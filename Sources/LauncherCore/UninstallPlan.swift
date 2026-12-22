import AppKit
import Darwin

/// A snapshot of exactly the files the user can review. Execution never expands the selection.
public struct UninstallPlan: Sendable {
    public struct Item: Identifiable, Sendable {
        public enum Kind: Sendable { case application, data, nameMatch }
        public let url: URL
        public let kind: Kind
        public let locked: Bool
        fileprivate let identity: Identity
        public var id: String { url.path }
        public var preselected: Bool { !locked && kind != .nameMatch }

        public func size() -> Int64? {
            guard !locked, Identity(url) == identity else { return nil }
            let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey]
            if !identity.directory {
                return (try? url.resourceValues(forKeys: Set(keys)).fileSize).map(Int64.init)
            }
            var readable = true
            guard let files = FileManager.default.enumerator(
                at: url, includingPropertiesForKeys: keys, options: [],
                errorHandler: { _, _ in readable = false; return false }
            ) else { return nil }
            var bytes: Int64 = 0
            let keySet = Set(keys)
            for case let file as URL in files {
                guard !Task.isCancelled, let info = try? file.resourceValues(forKeys: keySet) else { return nil }
                if info.isRegularFile == true && info.isSymbolicLink != true {
                    bytes += Int64(info.fileSize ?? 0)
                }
            }
            return readable ? bytes : nil
        }
    }

    fileprivate struct Identity: Equatable, Sendable {
        let volume: dev_t
        let inode: ino_t
        let owner: uid_t
        let birthSeconds: Int
        let birthNanoseconds: Int
        let directory: Bool
        let immutable: Bool

        init?(_ url: URL) {
            var info = stat()
            guard lstat(url.path, &info) == 0 else { return nil }
            let type = info.st_mode & S_IFMT
            guard type == S_IFREG || type == S_IFDIR else { return nil }
            volume = info.st_dev
            inode = info.st_ino
            owner = info.st_uid
            birthSeconds = info.st_birthtimespec.tv_sec
            birthNanoseconds = info.st_birthtimespec.tv_nsec
            directory = type == S_IFDIR
            immutable = info.st_flags & UInt32(UF_IMMUTABLE | SF_IMMUTABLE) != 0
        }
    }

    public struct Report: Sendable {
        public fileprivate(set) var moved = [URL]()
        public fileprivate(set) var errors = [String]()
        public fileprivate(set) var appMoveFailed = false
        public fileprivate(set) var finderAccessDenied = false
    }

    public let app: Application
    public let items: [Item]
    public let note: String?
    private let appIdentity: Identity
    private let roots: [URL]

    public static func isSupported(_ app: Application) -> Bool {
        isSupported(app, roots: AppIndex.installationDirectories)
    }

    private static func isSupported(_ app: Application, roots: [URL]) -> Bool {
        let url = app.url
        return url.pathExtension.lowercased() == "app"
            && url.standardizedFileURL.path == url.path
            && roots.contains { url.path.hasPrefix($0.path + "/") }
            && !url.path.lowercased().contains(".app/")
            && url.resolvingSymlinksInPath().path == url.path
            && url.path != Bundle.main.bundleURL.path
            && !(app.identifier?.lowercased().hasPrefix("com.apple.") ?? false)
    }

    public static func scan(_ app: Application) -> Self? {
        scan(app, roots: AppIndex.installationDirectories,
             library: FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library"))
    }

    static func scan(_ app: Application, roots: [URL], library: URL) -> Self? {
        let fm = FileManager.default
        guard isSupported(app, roots: roots), let identity = Identity(app.url), identity.directory,
              matchesBundle(app) else { return nil }

        var items = [Item]()
        var seen = Set<String>()
        func add(_ url: URL, _ kind: Item.Kind) {
            guard seen.insert(url.path.lowercased()).inserted,
                  url.resolvingSymlinksInPath().path == url.path,
                  let file = Identity(url) else { return }
            // A Finder-style recycle can ask for authorization even when the
            // current process cannot delete the bundle directly.
            let locked = file.immutable || !fm.isReadableFile(atPath: url.path)
                || (kind != .application && !fm.isDeletableFile(atPath: url.path))
            items.append(Item(url: url, kind: kind, locked: locked, identity: file))
        }
        add(app.url, .application)
        guard items.first?.locked == false else { return nil }
        func plan(_ note: String? = nil) -> Self {
            Self(app: app, items: items, note: note, appIdentity: identity, roots: roots)
        }
        guard let id = app.identifier, validIdentifier(id), id != Bundle.main.bundleIdentifier else {
            return plan("Ohne eindeutige Bundle-ID wird nur die App angeboten.")
        }
        if hasOtherCopy(app, roots: roots) {
            return plan("Eine weitere Kopie ist installiert. Die gemeinsamen Daten bleiben erhalten.")
        }

        func include(_ directory: String, _ component: String, _ kind: Item.Kind = .data) {
            let folder = library.appending(component: directory, directoryHint: .isDirectory)
            add(folder.appending(component: component, directoryHint: .notDirectory), kind)
        }
        let identifiers = embeddedIdentifiers(in: app.url, parent: id).union([id])
        for bundleID in identifiers.sorted() {
            for directory in ["Application Scripts", "Application Support", "Caches", "Containers",
                              "HTTPStorages", "Logs", "WebKit", "Cookies", "Preferences"] {
                include(directory, bundleID)
            }
            include("HTTPStorages", bundleID + ".binarycookies")
            include("Cookies", bundleID + ".binarycookies")
            include("Preferences", bundleID + ".plist")
            include("Saved Application State", bundleID + ".savedState")
            include("LaunchAgents", bundleID + ".plist")
        }
        let byHost = library.appending(path: "Preferences/ByHost")
        if byHost.resolvingSymlinksInPath().path == byHost.path,
           let entries = try? fm.contentsOfDirectory(atPath: byHost.path) {
            for name in entries where name.hasSuffix(".plist") {
                let stem = name.dropLast(6)
                guard let dot = stem.lastIndex(of: "."), identifiers.contains(String(stem[..<dot])),
                      UUID(uuidString: String(stem[stem.index(after: dot)...])) != nil else { continue }
                add(byHost.appending(component: name), .data)
            }
        }

        // A filename alone is not evidence of exclusive ownership. Require explicit opt-in.
        let name = app.url.deletingPathExtension().lastPathComponent
        if !name.hasPrefix("."), name.count > 1, !name.contains(":") {
            for directory in ["Application Support", "Caches", "Logs"] {
                include(directory, name, .nameMatch)
            }
        }
        return plan()
    }

    // Only trust IDs actually present in this bundle, never a global prefix search in Library.
    private static func embeddedIdentifiers(in app: URL, parent: String) -> Set<String> {
        var result = Set<String>()
        for path in ["PlugIns", "Extensions", "XPCServices", "Library/LoginItems", "Frameworks"] {
            let folder = app.appending(path: "Contents/" + path)
            guard folder.resolvingSymlinksInPath().path == folder.path,
                  let entries = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { continue }
            for entry in entries where !entry.hasPrefix(".") {
                let url = folder.appending(component: entry)
                guard ["appex", "xpc", "app"].contains(url.pathExtension),
                      url.resolvingSymlinksInPath().path == url.path,
                      let id = Bundle(url: url)?.bundleIdentifier,
                      id.hasPrefix(parent + "."), validIdentifier(id) else { continue }
                result.insert(id)
            }
        }
        return result
    }

    private static func validIdentifier(_ id: String) -> Bool {
        let parts = id.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count >= 2 && parts.allSatisfy { part in
            !part.isEmpty && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
    }

    private static func matchesBundle(_ app: Application) -> Bool {
        // Read the current plist on disk instead of relying on Bundle's cached metadata.
        guard let data = try? Data(contentsOf: app.url.appending(path: "Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleExecutable"] is String else { return false }
        return (info["CFBundleIdentifier"] as? String) == app.identifier
    }

    private static func hasOtherCopy(_ app: Application, roots: [URL]) -> Bool {
        AppIndex.scan(in: roots).contains {
            $0.identifier?.lowercased() == app.identifier?.lowercased() && Identity($0.url) != Identity(app.url)
        }
    }

    // Moving a directory to another parent can require write access to the
    // directory itself, even when /Applications is writable.
    public var prefersFinder: Bool {
        appIdentity.owner != geteuid() || !FileManager.default.isDeletableFile(atPath: app.url.path)
    }

    public func moveToTrash(selection: Set<String>, useFinder: Bool = false) async -> Report {
        await execute(selection: selection) { url in
            if url.path == app.url.path {
                if useFinder || prefersFinder {
                    try FinderTrash.move(url)
                    return
                }
                let moved = try await NSWorkspace.shared.recycle([url])
                guard moved.keys.contains(where: { $0.path == url.path }) else {
                    throw CocoaError(.fileWriteUnknown)
                }
            } else {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            }
        }
    }

    func execute(selection: Set<String>, move: (URL) async throws -> Void) async -> Report {
        var report = Report()
        let chosen = items.filter { selection.contains($0.id) }
        guard !chosen.isEmpty, chosen.count == selection.count, !chosen.contains(where: \.locked),
              Self.isSupported(app, roots: roots), Identity(app.url) == appIdentity, Self.matchesBundle(app),
              !chosen.contains(where: { $0.kind != .application }) || !Self.hasOtherCopy(app, roots: roots)
        else {
            report.errors.append("Die App oder die Auswahl hat sich geändert. Bitte erneut prüfen.")
            return report
        }
        // Move the application first. If that fails, leave its data untouched.
        for item in chosen {
            let path = (item.id as NSString).abbreviatingWithTildeInPath
            do {
                guard item.url.resolvingSymlinksInPath().path == item.id, Identity(item.url) == item.identity else {
                    report.errors.append("\(path) – seit der Prüfung geändert oder nicht mehr vorhanden.")
                    if item.kind == .application { break }
                    continue
                }
                try await move(item.url)
                report.moved.append(item.url)
            } catch {
                report.errors.append("\(path) – \(error.localizedDescription)")
                if item.kind == .application {
                    report.appMoveFailed = true
                    report.finderAccessDenied = error as? FinderTrash.Failure == .accessDenied
                    break
                }
            }
        }
        return report
    }
}

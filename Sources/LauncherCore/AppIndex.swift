import Foundation

public struct Application: Sendable, Equatable {
    public let name: String
    public let url: URL
    public let identifier: String?
    public let iconPath: String
    let path: String
    private let modified: Date?
    private let asciiKeys: Bool
    private static let locale = Locale(identifier: "de_DE")
    private let keys: [String]
    private let initials: String

    public init(name: String, url: URL, identifier: String? = nil, resolved: URL? = nil, modified: Date? = nil) {
        path = url.path
        iconPath = resolved?.path ?? path
        self.modified = modified
        self.name = name
        self.url = url
        self.identifier = identifier
        let filename = url.deletingPathExtension().lastPathComponent
        keys = (name == filename ? [name] : [name, filename]).map(Self.normalize)
        asciiKeys = keys.allSatisfy { $0.utf8.allSatisfy { $0 < 128 } }
        initials = Self.normalize(String(name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).compactMap(\.first)))
    }

    static func normalize(_ input: String) -> String {
        input.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                      locale: locale).filter { !$0.isWhitespace }
    }

    // ASCII names can be compared byte by byte. Keep grapheme boundaries for all other names.
    func score(_ query: String, bytes: [UInt8]) -> Int? {
        let initialsMatch = asciiKeys ? initials.utf8.starts(with: bytes) : initials.hasPrefix(query)
        var best: Int?
        for key in keys {
            let score = asciiKeys
                ? Self.score(key.utf8, query: bytes, initialsMatch: initialsMatch)
                : Self.score(key, query: query, initialsMatch: initialsMatch)
            if let score { best = max(best ?? Int.min, score) }
        }
        return best
    }

    private static func score<K: Collection, Q: Collection>(_ key: K, query: Q, initialsMatch: Bool) -> Int?
    where K.Element == Q.Element, K.Element: Equatable {
        if key.starts(with: query) { return key.count == query.count ? 10000 : 8000 - key.count }
        if initialsMatch { return 7000 - key.count }

        // A contiguous match outranks even an earlier fuzzy match.
        var next = query.startIndex
        var distance = 0
        for index in key.indices {
            if key[index] == query.first && key[index...].starts(with: query) { return 6000 - key.count }
            if next != query.endIndex {
                if key[index] == query[next] { query.formIndex(after: &next) }
                else { distance += 1 }
            }
        }
        return next == query.endIndex ? 4000 - distance * 10 - key.count : nil
    }
}

public enum AppIndex {
    public static let installationDirectories = [
        URL(filePath: "/Applications"),
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications")
    ]

    public static let systemDirectories = [
        URL(filePath: "/System/Applications"),
        URL(filePath: "/System/Library/CoreServices/Applications"),
        // Index Finder directly to avoid listing background agents in CoreServices.
        URL(filePath: "/System/Library/CoreServices/Finder.app")
    ]

    public static let directories = installationDirectories + systemDirectories

    public static func scan(in roots: [URL] = directories, excluding ownID: String? = nil) -> [Application] {
        let manager = FileManager.default
        var apps = [Application]()
        var seen = Set<URL>()
        let keys: Set<URLResourceKey> = [.isHiddenKey, .isSymbolicLinkKey, .isDirectoryKey, .localizedNameKey, .contentModificationDateKey]

        func addApplication(at url: URL, info: URLResourceValues) {
            let resolved = url.resolvingSymlinksInPath()
            guard seen.insert(resolved).inserted,
                  let bundle = Bundle(url: url), bundle.executableURL != nil,
                  ownID == nil || bundle.bundleIdentifier != ownID else { return }
            let display = info.localizedName ?? manager.displayName(atPath: url.path)
            let name = display.hasSuffix(".app") ? String(display.dropLast(4)) : display
            apps.append(Application(name: name, url: url, identifier: bundle.bundleIdentifier,
                                    resolved: resolved, modified: info.contentModificationDate))
        }

        for root in roots {
            if root.pathExtension.lowercased() == "app" {
                if let info = try? root.resourceValues(forKeys: keys) {
                    addApplication(at: root, info: info)
                }
                continue
            }
            guard let files = manager.enumerator(at: root, includingPropertiesForKeys: Array(keys),
                                                options: [.skipsPackageDescendants])
            else { continue }
            for case let url as URL in files {
                guard let info = try? url.resourceValues(forKeys: keys) else { continue }
                // Safari can be a Finder-hidden symlink into the system cryptex.
                if info.isHidden == true && (info.isSymbolicLink != true || url.lastPathComponent.hasPrefix(".")) {
                    if info.isDirectory == true { files.skipDescendants() }
                    continue
                }
                guard url.pathExtension.lowercased() == "app" else { continue }
                if info.isDirectory == true { files.skipDescendants() }
                addApplication(at: url, info: info)
            }
        }
        return apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static let suggestions = [
        "com.apple.Safari", "com.apple.mail", "com.apple.Notes", "com.apple.iCal",
        "com.apple.Music", "com.apple.systempreferences", "com.apple.Terminal"
    ]

    public static func search(_ query: String, in apps: [Application], recent: [String] = []) -> [Application] {
        let term = Application.normalize(query)
        let bytes = Array(term.utf8)
        let bonuses = Dictionary(recent.enumerated().map { ($0.element, max(0, 100 - $0.offset)) },
                                 uniquingKeysWith: max)
        var ranked: [(score: Int, index: Int)] = []
        ranked.reserveCapacity(apps.count)
        for (index, app) in apps.enumerated() {
            if term.isEmpty {
                let initial = suggestions.firstIndex(of: app.identifier ?? "").map { 10 - $0 } ?? 0
                ranked.append((max(initial, bonuses[app.path] ?? 0), index))
            } else if let score = app.score(term, bytes: bytes) {
                ranked.append((score + (bonuses[app.path] ?? 0), index))
            }
        }
        // Swift's stable sort preserves the original catalog order for equal scores.
        ranked.sort { $0.score > $1.score }
        return ranked.map { apps[$0.index] }
    }
}

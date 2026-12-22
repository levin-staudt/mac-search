import AppKit

struct UpdateInstaller: Sendable {
    let target: URL
    let publicKey: Data

    private static func fetch(_ url: URL, maxSize: Int) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("Mac-Search-Updater", forHTTPHeaderField: "User-Agent")
        let (file, response) = try await URLSession.shared.download(for: request)
        defer { try? FileManager.default.removeItem(at: file) }
        guard let http = response as? HTTPURLResponse else { throw UpdateError.metadata }
        guard http.statusCode == 200 else { throw UpdateError.request(http.statusCode) }
        let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize
        guard let size, size > 0, size <= maxSize else { throw UpdateError.incomplete }
        return try Data(contentsOf: file)
    }

    static func check(current: String) async throws -> UpdateRelease? {
        let json = try await fetch(UpdateRelease.endpoint, maxSize: 2_000_000)
        return try UpdateRelease.newer(in: json, than: current)
    }

    func prepare(_ release: UpdateRelease) async throws -> StagedUpdate {
        let name = UpdateRelease.archiveName
        async let signature = Self.fetch(release.asset(name + ".sig"), maxSize: 64)
        async let archive = Self.fetch(release.asset(name), maxSize: 64 * 1024 * 1024)
        return try await stage(archive, signature: signature, version: release.version)
    }

    func stage(_ data: Data, signature: Data, version: String) throws -> StagedUpdate {
        try UpdateRelease.verify(data, signature: signature, publicKey: publicKey)
        let files = FileManager.default
        guard target.pathExtension == "app",
              files.isWritableFile(atPath: target.deletingLastPathComponent().path),
              try target.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly != true else {
            throw UpdateError.notWritable
        }
        let local = try Data(contentsOf: target.appending(path: "Contents/Info.plist"))
        let metadata = try PropertyListSerialization.propertyList(from: local, format: nil) as? [String: Any]
        guard let localVersion = metadata?["CFBundleShortVersionString"] as? String,
              let current = AppVersion(localVersion), let candidate = AppVersion(version),
              candidate > current else { throw UpdateError.invalidApp }
        // Keep the staging area on the same volume so the final exchange is atomic.
        let directory = try files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                      appropriateFor: target, create: true)
        do {
            let zip = directory.appending(path: UpdateRelease.archiveName)
            try data.write(to: zip)
            try run("/usr/bin/ditto", ["-x", "-k", zip.path, directory.path])
            let app = directory.appending(path: "Mac Search.app")
            try run("/usr/bin/codesign", ["--verify", "--strict", "--deep", "--all-architectures", app.path])
            let plist = try Data(contentsOf: app.appending(path: "Contents/Info.plist"))
            let info = try PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any]
            let nextKey = try String(contentsOf: app.appending(path: "Contents/Resources/UpdatePublicKey.txt"),
                                     encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            guard Data(base64Encoded: nextKey) == publicKey,
                  metadata?["CFBundleIdentifier"] as? String == info?["CFBundleIdentifier"] as? String,
                  info?["CFBundleIdentifier"] as? String == "local.levin.mac-search",
                  info?["CFBundleShortVersionString"] as? String == version,
                  info?["CFBundleExecutable"] as? String == "mac-search",
                  let minimum = info?["LSMinimumSystemVersion"] as? String,
                  let required = AppVersion(minimum),
                  let installed = AppVersion(ProcessInfo.processInfo.operatingSystemVersion.versionString),
                  installed >= required else { throw UpdateError.invalidApp }
            return StagedUpdate(target: target, directory: directory, originalInfo: local)
        } catch {
            try? files.removeItem(at: directory)
            throw error
        }
    }

    private func run(_ path: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateError.invalidApp }
    }
}

private extension OperatingSystemVersion {
    var versionString: String { "\(majorVersion).\(minorVersion).\(patchVersion)" }
}

struct StagedUpdate: Sendable {
    let target: URL
    let directory: URL
    // A user may replace the installed bundle while a restart prompt is open.
    private let originalInfo: Data?

    init(target: URL, directory: URL, originalInfo: Data? = nil) {
        self.target = target
        self.directory = directory
        self.originalInfo = originalInfo
    }

    private var replacement: URL { directory.appending(path: "Mac Search.app") }

    @MainActor
    static func relaunch(_ url: URL) async throws {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        let app = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
        guard app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              app.bundleURL?.standardizedFileURL.path == url.standardizedFileURL.path else {
            throw UpdateError.restart
        }
        // Launch Services can return before the new process completes startup.
        for _ in 0..<100 {
            if app.isTerminated { throw UpdateError.restart }
            if app.isFinishedLaunching { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        app.terminate()
        throw UpdateError.restart
    }

    @MainActor
    func install(relaunch: (URL) async throws -> Void) async throws {
        let files = FileManager.default
        if let originalInfo,
           (try? Data(contentsOf: target.appending(path: "Contents/Info.plist"))) != originalInfo {
            try? files.removeItem(at: directory)
            throw UpdateError.invalidApp
        }
        guard renamex_np(target.path, replacement.path, UInt32(RENAME_SWAP)) == 0 else {
            try? files.removeItem(at: directory)
            throw UpdateError.notWritable
        }
        do {
            try await relaunch(target)
        } catch {
            guard renamex_np(target.path, replacement.path, UInt32(RENAME_SWAP)) == 0 else {
                throw UpdateError.rollback(replacement.path)
            }
            try? files.removeItem(at: directory)
            throw UpdateError.restart
        }
        try? files.removeItem(at: directory)
    }
}

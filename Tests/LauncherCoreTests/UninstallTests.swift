import Foundation
import Testing
@testable import LauncherCore

private struct Fixture {
    let base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appending(path: UUID().uuidString)
    var apps: URL { base.appending(path: "Applications") }
    var library: URL { base.appending(path: "Library") }
    let id = "test.example.Sample"

    func create(_ path: String, data: String = "test") throws -> URL {
        let url = base.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(data.utf8).write(to: url)
        return url
    }

    func app(_ name: String = "Sample", identifier: String? = nil) throws -> Application {
        let identifier = identifier ?? id
        let path = "Applications/\(name).app"
        _ = try create(path + "/Contents/MacOS/Sample")
        let info = ["CFBundleIdentifier": identifier, "CFBundleExecutable": "Sample", "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: base.appending(path: path + "/Contents/Info.plist"))
        return Application(name: name, url: base.appending(path: path), identifier: identifier)
    }

    func scan(_ application: Application) throws -> UninstallPlan {
        try #require(UninstallPlan.scan(application, roots: [apps], library: library))
    }

    func cleanup() { try? FileManager.default.removeItem(at: base) }
}

@Test func uninstallMatchesOnlySpecificData() async throws {
    let f = Fixture()
    defer { f.cleanup() }
    let app = try f.app()
    let cache = try f.create("Library/Caches/\(f.id)/data").deletingLastPathComponent()
    let prefs = try f.create("Library/Preferences/\(f.id).plist")
    let hostPrefs = try f.create("Library/Preferences/ByHost/\(f.id).\(UUID().uuidString).plist")
    let support = try f.create("Library/Application Support/Sample/private").deletingLastPathComponent()
    _ = try f.create("Library/Preferences/\(f.id).other.plist")
    _ = try f.create("Library/Caches/\(f.id)Pro/file")
    _ = try f.create("Library/Group Containers/\(f.id)/shared")
    _ = try f.create("Documents/Sample")
    let plan = try f.scan(app)
    #expect(Set(plan.items.filter(\.preselected).map(\.id)) == Set([app.url, cache, prefs, hostPrefs].map(\.path)))
    #expect(plan.items.filter { !$0.preselected }.map(\.id) == [support.path])
    #expect(plan.items.first { $0.id == cache.path }?.size() == 4)
    var calls = [String]()
    let report = await plan.execute(selection: [prefs.path, app.url.path]) { calls.append($0.path) }
    #expect(calls == [app.url.path, prefs.path])
    #expect(report.errors.isEmpty)
    #expect(await plan.execute(selection: []) { _ in Issue.record("Empty selection") }.moved.isEmpty)
    #expect(await plan.execute(selection: [app.url.path, f.base.path]) { _ in Issue.record("Unknown path") }.moved.isEmpty)
}

@Test func failedAppMovePreservesData() async throws {
    let f = Fixture()
    defer { f.cleanup() }
    let app = try f.app()
    _ = try f.create("Library/Application Scripts/\(f.id)/action")
    let plan = try f.scan(app)
    var calls = [String]()
    let report = await plan.execute(selection: Set(plan.items.map(\.id))) { url in
        calls.append(url.path)
        throw CocoaError(.fileWriteNoPermission)
    }
    #expect(plan.items.count == 2)
    #expect(calls == [app.url.path])
    #expect(report.errors.count == 1)
    #expect(report.moved.isEmpty)
    #expect(report.appMoveFailed)
}

@Test func duplicateInstallationProtectsSharedFiles() async throws {
    let f = Fixture()
    defer { f.cleanup() }
    let app = try f.app()
    _ = try f.create("Library/Containers/\(f.id)/database")
    let plan = try f.scan(app)
    #expect(plan.items.count == 2)
    _ = try f.app("Second")
    let refreshed = try f.scan(app)
    #expect(refreshed.items.map(\.id) == [app.url.path])
    let report = await plan.execute(selection: Set(plan.items.map(\.id))) { _ in Issue.record("Stale plan") }
    #expect(!report.errors.isEmpty)
}

@Test func symlinksAndReplacementsAreSkipped() async throws {
    let f = Fixture()
    defer { f.cleanup() }
    let app = try f.app()
    let outside = try f.create("Other/\(f.id)/secret")
    let cache = try f.create("Library/Caches/\(f.id)/small").deletingLastPathComponent()
    let fm = FileManager.default
    try fm.createSymbolicLink(at: f.library.appending(path: "Logs"), withDestinationURL: f.base.appending(path: "Other"))
    try fm.createSymbolicLink(at: cache.appending(path: "link"), withDestinationURL: outside)
    let plan = try f.scan(app)
    #expect(plan.items.count == 2)
    #expect(plan.items.last?.size() == 4)
    try fm.moveItem(at: cache, to: f.base.appending(path: "Old"))
    _ = try f.create("Library/Caches/\(f.id)/different")
    let report = await plan.execute(selection: [cache.path]) { _ in Issue.record("Replaced folder") }
    #expect(report.errors.count == 1)
    try fm.moveItem(at: app.url, to: f.base.appending(path: "Original"))
    try fm.createSymbolicLink(at: app.url, withDestinationURL: f.base.appending(path: "Original"))
    #expect(UninstallPlan.scan(app, roots: [f.apps], library: f.library) == nil)
    #expect(await plan.execute(selection: [app.url.path]) { _ in Issue.record("Replaced app") }.moved.isEmpty)
}

@Test func systemAppsAndUnsafeIdentifiers() throws {
    let f = Fixture()
    defer { f.cleanup() }
    let app = try f.app(identifier: "../../Other")
    #expect(!UninstallPlan.isSupported(app))
    #expect(!UninstallPlan.isSupported(Application(name: "Finder", url: URL(filePath: "/System/Library/CoreServices/Finder.app"))))
    _ = try f.create("Other/file")
    let plan = try f.scan(app)
    #expect(plan.items.map(\.id) == [app.url.path])
    #expect(plan.note != nil)
}

@Test func extensionDataNeedsAnEmbeddedBundle() throws {
    let f = Fixture()
    defer { f.cleanup() }
    let app = try f.app()
    let widget = try f.app("Widget", identifier: f.id + ".Widget")
    let plugins = app.url.appending(path: "Contents/PlugIns")
    try FileManager.default.createDirectory(at: plugins, withIntermediateDirectories: true)
    try FileManager.default.moveItem(at: widget.url, to: plugins.appending(path: "Widget.appex"))
    let cache = try f.create("Library/Caches/\(f.id).Widget/data").deletingLastPathComponent()
    _ = try f.create("Library/Caches/\(f.id).Other/data")
    let plan = try f.scan(app)
    #expect(plan.items.map(\.id) == [app.url.path, cache.path])
}


@Test func authorizationCanBeRequestedForReadOnlyParent() async throws {
    let f = Fixture()
    defer { f.cleanup() }
    let app = try f.app()
    let fm = FileManager.default
    try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: f.apps.path)
    defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.apps.path) }
    let plan = try f.scan(app)
    #expect(plan.items.first?.preselected == true)
    let report = await plan.execute(selection: [app.url.path]) { _ in throw CocoaError(.userCancelled) }
    #expect(report.appMoveFailed)
    #expect(report.moved.isEmpty)
}

@Test func finderCancellationAndDenialPreserveRelatedData() async throws {
    let f = Fixture()
    defer { f.cleanup() }
    let app = try f.app()
    let prefs = try f.create("Library/Preferences/\(f.id).plist")
    let plan = try f.scan(app)
    #expect(!plan.prefersFinder)
    for code in [-1743, -1744, -128, -1712] {
        let report = await plan.execute(selection: [app.url.path, prefs.path]) { url in
            #expect(url == app.url)
            throw FinderTrash.failure(for: code)
        }
        #expect(report.appMoveFailed)
        #expect(report.finderAccessDenied == (code == -1743 || code == -1744))
        #expect(report.moved.isEmpty)
    }
}

@Test func finderRetryRevalidatesTheSelectedBundle() async throws {
    let f = Fixture()
    defer { f.cleanup() }
    let app = try f.app()
    let plan = try f.scan(app)
    try FileManager.default.moveItem(at: app.url, to: f.base.appending(path: "Old.app"))
    let replacement = try f.app()
    let report = await plan.moveToTrash(selection: [app.url.path], useFinder: true)
    #expect(!report.errors.isEmpty)
    #expect(report.moved.isEmpty)
    #expect(FileManager.default.fileExists(atPath: replacement.url.path))
}

import Foundation

/// System apps change rarely. Retain them across ordinary changes in the two writable roots.
public struct CatalogSnapshot: Sendable {
    private let system: [Application]
    public let apps: [Application]

    public init(excluding ownID: String?, reusingSystemFrom previous: Self? = nil) {
        let installed = AppIndex.scan(in: AppIndex.installationDirectories, excluding: ownID)
        let system = previous?.system ?? AppIndex.scan(in: AppIndex.systemDirectories, excluding: ownID)
        self.init(installed: installed, system: system)
    }

    init(installed: [Application], system: [Application]) {
        self.system = system
        let paths = Set(installed.map(\.iconPath))
        apps = (installed + system.filter { !paths.contains($0.iconPath) }).sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    // FSEvents delivers affected directories. Preserve changes to metadata, executables,
    // localized names and icons, but ignore churn in frameworks and other bundle internals.
    public static func affectsCatalog(_ directory: String) -> Bool {
        let path = directory.lowercased()
        guard let marker = path.range(of: ".app/") else { return true }
        let suffix = path[marker.upperBound...].split(separator: "/")
        if suffix.isEmpty { return true }
        guard suffix[0] == "contents" else { return false }
        if suffix.count == 1 { return true }
        if suffix.count == 2 { return suffix[1] == "macos" || suffix[1] == "resources" }
        return suffix.count == 3 && suffix[1] == "resources" && suffix[2].hasSuffix(".lproj")
    }
}

import Foundation
import Testing
@testable import LauncherCore

@Test func catalogEvents() {
    for directory in ["/Applications", "/Applications/Subfolder", "/Applications/Example.app/",
                      "/Applications/Example.app/Contents", "/Applications/Example.app/Contents/MacOS/",
                      "/Applications/Example.app/Contents/Resources",
                      "/Applications/Example.APP/Contents/Resources/de.lproj"] {
        #expect(CatalogSnapshot.affectsCatalog(directory))
    }
    for directory in ["/Applications/Example.app/Contents/Frameworks",
                      "/Applications/Example.app/Contents/Developer/Library/Xcode",
                      "/Applications/Example.app/Contents/Resources/Dictionaries/en"] {
        #expect(!CatalogSnapshot.affectsCatalog(directory))
    }
}

@Test func catalogMergePreservesSymlinkPrecedence() {
    let target = URL(filePath: "/System/Applications/Example.app")
    let link = Application(name: "Example", url: URL(filePath: "/Applications/Example.app"), resolved: target)
    let system = Application(name: "Example", url: target)
    let other = Application(name: "Books", url: URL(filePath: "/System/Applications/Books.app"))
    let snapshot = CatalogSnapshot(installed: [link], system: [other, system])
    #expect(snapshot.apps == [other, link])
    #expect(link.iconPath == target.path)
}

@Test func incrementalCatalogMatchesFullScan() {
    let snapshot = CatalogSnapshot(excluding: nil)
    let next = CatalogSnapshot(excluding: nil, reusingSystemFrom: snapshot)
    #expect(next.apps == snapshot.apps)
    #expect(next.apps == AppIndex.scan())
}

@Test func finderIsSearchableAndProtected() throws {
    let snapshot = CatalogSnapshot(excluding: "local.levin.mac-search")
    let matches = AppIndex.search("finder", in: snapshot.apps)
    let finder = try #require(matches.first)
    #expect(finder.identifier == "com.apple.finder")
    #expect(finder.iconPath == "/System/Library/CoreServices/Finder.app")
    #expect(matches.filter { $0.identifier == "com.apple.finder" }.count == 1)
    #expect(!UninstallPlan.isSupported(finder))
}

@Test func contiguousMatchOutranksEarlierFuzzyMatch() {
    let apps = ["aXbYc", "aXbYcabc", "A Big Cat", "abcde", "abc"].map {
        Application(name: $0, url: URL(filePath: "/Applications/\($0).app"))
    }
    #expect(AppIndex.search("abc", in: apps).map(\.name) == ["abc", "abcde", "A Big Cat", "aXbYcabc", "aXbYc"])
}

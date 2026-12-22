import Foundation
import ServiceManagement
import Testing
@testable import mac_search

@MainActor
@Test(arguments: [true, false])
func askOnlyOnce(accept: Bool) {
    let suite = "LoginTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    var count = 0
    func prompt() -> Bool {
        AppServices.requestLoginItem(defaults: defaults, status: .notRegistered) {
            count += 1
            return accept
        }
    }
    #expect(prompt() == accept)
    #expect(!prompt())
    #expect(count == 1)
}

@MainActor
@Test func respectExistingLoginItem() {
    for status in [SMAppService.Status.enabled, .requiresApproval, .notFound] {
        let suite = "LoginTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let requested = AppServices.requestLoginItem(defaults: defaults, status: status) {
            Issue.record("Unexpected prompt for \(status.rawValue)")
            return true
        }
        #expect(!requested)
    }
}

@Test func stableNewerReleaseOnly() throws {
    func release(_ tag: String, draft: Bool = false, prerelease: Bool = false) throws -> UpdateRelease? {
        let json = #"{"tag_name":"\#(tag)","draft":\#(draft),"prerelease":\#(prerelease),"assets":[{"name":"Mac-Search.zip"},{"name":"Mac-Search.zip.sig"}],"html_url":"https://example.org"}"#
        return try UpdateRelease.newer(in: Data(json.utf8), than: "1.9.0")
    }
    let update = try #require(try release("v1.10.0"))
    #expect(update.notes.absoluteString == "https://github.com/levin-staudt/mac-search/releases/tag/v1.10.0")
    #expect(try release("v1.9") == nil)
    #expect(try release("v1.8.9") == nil)
    #expect(throws: Error.self) { try release("v2.0.0", draft: true) }
    #expect(throws: Error.self) { try release("v2.0.0", prerelease: true) }
    for tag in ["v2.0-rc1", "v2.0/path", "v02.0", "v2..0", "v2.3.4.5", "2.0"] {
        #expect(throws: Error.self) { try release(tag) }
    }
}

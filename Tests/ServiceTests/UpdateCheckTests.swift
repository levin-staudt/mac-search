@testable import mac_search
import Foundation
import Testing

@MainActor
struct UpdateCheckTests {
    private final class Fixture {
        let suite = "UpdateChecksTests.\(UUID().uuidString)"
        var defaults: UserDefaults { UserDefaults(suiteName: suite)! }
        var now = Date.now
        var requests = 0
        var result: Result<UpdateRelease?, Error> = .success(nil)

        @MainActor func checks(version: String = "1.2.0") -> UpdateChecks {
            UpdateChecks(current: version, defaults: defaults, now: { self.now }) { _ in
                self.requests += 1
                return try self.result.get()
            }
        }

        deinit { defaults.removePersistentDomain(forName: suite) }
    }

    @Test func launchWakeAndManualCheckShareOneRequest() async throws {
        let f = Fixture()
        let checks = f.checks()
        #expect(checks.automatic)
        let first = try #require(checks.schedule())
        #expect(checks.schedule() == nil)
        let manual = checks.request()
        _ = try await first.value
        _ = try await manual.value
        #expect(f.requests == 1)
        #expect(checks.lastSuccess == f.now)

        f.now.addTimeInterval(86_399)
        let restarted = f.checks()
        #expect(restarted.schedule() == nil)
        f.now.addTimeInterval(1)
        let due = try #require(restarted.schedule())
        _ = try await due.value
        #expect(f.requests == 2)

        f.now.addTimeInterval(4 * 86_400)
        let afterSleep = try #require(restarted.schedule())
        _ = try await afterSleep.value
        #expect(restarted.schedule() == nil)
        #expect(f.requests == 3)
    }

    @Test func disabledSurvivesRestartAndAllowsManualChecks() async throws {
        let f = Fixture()
        f.checks().automatic = false
        let restarted = f.checks()
        #expect(!restarted.automatic)
        #expect(restarted.schedule() == nil)
        _ = try await restarted.request().value
        #expect(f.requests == 1)
        f.now.addTimeInterval(2 * 86_400)
        #expect(restarted.schedule() == nil)
        restarted.automatic = true
        _ = try await restarted.request().value
        #expect(f.requests == 2)
    }

    @Test func offlineAttemptRetainsHintWithoutRetryLoop() async throws {
        let f = Fixture()
        f.result = .success(UpdateRelease(tag: "v1.3.0"))
        let checks = f.checks()
        _ = try await checks.request().value
        let lastSuccess = f.now
        #expect(checks.available?.version == "1.3.0")
        f.now.addTimeInterval(86_400)
        f.result = .failure(URLError(.notConnectedToInternet))
        let offline = try #require(checks.schedule())
        _ = await offline.result
        let restart = f.checks()
        #expect(restart.schedule() == nil)
        #expect(restart.lastSuccess == lastSuccess)
        #expect(restart.available?.version == "1.3.0")
        #expect(f.checks(version: "1.3.0").available == nil)
        #expect(f.requests == 2)
    }

    @Test func manualCheckResetsIntervalAndRemovesWithdrawnRelease() async throws {
        let f = Fixture()
        let checks = f.checks()
        f.result = .success(UpdateRelease(tag: "v1.3.0"))
        _ = try await checks.request().value
        f.now.addTimeInterval(43_200)
        f.result = .success(nil)
        _ = try await checks.request().value
        #expect(checks.available == nil)
        f.now.addTimeInterval(43_200)
        #expect(checks.schedule() == nil)
        #expect(f.requests == 2)
    }
}

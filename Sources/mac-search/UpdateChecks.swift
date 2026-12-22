import Foundation
import Observation

struct AppVersion: Comparable, Sendable {
    private let parts: [Int]

    init?(_ value: String) {
        let fields = value.split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(fields.count) else { return nil }
        var values: [Int] = []
        for field in fields {
            guard let number = Int(field), number >= 0, String(number) == field else { return nil }
            values.append(number)
        }
        parts = values.count == 2 ? values + [0] : values
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.parts.lexicographicallyPrecedes(rhs.parts)
    }
}

struct UpdateRelease: Sendable {
    let tag: String
    var version: String { String(tag.dropFirst()) }

    func page(repository: String) -> URL {
        URL(string: "https://github.com/levin-staudt/\(repository)/releases")!.appending(path: "tag/\(tag)")
    }

    private struct Response: Decodable {
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
    }

    // Only accept stable numeric version tags. Never open URLs from GitHub metadata.
    static func newer(in data: Data, than installed: String) throws -> Self? {
        let info = try JSONDecoder().decode(Response.self, from: data)
        guard !info.draft, !info.prerelease, info.tag_name.first == "v",
              let candidate = AppVersion(String(info.tag_name.dropFirst())),
              let current = AppVersion(installed) else { throw URLError(.cannotParseResponse) }
        return candidate > current ? Self(tag: info.tag_name) : nil
    }

    static func check(repository: String, installed: String) async throws -> Self? {
        let endpoint = URL(string: "https://api.github.com/repos/levin-staudt/\(repository)/releases/latest")!
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("\(repository)/\(installed)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try newer(in: data, than: installed)
    }
}

/// Shared by the daily schedule and the manual command. Only the manual command
/// presents progress or errors. A check never starts an installation.
@MainActor @Observable
final class UpdateChecks {
    private enum Key {
        static let automatic = "automaticUpdateChecks"
        static let attempted = "lastUpdateAttempt"
        static let completed = "lastSuccessfulUpdateCheck"
        static let available = "availableUpdateTag"
    }

    private let defaults: UserDefaults
    private let now: () -> Date
    private let lookup: (String) async throws -> UpdateRelease?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var inFlight: Task<UpdateRelease?, Error>?

    let current: String
    private(set) var available: UpdateRelease?
    private(set) var lastSuccess: Date?
    var automatic: Bool {
        didSet {
            defaults.set(automatic, forKey: Key.automatic)
            schedule()
        }
    }

    init(current: String, defaults: UserDefaults = .standard, now: @escaping () -> Date = { .now },
         lookup: @escaping (String) async throws -> UpdateRelease?) {
        self.current = current
        self.defaults = defaults
        self.now = now
        self.lookup = lookup
        automatic = defaults.object(forKey: Key.automatic) as? Bool ?? true
        lastSuccess = defaults.object(forKey: Key.completed) as? Date
        if let tag = defaults.string(forKey: Key.available), tag.first == "v",
           let candidate = AppVersion(String(tag.dropFirst())), let installed = AppVersion(current),
           candidate > installed {
            available = UpdateRelease(tag: tag)
        } else {
            defaults.removeObject(forKey: Key.available)
        }
    }

    // One non-repeating timer. Re-evaluate the wall clock on launch, wake and clock changes.
    @discardableResult
    func schedule() -> Task<UpdateRelease?, Error>? {
        timer?.invalidate()
        timer = nil
        guard automatic, inFlight == nil else { return nil }
        let date = now()
        if let last = defaults.object(forKey: Key.attempted) as? Date, last <= date {
            let due = last.addingTimeInterval(24 * 60 * 60)
            if due > date {
                let next = Timer(fire: due, interval: 0, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated { _ = self?.schedule() }
                }
                next.tolerance = 300
                RunLoop.main.add(next, forMode: .common)
                timer = next
                return nil
            }
        }
        return request()
    }

    @discardableResult
    func request() -> Task<UpdateRelease?, Error> {
        if let inFlight { return inFlight }
        timer?.invalidate()
        // Record attempts as well as successes to avoid retry loops when offline.
        defaults.set(now(), forKey: Key.attempted)
        let task = Task {
            defer {
                inFlight = nil
                schedule()
            }
            let result = try await lookup(current)
            available = result
            lastSuccess = now()
            defaults.set(result?.tag, forKey: Key.available)
            defaults.set(lastSuccess, forKey: Key.completed)
            return result
        }
        inFlight = task
        return task
    }
}

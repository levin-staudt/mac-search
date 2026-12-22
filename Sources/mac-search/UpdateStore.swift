import AppKit
import Observation

@MainActor @Observable
final class UpdateStore {
    enum State {
        case idle, checking, current, downloading, restarting, failed(String)
    }

    let checks = UpdateChecks(current: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
    var current: String { checks.current }
    private(set) var state: State = .idle

    var busy: Bool {
        switch state {
        case .checking, .downloading, .restarting: true
        default: false
        }
    }

    func close() {
        if !busy { state = .idle }
    }

    func check() {
        guard !busy else { return }
        state = .checking
        Task {
            do {
                let release = try await checks.request().value
                state = release == nil ? .current : .idle
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }

    // The delegate releases global shortcuts only after the package is verified.
    @ObservationIgnored var prepareForRestart: () throws -> Void = {}
    @ObservationIgnored var resumeAfterFailure: () -> Void = {}

    var restarting: Bool {
        if case .restarting = state { return true }
        return false
    }

    func install() {
        guard !busy, let release = checks.available else { return }
        state = .downloading
        Task {
            do {
                guard let url = Bundle.main.url(forResource: "UpdatePublicKey", withExtension: "txt"),
                      let key = try? Data(base64Encoded: String(contentsOf: url, encoding: .utf8)
                        .trimmingCharacters(in: .whitespacesAndNewlines)) else { throw UpdateError.signature }
                let installer = UpdateInstaller(target: Bundle.main.bundleURL, publicKey: key)
                let update = try await installer.prepare(release)
                state = .restarting
                do {
                    try prepareForRestart()
                } catch {
                    try? FileManager.default.removeItem(at: update.directory)
                    throw error
                }
                do {
                    try await update.install(relaunch: StagedUpdate.relaunch)
                } catch {
                    resumeAfterFailure()
                    throw error
                }
                state = .idle
                NSApp.terminate(nil)
            } catch CocoaError.userCancelled {
                state = .idle
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }
}

import AppKit
import Observation
import ServiceManagement

@MainActor @Observable
final class AppServices: NSObject {
    let name: String
    let repository: String
    let updates: UpdateChecks
    private(set) var login = SMAppService.mainApp.status
    private(set) var loginError: String?

    init(name: String, repository: String) {
        self.name = name
        self.repository = repository
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        updates = UpdateChecks(current: version) { installed in
            try await UpdateRelease.check(repository: repository, installed: installed)
        }
    }

    func start() {
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(reschedule),
                                                          name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reschedule),
                                               name: .NSSystemClockDidChange, object: nil)
        updates.schedule()
        guard Self.requestLoginItem(status: login, ask: confirmLoginItem) else { return }
        setLogin(true)
        if login == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        } else if let loginError {
            let alert = NSAlert()
            alert.messageText = "Autostart konnte nicht aktiviert werden"
            alert.informativeText = loginError
            alert.runModal()
        }
    }

    @objc private func reschedule(_ notification: Notification) {
        updates.schedule()
    }

    static func requestLoginItem(defaults: UserDefaults = .standard, status: SMAppService.Status,
                                 ask: () -> Bool) -> Bool {
        guard !defaults.bool(forKey: "firstLaunchCompleted") else { return false }
        let accepted = status == .notRegistered && ask()
        defaults.set(true, forKey: "firstLaunchCompleted")
        return accepted
    }

    private func confirmLoginItem() -> Bool {
        let alert = NSAlert()
        alert.messageText = "\(name) bei Anmeldung starten?"
        alert.informativeText = "So ist \(name) nach jeder Anmeldung direkt in der Menüleiste verfügbar. Du kannst das später in den Einstellungen ändern."
        alert.addButton(withTitle: "Bei Anmeldung starten")
        alert.addButton(withTitle: "Nein, danke").keyEquivalent = "\u{1b}"
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }

    func refreshLogin() {
        let status = SMAppService.mainApp.status
        if status != login { loginError = nil }
        login = status
    }

    func setLogin(_ enabled: Bool) {
        refreshLogin()
        loginError = nil
        if enabled && login == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
            return
        }
        guard enabled != (login == .enabled) else { return }
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            loginError = "Prüfe, ob \(name) im Ordner „Programme“ liegt. " + error.localizedDescription
        }
        refreshLogin()
    }
}

import ServiceManagement
import SwiftUI

struct GeneralSection: View {
    let services: AppServices

    var body: some View {
        Section("Allgemein") {
            Toggle(isOn: Binding(get: { services.login == .enabled }, set: services.setLogin)) {
                Label("Bei Anmeldung starten", systemImage: "person.crop.circle")
            }
            .toggleStyle(.switch)
            if services.login == .requiresApproval {
                Button("Autostart in den Systemeinstellungen erlauben") {
                    SMAppService.openSystemSettingsLoginItems()
                }.buttonStyle(.link)
            }
            if let error = services.loginError {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
        }
        .onAppear { services.refreshLogin() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            services.refreshLogin()
        }
    }
}

struct UpdatesSection: View {
    let services: AppServices
    private var updates: UpdateStore { services.updater }

    var body: some View {
        @Bindable var checks = updates.checks
        Section {
            Toggle(isOn: $checks.automatic) {
                Label("Täglich nach Updates suchen", systemImage: "arrow.triangle.2.circlepath")
            }
            .toggleStyle(.switch)
            LabeledContent("Version \(updates.current)") {
                if updates.busy { ProgressView().controlSize(.small) }
                Button("Nach Updates suchen …") { updates.check() }
                    .disabled(updates.busy)
            }
            if let release = checks.available, !updates.busy {
                VStack(alignment: .leading, spacing: 8) {
                    Link("Änderungen in Version \(release.version) auf GitHub", destination: release.notes)
                    Button("Installieren und neu starten") { updates.install() }
                        .buttonStyle(.borderedProminent)
                }
            }
            if case .failed(let reason) = updates.state {
                Label(reason, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                Link("GitHub-Releases", destination: UpdateRelease.repository)
            }
        } header: {
            Text("Updates")
        } footer: {
            VStack(alignment: .leading, spacing: 3) {
                switch updates.state {
                case .downloading: Text("Update laden und Signatur prüfen …")
                case .restarting: Text("\(services.name) wird neu gestartet …")
                case .current where checks.available == nil:
                    Text("\(services.name) ist auf dem neuesten Stand.")
                default: EmptyView()
                }
                if let date = checks.lastSuccess {
                    Text("Zuletzt geprüft am \(date, format: .dateTime.day().month().hour().minute())")
                } else {
                    Text("Die Suche prüft GitHub. Du entscheidest, ob du ein Update lädst.")
                }
            }
        }
    }
}

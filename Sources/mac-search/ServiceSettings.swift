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
    @State private var checking = false
    @State private var message: String?

    var body: some View {
        @Bindable var checks = services.updates
        Section {
            Toggle(isOn: $checks.automatic) {
                Label("Täglich nach Updates suchen", systemImage: "arrow.triangle.2.circlepath")
            }
            .toggleStyle(.switch)
            LabeledContent("Version \(checks.current)") {
                if checking {
                    ProgressView().controlSize(.small)
                }
                Button("Nach Updates suchen …") {
                    checking = true
                    message = nil
                    Task {
                        defer { checking = false }
                        do {
                            if try await checks.request().value == nil {
                                message = "\(services.name) ist auf dem neuesten Stand."
                            }
                        } catch {
                            message = "GitHub konnte nicht geprüft werden. Versuche es später erneut."
                        }
                    }
                }
                .disabled(checking)
            }
            if let update = checks.available {
                Link("Version \(update.version) auf GitHub laden ↗", destination: update.page(repository: services.repository))
            }
        } header: {
            Text("Updates")
        } footer: {
            VStack(alignment: .leading, spacing: 3) {
                if let message {
                    Text(message)
                }
                if let date = checks.lastSuccess {
                    Text("Zuletzt geprüft am \(date, format: .dateTime.day().month().hour().minute())")
                } else {
                    Text("Die Suche prüft GitHub. Du entscheidest, ob du ein Update lädst.")
                }
            }
        }
        .onChange(of: checks.available?.tag) { message = nil }
    }
}

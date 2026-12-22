import Carbon.HIToolbox
import LauncherCore
import SwiftUI

@MainActor
final class Preferences: ObservableObject {
    @Published private(set) var shortcut = Shortcut.load(from: .standard)
    @Published private(set) var warning: String?
    @Published private(set) var recording = false
    private var monitor: Any?
    let hotKey = HotKey()

    func set(_ choice: Shortcut) {
        guard hotKey.register(choice) else {
            warning = "„\(choice.title)“ ist nicht verfügbar. Wähle ein anderes Kürzel."
            return
        }
        cancelRecording()
        warning = nil
        shortcut = choice
        choice.save(to: .standard)
    }

    func record() {
        guard monitor == nil else { return }
        warning = nil
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.recording else { return event }
            if event.isARepeat { return nil }
            if event.keyCode == kVK_Escape {
                self.cancelRecording()
                return nil
            }
            let flags = event.modifierFlags
            var modifiers = 0
            if flags.contains(.control) { modifiers |= controlKey }
            if flags.contains(.option) { modifiers |= optionKey }
            if flags.contains(.shift) { modifiers |= shiftKey }
            if flags.contains(.command) { modifiers |= cmdKey }
            if let choice = Shortcut(keyCode: event.keyCode, modifiers: modifiers,
                                     character: event.characters(byApplyingModifiers: []) ?? "") {
                self.set(choice)
            } else {
                self.warning = "Verwende ⌘, ⌥ oder ⌃ mit einer Taste oder eine Funktionstaste."
            }
            return nil
        }
    }

    func cancelRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording { warning = nil }
        recording = false
    }
}

struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    let services: AppServices

    var body: some View {
        Form {
            GeneralSection(services: services)
            Section {
                Picker("Suche öffnen", selection: Binding(get: { preferences.shortcut }, set: preferences.set)) {
                    ForEach(Shortcut.presets, id: \.self) { Text($0.title).tag($0) }
                    if !Shortcut.presets.contains(preferences.shortcut) {
                        Divider()
                        Text(preferences.shortcut.title).tag(preferences.shortcut)
                    }
                }
                .disabled(preferences.recording)
                LabeledContent(preferences.recording ? "Jetzt Tasten drücken …" : "Eigenes Tastenkürzel") {
                    if preferences.recording {
                        Button("Abbrechen", action: preferences.cancelRecording)
                    } else {
                        Button("Aufnehmen …", action: preferences.record)
                    }
                }
                if let warning = preferences.warning {
                    Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            } header: {
                Text("Tastenkürzel")
            } footer: {
                Text(preferences.recording
                     ? "Drücke dein Kürzel mit ⌘, ⌥ oder ⌃ oder eine Funktionstaste. Esc bricht die Aufnahme ab."
                     : "Mit ↩ öffnest du die ausgewählte App oder kopierst das Rechenergebnis. Mit Esc schließt du die Suche.")
            }
            Section {
                LabeledContent {
                    AppManagementButton()
                } label: {
                    Label("Apps deinstallieren", systemImage: "trash")
                }
            } header: {
                Text("Berechtigungen")
            } footer: {
                Text("Für den direkten Zugriff kannst du Mac Search in der App-Verwaltung freigeben. Bei geschützten Installationen fragt macOS separat nach dem Zugriff auf den Finder unter „Automation“.")
            }
            UpdatesSection(services: services)
        }
        .formStyle(.grouped)
        .frame(width: 480, height: min(660, (NSScreen.main?.visibleFrame.height ?? 800) - 70))
    }
}

struct AppManagementButton: View {
    var body: some View {
        Button("App-Verwaltung öffnen …") {
            let workspace = NSWorkspace.shared
            let link = "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AppBundles"
            if !workspace.open(URL(string: link)!) {
                workspace.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles")!)
            }
        }
    }
}

import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let services = AppServices(name: "Mac Search", repository: "mac-search")
    private let preferences = Preferences()
    private let catalog = Catalog()
    private lazy var launcher = Launcher()
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?

    private func makeSettingsWindow() -> NSWindow {
        let controller = NSHostingController(rootView: SettingsView(preferences: preferences, services: services))
        controller.sizingOptions = [.preferredContentSize]
        let window = NSWindow(contentViewController: controller)
        window.delegate = self
        window.title = "Mac Search – Einstellungen"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenus()
        launcher.onSettings = { [weak self] in self?.settings() }
        launcher.onRemoved = { [weak self] in self?.catalog.refresh(full: false) }
        preferences.hotKey.onPress = { [weak self] in
            guard let self else { return }
            if self.preferences.recording { self.preferences.cancelRecording() }
            else { self.launcher.toggle() }
        }
        preferences.set(preferences.shortcut)
        catalog.onChange = { [weak self] apps, full in self?.launcher.update(apps, force: full) }
        catalog.start()
        let event = NSAppleEventManager.shared().currentAppleEvent
        let loginLaunch = event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
            || event?.paramDescriptor(forKeyword: keyAELaunchedAsLogInItem) != nil
            || (event == nil && services.login == .enabled)
        Task { @MainActor in
            services.start()
            if preferences.warning != nil { settings() }
            else if !loginLaunch { launcher.show() }
        }
    }

    private func setupMenus() {
        let menu = NSMenu()
        menu.addItem(withTitle: "Mac Search öffnen", action: #selector(show), keyEquivalent: "")
        menu.addItem(withTitle: "Einstellungen …", action: #selector(settings), keyEquivalent: ",")
        menu.addItem(withTitle: "App-Liste aktualisieren", action: #selector(refresh), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Mac Search beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for item in menu.items where item.action != nil { item.target = self }
        menu.items.last?.target = NSApp
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "text.magnifyingglass", accessibilityDescription: "Mac Search")
        statusItem.button?.toolTip = "Mac Search"
        menu.delegate = self
        statusItem.menu = menu

        let main = NSMenu()
        let edit = NSMenu(title: "Bearbeiten")
        edit.addItem(withTitle: "Widerrufen", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Ausschneiden", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Kopieren", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Einsetzen", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Alles auswählen", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(NSMenuItem())
        main.items[0].submenu = menu.copy() as? NSMenu
        main.addItem(NSMenuItem())
        main.items[1].submenu = edit
        NSApp.mainMenu = main
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let settingsItem = menu.items.first { $0.action == #selector(settings) }
        settingsItem?.title = services.updates.available == nil ? "Einstellungen …" : "Einstellungen · Update verfügbar …"
    }

    @objc private func show() { launcher.show() }
    @objc private func refresh() { catalog.refresh() }
    @objc private func settings() {
        launcher.hide()
        NSApp.activate()
        let window = settingsWindow ?? makeSettingsWindow()
        settingsWindow = window
        window.makeKeyAndOrderFront(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        preferences.cancelRecording()
    }

    func windowWillClose(_ notification: Notification) {
        preferences.cancelRecording()
        settingsWindow = nil
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        launcher.show()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        preferences.hotKey.stop()
        catalog.stop()
    }
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.setActivationPolicy(.accessory)
application.delegate = delegate
application.run()

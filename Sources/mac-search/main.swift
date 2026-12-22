import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let services = AppServices()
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
        services.updater.prepareForRestart = { [weak self] in
            guard let self else { throw CocoaError(.userCancelled) }
            guard !launcher.reviewingUninstall else { throw UpdateError.inUse }
            preferences.cancelRecording()
            preferences.hotKey.stop()
        }
        services.updater.resumeAfterFailure = { [weak self] in
            guard let self else { return }
            preferences.set(preferences.shortcut)
        }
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

    // Shared menu bar grid: 16 pt canvas, 14 pt optical width, 1.5 pt round strokes.
    private static let menuIcon: NSImage = {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in
            let outline = NSBezierPath(ovalIn: NSRect(x: 1.75, y: 4.75, width: 9.5, height: 9.5))
            outline.move(to: NSPoint(x: 9.85, y: 6.15))
            outline.line(to: NSPoint(x: 14.25, y: 1.75))
            outline.lineWidth = 1.5
            outline.lineCapStyle = .round
            NSColor.black.setStroke()
            outline.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Mac Search"
        return image
    }()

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
        statusItem.button?.image = Self.menuIcon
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
        settingsItem?.title = services.updater.checks.available == nil ? "Einstellungen …" : "Einstellungen · Update verfügbar …"
    }

    @objc private func show() { if !services.updater.restarting { launcher.show() } }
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
        services.updater.close()
        settingsWindow = nil
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        services.updater.restarting ? .terminateCancel : .terminateNow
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

import AppKit
import LauncherCore
import SwiftUI

private let width: CGFloat = 640
private let rowHeight: CGFloat = 42
private let maxRows = 6
private let inset: CGFloat = 10
private let listTop: CGFloat = 99
private let maxHeight = listTop + CGFloat(maxRows) * rowHeight + inset

private final class SearchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    var handleKey: (NSEvent) -> Bool = { _ in false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, (firstResponder as? NSTextView)?.hasMarkedText() != true,
           handleKey(event) { return }
        super.sendEvent(event)
    }
}

private final class Backdrop: NSView {
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }
}

private final class ResultsTable: NSTableView {
    var contextActions: (Int) -> NSMenu? = { _ in nil }

    override func menu(for event: NSEvent) -> NSMenu? {
        let index = row(at: convert(event.locationInWindow, from: nil))
        guard index >= 0, let menu = contextActions(index) else { return nil }
        selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        return menu
    }
}

private final class Row: NSTableRowView {
    override var isEmphasized: Bool {
        get { false }
        set {}
    }
    override func drawSelection(in dirtyRect: NSRect) {
        NSColor.quaternaryLabelColor.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 12, yRadius: 12).fill()
    }
    override var isSelected: Bool {
        didSet { for case let cell as Cell in subviews { cell.action.isHidden = !isSelected } }
    }
}

@MainActor
private func label(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular,
                   color: NSColor = .labelColor) -> NSTextField {
    let field = NSTextField(labelWithString: text)
    field.font = .systemFont(ofSize: size, weight: weight)
    field.textColor = color
    field.lineBreakMode = .byTruncatingTail
    field.maximumNumberOfLines = 1
    field.sizeToFit()
    return field
}

private final class Cell: NSTableCellView {
    static let openIcon = NSImage(systemSymbolName: "return", accessibilityDescription: "Öffnen")
    static let copyIcon = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: "Kopieren")
    static let resultIcon = NSImage(systemSymbolName: "equal", accessibilityDescription: "Ergebnis")
    static let infoIcon = NSImage(systemSymbolName: "info.circle", accessibilityDescription: nil)

    let icon = NSImageView()
    let title = label("", size: 15)
    let action = NSImageView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        identifier = .init("result")
        icon.frame = NSRect(x: 11, y: 6, width: 30, height: 30)
        icon.symbolConfiguration = .init(pointSize: 17, weight: .medium)
        action.contentTintColor = .secondaryLabelColor
        action.symbolConfiguration = .init(pointSize: 13, weight: .medium)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.contentTintColor = nil
        addSubview(icon)
        addSubview(title)
        addSubview(action)
        textField = title
        imageView = icon
    }

    override func layout() {
        super.layout()
        action.frame.size = NSSize(width: 20, height: 20)
        action.frame.origin = NSPoint(x: bounds.width - action.frame.width - 14,
                                      y: (bounds.height - action.frame.height) / 2)
        title.sizeToFit()
        title.frame = NSRect(x: 51, y: (bounds.height - title.frame.height) / 2,
                             width: max(0, action.frame.minX - 63), height: title.frame.height)
    }

    required init?(coder: NSCoder) { fatalError() }
}

@MainActor
final class Launcher: NSObject, NSTextFieldDelegate, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private let panel = SearchPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: maxHeight),
                                    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let background = Backdrop()
    private let query = NSTextField()
    private let heading = label("Vorschläge", size: 12, weight: .semibold, color: .secondaryLabelColor)
    private let scroll = NSScrollView()
    private let table = ResultsTable()
    private let actions = NSButton()
    var reviewingUninstall: Bool { review != nil }
    private var review: UninstallReview?
    private var reviewHost: NSHostingView<UninstallView>?
    private var searchFrame = NSRect.zero
    private let cache = NSCache<NSURL, NSImage>()
    private var apps: [Application] = []
    private var recent = UserDefaults.standard.stringArray(forKey: "recent") ?? []
    private var loaded = false
    private var matches: [Application] = []
    private var result: String?
    private var message: String?
    var onSettings: () -> Void = {}
    var onRemoved: () -> Void = {}

    override init() {
        super.init()
        cache.countLimit = 64
        panel.title = "Mac Search"
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.animationBehavior = .none
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.delegate = self
        setupMaterial()
        setupSearch()
        setupTable()
        panel.handleKey = { [weak self] event in self?.key(event) ?? false }
    }

    private func setupMaterial() {
        let bounds = NSRect(origin: .zero, size: panel.frame.size)
        background.frame = bounds
        background.autoresizingMask = [.width, .height]
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView(frame: bounds)
            glass.style = .regular
            glass.cornerRadius = 28
            glass.contentView = background
            panel.contentView = glass
        } else {
            let material = NSVisualEffectView(frame: bounds)
            material.material = .popover
            material.blendingMode = .behindWindow
            material.state = .active
            material.wantsLayer = true
            material.layer?.cornerRadius = 20
            material.layer?.cornerCurve = .continuous
            material.layer?.masksToBounds = true
            material.addSubview(background)
            panel.contentView = material
        }
    }

    private func setupSearch() {
        let search = NSImageView(frame: NSRect(x: 22, y: 19, width: 27, height: 27))
        search.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        search.symbolConfiguration = .init(pointSize: 23, weight: .regular)
        search.contentTintColor = .secondaryLabelColor
        background.addSubview(search)
        query.frame = NSRect(x: 59, y: 17, width: width - 122, height: 32)
        query.font = .systemFont(ofSize: 24)
        query.placeholderAttributedString = NSAttributedString(
            string: "Suchen oder rechnen",
            attributes: [.foregroundColor: NSColor.secondaryLabelColor, .font: NSFont.systemFont(ofSize: 24)]
        )
        query.drawsBackground = false
        query.isBordered = false
        query.focusRingType = .none
        query.cell?.isScrollable = true
        query.usesSingleLineMode = true
        query.delegate = self
        query.setAccessibilityLabel("Apps suchen oder rechnen")
        background.addSubview(query)

        let gear = NSButton(image: NSImage(systemSymbolName: "gearshape", accessibilityDescription: "Einstellungen")!,
                            target: self, action: #selector(settings))
        gear.frame = NSRect(x: width - 54, y: 16, width: 32, height: 32)
        gear.bezelStyle = .circular
        gear.symbolConfiguration = .init(pointSize: 17, weight: .regular)
        gear.showsBorderOnlyWhileMouseInside = true
        gear.contentTintColor = .secondaryLabelColor
        gear.toolTip = "Einstellungen (⌘,)"
        background.addSubview(gear)

        let separator = NSBox(frame: NSRect(x: 20, y: 64, width: width - 40, height: 1))
        separator.boxType = .separator
        background.addSubview(separator)
        heading.frame = NSRect(x: 24, y: 75, width: width - 180, height: 17)
        background.addSubview(heading)
        actions.title = "Aktionen  ⌘K"
        actions.font = .systemFont(ofSize: 12, weight: .medium)
        actions.bezelStyle = .accessoryBarAction
        actions.showsBorderOnlyWhileMouseInside = true
        actions.frame = NSRect(x: width - 129, y: 69, width: 113, height: 26)
        actions.target = self
        actions.action = #selector(showActions)
        background.addSubview(actions)
    }

    private func setupTable() {
        scroll.drawsBackground = false
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        background.addSubview(scroll)
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = .clear
        table.intercellSpacing = .zero
        table.rowHeight = rowHeight
        table.focusRingType = .none
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        let column = NSTableColumn(identifier: .init("item"))
        column.width = width - 2 * inset
        table.addTableColumn(column)
        table.delegate = self
        table.dataSource = self
        table.target = self
        table.action = #selector(clicked)
        table.contextActions = { [weak self] row in self?.menu(for: row) }
    }

    func update(_ apps: [Application], force: Bool = false) {
        guard force || !loaded || self.apps != apps else { return }
        if force {
            cache.removeAllObjects()
        } else if !self.apps.isEmpty {
            let current = Dictionary(uniqueKeysWithValues: apps.map { ($0.url, $0) })
            for old in self.apps where current[old.url] != old {
                cache.removeObject(forKey: old.url as NSURL)
            }
        }
        self.apps = apps
        loaded = true
        if panel.isVisible && review == nil {
            let selected = matches.indices.contains(table.selectedRow) ? matches[table.selectedRow].url : nil
            reload(force: force, preserving: selected)
        }
    }

    func toggle() {
        if panel.isVisible { hide() } else { show() }
    }

    func show() {
        if review != nil { panel.makeKeyAndOrderFront(nil); return }
        query.stringValue = ""
        reload(force: true)
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
            let frame = screen.visibleFrame
            let top = frame.maxY - max(0, (frame.height - maxHeight) * 0.35)
            panel.setFrameTopLeftPoint(NSPoint(x: round(frame.midX - width / 2), y: round(top)))
        }
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(query)
    }

    func hide() {
        guard review?.moving != true else { return }
        panel.orderOut(nil)
        if review != nil { closeReview() }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        panel.level = .floating
    }

    func windowDidResignKey(_ notification: Notification) {
        // Keep the review accessible without covering system authorization dialogs.
        if review != nil { panel.level = .normal }
        if panel.isVisible && review == nil { hide() }
    }

    @objc private func settings() {
        hide()
        onSettings()
    }

    func controlTextDidChange(_ obj: Notification) {
        if review == nil { reload() }
    }

    private func reload(force: Bool = false, preserving selected: URL? = nil) {
        let previousMatches = matches
        let previousResult = result
        let previousMessage = message
        let text = query.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        result = nil
        message = nil
        matches = []
        if let calculation = Calculator.evaluate(text) {
            heading.stringValue = "Taschenrechner"
            switch calculation {
            case .success(let value): result = value
            case .failure(let error): message = error.rawValue
            }
        } else {
            matches = AppIndex.search(text, in: apps, recent: recent)
            heading.stringValue = text.isEmpty ? "Vorschläge" : "Apps"
            if matches.isEmpty { message = loaded ? "Keine App gefunden" : "Apps werden eingelesen …" }
        }
        let row = selected.flatMap { url in matches.firstIndex { $0.url == url } } ?? 0
        if !force && matches == previousMatches && result == previousResult && message == previousMessage {
            if selected == nil { select(row) }
            return
        }
        let count = numberOfRows(in: table)
        // Resizing the panel can synchronously ask the table to lay out visible rows.
        // Publish the new row count before AppKit can request a stale index.
        table.reloadData()
        actions.isHidden = matches.isEmpty
        let height = CGFloat(min(maxRows, count)) * rowHeight
        let panelHeight = listTop + height + inset
        if panel.frame.height != panelHeight {
            panel.setFrame(NSRect(x: panel.frame.minX, y: panel.frame.maxY - panelHeight,
                                  width: width, height: panelHeight), display: false)
        }
        scroll.frame = NSRect(x: inset, y: listTop, width: width - 2 * inset, height: height)
        select(row)
    }

    private func select(_ row: Int) {
        table.selectRowIndexes(message == nil ? IndexSet(integer: row) : [], byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { max(1, matches.count) }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let id = NSUserInterfaceItemIdentifier("resultRow")
        if let reused = tableView.makeView(withIdentifier: id, owner: self) as? Row { return reused }
        let view = Row()
        view.identifier = id
        return view
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { message == nil }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard matches.indices.contains(row) || (row == 0 && (result != nil || message != nil)) else { return nil }
        let cell = tableView.makeView(withIdentifier: .init("result"), owner: self) as? Cell ?? Cell()
        cell.action.isHidden = row != table.selectedRow || message != nil
        cell.icon.contentTintColor = nil
        cell.title.textColor = .labelColor
        cell.title.font = .systemFont(ofSize: 15)
        if let result {
            cell.icon.image = Cell.resultIcon
            cell.icon.contentTintColor = .secondaryLabelColor
            cell.title.stringValue = result
            cell.title.font = .monospacedDigitSystemFont(ofSize: 22, weight: .semibold)
            cell.action.image = Cell.copyIcon
        } else if let message {
            cell.icon.image = Cell.infoIcon
            cell.icon.contentTintColor = .secondaryLabelColor
            cell.title.stringValue = message
            cell.title.textColor = .secondaryLabelColor
            cell.action.image = nil
        } else {
            let app = matches[row]
            if let icon = cache.object(forKey: app.url as NSURL) {
                cell.icon.image = icon
            } else {
                let icon = NSWorkspace.shared.icon(forFile: app.iconPath)
                cache.setObject(icon, forKey: app.url as NSURL)
                cell.icon.image = icon
            }
            cell.title.stringValue = app.name
            cell.action.image = Cell.openIcon
        }
        cell.needsLayout = true
        return cell
    }

    private func key(_ event: NSEvent) -> Bool {
        if let review { return review.handleKey(event) }
        if event.modifierFlags.contains(.command) {
            if event.charactersIgnoringModifiers == "k" { showActions(); return true }
            if event.keyCode == 51, matches.indices.contains(table.selectedRow) {
                if !event.isARepeat { beginReview(matches[table.selectedRow]) }
                return true
            }
            if event.charactersIgnoringModifiers == "," { settings(); return true }
            if event.charactersIgnoringModifiers == "c", result != nil,
               (query.currentEditor()?.selectedRange.length ?? 0) == 0 { perform(0); return true }
            return false
        }
        switch event.keyCode {
        case 53: hide()
        case 36, 76: perform(table.selectedRow)
        case 125, 126:
            guard message == nil else { return true }
            let count = numberOfRows(in: table)
            let row = (table.selectedRow + (event.keyCode == 125 ? 1 : -1) + count) % count
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            table.scrollRowToVisible(row)
        default: return false
        }
        return true
    }

    @objc private func clicked() { perform(table.clickedRow) }

    @objc private func showActions() {
        guard let menu = menu(for: table.selectedRow) else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: width - menu.size.width - 18, y: 99), in: background)
    }

    private func menu(for row: Int) -> NSMenu? {
        guard matches.indices.contains(row) else { return nil }
        let app = matches[row]
        let menu = NSMenu()
        menu.autoenablesItems = false
        func entry(_ title: String, _ symbol: String, _ action: Selector) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            item.representedObject = app
            return item
        }
        _ = entry("Öffnen", "arrow.up.forward.app", #selector(openFromMenu))
        _ = entry("Im Finder zeigen", "folder", #selector(reveal))
        menu.addItem(.separator())
        let supported = UninstallPlan.isSupported(app)
        let remove = entry(supported ? "App deinstallieren …" : "Geschützte App",
                           supported ? "trash" : "lock", #selector(uninstall))
        remove.isEnabled = supported
        if supported {
            remove.keyEquivalent = "\u{8}"
            remove.keyEquivalentModifierMask = .command
            remove.attributedTitle = NSAttributedString(string: remove.title, attributes: [.foregroundColor: NSColor.systemRed])
        }
        return menu
    }

    @objc private func openFromMenu(_ sender: NSMenuItem) {
        guard let app = sender.representedObject as? Application, let index = matches.firstIndex(of: app) else { return }
        perform(index)
    }

    @objc private func reveal(_ sender: NSMenuItem) {
        guard let app = sender.representedObject as? Application else { return }
        hide()
        NSWorkspace.shared.activateFileViewerSelecting([app.url])
    }

    @objc private func uninstall(_ sender: NSMenuItem) {
        guard let app = sender.representedObject as? Application else { return }
        beginReview(app)
    }

    private func beginReview(_ app: Application) {
        guard review == nil, UninstallPlan.isSupported(app) else { NSSound.beep(); return }
        let model = UninstallReview(app: app, back: { [weak self] in self?.closeReview() }) { [weak self] url in
            guard let self else { return }
            self.apps.removeAll { $0.url == url }
            self.cache.removeObject(forKey: url as NSURL)
            self.recent.removeAll { $0 == url.path }
            UserDefaults.standard.set(self.recent, forKey: "recent")
            self.onRemoved()
        }
        review = model
        searchFrame = panel.frame
        panel.makeFirstResponder(nil)
        background.subviews.forEach { $0.isHidden = true }
        let available = panel.screen?.visibleFrame ?? panel.frame
        let size = NSSize(width: min(720, available.width), height: min(466, available.height))
        let origin = NSPoint(x: min(max(available.minX, searchFrame.midX - size.width / 2), available.maxX - size.width),
                             y: max(available.minY, searchFrame.maxY - size.height))
        panel.setFrame(NSRect(origin: origin, size: size), display: false)
        let host = NSHostingView(rootView: UninstallView(review: model))
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: size)
        host.autoresizingMask = [.width, .height]
        background.addSubview(host)
        reviewHost = host
        model.start()
    }

    private func closeReview() {
        guard let review, !review.moving else { return }
        review.cancel()
        reviewHost?.removeFromSuperview()
        reviewHost = nil
        self.review = nil
        background.subviews.forEach { $0.isHidden = false }
        panel.setFrame(searchFrame, display: false)
        reload(force: true, preserving: review.app.url)
        if panel.isVisible { panel.makeFirstResponder(query) }
    }

    private func perform(_ row: Int) {
        guard row >= 0 else { return }
        if let result {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(result, forType: .string)
            hide()
        } else if matches.indices.contains(row) {
            let app = matches[row]
            hide()
            NSWorkspace.shared.openApplication(at: app.url, configuration: .init()) { [weak self] _, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let error {
                        NSApp.activate()
                        NSAlert(error: error).runModal()
                        return
                    }
                    self.recent.removeAll { $0 == app.url.path }
                    self.recent.insert(app.url.path, at: 0)
                    self.recent = Array(self.recent.prefix(12))
                    UserDefaults.standard.set(self.recent, forKey: "recent")
                }
            }
        }
    }
}

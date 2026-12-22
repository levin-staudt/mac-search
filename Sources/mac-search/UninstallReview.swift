import AppKit
import LauncherCore
import SwiftUI

@MainActor
final class UninstallReview: ObservableObject {
    let app: Application
    let icon: NSImage
    let back: () -> Void
    let didRemove: (URL) -> Void
    @Published var plan: UninstallPlan?
    @Published var selection = Set<String>()
    @Published var sizes = [String: Int64]()
    @Published var measuring = false
    @Published var confirming = false
    @Published var moving = false
    @Published var useFinder = false
    @Published var report: UninstallPlan.Report?
    @Published var problem: String?
    @Published var filter = "" { didSet { cursor = nil } }
    @Published var cursor: String?
    @Published var bySize = false
    private var scan: Task<Void, Never>?
    private var fileIcons: [String: NSImage] = [:]

    init(app: Application, back: @escaping () -> Void, didRemove: @escaping (URL) -> Void) {
        self.app = app
        self.back = back
        self.didRemove = didRemove
        icon = NSWorkspace.shared.icon(forFile: app.iconPath)
    }

    func icon(for item: UninstallPlan.Item) -> NSImage {
        if item.kind == .application { return icon }
        if let image = fileIcons[item.id] { return image }
        let image = NSWorkspace.shared.icon(forFile: item.id)
        fileIcons[item.id] = image
        return image
    }

    var items: [UninstallPlan.Item] { plan?.items ?? [] }
    var visible: [UninstallPlan.Item] {
        items.filter { filter.isEmpty || $0.id.localizedStandardContains(filter) }
            .sorted {
                if bySize { return (sizes[$0.id] ?? -1) > (sizes[$1.id] ?? -1) }
                if $0.kind == .application || $1.kind == .application { return $1.kind != .application }
                return $0.id.localizedStandardCompare($1.id) == .orderedAscending
            }
    }
    var sizeSummary: String {
        let known = selection.compactMap { sizes[$0] }
        let total = ByteCountFormatter.string(fromByteCount: known.reduce(0, +), countStyle: .file)
        if known.count == selection.count { return total }
        if measuring { return "Größe wird ermittelt …" }
        return known.isEmpty ? "Größe unbekannt" : "Mindestens " + total
    }

    func start() {
        let app = self.app
        scan = Task {
            let plan = await Task.detached(priority: .userInitiated) { UninstallPlan.scan(app) }.value
            guard !Task.isCancelled else { return }
            guard let plan else {
                problem = "Die App ist geschützt, nicht mehr vorhanden oder kann nicht in den Papierkorb gelegt werden."
                return
            }
            self.plan = plan
            useFinder = plan.prefersFinder
            selection = Set(plan.items.filter(\.preselected).map(\.id))
            measuring = true
            for item in plan.items where !item.locked {
                let worker = Task.detached(priority: .utility) { item.size() }
                let bytes = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
                guard !Task.isCancelled else { return }
                sizes[item.id] = bytes
            }
            measuring = false
        }
    }

    func cancel() { scan?.cancel(); measuring = false }

    func toggle(_ item: UninstallPlan.Item) {
        guard !item.locked, !confirming, !moving else { return }
        cursor = item.id
        if !selection.insert(item.id).inserted { selection.remove(item.id) }
    }

    func requestConfirmation() {
        guard !selection.isEmpty, !moving, report == nil else { return }
        problem = nil
        confirming = true
    }

    func confirm() {
        guard confirming, !moving, let plan else { return }
        confirming = false
        if NSWorkspace.shared.runningApplications.contains(where: {
            $0.bundleURL?.path == app.url.path || (app.identifier != nil && $0.bundleIdentifier == app.identifier)
        }) {
            problem = "„\(app.name)“ läuft noch. Beende die App und versuche es erneut."
            return
        }
        cancel()
        moving = true
        let selected = selection
        let viaFinder = useFinder
        Task {
            let outcome = await Task.detached(priority: .userInitiated) {
                await plan.moveToTrash(selection: selected, useFinder: viaFinder)
            }.value
            if outcome.moved.contains(where: { $0.path == app.url.path }) { didRemove(app.url) }
            report = outcome
            moving = false
        }
    }

    func handleKey(_ event: NSEvent) -> Bool {
        if moving { return true }
        if confirming {
            if event.keyCode == 53 { confirming = false; return true }
            // Repeating Return must never automatically confirm an uninstall.
            if [36, 76].contains(event.keyCode) { return true }
            if event.modifierFlags.contains(.command), event.keyCode == 51, !event.isARepeat {
                confirm()
                return true
            }
            return false
        }
        if event.keyCode == 53 { back(); return true }
        if report == nil, !event.modifierFlags.contains(.command) {
            if [125, 126].contains(event.keyCode) {
                let rows = visible.filter { !$0.locked }
                guard !rows.isEmpty else { return true }
                let down = event.keyCode == 125
                let index = rows.firstIndex { $0.id == cursor } ?? (down ? -1 : rows.count)
                cursor = rows[(index + (down ? 1 : -1) + rows.count) % rows.count].id
                return true
            }
            if event.keyCode == 49, let item = visible.first(where: { $0.id == cursor }) {
                if !event.isARepeat { toggle(item) }
                return true
            }
        }
        if [36, 76].contains(event.keyCode) && !event.isARepeat {
            if report != nil { back() } else { requestConfirmation() }
            return true
        }
        return false
    }
}

struct UninstallView: View {
    @ObservedObject var review: UninstallReview
    @FocusState private var searching: Bool

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                header
                Divider().padding(.horizontal, 18)
                if let report = review.report {
                    summary(report)
                } else if review.moving {
                    ProgressView("In den Papierkorb legen …").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if review.plan != nil {
                    files
                } else if let problem = review.problem {
                    ContentUnavailableView {
                        Label("Deinstallation nicht möglich", systemImage: "lock")
                    } description: {
                        Text(problem)
                    } actions: {
                        AppManagementButton()
                    }
                } else {
                    ProgressView("Zugehörige Dateien suchen …").frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Divider()
                footer
            }
            .disabled(review.confirming || review.moving)
            .accessibilityHidden(review.confirming)
            if review.confirming { confirmation }
        }
        .onChange(of: review.confirming) { _, showing in searching = !showing }
        .onChange(of: review.plan != nil) { _, ready in if ready { searching = true } }
    }

    private var header: some View {
        HStack(spacing: 13) {
            Button(action: review.back) { Image(systemName: "chevron.backward").font(.title3.weight(.medium)) }
                .buttonStyle(.plain).help("Zurück (Esc)").accessibilityLabel("Zurück")
            if review.report == nil && !review.moving {
                TextField("Dateien und Ordner filtern", text: $review.filter)
                    .textFieldStyle(.plain).font(.system(size: 20)).focused($searching)
                Menu {
                    Picker("Sortieren", selection: $review.bySize) {
                        Text("Nach Pfad").tag(false)
                        Text("Nach Größe").tag(true)
                    }
                } label: {
                    Label(review.bySize ? "Größe" : "Pfad", systemImage: "arrow.up.arrow.down")
                }
                .fixedSize().menuStyle(.borderlessButton).help("Sortieren")
            } else {
                Text("Deinstallation").font(.title3.weight(.medium))
                Spacer()
            }
        }
        .padding(.horizontal, 24).frame(height: 62)
    }

    private var files: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(review.selection.count) von \(review.items.count) ausgewählt")
                    .fontWeight(.medium)
                Text("·  " + review.sizeSummary)
                Spacer()
                if !review.filter.isEmpty {
                    Text("Davon ausgeblendet: \(review.selection.subtracting(review.visible.map(\.id)).count)")
                }
            }
            .font(.callout).foregroundStyle(.secondary).padding(.horizontal, 14)
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        if review.visible.isEmpty {
                            Text("Keine passenden Dateien").foregroundStyle(.secondary).padding(.top, 42)
                        }
                        ForEach(review.visible) { item in
                            fileRow(item).id(item.id)
                        }
                    }
                }
                .onChange(of: review.cursor) { _, id in if let id { reader.scrollTo(id) } }
            }
            if let message = review.problem ?? review.plan?.note {
                Label(message, systemImage: "info.circle").font(.callout).padding(.horizontal, 14)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 12)
    }

    private func fileRow(_ item: UninstallPlan.Item) -> some View {
        let checked = Binding<Bool>(
            get: { review.selection.contains(item.id) },
            set: { value in if value != review.selection.contains(item.id) { review.toggle(item) } }
        )
        return HStack(spacing: 12) {
            Toggle(isOn: checked) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.url.lastPathComponent).font(.body.weight(.medium))
                    HStack(spacing: 6) {
                        Text((item.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                            .truncationMode(.middle)
                        if item.kind == .nameMatch { Text("· Nur Namensübereinstimmung").foregroundStyle(.orange) }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }.lineLimit(1).padding(.leading, 6)
            }
            .toggleStyle(.checkbox).disabled(item.locked)
            Spacer(minLength: 0)
            if let bytes = review.sizes[item.id] {
                Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                    .monospacedDigit().foregroundStyle(.secondary)
            } else if !item.locked {
                Text(review.measuring ? "…" : "—").foregroundStyle(.secondary)
            }
            if item.locked {
                Image(systemName: "lock.fill").foregroundStyle(.secondary).help("Kein Zugriff")
            } else {
                Image(nsImage: review.icon(for: item))
                    .resizable().frame(width: 23, height: 23)
            }
        }
        .padding(.horizontal, 13).frame(height: 48)
        .background(.primary.opacity(review.cursor == item.id ? 0.10 : 0), in: RoundedRectangle(cornerRadius: 12))
        .help(item.id)
        .contextMenu {
            Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Image(nsImage: review.icon).resizable().frame(width: 29, height: 29)
            Text(review.app.name).lineLimit(1).fontWeight(.medium)
            Spacer()
            if review.report != nil || (review.plan == nil && review.problem != nil) {
                Button("Fertig", action: review.back)
            } else {
                Button(role: .destructive, action: review.requestConfirmation) {
                    Label(review.selection.contains(review.app.url.path) ? "Deinstallieren …" : "Auswahl entfernen …",
                          systemImage: "trash")
                }
                .disabled(review.selection.isEmpty).help("Auswahl prüfen (↩)")
            }
        }
        .controlSize(.large).padding(.horizontal, 20).frame(height: 60)
    }

    private var confirmation: some View {
        let uninstall = review.selection.contains(review.app.url.path)
        return ZStack {
            Color.black.opacity(0.28).ignoresSafeArea().onTapGesture { review.confirming = false }
            VStack(spacing: 14) {
                Image(nsImage: review.icon).resizable().frame(width: 52, height: 52)
                Text(uninstall ? "„\(review.app.name)“ deinstallieren?" : "Auswahl entfernen?")
                    .font(.title3.weight(.semibold)).lineLimit(2)
                Text(review.selection.count == 1
                     ? "Der ausgewählte Eintrag wird in den Papierkorb gelegt."
                     : "\(review.selection.count) ausgewählte Einträge werden in den Papierkorb gelegt.")
                    .foregroundStyle(.secondary)
                if uninstall && review.useFinder {
                    Text("Der Finder verschiebt die App. macOS kann um Zugriff auf den Finder und ein Administratorpasswort bitten.")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                if review.items.contains(where: { $0.kind != .application && review.selection.contains($0.id) }) {
                    Text("Die Auswahl kann persönliche App-Daten enthalten.").font(.callout)
                }
                if !review.selection.isSubset(of: review.visible.map(\.id)) {
                    Text("Auch ausgeblendete Einträge sind ausgewählt.").font(.callout)
                }
                HStack {
                    Button("Abbrechen") { review.confirming = false }
                    Button("In den Papierkorb", role: .destructive, action: review.confirm)
                        .buttonStyle(.borderedProminent).tint(.red).help("In den Papierkorb (⌘⌫)")
                }.controlSize(.large)
            }
            .multilineTextAlignment(.center).padding(24).frame(width: 370)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
            .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
        }.accessibilityAddTraits(.isModal)
    }

    private func summary(_ report: UninstallPlan.Report) -> some View {
        VStack(spacing: 12) {
            Image(systemName: report.errors.isEmpty ? "trash.circle" : "exclamationmark.triangle")
                .font(.system(size: 36)).foregroundStyle(.secondary)
            Text("\(report.moved.count) von \(review.selection.count) im Papierkorb").font(.title3.weight(.semibold))
            if report.errors.isEmpty {
                Text("Du kannst die Einträge im Finder wiederherstellen.").foregroundStyle(.secondary)
            } else {
                if report.appMoveFailed {
                    Text("Die ausgewählten App-Daten bleiben erhalten.").foregroundStyle(.secondary)
                    HStack {
                        if report.finderAccessDenied {
                            Button("Automation öffnen …") {
                                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Automation")!)
                            }
                        } else if !review.useFinder {
                            Button("Über Finder versuchen …") {
                                review.useFinder = true
                                review.report = nil
                                review.requestConfirmation()
                            }
                        }
                        Button("Im Finder zeigen") {
                            NSWorkspace.shared.activateFileViewerSelecting([review.app.url])
                        }
                        Button("Zurück zur Auswahl") { review.report = nil }
                    }
                }
                ScrollView {
                    Text(report.errors.joined(separator: "\n\n")).textSelection(.enabled).font(.callout)
                }
            }
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

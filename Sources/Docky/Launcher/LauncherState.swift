import AppKit
import DockyCore
import Observation

enum LauncherViewMode: Hashable { case grid, categories }

/// Was der geöffnete Launcher zeigt; kein `@State`, siehe CLAUDE.md.
@MainActor @Observable
final class LauncherState {
    @ObservationIgnored let model: AppModel
    @ObservationIgnored var close: () -> Void = {}
    @ObservationIgnored private let store: LauncherStore
    @ObservationIgnored private var scanning: Task<Void, Never>?
    @ObservationIgnored private var backgroundTask: Task<Void, Never>?

    /// Höhe von Menüleiste bzw. Kameraaussparung.
    var topInset: CGFloat = 0
    private(set) var apps: [InstalledApp] = []
    private(set) var layout: LauncherLayout
    @ObservationIgnored private(set) var systemDates: [String: Date] = [:]

    var viewMode = LauncherViewMode.grid
    var page = 0
    /// Raster je Seite; ergibt sich aus der Fenstergröße.
    @ObservationIgnored var columns_ = 7
    @ObservationIgnored var rows_ = 5
    @ObservationIgnored var editWidget: (UUID) -> Void = { _ in }
    var isSelecting = false
    var selection: Set<String> = []
    var openFolder: String?
    var folderPage = 0
    /// Eintrag, der gerade umbenannt wird, und der Text dazu.
    var renaming: String?
    var renameText = ""
    var dropTarget: String?

    var query = "" { didSet { if query != oldValue { queryChanged() } } }
    var searchMode = LauncherSearchMode.apps { didSet { if searchMode != oldValue { queryChanged() } } }
    var highlight = 0
    var emojiSection = EmojiSection.category(.smileys)
    let files = FileSearch()
    @ObservationIgnored var showPreview: (URL) -> Void = { _ in }

    init(model: AppModel) {
        self.model = model
        store = LauncherStore(fileURL: model.fileURL.deletingLastPathComponent().appending(path: "launcher.json"))
        layout = store.load()
    }

    /// Beim Öffnen.
    func prepare() {
        page = 0
        isSelecting = false
        selection = []
        openFolder = nil
        renaming = nil
        viewMode = .grid
        query = ""
        searchMode = .apps
        highlight = 0
        rescan()
        refreshBackground()
    }

    /// Holt, was der gewählte Hintergrund braucht, solange der Launcher offen ist.
    private func refreshBackground() {
        backgroundTask?.cancel()
        backgroundTask = Task { [weak self] in
            while !Task.isCancelled, let self {
                let appearance = model.document.settings.launcher.appearance
                if appearance.background == .weather, let place = appearance.weatherPlace {
                    model.widgets.weather.refresh([place])
                }
                if appearance.background == .cover { model.widgets.music.refresh() }
                // Daten für die Widgets im Launcher.
                model.widgets.tick(dockWidgets(), consumer: .launcher)
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    func closed() {
        backgroundTask?.cancel()
        backgroundTask = nil
        model.widgets.pause(consumer: .launcher)
        files.stop()
    }

    func rescan() {
        let extra = model.document.settings.launcher.extraFolders.map { URL(filePath: $0) }
        scanning?.cancel()
        scanning = Task { [weak self] in
            let (found, dates) = await Task.detached(priority: .userInitiated) {
                let found = AppScanner.scan(AppScanner.standardDirectories + extra)
                var dates: [String: Date] = [:]
                for app in found {
                    if let item = MDItemCreate(nil, app.path as CFString),
                       let date = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date {
                        dates[app.path] = date
                    }
                }
                return (found, dates)
            }.value
            guard let self, !Task.isCancelled else { return }
            systemDates = dates
            if apps != found { apps = found }
            change { $0.add(found) }
        }
    }

    /// Ändert die Anordnung und speichert sie gleich.
    func change(_ body: (inout LauncherLayout) -> Void) {
        var next = layout
        body(&next)
        guard next != layout else { return }
        layout = next
        // Ein Ordner mit nur noch einer App löst sich auf; sonst bliebe der Launcher abgedunkelt.
        if let openFolder, !items.contains(where: { $0.id == openFolder }) { self.openFolder = nil }
        try? store.save(next)
    }

    // MARK: - Lesen

    var appsByPath: [String: InstalledApp] {
        Dictionary(apps.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
    }

    var items: [LauncherItem] { layout.visible(installed: Set(apps.map(\.path))) }

    func name(_ path: String) -> String {
        layout.names[path] ?? appsByPath[path]?.name
            ?? URL(filePath: path).deletingPathExtension().lastPathComponent
    }

    func title(_ item: LauncherItem) -> String {
        switch item {
        case let .app(path): name(path)
        case let .folder(folder): folder.name
        }
    }

    @ObservationIgnored private let icons = NSCache<NSString, NSImage>()

    func icon(_ path: String) -> NSImage {
        if let cached = icons.object(forKey: path as NSString) { return cached }
        let image = NSWorkspace.shared.icon(forFile: path)
        icons.setObject(image, forKey: path as NSString)
        return image
    }

    // MARK: - Aktionen

    func open(_ path: String) {
        change { $0.recordOpen(path, at: Date()) }
        close()
        AppActions.open(bundleID: appsByPath[path]?.bundleID ?? "", path: path)
    }

    func click(_ item: LauncherItem, command: Bool) {
        if isSelecting || command {
            isSelecting = true
            selection.formSymmetricDifference([item.id])
            return
        }
        switch item {
        case let .app(path): open(path)
        case .folder:
            folderPage = 0
            openFolder = item.id
        }
    }

    /// Ein gezogener Eintrag nimmt die übrige Auswahl mit.
    private func dragged(_ id: String) -> Set<String> {
        selection.contains(id) ? selection : [id]
    }

    /// `position` ist die Stelle im Zielfeld von 0 (links) bis 1.
    func drop(_ id: String, on target: String, position: CGFloat) -> Bool {
        guard layout.item(id) != nil else { return false }
        let ids = dragged(id)
        guard !ids.contains(target) else { return false }
        let onlyApps = ids.allSatisfy { layout.item($0).map { if case .app = $0 { true } else { false } } ?? false }
        change { layout in
            if onlyApps, position > 0.28, position < 0.72 {
                layout.combine(ids, onto: target, folderName: String(localized: "launcher.newFolder", bundle: .docky))
            } else {
                layout.move(ids, next: target, after: position >= 0.5)
            }
        }
        selection = []
        return true
    }

    func groupSelection() {
        change { $0.group(selection, folderName: String(localized: "launcher.newFolder", bundle: .docky)) }
        selection = []
        isSelecting = false
    }

    func hideSelection() {
        let paths = Set(items.filter { selection.contains($0.id) }.flatMap(\.apps))
        change { $0.hide(paths) }
        selection = []
        isSelecting = false
    }

    func startRenaming(_ id: String, current: String) {
        renameText = current
        renaming = id
    }

    func finishRenaming() {
        if let renaming { change { $0.rename(renaming, to: renameText) } }
        renaming = nil
    }

    func sortByName() {
        change { layout in
            let names = Dictionary(layout.items.flatMap(\.apps).map { ($0, name($0)) }, uniquingKeysWith: { a, _ in a })
            layout.sortByName { names[$0] ?? $0 }
        }
        page = 0
    }

    func groupAutomatically() {
        let apps = apps
        change { $0.groupAutomatically(apps) { LauncherState.title($0) } }
        page = 0
    }

    func addToDock(_ path: String) {
        guard let item = DockItem.app(at: URL(filePath: path)) else { return }
        model.document.insert([item], at: model.document.items.count)
    }

    var pages: [LauncherPaging.Page] {
        LauncherPaging.pages(itemCount: items.count, widgets: layout.widgets, columns: columns_, rows: rows_)
    }

    func turnPage(by offset: Int) {
        page = min(max(page + offset, 0), pages.count - 1)
    }

    func addWidget(_ content: LauncherWidgetContent) {
        let size: LauncherWidgetSize = switch content {
        case .photoShape, .lamp: .small
        case let .dock(item):
            if case let .widget(widget) = item.kind, widget.widthFactor <= 1.2 { .small } else { .wide }
        case .image, .quote: .wide
        }
        change { $0.addWidget(content, size: size, page: page, columns: columns_, rows: rows_) }
        // Auf die Seite blättern, auf der es gelandet ist.
        if let added = layout.widgets.last { page = added.page }
    }

    func removeWidget(_ id: UUID) {
        change { $0.widgets.removeAll { $0.id == id } }
    }

    func dockWidgets() -> [DockWidget] {
        layout.widgets.compactMap {
            if case let .dock(item) = $0.content, case let .widget(widget) = item.kind { widget } else { nil }
        }
    }

    /// Esc: erst Untergeordnetes schließen, dann den Launcher.
    func cancel() {
        if renaming != nil {
            renaming = nil
        } else if openFolder != nil {
            openFolder = nil
        } else if isSelecting {
            isSelecting = false
            selection = []
        } else if !query.isEmpty {
            query = ""
        } else if searchMode != .apps {
            searchMode = .apps
        } else {
            close()
        }
    }

    static func title(_ category: AppCategory) -> String {
        Bundle.docky.localizedString(forKey: "category.\(category.rawValue)", value: nil, table: nil)
    }
}

import AppKit
import DockyCore
import Quartz

/// Öffnet, füllt und schließt das Ordnerfenster.
@MainActor
final class FolderPanelController {
    private static let maxColumns = 5
    private static let maxRows = 4
    private static let headerHeight: CGFloat = 30

    private let model: AppModel
    private let panel = FolderPanel()
    private(set) var folderID: DockItem.ID?
    /// Die Leiste, aus der der Ordner geöffnet wurde.
    private(set) var barID: DockBar.ID?
    private var anchor = CGRect.zero
    private var screen: NSScreen?
    private var loading: Task<Void, Never>?
    private var monitors: [Any] = []
    private var outsidePress: NSPoint?

    /// Seite, an der das Dock steht; das Fenster öffnet zur Mitte hin.
    var side = DockPosition.bottom
    /// Offen oder geschlossen.
    var onOpenChange: ((Bool) -> Void)?
    var appearance: NSAppearance? {
        get { panel.appearance }
        set { panel.appearance = newValue }
    }
    /// Dateien werden über das Fenster gezogen.
    var onDragging: ((Bool) -> Void)?
    /// Klicks auf dieses Fenster schließen den Ordner nicht.
    weak var dockWindow: NSWindow?
    /// Ein Menü aus dem Ordner öffnet sich gleich.
    var onMenu: ((NSMenu) -> Void)?
    var isOpen: Bool { folderID != nil }
    var frame: CGRect { panel.frame }

    init(model: AppModel) {
        self.model = model
        panel.onCancel = { [weak self] in self?.close() }
    }

    /// Eintrags-IDs können sich zwischen Leisten wiederholen.
    func isShowing(_ id: DockItem.ID, in bar: DockBar.ID) -> Bool {
        folderID == id && barID == bar
    }

    func toggle(_ id: DockItem.ID, in bar: DockBar.ID, anchor: CGRect, screen: NSScreen) {
        isShowing(id, in: bar) ? close() : open(id, in: bar, anchor: anchor, screen: screen)
    }

    func open(_ id: DockItem.ID, in bar: DockBar.ID, anchor: CGRect, screen: NSScreen) {
        let wasOpen = folderID != nil
        // Beim Wechsel nicht kurz den Inhalt des vorigen Ordners zeigen.
        if !isShowing(id, in: bar) { panel.contentView = nil }
        folderID = id
        barID = bar
        self.anchor = anchor
        self.screen = screen
        reload()
        guard folderID != nil else { return }
        panel.orderFrontRegardless()
        if !wasOpen { observeClicks() }
        // Auch beim Wechsel der Leiste.
        onOpenChange?(true)
    }

    func close() {
        guard folderID != nil else { return }
        folderID = nil
        barID = nil
        loading?.cancel()
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        outsidePress = nil
        if QLPreviewPanel.sharedPreviewPanelExists(), panel.previewURL != nil {
            QLPreviewPanel.shared()?.orderOut(nil)
        }
        panel.previewURL = nil
        panel.orderOut(nil)
        panel.contentView = nil
        onOpenChange?(false)
    }

    /// Nach Änderungen am Dokument neu aufbauen.
    func reload() {
        guard let folderID, let barID else { return }
        loading?.cancel()
        switch model.document.item(folderID, in: barID)?.kind {
        case let .appFolder(name, apps):
            showApps(apps, name: name, folderID: folderID)
        case let .folder(path):
            showFiles(in: URL(filePath: path, directoryHint: .isDirectory))
        case .system(.downloads):
            showDownloads()
        case .system(.applications):
            showApplications()
        case .system(.trash):
            showTrash()
        default:
            close()
        }
    }

    // MARK: - App-Ordner

    private func showApps(_ apps: [DockItem], name: String, folderID: DockItem.ID) {
        guard let bar = barID else { return }
        guard !apps.isEmpty else {
            show(message: "folder.empty", title: name)
            return
        }
        let cells = apps.map { appCell($0, folderID: folderID, bar: bar) }
        let grid = FolderGridView(cells: cells, columns: min(apps.count, Self.maxColumns))
        grid.acceptsFiles = true
        grid.onDragging = { [weak self] in self?.onDragging?($0) }
        grid.onDropOnCell = { [weak self] index, files in
            guard case let .app(bundleID, path) = apps[index].kind else { return }
            AppActions.open(bundleID: bundleID, path: path, files: files)
            self?.close()
        }
        for (index, cell) in cells.enumerated() {
            cell.onMove = { [weak self, weak grid] point, done in
                guard let self, let grid else { return }
                let target = grid.index(near: point)
                for (other, cell) in grid.cells.enumerated() {
                    cell.isHighlighted = !done && other == target && other != index
                }
                if done {
                    model.document.updateBar(id: bar) {
                        $0.moveInFolder(folderID, app: apps[index].id, to: target)
                    }
                }
            }
        }
        show(grid, title: name)
    }

    private func appCell(_ app: DockItem, folderID: DockItem.ID, bar: DockBar.ID) -> FolderCell {
        guard case let .app(bundleID, path) = app.kind else {
            return FolderCell(title: "", icon: NSImage())
        }
        let cell = FolderCell(
            title: AppActions.name(path: path),
            icon: AppActions.icon(for: app, icons: model.icons)
        )
        cell.onClick = { [weak self] in
            self?.close()
            AppActions.open(bundleID: bundleID, path: path)
        }
        cell.makeMenu = { [model] in
            let menu = NSMenu()
            menu.addItem(ActionMenuItem("menu.open") {
                AppActions.open(bundleID: bundleID, path: path)
            })
            menu.addItem(ActionMenuItem("menu.showInFinder") {
                AppActions.showInFinder(bundleID: bundleID, path: path)
            })
            menu.addItem(.separator())
            menu.addItem(ActionMenuItem("menu.moveToDock") {
                model.document.updateBar(id: bar) { $0.removeFromFolder(folderID, app: app.id, toDock: true) }
            })
            menu.addItem(ActionMenuItem("menu.removeFromFolder") {
                model.document.updateBar(id: bar) { $0.removeFromFolder(folderID, app: app.id, toDock: false) }
            })
            return menu
        }
        return cell
    }

    // MARK: - Finder-Ordner

    private func showFiles(in folder: URL) {
        let title = FileManager.default.displayName(atPath: folder.path(percentEncoded: false))
        load(title: title, { try FolderListing.load(folder) }) { [weak self] listing in
            self?.show(listing, folder: folder, title: title)
        } failure: { [weak self] error in
            self?.show(error, title: title)
        }
    }

    private func load<Value: Sendable>(
        title: String,
        _ work: @escaping @Sendable () throws -> Value,
        success: @escaping (Value) -> Void,
        failure: @escaping (any Error) -> Void
    ) {
        // Beim Neuladen den alten Inhalt stehen lassen, bis der neue da ist.
        if panel.contentView == nil { show(message: "folder.loading", title: title) }
        // Nicht auf dem Haupt-Thread: macOS fragt dabei unter Umständen nach der Berechtigung
        // und hält den Zugriff so lange an.
        loading = Task {
            let result = await Task.detached { Result { try work() } }.value
            guard !Task.isCancelled else { return }
            switch result {
            case let .success(value): success(value)
            case let .failure(error): failure(error)
            }
        }
    }

    // MARK: - Systemelemente

    private func showDownloads() {
        let folder = SystemActions.downloadsURL
        let title = String(localized: "dock.item.downloads", bundle: .docky)
        load(title: title, { try DownloadsListing.load(folder) }) { [weak self] listing in
            self?.show(listing, folder: folder, title: title)
        } failure: { [weak self] error in
            self?.show(error, title: title)
        }
    }

    private func showApplications() {
        let folder = SystemActions.applicationsURL
        let title = String(localized: "dock.item.applications", bundle: .docky)
        load(title: title, { try FolderListing.load(folder, limit: 400) }) { [weak self] listing in
            self?.show(listing, folder: folder, title: title)
        } failure: { [weak self] error in
            self?.show(error, title: title)
        }
    }

    private func showTrash() {
        let title = String(localized: "dock.item.trash", bundle: .docky)
        let trash = SystemActions.trash
        load(title: title, { try trash.entries() }) { [weak self] entries in
            guard let self else { return }
            guard !entries.isEmpty else {
                show(message: "trash.isEmpty", title: title)
                return
            }
            var cells = entries.prefix(200).map(trashCell)
            if entries.count > 200 {
                let more = FolderCell(
                    title: String(localized: "folder.more \(entries.count - 200)", bundle: .docky),
                    icon: NSImage(named: NSImage.trashFullName) ?? NSImage()
                )
                more.onClick = { [weak self] in
                    self?.close()
                    NSWorkspace.shared.open(trash.directory)
                }
                cells.append(more)
            }
            show(
                FolderGridView(cells: cells, columns: min(cells.count, Self.maxColumns)),
                title: title,
                headerButton: ("trash.empty", { [weak self] in
                    SystemActions.confirmEmptyTrash()
                    self?.reload()
                })
            )
        } failure: { [weak self] error in
            // Ohne Festplattenvollzugriff verweigert macOS den Papierkorb.
            self?.show(
                message: "trash.noAccess", title: title,
                button: ("folder.openPrivacy", { SystemActions.openFullDiskAccessSettings() })
            )
        }
    }

    private func trashCell(_ entry: Trash.Entry) -> FolderCell {
        let url = entry.url
        let path = url.path(percentEncoded: false)
        let cell = FolderCell(
            title: FileManager.default.displayName(atPath: path),
            icon: NSWorkspace.shared.icon(forFile: path)
        )
        cell.draggableFile = url
        cell.loadThumbnail(for: url)
        cell.onClick = { [weak self] in self?.panel.showPreview(of: url) }
        cell.makeMenu = { [weak self] in
            let menu = NSMenu()
            let putBack = ActionMenuItem("menu.putBack") {
                SystemActions.putBack(entry)
                self?.reload()
            }
            // Ohne gemerkten Ort graut macOS den Eintrag aus.
            if entry.originalURL == nil {
                putBack.action = nil
                putBack.toolTip = String(localized: "trash.originUnknown", bundle: .docky)
            }
            menu.addItem(putBack)
            menu.addItem(ActionMenuItem("menu.quickLook") { self?.panel.showPreview(of: url) })
            menu.addItem(ActionMenuItem("menu.showInFinder") {
                self?.close()
                NSWorkspace.shared.activateFileViewerSelecting([url])
            })
            menu.addItem(.separator())
            menu.addItem(ActionMenuItem("menu.deletePermanently") {
                SystemActions.confirmDelete(entry)
                self?.reload()
            })
            return menu
        }
        return cell
    }

    private func show(_ listing: FolderListing, folder: URL, title: String) {
        guard !listing.files.isEmpty else {
            show(message: "folder.empty", title: title)
            return
        }
        var cells = listing.files.map(fileCell)
        if listing.omitted > 0 {
            let more = FolderCell(
                title: String(localized: "folder.more \(listing.omitted)", bundle: .docky),
                icon: NSWorkspace.shared.icon(forFile: folder.path(percentEncoded: false))
            )
            more.onClick = { [weak self] in
                self?.close()
                NSWorkspace.shared.open(folder)
            }
            cells.append(more)
        }
        show(FolderGridView(cells: cells, columns: min(cells.count, Self.maxColumns)), title: title)
    }

    private func fileCell(_ url: URL) -> FolderCell {
        let path = url.path(percentEncoded: false)
        let cell = FolderCell(
            title: FileManager.default.displayName(atPath: path),
            icon: NSWorkspace.shared.icon(forFile: path)
        )
        cell.draggableFile = url
        cell.loadThumbnail(for: url)
        cell.onClick = { [weak self] in
            self?.close()
            AppActions.openFile(url)
        }
        cell.makeMenu = { [weak self] in
            let menu = NSMenu()
            menu.addItem(ActionMenuItem("menu.open") {
                self?.close()
                AppActions.openFile(url)
            })
            menu.addItem(ActionMenuItem("menu.showInFinder") {
                self?.close()
                NSWorkspace.shared.activateFileViewerSelecting([url])
            })
            menu.addItem(ActionMenuItem("menu.quickLook") { self?.panel.showPreview(of: url) })
            menu.addItem(.separator())
            menu.addItem(ActionMenuItem("menu.copyFile") { AppActions.copy(file: url) })
            menu.addItem(ActionMenuItem("menu.copyName") { AppActions.copy(url.lastPathComponent) })
            menu.addItem(ActionMenuItem("menu.copyPath") { AppActions.copy(path) })
            menu.addItem(.separator())
            menu.addItem(ActionMenuItem("menu.moveToTrash") {
                AppActions.moveToTrash(url)
                self?.reload()
            })
            return menu
        }
        return cell
    }

    private func show(_ error: any Error, title: String) {
        let denied = (error as? CocoaError)?.code == .fileReadNoPermission
        show(
            message: denied ? "folder.noAccess" : "folder.unreadable",
            title: title,
            button: denied ? ("folder.openPrivacy", { AppActions.openFilePrivacySettings() }) : nil
        )
    }

    // MARK: - Aufbau

    private func show(
        message: String.LocalizationValue,
        title: String,
        button: (String.LocalizationValue, () -> Void)? = nil
    ) {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: button == nil ? 80 : 120))
        let label = NSTextField(wrappingLabelWithString: String(localized: message, bundle: .docky))
        label.alignment = .center
        label.frame = NSRect(x: 16, y: button == nil ? 20 : 52, width: 248, height: 50)
        view.addSubview(label)
        if let (key, action) = button {
            let control = ActionButton(title: String(localized: key, bundle: .docky), handler: action)
            control.sizeToFit()
            control.setFrameOrigin(NSPoint(x: (280 - control.frame.width) / 2, y: 14))
            view.addSubview(control)
        }
        show(view, title: title)
    }

    private func show(
        _ content: NSView,
        title: String,
        headerButton: (String.LocalizationValue, () -> Void)? = nil
    ) {
        guard let screen else { return }
        let maxHeight = CGFloat(Self.maxRows) * FolderCell.size.height + 2 * FolderGridView.padding
        let width = max(content.frame.width, 220)
        let height = min(content.frame.height, maxHeight)
        let size = NSSize(width: width, height: height + Self.headerHeight)

        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        background.material = .hudWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = DockStyle.panelRadius
        background.layer?.cornerCurve = .continuous
        background.layer?.masksToBounds = true

        let header = NSTextField(labelWithString: title)
        header.font = .boldSystemFont(ofSize: 13)
        header.alignment = .center
        header.lineBreakMode = .byTruncatingMiddle
        header.frame = NSRect(x: 12, y: height + 6, width: width - 24, height: 18)
        background.addSubview(header)

        if let (key, action) = headerButton {
            let control = ActionButton(title: String(localized: key, bundle: .docky), handler: action)
            control.controlSize = .small
            control.sizeToFit()
            control.setFrameOrigin(NSPoint(x: width - control.frame.width - 10, y: height + 3))
            // Platz für den Knopf, auf beiden Seiten gleich, damit der Titel mittig bleibt.
            header.frame = header.frame.insetBy(dx: control.frame.width + 4, dy: 0)
            background.addSubview(control)
        }

        let scroll = NSScrollView(frame: NSRect(
            x: (width - content.frame.width) / 2, y: 0,
            width: content.frame.width, height: height
        ))
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = content.frame.height > height
        scroll.scrollerStyle = .overlay
        scroll.documentView = content
        if let grid = content as? FolderGridView { reportMenus(of: grid.cells) }
        background.addSubview(scroll)

        panel.contentView = background
        panel.setFrame(
            DockGeometry.popupFrame(size: size, anchor: anchor, visible: screen.visibleFrame, dock: side),
            display: true
        )
        if content.isFlipped { content.scroll(.zero) }
        panel.invalidateShadow()
    }

    /// Meldet jedes Menü einer Kachel, bevor es aufgeht.
    private func reportMenus(of cells: [FolderCell]) {
        for cell in cells {
            guard let make = cell.makeMenu else { continue }
            cell.makeMenu = { [weak self] in
                let menu = make()
                if let menu { self?.onMenu?(menu) }
                return menu
            }
        }
    }

    /// Ein Klick außerhalb schließt den Ordner.
    private func observeClicks() {
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        // Klicks in anderen Apps. Erst beim Loslassen schließen und nur, wenn der Zeiger sich
        // nicht bewegt hat: Beim Ziehen einer Datei aus dem Finder soll der Ordner offen bleiben.
        let outside: NSEvent.EventTypeMask = mask.union([.leftMouseUp, .rightMouseUp])
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: outside, handler: { [weak self] event in
            let isDown = event.type == .leftMouseDown || event.type == .rightMouseDown
            MainActor.assumeIsolated {
                guard let self else { return }
                let pointer = NSEvent.mouseLocation
                if isDown {
                    self.outsidePress = pointer
                } else if let start = self.outsidePress {
                    self.outsidePress = nil
                    if hypot(pointer.x - start.x, pointer.y - start.y) < 4 { self.close() }
                }
            }
        }) {
            monitors.append(monitor)
        }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            let window = event.window
            MainActor.assumeIsolated {
                guard let self, let window else { return }
                // Menüs, Vorschau und Dock gehören dazu; alles andere wie die Einstellungen nicht.
                if window !== self.panel, window !== self.dockWindow, window.styleMask.contains(.titled),
                   !(window is QLPreviewPanel) {
                    self.close()
                }
            }
            return event
        }) {
            monitors.append(monitor)
        }
    }
}

/// Knopf, der eine Closure ausführt.
private final class ActionButton: NSButton {
    private var handler: () -> Void = {}

    convenience init(title: String, handler: @escaping () -> Void) {
        self.init(frame: .zero)
        self.title = title
        bezelStyle = .rounded
        self.handler = handler
        target = self
        action = #selector(run)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    @objc private func run() { handler() }
}

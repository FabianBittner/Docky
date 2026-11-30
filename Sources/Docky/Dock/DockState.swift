import DockyCore
import Foundation
import Observation

/// Was das Dock gerade zeigt: Einträge, Maße, Scrollstand und laufende Ziehvorgänge.
@MainActor @Observable
final class DockState {
    struct Drag: Equatable {
        let id: DockItem.ID
        /// Abstand des Zeigers zum Anfang des gezogenen Eintrags.
        let grabOffset: CGFloat
        /// Zeiger entlang des Docks, in Fensterkoordinaten von links bzw. oben.
        var position: CGFloat
        /// Zielposition unter den gespeicherten Einträgen.
        var index: Int
        /// Eintrag, auf den beim Loslassen gelegt wird.
        var mergeTarget: DockItem.ID?
    }

    let model: AppModel
    private(set) var entries: [DockEntry] = []
    private(set) var layout = DockLayout(isSeparator: [], iconSize: 48, maxLength: 0, autoFit: false)
    private(set) var scrollOffset: CGFloat = 0
    /// Platz des Ziehgriffs vor den Einträgen (links bzw. oben), nur im schwebenden Modus.
    private(set) var handleLength: CGFloat = 0
    private(set) var drag: Drag?
    /// Das Dock ist zu sehen; sonst ruhen alle Aktualisierungen.
    private(set) var isVisible = false
    let systemTiles = SystemTiles()
    var widgets: WidgetHub { model.widgets }
    @ObservationIgnored private var refreshTimer: Timer?
    /// Eintrag, mit dem gerade herangezogene Dateien geöffnet würden.
    var dropTarget: DockEntry.ID?
    /// Eintrag unter dem Zeiger.
    var hovered: DockEntry.ID?
    private(set) var runningApps: [RunningApp] = []
    @ObservationIgnored private var screenSize = CGSize.zero

    init(model: AppModel) {
        self.model = model
    }

    /// Größe des ganzen Docks samt Griff.
    var size: CGSize {
        isVertical
            ? CGSize(width: layout.size.width, height: layout.size.height + handleLength)
            : CGSize(width: layout.size.width + handleLength, height: layout.size.height)
    }

    var isVertical: Bool { layout.isVertical }

    private static let handle: CGFloat = 16

    func update(screenSize: CGSize) {
        self.screenSize = screenSize
        relayout()
    }

    func setVisible(_ visible: Bool) {
        guard visible != isVisible else { return }
        isVisible = visible
        refreshTimer?.invalidate()
        refreshTimer = nil
        guard visible else {
            hovered = nil
            widgets.pause()
            return
        }
        refresh()
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    /// Alles, was nur bei sichtbarem Dock aktuell sein muss.
    func refresh() {
        guard isVisible else { return }
        refreshTiles()
        widgets.tick(entries.compactMap(\.widget))
    }

    func refreshTiles() {
        systemTiles.refresh(
            downloads: entries.contains { $0.system == .downloads },
            trash: entries.contains { $0.system == .trash }
        )
    }

    /// Die Breite eines Widgets hat sich geändert.
    func widgetsChanged() {
        relayout()
    }

    func update(runningApps: [RunningApp]) {
        self.runningApps = runningApps
        relayout()
    }

    private func relayout() {
        let settings = model.document.primaryBar.settings
        var items = model.document.items
        // Während des Ziehens die künftige Reihenfolge zeigen.
        if let drag, let from = items.firstIndex(where: { $0.id == drag.id }) {
            let item = items.remove(at: from)
            items.insert(item, at: min(drag.index, items.count))
        }
        let display = model.document.settings.runningApps
        entries = DockEntry.entries(items: items, running: runningApps, display: display)
        let isVertical = settings.position != .bottom
        handleLength = settings.mode == .floating ? Self.handle : 0
        layout = DockLayout(
            widthFactors: entries.map { $0.widthFactor(hasTrack: widgets.music.current != nil, isVertical: isVertical) },
            iconSize: settings.iconSize,
            maxLength: (isVertical ? screenSize.height : screenSize.width) * settings.maxLength - handleLength,
            autoFit: settings.autoFit,
            showLabels: settings.showLabels,
            isVertical: isVertical
        )
        scrollOffset = layout.clampedScrollOffset(scrollOffset)
    }

    func scroll(by delta: CGFloat) {
        scrollOffset = layout.clampedScrollOffset(scrollOffset + delta)
        if let drag { moveDrag(to: drag.position) }
    }

    /// Rechnet eine Stelle entlang des Fensters in den scrollbaren Inhalt um.
    private func contentPosition(_ position: CGFloat) -> CGFloat { position - handleLength + scrollOffset }

    /// Eintrag an der Stelle `position` entlang des Docks.
    func entry(at position: CGFloat) -> DockEntry? {
        guard position >= handleLength else { return nil }
        return layout.index(at: contentPosition(position)).map { entries[$0] }
    }

    /// Rahmen eines Eintrags in Fensterkoordinaten, Ursprung oben links.
    func frame(of id: DockEntry.ID) -> CGRect? {
        let offset = handleLength - scrollOffset
        return entries.firstIndex { $0.id == id }.map {
            layout.frames[$0].offsetBy(dx: isVertical ? 0 : offset, dy: isVertical ? offset : 0)
        }
    }

    /// Stelle unter den gespeicherten Einträgen, an der etwas bei `position` eingefügt würde.
    func insertionIndex(at position: CGFloat) -> Int {
        min(layout.insertionIndex(at: contentPosition(position)), model.document.items.count)
    }

    // MARK: - Verschieben

    /// Nur gespeicherte Einträge lassen sich verschieben.
    func beginDrag(_ id: DockEntry.ID, at position: CGFloat) -> Bool {
        guard case let .item(itemID) = id, let index = entries.firstIndex(where: { $0.id == id })
        else { return false }
        let grabOffset = contentPosition(position) - layout.along(layout.frames[index]).minX
        drag = Drag(id: itemID, grabOffset: grabOffset, position: position, index: index)
        return true
    }

    func moveDrag(to position: CGFloat) {
        guard var drag, let current = entries.firstIndex(where: { $0.id == .item(drag.id) })
        else { return }
        drag.position = position
        // Mit der Mitte des gezogenen Eintrags an den übrigen gespeicherten messen.
        let center = contentPosition(position) - drag.grabOffset
            + layout.along(layout.frames[current]).width / 2
        let items = model.document.items
        let isApp = items.first { $0.id == drag.id }?.isApp == true
        let pinned = entries.prefix(items.count)
        let result = DockDragResolver.resolve(
            center: center,
            frames: layout.frames.prefix(items.count).map(layout.along),
            current: current,
            mergeable: pinned.map { isApp && $0.acceptsApps }
        )
        switch result {
        case let .move(index):
            drag.index = index
            drag.mergeTarget = nil
        case let .merge(target):
            if case let .item(item) = entries[target].content { drag.mergeTarget = item.id }
        }
        self.drag = drag
        relayout()
    }

    func endDrag(commit: Bool) {
        guard let drag else { return }
        self.drag = nil
        if commit {
            let items = model.document.items
            if let target = drag.mergeTarget, let item = items.first(where: { $0.id == drag.id }) {
                model.document.merge([item], into: target, folderName: AppActions.newFolderName)
            } else {
                model.document.moveItem(drag.id, to: drag.index)
            }
        }
        relayout()
    }
}

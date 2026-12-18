import DockyCore
import Foundation
import Observation

/// Was eine Leiste gerade zeigt: Einträge, Maße, Scrollstand und laufende Ziehvorgänge.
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
        /// Ausgangsposition, auf die der Eintrag zurückfällt, solange der Zeiger draußen ist.
        let origin: Int
        /// Eintrag, auf den beim Loslassen gelegt wird.
        var mergeTarget: DockItem.ID?
    }

    let model: AppModel
    let barID: DockBar.ID
    private(set) var entries: [DockEntry] = []
    private(set) var layout = DockLayout(isSeparator: [], iconSize: 48, maxLength: 0, autoFit: false)
    private(set) var scrollOffset: CGFloat = 0
    /// Platz des Ziehgriffs vor den Einträgen (links bzw. oben), nur im schwebenden Modus.
    private(set) var handleLength: CGFloat = 0
    private(set) var drag: Drag?
    /// Die Leiste ist zu sehen; sonst ruhen alle Aktualisierungen.
    private(set) var isVisible = false
    let systemTiles: SystemTiles
    var widgets: WidgetHub { model.widgets }
    /// Eintrag, mit dem gerade herangezogene Dateien geöffnet würden.
    var dropTarget: DockEntry.ID?
    /// Eintrag unter dem Zeiger; in der flachen Leiste der geöffnete.
    var hovered: DockEntry.ID? {
        didSet {
            if hovered != oldValue {
                updateWindowPreview()
                updateExpansion()
            }
        }
    }
    /// Fensterbilder des geöffneten Eintrags; nur für den einen, damit nicht jede App abgefragt wird.
    @ObservationIgnored private(set) var windowPreview: (id: DockEntry.ID, model: WindowPreviewModel)?
    /// Wie sich die flache Leiste gerade um den geöffneten Eintrag wölbt.
    private(set) var expansion: SlimExpansion?
    /// Wo die Karte zuletzt stand: Dort klappt sie zusammen, und dort beginnt die nächste.
    private(set) var restingCard: ClosedRange<CGFloat>?
    /// Platz vor und hinter der flachen Leiste bis zum Ende des Bildschirms.
    @ObservationIgnored var slimRoom: (before: CGFloat, after: CGFloat) = (.infinity, .infinity) {
        didSet {
            if slimRoom != oldValue { updateExpansion() }
        }
    }
    /// Stelle unter den gespeicherten Einträgen, an der ein von einer anderen Leiste gezogener
    /// Eintrag landen würde.
    var incoming: Int?
    /// Der Zeiger ist beim Ziehen aus dem eigenen Fenster heraus: Die Reihenfolge bleibt wie zu Beginn.
    private(set) var isDragOutside = false
    private(set) var runningApps: [RunningApp] = []
    @ObservationIgnored private var screenSize = CGSize.zero
    /// Höchstlänge, die die Anordnung zuteilt; `nil` ohne Begrenzung.
    @ObservationIgnored private var allottedLength: CGFloat?

    init(model: AppModel, barID: DockBar.ID, systemTiles: SystemTiles) {
        self.model = model
        self.barID = barID
        self.systemTiles = systemTiles
    }

    /// Eine entfernte Leiste ist leer.
    var bar: DockBar? { model.document.bar(id: barID) }
    var settings: DockBarSettings { bar?.settings ?? DockBarSettings() }
    var allItems: [DockItem] { bar?.items ?? [] }
    /// Die Einträge, die gerade zu sehen sind.
    var items: [DockItem] { allItems.filter { !isHidden($0) } }
    var hiddenItems: [DockItem] { allItems.filter(isHidden) }

    /// Ein Akku-Widget ohne verbundenes Gerät verschwindet.
    private func isHidden(_ item: DockItem) -> Bool {
        guard case let .widget(.battery(options)) = item.kind else { return false }
        return options.hidesInDock(widgets.battery.devices)
    }

    /// Platz in der gespeicherten Liste zum sichtbaren `index`.
    private func storedIndex(_ index: Int, without dragged: DockItem.ID? = nil) -> Int {
        HiddenItems.storedIndex(
            forVisible: index, in: allItems.map(\.id).filter { $0 != dragged },
            hidden: Set(hiddenItems.map(\.id))
        )
    }

    /// Ändert diese Leiste.
    func updateBar(_ change: (inout DockBar) -> Void) {
        model.document.updateBar(id: barID, change)
    }

    /// Größe der ganzen Leiste samt Griff.
    var size: CGSize { size(of: layout) }

    var isVertical: Bool { layout.isVertical }

    // MARK: - Flache Leiste

    var isSlim: Bool { settings.isSlim }
    /// Kantenlänge einer Widget-Kachel; in der flachen Leiste die auf der Karte.
    var tileSize: CGFloat { isSlim ? SlimBar.tile(iconSize: settings.iconSize) : layout.iconSize }
    /// Breite des ruhenden Streifens.
    var thickness: CGFloat { isVertical ? size.width : size.height }

    /// Der geöffnete Eintrag.
    var expanded: DockEntry? {
        expansion?.index.flatMap { entries.indices.contains($0) ? entries[$0] : nil }
    }

    func card(of entry: DockEntry) -> (along: CGFloat, across: CGFloat) {
        let content: SlimBar.Content
        if WindowPreviewModel.app(of: entry) != nil {
            let model = windowPreview?.id == entry.id ? windowPreview?.model : nil
            content = .windows(widths: model?.widths ?? [])
        } else if entry.id == .runningFolder, !runningApps.isEmpty {
            let grid = SlimBar.appGrid(count: runningApps.count)
            content = .apps(columns: grid.columns, rows: grid.rows)
        } else if entry.widget == nil {
            content = .label(textWidth: SlimLabel(entry: entry, state: self).width)
        } else {
            content = .widget(widthFactor: entry.widthFactor(hasTrack: true, isVertical: true) ?? 1)
        }
        return SlimBar.card(content, tile: tileSize, isVertical: isVertical)
    }

    /// Äußere Kante der offenen Karte vom Rand aus, ohne Karte die des Streifens.
    var depth: CGFloat { expanded.map { thickness + SlimBar.cardGap + card(of: $0).across } ?? thickness }

    /// So weit kann die Leiste ausgeklappt über den Streifen hinausragen.
    var slimReach: (along: CGFloat, across: CGFloat) {
        entries.reduce((0, thickness)) { reach, entry in
            guard !entry.isSeparator else { return reach }
            let card = card(of: entry)
            return (max(reach.0, card.along), max(reach.1, thickness + SlimBar.cardGap + card.across))
        }
    }

    private func updateWindowPreview() {
        guard isSlim, drag == nil, let id = hovered, let entry = entries.first(where: { $0.id == id }),
              let app = WindowPreviewModel.app(of: entry)
        else {
            windowPreview = nil
            return
        }
        if windowPreview?.id == id { return }
        windowPreview = (id, WindowPreviewModel(pids: WindowPreviewModel.pids(bundleID: app.bundleID, path: app.path)))
    }

    private func updateExpansion() {
        guard isSlim else {
            if expansion != nil { expansion = nil }
            return
        }
        let next = expansion(for: drag == nil ? hovered : nil)
        if let card = next.card, card != restingCard { restingCard = card }
        if next != expansion { expansion = next }
    }

    private func expansion(for id: DockEntry.ID?) -> SlimExpansion {
        let index = id.flatMap { id in entries.firstIndex { $0.id == id } }
        return SlimExpansion(
            layout: layout, index: index, length: index.map { card(of: entries[$0]).along } ?? 0,
            scrollOffset: scrollOffset, room: slimRoom
        )
    }

    /// Legt fest, wo die nächste Karte herauswächst, bevor sie sich öffnet.
    func prepareCard(for id: DockEntry.ID) {
        restingCard = expansion(for: id).card
    }

    /// Der Eintrag, der sich öffnet, wenn der Zeiger hier steht.
    func slimTarget(along: CGFloat, across: CGFloat) -> DockEntry.ID? {
        guard let expansion else { return nil }
        return SlimHover.target(
            along: along, across: across, layout: layout, expansion: expansion, depth: depth,
            scrollOffset: scrollOffset
        ) { [entries] in entries.indices.contains($0) && !entries[$0].isSeparator }
            .flatMap { entries.indices.contains($0) ? entries[$0].id : nil }
    }

    private static let handle: CGFloat = 16
    /// So viele Symbole kleinster Größe bleiben auch bei Platzmangel sichtbar.
    private static let minimumIcons: CGFloat = 3

    private func size(of layout: DockLayout) -> CGSize {
        layout.isVertical
            ? CGSize(width: layout.size.width, height: layout.size.height + handleLength)
            : CGSize(width: layout.size.width + handleLength, height: layout.size.height)
    }

    /// Wunschmaße auf einem Bildschirm, unabhängig von der Zuteilung.
    func demand(on screenSize: CGSize) -> (length: CGFloat, minLength: CGFloat, thickness: CGFloat) {
        let layout = makeLayout(screenSize: screenSize, allotted: nil)
        let size = size(of: layout)
        let length = layout.isVertical ? size.height : size.width
        let icons = Self.minimumIcons
        let metrics = layout.metrics
        let minimum = handleLength + 2 * metrics.padding
            + icons * metrics.minimumIcon + (icons - 1) * metrics.spacing
        return (length, min(minimum, length), layout.isVertical ? size.width : size.height)
    }

    func update(screenSize: CGSize, allottedLength: CGFloat?) {
        self.screenSize = screenSize
        self.allottedLength = allottedLength
        relayout()
    }

    func setVisible(_ visible: Bool) {
        guard visible != isVisible else { return }
        isVisible = visible
        guard visible else {
            hovered = nil
            release()
            return
        }
        refresh()
    }

    /// Meldet den Bedarf an Widgets und Kacheln ab.
    func release() {
        widgets.pause(consumer: .bar(barID))
        systemTiles.remove(barID)
    }

    /// Alles, was nur bei sichtbarer Leiste aktuell sein muss.
    func refresh() {
        guard isVisible else { return }
        refreshTiles()
        // Auch ausgeblendete Widgets melden Bedarf, sonst kämen sie nie wieder.
        widgets.tick(
            allItems.compactMap { if case let .widget(widget) = $0.kind { widget } else { nil } },
            consumer: .bar(barID)
        )
    }

    func refreshTiles() {
        guard isVisible else { return }
        systemTiles.refresh(
            for: barID,
            downloads: entries.contains { $0.system == .downloads },
            trash: entries.contains { $0.system == .trash }
        )
    }

    /// Die Einträge oder ihre Breiten haben sich geändert.
    func reload() {
        relayout()
    }

    func update(runningApps: [RunningApp]) {
        self.runningApps = runningApps
        relayout()
    }

    private func relayout() {
        var items = items
        // Während des Ziehens die künftige Reihenfolge zeigen.
        if let drag, let from = items.firstIndex(where: { $0.id == drag.id }) {
            let item = items.remove(at: from)
            items.insert(item, at: min(drag.index, items.count))
        }
        let display = settings.runningApps
        entries = DockEntry.entries(items: items, running: runningApps, display: display)
        // Die Karte zeigt jedes Widget ausführlich.
        if isSlim { entries = entries.map(\.detailed) }
        handleLength = settings.mode == .floating ? Self.handle : 0
        layout = makeLayout(screenSize: screenSize, allotted: allottedLength)
        scrollOffset = layout.clampedScrollOffset(scrollOffset)
        updateExpansion()
    }

    private func makeLayout(screenSize: CGSize, allotted: CGFloat?) -> DockLayout {
        let settings = settings
        let isVertical = !settings.position.isHorizontal
        let configured = (isVertical ? screenSize.height : screenSize.width) * settings.maxLength
        func layout(maxLength: CGFloat) -> DockLayout {
            if settings.isSlim {
                let thickness = CGFloat(settings.slimThickness)
                let metrics = SlimBar.metrics(thickness: thickness)
                return DockLayout(
                    widthFactors: entries.map { $0.isSeparator ? nil : 1 },
                    iconSize: thickness - 2 * metrics.inset, maxLength: maxLength,
                    autoFit: settings.autoFit, isVertical: isVertical, metrics: metrics
                )
            }
            return DockLayout(
                widthFactors: entries.map { $0.widthFactor(hasTrack: widgets.music.current != nil, isVertical: isVertical) },
                iconSize: settings.iconSize,
                maxLength: max(maxLength - handleLength, 0),
                autoFit: settings.autoFit,
                showLabels: settings.showLabels,
                isVertical: isVertical
            )
        }
        let wanted = layout(maxLength: configured)
        // Nur kürzen, wenn weniger zugeteilt ist, als die Leiste sein will.
        let size = size(of: wanted)
        guard let allotted, allotted < (isVertical ? size.height : size.width) else { return wanted }
        return layout(maxLength: allotted)
    }

    func scroll(by delta: CGFloat) {
        scrollOffset = layout.clampedScrollOffset(scrollOffset + delta)
        if let drag { moveDrag(to: drag.position) } else { updateExpansion() }
    }

    /// Rechnet eine Stelle entlang des Fensters in den scrollbaren Inhalt um.
    private func contentPosition(_ position: CGFloat) -> CGFloat { position - handleLength + scrollOffset }

    /// Eintrag an der Stelle `position` entlang des Docks; `across` ist in der flachen Leiste der
    /// Abstand vom Rand.
    func entry(at position: CGFloat, across: CGFloat? = nil) -> DockEntry? {
        // Die Karte steht über dem Streifen; darunter bleiben die Nachbarn erreichbar.
        if let expanded, let across, across > thickness, expansion?.card?.contains(position) == true {
            return expanded
        }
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
        storedIndex(visibleInsertionIndex(at: position))
    }

    /// Dieselbe Stelle unter den sichtbaren Einträgen, für die Markierung.
    func visibleInsertionIndex(at position: CGFloat) -> Int {
        min(layout.insertionIndex(at: contentPosition(position)), items.count)
    }

    // MARK: - Verschieben

    /// Nur gespeicherte Einträge lassen sich verschieben, Apps nicht: Ein versehentliches Ziehen
    /// soll weder umsortieren noch zu einem Ordner zusammenlegen.
    func beginDrag(_ id: DockEntry.ID, at position: CGFloat) -> Bool {
        guard case let .item(itemID) = id, let index = entries.firstIndex(where: { $0.id == id }),
              items.first(where: { $0.id == itemID })?.isApp != true
        else { return false }
        let grabOffset = contentPosition(position) - layout.along(layout.frames[index]).minX
        drag = Drag(id: itemID, grabOffset: grabOffset, position: position, index: index, origin: index)
        return true
    }

    func moveDrag(to position: CGFloat) {
        guard var drag, let current = entries.firstIndex(where: { $0.id == .item(drag.id) })
        else { return }
        drag.position = position
        // Mit der Mitte des gezogenen Eintrags an den übrigen gespeicherten messen.
        let center = contentPosition(position) - drag.grabOffset
            + layout.along(layout.frames[current]).width / 2
        let items = items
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
        if isDragOutside {
            drag.index = drag.origin
            drag.mergeTarget = nil
        }
        self.drag = drag
        relayout()
    }

    func setDragOutside(_ outside: Bool) {
        guard outside != isDragOutside else { return }
        isDragOutside = outside
        if let drag { moveDrag(to: drag.position) }
    }

    func endDrag(commit: Bool) {
        guard let drag else { return }
        self.drag = nil
        isDragOutside = false
        if commit {
            if let target = drag.mergeTarget, let item = items.first(where: { $0.id == drag.id }) {
                updateBar { $0.merge([item], into: target, folderName: AppActions.newFolderName) }
            } else {
                let index = storedIndex(drag.index, without: drag.id)
                updateBar { $0.moveItem(drag.id, to: index) }
            }
        }
        relayout()
    }
}

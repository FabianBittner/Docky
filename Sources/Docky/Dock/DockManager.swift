import AppKit
import DockyCore
import SwiftUI

/// Hält je Leiste einen `DockController` und alles, was es nur einmal gibt: Beobachter,
/// Tastenkürzel, laufende Apps, die Fenster über den Leisten und die Anordnung.
@MainActor
final class DockManager {
    let model: AppModel
    let appleDock: AppleDockController?
    let showSettings: () -> Void
    let widgetWindows: WidgetWindows?
    private let showLauncher: () -> Void
    let systemTiles = SystemTiles()

    /// In der Reihenfolge des Dokuments.
    private var controllers: [DockController] = []
    private let runningAppsMonitor = RunningAppsMonitor()
    private let folders: FolderPanelController
    private let clipboard: ClipboardPanelController
    private let hover = HoverPanelController()
    /// Die Leiste, deren Einzelheiten gerade erscheinen.
    private var hoverBar: DockBar.ID?
    private var isDraggingInFolder = false
    /// Je verschiedenem Kürzel eine Anmeldung.
    private var hotKeys: [(key: HotKey, center: HotKeyCenter)] = []
    private static let clipboardHotKeyID: UInt32 = 2
    /// Gehört dem Launcher.
    private static let launcherHotKeyID: UInt32 = 3
    private let clipboardHotKey = HotKeyCenter(id: DockManager.clipboardHotKeyID)
    private static let allBarsHotKeyID: UInt32 = 4
    private let allBarsHotKey = HotKeyCenter(id: DockManager.allBarsHotKeyID)

    private var targets: [DockBar.ID: ScreenResolver.Target] = [:]
    /// Je Bildschirm, verworfen bei jeder Änderung.
    private var arrangements: [Int: (screen: BarArrangement.Screen, result: [UUID: BarArrangement.Placement])] = [:]
    private var fullScreenCache: [String: (frame: CGRect, time: TimeInterval, value: Bool)] = [:]
    /// Menüs, deren Leiste feststeht.
    private var menus: [ObjectIdentifier: (menu: NSMenu, bar: DockBar.ID)] = [:]
    /// Läuft, solange eine Leiste zu sehen ist.
    private var refreshTimer: Timer?
    private var eventMonitors: [Any] = []
    /// Hält fremde Fenster aus den Streifen von Leisten mit „Platz reservieren“.
    private var reserver: SpaceReserver?

    var runningApps: [RunningApp] { runningAppsMonitor.apps }

    init(
        model: AppModel,
        appleDock: AppleDockController? = nil,
        showSettings: @escaping () -> Void = {},
        widgets: WidgetWindows? = nil,
        showLauncher: @escaping () -> Void = {}
    ) {
        self.model = model
        self.appleDock = appleDock
        self.showSettings = showSettings
        widgetWindows = widgets
        self.showLauncher = showLauncher
        folders = FolderPanelController(model: model)
        clipboard = ClipboardPanelController(model: model)
        clipboard.showSettings = showSettings

        folders.onOpenChange = { [weak self] open in
            // Beim Schließen kann das Raster mitten im Ziehen verschwinden.
            if !open { self?.isDraggingInFolder = false }
            self?.syncPopupHolds()
        }
        folders.onDragging = { [weak self] dragging in
            self?.isDraggingInFolder = dragging
            self?.syncPopupHolds()
        }
        folders.onMenu = { [weak self] menu in
            guard let self, let bar = folders.barID else { return }
            register(menu, of: bar)
        }
        clipboard.onOpenChange = { [weak self] _ in self?.syncPopupHolds() }

        runningAppsMonitor.onChange = { [weak self] apps in
            guard let self else { return }
            for controller in controllers { controller.state.update(runningApps: apps) }
            relayout()
        }
        runningAppsMonitor.start()
        model.widgets.music.onChange = { [weak self] in self?.widgetsChanged() }
        // Erst im nächsten Durchlauf: Gemessen wird auch mitten in einem Neuaufbau der Leisten.
        model.widgets.battery.onChange = { [weak self] in
            DispatchQueue.main.async { self?.widgetsChanged() }
        }

        clipboardHotKey.onPress = { [weak self] in self?.showClipboard() }
        allBarsHotKey.onPress = { [weak self] in self?.toggleAll() }
        model.observe { [weak self] in
            // `didSet` soll fertig sein, bevor die Fenster neu rechnen.
            DispatchQueue.main.async { self?.apply() }
        }
        observeMouse()
        observeSystem()
        apply()
        let reserver = SpaceReserver { [weak self] in self?.reservedZones() ?? [] }
        reserver.start()
        self.reserver = reserver
    }

    private func controller(_ bar: DockBar.ID?) -> DockController? {
        controllers.first { $0.barID == bar }
    }

    /// Vergisst gemerkte Positionen der Hauptleiste und zeigt sie auf dem Bildschirm unter dem Zeiger.
    func resetPositionAndShow() {
        let target = screenUnderPointer()
        var settings = model.document.primaryBar.settings
        settings.enabled = true
        settings.floatingPositions = [:]
        settings.floatingScreen = target?.identifier
        settings.screen = nil
        model.document.primaryBar.settings = settings
        apply()
        fullScreenCache = [:]
        controller(model.document.primaryBar.id)?.reveal(on: target)
    }

    // MARK: - Einstellungen

    private func apply() {
        let settings = model.document.settings
        // Fenster über den Leisten folgen dem globalen Farbschema.
        let appearance = DockStyle.appearance(for: settings.theme)
        folders.appearance = appearance
        hover.appearance = appearance
        hideHover()
        resolveTargets()
        syncControllers()
        registerHotKeys()
        appleDock?.update()
        alignWithAppleDock()
        model.widgets.clipboard.apply(settings.clipboard)
        // Erst alle Einträge, dann anordnen.
        for controller in controllers { controller.state.reload() }
        for controller in controllers { controller.apply() }
        screensResolved()
        for controller in controllers { controller.update() }
        publishLayout()
        if let origin = controller(folders.barID) { folders.side = origin.position }
        if let origin = controller(clipboard.barID) { clipboard.side = origin.position }
        folders.reload()
        if let pending = pendingReveal {
            pendingReveal = nil
            controller(pending.bar)?.reveal(on: pending.screen)
            publishLayout()
        }
    }

    /// Je Leiste des Dokuments ein Controller.
    private func syncControllers() {
        let ids = model.document.bars.map(\.id)
        let removed = controllers.filter { !ids.contains($0.barID) }
        controllers.removeAll { !ids.contains($0.barID) }
        arrangements = [:]
        for controller in removed {
            closePopups(of: controller.barID)
            menus = menus.filter { $0.value.bar != controller.barID }
            controller.remove()
        }
        controllers = ids.map { id in
            if let existing = controller(id) { return existing }
            let controller = DockController(barID: id, manager: self)
            controller.state.update(runningApps: runningApps)
            return controller
        }
        if !removed.isEmpty { visibilityChanged() }
    }

    private func registerHotKeys(isRetry: Bool = false) {
        let settings = model.document.settings
        let allBarsKey = settings.allBarsHotKeyEnabled && !model.isRecordingHotKey ? settings.allBarsHotKey : nil
        let bars = model.isRecordingHotKey ? [] : model.document.bars.filter {
            $0.settings.enabled && $0.settings.hotKeyEnabled && $0.settings.hotKey != allBarsKey
        }
        let wanted = bars.map(\.settings.hotKey)
        // Erst abmelden, was niemand mehr braucht.
        hotKeys.removeAll { !wanted.contains($0.key) }
        for key in wanted where !hotKeys.contains(where: { $0.key == key }) {
            let used = hotKeys.map(\.center.id) + [Self.clipboardHotKeyID, Self.launcherHotKeyID, Self.allBarsHotKeyID]
            var id: UInt32 = 1
            while used.contains(id) { id += 1 }
            let center = HotKeyCenter(id: id)
            center.onPress = { [weak self] in self?.toggle(key) }
            hotKeys.append((key, center))
        }
        var failed: [HotKey] = []
        for (key, center) in hotKeys where !center.register(key) { failed.append(key) }
        let allBarsUnavailable = !allBarsHotKey.register(allBarsKey)
        // Das Kürzel gilt, sobald der Verlauf läuft oder in einer Leiste liegt.
        let usesClipboard = model.document.activeHotKeys().contains { $0.0 == .clipboard }
        let clipboardKey = usesClipboard && !model.isRecordingHotKey ? settings.clipboard.hotKey : nil
        let clipboardUnavailable = !clipboardHotKey.register(clipboardKey)
        guard !model.isRecordingHotKey else { return }
        if model.clipboardHotKeyUnavailable != clipboardUnavailable {
            model.clipboardHotKeyUnavailable = clipboardUnavailable
        }
        // Vielleicht hielt es noch ein anderes Kürzel von Docky, das sich gerade ändert (auch das
        // des Launchers): einmal wiederholen, wenn alle durch sind.
        if !isRetry, !failed.isEmpty || allBarsUnavailable || clipboardUnavailable {
            DispatchQueue.main.async { [weak self] in self?.registerHotKeys(isRetry: true) }
        }
        let unavailable = Set(bars.filter { failed.contains($0.settings.hotKey) }.map(\.id))
        if model.unavailableBarHotKeys != unavailable { model.unavailableBarHotKeys = unavailable }
        if model.allBarsHotKeyUnavailable != allBarsUnavailable {
            model.allBarsHotKeyUnavailable = allBarsUnavailable
        }
    }

    /// Schaltet alle Leisten mit diesem Kürzel gemeinsam.
    private func toggle(_ key: HotKey) {
        toggle(controllers.filter {
            $0.state.settings.enabled && $0.state.settings.hotKeyEnabled
                && $0.state.settings.hotKey == key
        })
    }

    /// Schaltet alle eingeschalteten Leisten gemeinsam.
    func toggleAll() {
        toggle(controllers.filter { $0.state.settings.enabled })
    }

    private func toggle(_ group: [DockController]) {
        // Verdeckte holt das Kürzel nach vorn, statt auszublenden.
        let covered = group.filter(\.isCovered)
        guard covered.isEmpty else {
            for controller in covered { controller.bringToFront() }
            return
        }
        let hides = group.contains(where: \.isVisible)
        for controller in group where controller.isVisible == hides { controller.toggle() }
    }

    /// Schreibt die Lage der Leisten für die Übersicht, nur bei einer Änderung.
    private func publishLayout() {
        let screens = NSScreen.screens
        let infos = screens.map {
            BarOverview.ScreenInfo(id: $0.identifier, name: $0.localizedName, frame: $0.frame)
        }
        var bars: [BarOverview.BarInfo] = []
        for bar in model.document.bars where bar.settings.enabled {
            let target = target(for: bar.id)
            // Automatische Leisten zeigt die Übersicht auf dem Hauptbildschirm.
            for (index, screen) in screens.enumerated() where target.includes(index) && (target != .automatic || index == 0) {
                guard let frame = placement(of: bar.id, on: screen)?.frame else { continue }
                bars.append(.init(id: bar.id, screen: index, frame: frame, isAutomatic: bar.settings.screen == nil))
            }
        }
        let layout = BarOverview.Input(screens: infos, bars: bars)
        if model.barLayout != layout { model.barLayout = layout }
    }

    // MARK: - Neue Leiste

    /// Zeigt die neue Leiste nach dem nächsten `apply`.
    private var pendingReveal: (bar: DockBar.ID, screen: NSScreen)?

    /// „Neue Leiste hier“: eine leere Leiste hinter `source`, fest auf diesem Bildschirm.
    func newBar(like source: DockController, on screen: NSScreen, at point: NSPoint) {
        let template = source.state.settings
        var anchor: DockAnchor?
        if template.mode == .floating {
            let bounds = floatingBounds(of: screen, position: template.position)
            anchor = FloatingPlacement.anchor(for: CGRect(origin: point, size: .zero), visible: bounds)
        }
        let settings = DockBarSettings.newBar(like: template, screen: screen.identifier, anchor: anchor)
        let id = model.document.addBar(after: source.barID, settings: settings)
        model.dockTabState.selected = id
        pendingReveal = (id, screen)
    }

    // MARK: - Ziehen zwischen Leisten

    private struct DragTarget {
        let bar: DockBar.ID
        let source: DockBar.ID
        let item: DockItem.ID
        let index: Int
    }

    private var dragTarget: DragTarget?
    private static let dragHold = ObjectIdentifier(DockState.self)

    /// Der Zeiger ist beim Ziehen aus `source` an dieser Stelle auf dem Bildschirm; `nil` heißt zurück.
    func dragOver(from source: DockController, at pointer: NSPoint?) {
        guard let pointer, let itemID = source.state.drag?.id,
              let item = model.document.item(itemID, in: source.barID)
        else {
            clearDragTarget()
            return
        }
        let target = controllers.first {
            $0.barID != source.barID && $0.isShown && $0.visibleFrame.contains(pointer)
        }
        guard let target, model.document.canReceive(item, in: target.barID) else {
            clearDragTarget()
            return
        }
        if let current = dragTarget, current.bar != target.barID { clearDragTarget() }
        target.setHold(Self.dragHold, true)
        let index = target.state.insertionIndex(at: target.alongPosition(ofScreenPoint: pointer))
        let marker = target.state.visibleInsertionIndex(at: target.alongPosition(ofScreenPoint: pointer))
        if target.state.incoming != marker { target.state.incoming = marker }
        dragTarget = DragTarget(bar: target.barID, source: source.barID, item: itemID, index: index)
    }

    /// Der Zeiger wurde über einer Zielleiste losgelassen.
    func dropDragged(_ item: DockItem.ID, from source: DockController, copy: Bool) {
        guard let target = dragTarget, target.source == source.barID, target.item == item else {
            clearDragTarget()
            return
        }
        clearDragTarget()
        model.document.transferItem(item, from: source.barID, to: target.bar, at: target.index, copy: copy)
    }

    private func clearDragTarget() {
        dragTarget = nil
        for controller in controllers {
            if controller.state.incoming != nil { controller.state.incoming = nil }
            controller.setHold(Self.dragHold, false)
        }
    }

    // MARK: - Bildschirme und Anordnung

    private func resolveTargets() {
        targets = ScreenResolver.targets(
            for: model.document.bars,
            screens: NSScreen.screens.map(\.identifier),
            appleDockSuppressed: model.document.settings.appleDock == .suppressed
        )
    }

    func target(for bar: DockBar.ID) -> ScreenResolver.Target {
        targets[bar] ?? .hidden
    }

    /// Nach Änderungen, die Bildschirmwahl oder Anordnung betreffen.
    func screensResolved() {
        resolveTargets()
        arrangements = [:]
    }

    /// Länge gilt waagerecht über die ganze Breite, seitlich bleibt die Menüleiste frei.
    func layoutSize(of screen: NSScreen) -> CGSize {
        CGSize(width: screen.frame.width, height: screen.visibleFrame.height)
    }

    private func description(of screen: NSScreen) -> BarArrangement.Screen {
        BarArrangement.Screen(
            frame: screen.frame, visible: screen.visibleFrame,
            top: DockGeometry.usableTop(
                screen: screen.frame, visible: screen.visibleFrame,
                notchInset: screen.safeAreaInsets.top, menuBarHeight: NSStatusBar.system.thickness
            )
        )
    }

    /// Worin sich eine schwebende Leiste bewegt.
    func floatingBounds(of screen: NSScreen, position: DockPosition) -> CGRect {
        position == .top ? description(of: screen).belowTop : screen.visibleFrame
    }

    /// Der Platz einer Leiste auf einem Bildschirm; `nil`, wenn sie dort nicht erscheint.
    func placement(of bar: DockBar.ID, on screen: NSScreen) -> BarArrangement.Placement? {
        arrangement(on: screen)[bar]
    }

    /// Die Leisten am selben Rand erscheinen gemeinsam: deren Plätze und Fensterrahmen.
    func edgeGroup(of bar: DockBar.ID, on screen: NSScreen) -> [(placement: BarArrangement.Placement, frame: CGRect)] {
        let result = arrangement(on: screen)
        return BarArrangement.edgeGroup(of: bar, in: result).compactMap { id in
            guard let placement = result[id], let member = controller(id) else { return nil }
            return (placement, placement.fit(member.state.size))
        }
    }

    /// Das Apple-Dock, an dem sich Leisten im Modus „Am Apple-Dock“ ausrichten; `nil`, wenn es
    /// unterdrückt ist oder nichts darüber bekannt ist.
    var appleDockToAlign: AppleDockInfo? {
        guard model.document.settings.appleDock != .suppressed else { return nil }
        return appleDock?.info
    }

    /// Der Bildschirm des dauerhaft eingeblendeten Apple-Docks: macOS zieht es dort vom sichtbaren
    /// Bereich ab.
    func appleDockScreen() -> NSScreen? {
        guard let info = appleDockToAlign, !info.isAutoHidden else { return nil }
        return NSScreen.screens.first {
            info.reserved(at: info.edge, screen: $0.frame, visible: $0.visibleFrame, isSuppressed: false) > 0
        }
    }

    /// Leisten im Modus „Am Apple-Dock“ stehen an dessen Seite.
    private func alignWithAppleDock() {
        guard let edge = appleDockToAlign?.edge else { return }
        for bar in model.document.bars where bar.settings.mode == .appleDock && bar.settings.position != edge {
            model.document.updateBar(id: bar.id) { $0.settings.position = edge }
        }
    }

    private func arrangement(on screen: NSScreen) -> [UUID: BarArrangement.Placement] {
        guard let index = NSScreen.screens.firstIndex(of: screen) else { return [:] }
        let description = description(of: screen)
        if let cached = arrangements[index], cached.screen == description { return cached.result }
        // Auch ausgeblendete Leisten behalten ihren Platz.
        let items: [BarArrangement.Item] = controllers.compactMap { controller in
            guard target(for: controller.barID).includes(index), let own = controller.state.bar
            else { return nil }
            let settings = own.settings
            let demand = controller.state.demand(on: layoutSize(of: screen))
            // Am Rand dem Apple-Dock ausweichen.
            let reserved = settings.mode.staysAtEdge ? appleDock?.info.reserved(
                at: settings.position, screen: screen.frame, visible: screen.visibleFrame,
                isSuppressed: model.document.settings.appleDock == .suppressed
            ) ?? 0 : 0
            return BarArrangement.Item(
                id: own.id, mode: settings.mode, position: settings.position,
                // Mittig wie das Apple-Dock.
                alignment: settings.mode == .appleDock ? .center : settings.alignment, length: demand.length, minLength: demand.minLength,
                thickness: demand.thickness, margin: settings.edgeMargin, reserved: reserved,
                anchor: settings.floatingPositions[screen.identifier]
            )
        }
        let result = BarArrangement.arrange(items, on: description)
        arrangements[index] = (description, result)
        return result
    }

    /// Die Bildschirme mit Leisten, die Platz reservieren, samt dem Bereich, der für Fenster bleibt.
    private func reservedZones() -> [SpaceReserver.Zone] {
        let bars = model.document.bars.filter { $0.settings.enabled && $0.settings.reservesSpace && $0.settings.mode.staysAtEdge }
        guard !bars.isEmpty else { return [] }
        var zones: [SpaceReserver.Zone] = []
        for (index, screen) in NSScreen.screens.enumerated() {
            let strips: [SpaceReservation.Strip] = bars.compactMap { bar in
                guard target(for: bar.id).includes(index), let placement = placement(of: bar.id, on: screen)
                else { return nil }
                return SpaceReservation.Strip(position: placement.position, frame: placement.frame)
            }
            guard !strips.isEmpty else { continue }
            zones.append(.init(
                visible: screen.visibleFrame,
                allowed: SpaceReservation.allowed(in: screen.visibleFrame, strips: strips)
            ))
        }
        return zones
    }

    /// Größen haben sich geändert: neu anordnen.
    func relayout() {
        arrangements = [:]
        for controller in controllers where controller.isShown { controller.layoutPanel() }
        publishLayout()
    }

    func widgetsChanged() {
        for controller in controllers { controller.state.reload() }
        relayout()
    }

    func screenUnderPointer() -> NSScreen? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
    }

    /// - Parameter lifetime: So alt darf die gemerkte Antwort sein. Schwebend wird bei jeder
    ///   Mausbewegung gefragt; Space-Wechsel leeren den Speicher.
    func isFullScreen(_ screen: NSScreen, lifetime: TimeInterval) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        let key = screen.identifier
        if let cache = fullScreenCache[key], cache.frame == screen.frame, now - cache.time < lifetime {
            return cache.value
        }
        let value = FullScreenMonitor.isFullScreen(
            screen, appleDockHidden: appleDock?.info.isAutoHidden == true
        )
        fullScreenCache[key] = (screen.frame, now, value)
        return value
    }

    // MARK: - Fenster über den Leisten

    /// Per Kürzel oder Menüleiste: unabhängig von den Leisten auf dem Bildschirm unter dem Zeiger.
    func showClipboard() {
        guard let screen = screenUnderPointer() ?? NSScreen.screens.first else { return }
        folders.close()
        clipboard.toggle(bar: nil, anchor: nil, screen: screen)
    }

    func closePopups() {
        folders.close()
        clipboard.close()
    }

    private func closePopups(of bar: DockBar.ID) {
        closeFolder(of: bar)
        if clipboard.barID == bar { clipboard.close() }
        hideHover(of: bar)
    }

    func closeFolder(of bar: DockBar.ID) {
        if folders.barID == bar { folders.close() }
    }

    func barDidHide(_ bar: DockBar.ID) {
        closeFolder(of: bar)
        hideHover(of: bar)
    }

    func showFolder(_ id: DockItem.ID, of source: DockController, toggle: Bool) {
        let kind = model.document.item(id, in: source.barID)?.kind
        if kind == .system(.launcher) {
            // Beim Verweilen mit Dateien nicht aufspringen.
            if toggle {
                closePopups()
                showLauncher()
            }
            return
        }
        guard let screen = source.screen, let anchor = source.anchor(of: .item(id)) else { return }
        if kind == .system(.clipboard) {
            // Beim Verweilen mit Dateien nicht aufspringen.
            guard toggle else { return }
            folders.close()
            clipboard.side = source.position
            clipboard.toggle(bar: source.barID, anchor: anchor, screen: screen)
            return
        }
        clipboard.close()
        folders.side = source.position
        folders.dockWindow = source.panel
        if toggle {
            folders.toggle(id, in: source.barID, anchor: anchor, screen: screen)
        } else if !folders.isShowing(id, in: source.barID) {
            folders.open(id, in: source.barID, anchor: anchor, screen: screen)
        }
    }

    /// Offene Fenster und Züge darin halten die Leiste offen, aus der sie stammen.
    private func syncPopupHolds() {
        for controller in controllers {
            controller.setHold(ObjectIdentifier(folders), folders.barID == controller.barID)
            controller.setHold(
                ObjectIdentifier(FolderGridView.self),
                isDraggingInFolder && folders.barID == controller.barID
            )
            controller.setHold(ObjectIdentifier(clipboard), clipboard.barID == controller.barID)
        }
    }

    private struct HoverID: Hashable {
        let bar: DockBar.ID
        let entry: DockEntry.ID
    }

    /// Einzelheiten über dem Eintrag unter dem Zeiger; `nil` blendet sie aus.
    func showDetails(for entry: DockEntry?, of source: DockController) {
        if let entry, entry.id == .runningFolder, showRunningApps(of: source, entry: entry) { return }
        if let entry, entry.widget == nil, showWindowPreview(for: entry, of: source) { return }
        guard source.isShown, !source.isHeld, let screen = source.screen, let entry,
              let widget = entry.widget, hasDetails(widget), let anchor = source.anchor(of: entry.id)
        else {
            hideHover(of: source.barID)
            return
        }
        let model = model
        let widgets = model.widgets
        hoverBar = source.barID
        hover.schedule(
            HoverID(bar: source.barID, entry: entry.id), anchor: anchor,
            visible: screen.visibleFrame, theme: model.document.settings.theme, side: source.position
        ) {
            switch widget {
            case let .weather(options):
                AnyView(WeatherDetails(options: options, service: widgets.weather))
            case let .system(options):
                AnyView(ProcessDetails(metric: options.metric, top: TopProcesses()))
            case let .transit(options):
                AnyView(TransitDetails(
                    options: options, service: widgets.transit, design: self.model.document.settings.widgetDesign
                ))
            case let .battery(options):
                AnyView(BatteryDetails(options: options, model: model, design: self.model.document.settings.widgetDesign))
            case let .ticker(options):
                AnyView(TickerDetails(
                    options: options, service: widgets.ticker, design: self.model.document.settings.widgetDesign
                ))
            case let .clock(options):
                AnyView(ClockDetails(options: options))
            case let .calendar(options):
                AnyView(CalendarDetails(options: options, service: widgets.calendar))
            case .pomodoro:
                AnyView(PomodoroDetails(service: widgets.pomodoro))
            case let .sky(options):
                AnyView(SkyDetails(options: options))
            case let .note(options):
                AnyView(NoteDetails(text: options.text))
            case .music, .gif, .toolbar, .dispatch, .dayCount, .shortcut:
                nil
            }
        }
    }

    /// Die laufenden Apps als Raster über dem Eintrag „Laufende Apps“. Die flache Leiste zeigt sie auf der Karte.
    private func showRunningApps(of source: DockController, entry: DockEntry) -> Bool {
        guard !source.state.isSlim else { return false }
        let apps = runningApps
        guard source.isShown, !source.isHeld, let screen = source.screen, !apps.isEmpty,
              let anchor = source.anchor(of: entry.id)
        else {
            hideHover(of: source.barID)
            return true
        }
        hoverBar = source.barID
        hover.schedule(
            HoverID(bar: source.barID, entry: entry.id), anchor: anchor,
            visible: screen.visibleFrame, theme: model.document.settings.theme, side: source.position
        ) {
            AnyView(RunningAppsGrid(apps: apps).padding(12))
        }
        return true
    }

    /// Vorschaubilder der Fenster über einer laufenden App. `false`, wenn der Eintrag keine ist.
    private func showWindowPreview(for entry: DockEntry, of source: DockController) -> Bool {
        let app: (bundleID: String, path: String, name: String)
        switch entry.content {
        case let .item(item):
            guard case let .app(bundleID, path) = item.kind, entry.isRunning else { return false }
            app = (bundleID, path, FileManager.default.displayName(atPath: path).replacing(".app", with: ""))
        case let .running(running):
            app = (running.bundleID, running.path, FileManager.default.displayName(atPath: running.path).replacing(".app", with: ""))
        default:
            return false
        }
        guard source.isShown, !source.isHeld, let screen = source.screen, let anchor = source.anchor(of: entry.id) else {
            hideHover(of: source.barID)
            return true
        }
        let pids = WindowPreviewModel.pids(bundleID: app.bundleID, path: app.path)
        guard !pids.isEmpty else {
            hideHover(of: source.barID)
            return true
        }
        hoverBar = source.barID
        hover.schedule(
            HoverID(bar: source.barID, entry: entry.id), anchor: anchor,
            visible: screen.visibleFrame, theme: model.document.settings.theme, side: source.position
        ) {
            AnyView(WindowPreviewDetails(name: app.name, model: WindowPreviewModel(pids: pids)))
        }
        return true
    }

    private func hideHover() {
        hoverBar = nil
        hover.hide()
    }

    func hideHover(of bar: DockBar.ID) {
        if hoverBar == bar { hideHover() }
    }

    private func hasDetails(_ widget: DockWidget) -> Bool {
        switch widget {
        case let .weather(options): options.place.flatMap { model.widgets.weather.report(for: $0) } != nil
        case let .system(options): options.metric == .cpu || options.metric == .ram
        case let .transit(options): options.stop.flatMap { model.widgets.transit.board(for: $0) } != nil
        case let .battery(options): !options.visible(model.widgets.battery.devices ?? []).isEmpty
        case let .ticker(options): !options.assets.isEmpty || options.showsPortfolio
        case .clock, .pomodoro: true
        case .calendar: model.widgets.calendar.access == .granted
        case .sky: !widget.needsSetup
        case let .note(options): !options.isEmpty
        case .music, .gif, .toolbar, .dispatch, .dayCount, .shortcut: false
        }
    }

    // MARK: - Menüs

    /// Das Menü gehört zu dieser Leiste, auch wenn der Zeiger beim Öffnen anderswo ist.
    func register(_ menu: NSMenu, of bar: DockBar.ID) {
        menus[ObjectIdentifier(menu)] = (menu, bar)
    }

    private func beganTracking(_ object: AnyObject) {
        hideHover()
        // Untermenüs gehören zur Leiste ihres Hauptmenüs.
        var menu = object as? NSMenu
        var owner: DockBar.ID?
        while let current = menu, owner == nil {
            owner = menus[ObjectIdentifier(current)]?.bar
            menu = current.supermenu
        }
        controller(owner ?? barUnderPointer())?.setHold(ObjectIdentifier(object), true)
    }

    private func endedTracking(_ object: AnyObject) {
        let id = ObjectIdentifier(object)
        menus[id] = nil
        for controller in controllers { controller.setHold(id, false) }
    }

    private func barUnderPointer() -> DockBar.ID? {
        let pointer = NSEvent.mouseLocation
        if let bar = folders.barID, folders.frame.contains(pointer) { return bar }
        if let bar = clipboard.barID, clipboard.frame.contains(pointer) { return bar }
        let tolerance = DockGeometry.keepTolerance
        return controllers.first {
            $0.isShown && $0.visibleFrame.insetBy(dx: -tolerance, dy: -tolerance).contains(pointer)
        }?.barID
    }

    // MARK: - Beobachten

    private func evaluate() {
        for controller in controllers { controller.evaluate() }
    }

    func visibilityChanged() {
        let isNeeded = controllers.contains(where: \.isShown)
        guard isNeeded != (refreshTimer != nil) else { return }
        guard isNeeded else {
            refreshTimer?.invalidate()
            refreshTimer = nil
            return
        }
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.controllers.forEach { $0.state.refresh() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    private func observeMouse() {
        let mask: NSEvent.EventTypeMask = [
            .mouseMoved, .leftMouseDragged, .rightMouseDragged, .leftMouseUp,
        ]
        // Für Mausereignisse braucht der globale Monitor keine Berechtigung.
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.evaluate() }
        }) {
            eventMonitors.append(monitor)
        }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.evaluate() }
            return event
        }) {
            eventMonitors.append(monitor)
        }
    }

    private func observeSystem() {
        for name in [NSMenu.didBeginTrackingNotification, NSPopover.willShowNotification] {
            observe(name) { manager, object in
                if let object { manager.beganTracking(object) }
            }
        }
        for name in [NSMenu.didEndTrackingNotification, NSPopover.didCloseNotification] {
            observe(name) { manager, object in
                if let object { manager.endedTracking(object) }
            }
        }
        observe(NSApplication.didChangeScreenParametersNotification) { manager, _ in
            manager.screensChanged()
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didActivateApplicationNotification,
        ] {
            observe(name, center: workspace) { manager, _ in manager.spaceChanged() }
        }
    }

    private func observe(
        _ name: Notification.Name,
        center: NotificationCenter = .default,
        handler: @escaping @MainActor (DockManager, AnyObject?) -> Void
    ) {
        // Der Manager lebt so lange wie die App, deshalb wird nie abgemeldet.
        _ = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
            // `queue: .main`, das Objekt verlässt den Haupt-Thread nicht.
            nonisolated(unsafe) let object = note.object as AnyObject?
            MainActor.assumeIsolated {
                if let self { handler(self, object) }
            }
        }
    }

    private func screensChanged() {
        appleDock?.refreshInfo()
        alignWithAppleDock()
        fullScreenCache = [:]
        for controller in controllers { controller.abortDrag() }
        folders.close()
        hideHover()
        screensResolved()
        for controller in controllers { controller.update() }
        publishLayout()
    }

    private func spaceChanged() {
        runningAppsMonitor.refresh()
        appleDock?.refreshInfo()
        alignWithAppleDock()
        relayout()
        fullScreenCache = [:]
        evaluate()
        // Die Übergangsanimation in den Vollbildmodus dauert etwas.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.fullScreenCache = [:]
            self?.evaluate()
        }
    }
}

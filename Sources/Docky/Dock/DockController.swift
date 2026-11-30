import AppKit
import DockyCore
import SwiftUI

/// Verbindet Zeiger, Tastenkürzel und Systemereignisse mit dem Dock-Fenster.
@MainActor
final class DockController {
    private let model: AppModel
    private let appleDock: AppleDockController?
    private let panel = DockPanel()
    private let state: DockState
    private let content: DockContainerView
    private let hotKeys = HotKeyCenter()
    private let clipboardHotKey = HotKeyCenter(id: 2)
    private let clipboard: ClipboardPanelController
    private let runningApps = RunningAppsMonitor()
    private let folders: FolderPanelController
    private let hover = HoverPanelController()

    private var visibility = DockVisibility()
    private var screen: NSScreen?
    private var isShown = false
    /// Während am Griff gezogen wird, bleibt die Fensterposition unangetastet.
    private var isMoving = false
    private var mode: DockMode
    private var position: DockPosition
    private let showLauncher: () -> Void
    /// Offene Menüs und Popovers.
    private var holds: Set<ObjectIdentifier> = []
    private var timer: Timer?
    private var eventMonitors: [Any] = []
    private var fullScreenCache: (screen: CGRect, time: TimeInterval, value: Bool)?

    init(
        model: AppModel,
        appleDock: AppleDockController? = nil,
        showSettings: @escaping () -> Void = {},
        widgets: WidgetWindows? = nil,
        showLauncher: @escaping () -> Void = {}
    ) {
        self.showLauncher = showLauncher
        self.model = model
        self.appleDock = appleDock
        state = DockState(model: model)
        content = DockContainerView(state: state)
        mode = model.document.primaryBar.settings.mode
        position = model.document.primaryBar.settings.position
        folders = FolderPanelController(model: model)
        clipboard = ClipboardPanelController(model: model)
        clipboard.showSettings = showSettings
        panel.contentView = content
        content.onSettings = showSettings
        content.onGitHubSettings = { [model] in
            model.settingsTab = .gitHub
            showSettings()
        }
        content.onGallery = { widgets?.showGallery(at: $0) }
        content.onEditWidget = { widgets?.edit($0) }
        content.onDragging = { [weak self] dragging in self?.setDragging(dragging) }
        content.onFolder = { [weak self] id, toggle in self?.showFolder(id, toggle: toggle) }
        content.onHover = { [weak self] entry in self?.showDetails(for: entry) }
        content.onMoving = { [weak self] moving in self?.setMoving(moving) }
        content.onOtherClick = { [folders, clipboard] in
            folders.close()
            clipboard.close()
        }
        folders.dockWindow = panel
        folders.onOpenChange = { [weak self] open in
            guard let self else { return }
            let id = ObjectIdentifier(folders)
            open ? hold(id) : release(id)
            // Beim Schließen kann das Raster mitten im Ziehen verschwinden.
            if !open { setFolderDragging(false) }
        }
        folders.onDragging = { [weak self] dragging in self?.setFolderDragging(dragging) }

        content.runningApps = { [runningApps] in runningApps.apps }
        runningApps.onChange = { [weak self] apps in
            guard let self else { return }
            state.update(runningApps: apps)
            if isShown { layoutPanel() }
        }
        runningApps.start()
        model.widgets.music.onChange = { [weak self] in
            guard let self else { return }
            state.widgetsChanged()
            if isShown { layoutPanel() }
        }

        hotKeys.onPress = { [weak self] in self?.toggle() }
        clipboardHotKey.onPress = { [weak self] in self?.showClipboard() }
        clipboard.onOpenChange = { [weak self] open in
            guard let self else { return }
            let id = ObjectIdentifier(clipboard)
            open ? hold(id) : release(id)
        }
        model.observe { [weak self] in
            // `didSet` soll fertig sein, bevor das Fenster neu rechnet.
            DispatchQueue.main.async { self?.apply() }
        }
        observeMouse()
        observeSystem()
        apply()
    }

    /// Vergisst gemerkte Positionen und zeigt das Dock auf dem Bildschirm unter dem Zeiger.
    func resetPositionAndShow() {
        let target = screenUnderPointer()
        model.document.primaryBar.settings.enabled = true
        model.document.primaryBar.settings.floatingPositions = [:]
        model.document.primaryBar.settings.floatingScreen = target?.identifier
        screen = target
        apply()
        fullScreenCache = nil
        visibility.reveal(input())
        render()
        if isShown {
            layoutPanel()
            panel.orderFrontRegardless()
        }
    }

    // MARK: - Einstellungen

    private func apply() {
        let settings = model.document.settings
        let bar = model.document.primaryBar
        panel.appearance = DockStyle.appearance(for: model.document.theme(for: bar))
        // Fenster über dem Dock folgen dem globalen Farbschema.
        let appearance = DockStyle.appearance(for: settings.theme)
        folders.appearance = appearance
        hover.appearance = appearance
        hover.hide()
        let wanted = bar.settings.enabled && !model.isRecordingHotKey ? bar.settings.hotKey : nil
        let unavailable = !hotKeys.register(wanted)
        if model.hotKeyUnavailable != unavailable, !model.isRecordingHotKey {
            model.hotKeyUnavailable = unavailable
        }
        appleDock?.update()
        model.widgets.clipboard.apply(settings.clipboard)
        model.widgets.wallpaper.apply(settings.wallpaper)
        // Das Kürzel gilt, sobald der Verlauf läuft oder im Dock liegt.
        let usesClipboard = settings.clipboard.isEnabled
            || model.document.items.contains { $0.kind == .system(.clipboard) }
        let clipboardKey = usesClipboard && !model.isRecordingHotKey ? settings.clipboard.hotKey : nil
        let clipboardUnavailable = !clipboardHotKey.register(clipboardKey)
        if model.clipboardHotKeyUnavailable != clipboardUnavailable, !model.isRecordingHotKey {
            model.clipboardHotKeyUnavailable = clipboardUnavailable
        }
        folders.side = bar.settings.position
        clipboard.side = bar.settings.position
        if bar.settings.position != position {
            position = bar.settings.position
            // Das Dock soll an die neue Seite wandern; die gemerkten Stellen passen nicht mehr.
            if !model.document.primaryBar.settings.floatingPositions.isEmpty {
                model.document.primaryBar.settings.floatingPositions = [:]
            }
            visibility = DockVisibility()
            folders.close()
        }
        if bar.settings.mode != mode {
            mode = bar.settings.mode
            visibility = DockVisibility()
            folders.close()
        }
        if mode == .floating { screen = floatingScreen() }
        updateLevel()
        // Vor `evaluate`, das die Fenstergröße braucht.
        updateLayout()
        evaluate()
        if isShown {
            layoutPanel()
            state.refresh()
        }
        folders.reload()
    }

    /// Per Kürzel oder Menüleiste: unabhängig vom Dock auf dem Bildschirm unter dem Zeiger.
    func showClipboard() {
        folders.close()
        clipboard.toggle(anchor: nil, screen: screenUnderPointer() ?? NSScreen.screens[0])
    }

    private func showFolder(_ id: DockItem.ID, toggle: Bool) {
        if model.document.items.first(where: { $0.id == id })?.kind == .system(.launcher) {
            // Beim Verweilen mit Dateien nicht aufspringen.
            if toggle {
                folders.close()
                clipboard.close()
                showLauncher()
            }
            return
        }
        guard let screen, let frame = state.frame(of: .item(id)) else { return }
        let anchor = anchor(for: frame)
        if model.document.items.first(where: { $0.id == id })?.kind == .system(.clipboard) {
            // Beim Verweilen mit Dateien nicht aufspringen.
            guard toggle else { return }
            folders.close()
            clipboard.toggle(anchor: anchor, screen: screen)
            return
        }
        clipboard.close()
        if toggle {
            folders.toggle(id, anchor: anchor, screen: screen)
        } else if folders.folderID != id {
            folders.open(id, anchor: anchor, screen: screen)
        }
    }

    /// Einzelheiten über dem Eintrag unter dem Zeiger; `nil` blendet sie aus.
    private func showDetails(for entry: DockEntry?) {
        guard isShown, holds.isEmpty, let screen, let entry, let widget = entry.widget,
              hasDetails(widget), let frame = state.frame(of: entry.id)
        else {
            hover.hide()
            return
        }
        let anchor = anchor(for: frame)
        let widgets = model.widgets
        hover.schedule(
            entry.id, anchor: anchor, visible: screen.visibleFrame, theme: model.document.settings.theme,
            side: position
        ) {
            switch widget {
            case let .weather(options):
                AnyView(WeatherDetails(options: options, service: widgets.weather))
            case let .system(options):
                AnyView(ProcessDetails(metric: options.metric, top: TopProcesses()))
            case let .transit(options):
                AnyView(TransitDetails(options: options, service: widgets.transit))
            case .clock, .music, .calendar, .pomodoro, .gif, .cat, .wallpaper, .toolbar, .dispatch:
                nil
            }
        }
    }

    /// Der Eintrag in Bildschirmkoordinaten, quer zum Dock so dick wie das ganze Fenster.
    private func anchor(for frame: CGRect) -> CGRect {
        position == .bottom
            ? CGRect(
                x: panel.frame.minX + frame.minX, y: panel.frame.minY,
                width: frame.width, height: panel.frame.height
            )
            : CGRect(
                x: panel.frame.minX, y: panel.frame.maxY - frame.maxY,
                width: panel.frame.width, height: frame.height
            )
    }

    private func hasDetails(_ widget: DockWidget) -> Bool {
        switch widget {
        case let .weather(options): options.place.flatMap { model.widgets.weather.report(for: $0) } != nil
        case let .system(options): options.metric == .cpu || options.metric == .ram
        case let .transit(options): options.stop.flatMap { model.widgets.transit.board(for: $0) } != nil
        case .clock, .music, .calendar, .pomodoro, .gif, .cat, .wallpaper, .toolbar, .dispatch: false
        }
    }

    // MARK: - Beobachten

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
        observe(NSMenu.didBeginTrackingNotification) { $0.hold($1) }
        observe(NSMenu.didEndTrackingNotification) { $0.release($1) }
        observe(NSPopover.willShowNotification) { $0.hold($1) }
        observe(NSPopover.didCloseNotification) { $0.release($1) }
        observe(NSApplication.didChangeScreenParametersNotification) { controller, _ in
            controller.screensChanged()
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didActivateApplicationNotification,
        ] {
            observe(name, center: workspace) { controller, _ in controller.spaceChanged() }
        }
    }

    private func observe(
        _ name: Notification.Name,
        center: NotificationCenter = .default,
        handler: @escaping @MainActor (DockController, ObjectIdentifier?) -> Void
    ) {
        // Der Controller lebt so lange wie die App, deshalb wird nie abgemeldet.
        _ = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
            let id = (note.object as AnyObject?).map(ObjectIdentifier.init)
            MainActor.assumeIsolated {
                if let self { handler(self, id) }
            }
        }
    }

    private func hold(_ id: ObjectIdentifier?) {
        guard let id else { return }
        hover.hide()
        holds.insert(id)
        evaluate()
    }

    private func release(_ id: ObjectIdentifier?) {
        guard let id else { return }
        holds.remove(id)
        evaluate()
    }

    private func setDragging(_ dragging: Bool) {
        let id = ObjectIdentifier(content)
        dragging ? hold(id) : release(id)
        // Die Reihenfolge ist neu, die Größe kann sich beim Loslassen ändern.
        if !dragging, isShown { layoutPanel() }
    }

    private func setMoving(_ moving: Bool) {
        isMoving = moving
        if moving {
            folders.close()
            hold(ObjectIdentifier(panel))
            return
        }
        release(ObjectIdentifier(panel))
        guard mode == .floating else { return }
        let screens = NSScreen.screens
        guard let index = FloatingPlacement.screenIndex(
            for: panel.frame, screens: screens.map(\.frame)
        ) else { return }
        let target = screens[index]
        screen = target
        var settings = model.document.primaryBar.settings
        settings.floatingScreen = target.identifier
        settings.floatingPositions[target.identifier] = FloatingPlacement.anchor(
            for: panel.frame, visible: target.visibleFrame
        )
        model.document.primaryBar.settings = settings
        layoutPanel()
    }

    /// Der zuletzt gewählte Bildschirm, solange er angeschlossen ist.
    private func floatingScreen() -> NSScreen? {
        let preferred = model.document.primaryBar.settings.floatingScreen
        return NSScreen.screens.first { $0.identifier == preferred }
            ?? NSScreen.screens.first
    }

    private func setFolderDragging(_ dragging: Bool) {
        let id = ObjectIdentifier(FolderGridView.self)
        dragging ? hold(id) : release(id)
    }

    private func screensChanged() {
        appleDock?.refreshInfo()
        fullScreenCache = nil
        if let screen, !NSScreen.screens.contains(screen) { self.screen = nil }
        if mode == .floating { screen = floatingScreen() }
        folders.close()
        updateLayout()
        evaluate()
        if isShown { layoutPanel() }
    }

    private func spaceChanged() {
        runningApps.refresh()
        appleDock?.refreshInfo()
        if isShown { layoutPanel() }
        fullScreenCache = nil
        evaluate()
        // Die Übergangsanimation in den Vollbildmodus dauert etwas.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.fullScreenCache = nil
            self?.evaluate()
        }
    }

    // MARK: - Sichtbarkeit

    /// Das dauerhaft stehende, schwebende Dock dürfen andere Fenster überdecken. Was nur kurz
    /// erscheint, bleibt darüber.
    private func updateLevel() {
        let staysOnTop = mode == .edge || appleDockToFollow != nil
        if panel.staysOnTop != staysOnTop { panel.staysOnTop = staysOnTop }
    }

    private func toggle() {
        // Verdeckt holt das Kürzel das Dock nach vorn, statt es auszublenden.
        if isShown, !panel.staysOnTop, panel.isCovered {
            panel.orderFrontRegardless()
            return
        }
        if mode == .edge, !visibility.isVisible {
            screen = screenUnderPointer()
            updateLayout()
        }
        visibility.toggle(input())
        render()
    }

    private func evaluate() {
        if mode == .edge, !visibility.isVisible {
            let pointer = NSEvent.mouseLocation
            if let touched = NSScreen.screens.first(where: {
                DockGeometry.isAtEdge(pointer, screen: $0.frame, position: position)
            }), touched != screen {
                screen = touched
                updateLayout()
            }
        }
        visibility.update(input(), now: now)
        render()
    }

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func input() -> DockVisibility.Input {
        guard model.document.primaryBar.settings.enabled, let screen = screen ?? NSScreen.main else {
            return .init(isBlocked: true)
        }
        self.screen = screen
        if mode == .floating {
            guard let apple = appleDockToFollow else {
                return .init(
                    isHeld: !holds.isEmpty,
                    isBlocked: isFullScreen(screen),
                    isPersistent: true
                )
            }
            // Erscheint und verschwindet zusammen mit dem Apple-Dock.
            let pointer = NSEvent.mouseLocation
            let screens = NSScreen.screens.map(\.frame)
            let atEdge = screens.contains { apple.isAtEdge(pointer, screen: $0) }
            let overDock = visibility.isVisible && panelFrame(on: screen)
                .insetBy(dx: -DockGeometry.keepTolerance, dy: -DockGeometry.keepTolerance)
                .contains(pointer)
            let overAppleDock = visibility.isVisible
                && screens.contains { apple.isInStrip(pointer, screen: $0) }
            return .init(
                atEdge: atEdge,
                inKeepArea: overDock || overAppleDock,
                isHeld: !holds.isEmpty,
                isBlocked: (atEdge || visibility.isVisible) && isFullScreen(screen)
            )
        }
        let pointer = NSEvent.mouseLocation
        let atEdge = DockGeometry.isAtEdge(pointer, screen: screen.frame, position: position)
        let inKeepArea = visibility.isVisible && DockGeometry.isInKeepArea(
            pointer, panel: panelFrame(on: screen), screen: screen.frame, position: position
        )
        // Die Fensterliste nur abfragen, wenn es darauf ankommt.
        let needsCheck = atEdge || visibility.isVisible
        return .init(
            atEdge: atEdge,
            inKeepArea: inKeepArea,
            isHeld: !holds.isEmpty,
            isBlocked: needsCheck && isFullScreen(screen)
        )
    }

    private func isFullScreen(_ screen: NSScreen) -> Bool {
        // Schwebend wird bei jeder Mausbewegung gefragt; Space-Wechsel leeren den Speicher.
        let lifetime = mode == .floating ? 2 : 0.5
        if let cache = fullScreenCache, cache.screen == screen.frame, now - cache.time < lifetime {
            return cache.value
        }
        let value = FullScreenMonitor.isFullScreen(
            screen, appleDockHidden: appleDock?.info.isAutoHidden == true
        )
        fullScreenCache = (screen.frame, now, value)
        return value
    }

    private func screenUnderPointer() -> NSScreen? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
    }

    /// Das Apple-Dock, mit dem das schwebende Dock erscheinen soll. Ist es dauerhaft zu sehen
    /// oder unterdrückt, gibt es nichts zu folgen.
    private var appleDockToFollow: AppleDockInfo? {
        let settings = model.document.settings
        guard settings.showWithAppleDock, settings.appleDock != .suppressed,
              let info = appleDock?.info, info.isAutoHidden
        else { return nil }
        return info
    }

    // MARK: - Anzeige

    private func render() {
        timer?.invalidate()
        timer = nil
        if let deadline = visibility.nextDeadline {
            let timer = Timer(timeInterval: max(deadline - now, 0) + 0.01, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.evaluate() }
            }
            // `.common`, damit der Timer auch während eines Menüs läuft.
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }

        updateLevel()
        guard visibility.isVisible != isShown else { return }
        isShown = visibility.isVisible
        state.setVisible(isShown)
        if isShown {
            layoutPanel()
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            fade(to: 1)
        } else {
            content.cancelDrag()
            folders.close()
            hover.hide()
            fade(to: 0) { [weak self] in
                guard let self, !isShown else { return }
                panel.orderOut(nil)
            }
        }
    }

    private func fade(to alpha: CGFloat, completion: (@MainActor () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            panel.animator().alphaValue = alpha
        } completionHandler: {
            MainActor.assumeIsolated { completion?() }
        }
    }

    private func updateLayout() {
        guard let screen = screen ?? NSScreen.main else { return }
        // Seitlich bleibt die Menüleiste frei.
        state.update(screenSize: CGSize(width: screen.frame.width, height: screen.visibleFrame.height))
    }

    private func panelFrame(on screen: NSScreen) -> CGRect {
        let settings = model.document.primaryBar.settings
        switch mode {
        case .edge:
            // Dem Apple-Dock ausweichen, mit Abstand zum Rand und innerhalb des Rests.
            let reserved = appleDock?.info.reserved(
                at: settings.position,
                screen: screen.frame,
                visible: screen.visibleFrame,
                isSuppressed: model.document.settings.appleDock == .suppressed
            ) ?? 0
            var frame = DockGeometry.panelFrame(
                size: state.size, screen: screen.frame,
                bottomMargin: reserved + settings.bottomMargin,
                position: settings.position, visible: screen.visibleFrame
            )
            let visible = screen.visibleFrame
            if settings.position == .bottom {
                frame.origin.x = max(min(frame.minX, visible.maxX - frame.width), visible.minX)
            } else {
                frame.origin.y = max(min(frame.minY, visible.maxY - frame.height), visible.minY)
            }
            return frame
        case .floating:
            return FloatingPlacement.frame(
                size: state.size,
                anchor: settings.floatingPositions[screen.identifier],
                visible: screen.visibleFrame,
                position: settings.position
            )
        }
    }

    private func layoutPanel() {
        guard let screen, !isMoving else { return }
        updateLayout()
        panel.setFrame(panelFrame(on: screen), display: true)
        panel.invalidateShadow()
    }
}

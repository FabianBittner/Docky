import AppKit
import DockyCore

/// Fenster und Sichtbarkeit einer Leiste. Alles App-weite liegt beim `DockManager`; hier wird
/// nichts beobachtet, was sich nicht mit der Leiste entfernen ließe.
@MainActor
final class DockController {
    let barID: DockBar.ID
    let panel = DockPanel()
    let state: DockState
    private let content: DockContainerView
    private unowned let manager: DockManager

    private var visibility = DockVisibility()
    private(set) var screen: NSScreen?
    private(set) var isShown = false
    /// Während am Griff gezogen wird, bleibt die Fensterposition unangetastet.
    private var isMoving = false
    private var isRemoved = false
    private var mode: DockMode
    private(set) var position: DockPosition
    /// Offene Menüs, Popovers und Ziehvorgänge.
    private var holds: Set<ObjectIdentifier> = []
    private var timer: Timer?

    init(barID: DockBar.ID, manager: DockManager) {
        self.barID = barID
        self.manager = manager
        state = DockState(model: manager.model, barID: barID, systemTiles: manager.systemTiles)
        content = DockContainerView(state: state)
        mode = state.settings.mode
        position = state.settings.position
        panel.contentView = content
        content.onSettings = manager.showSettings
        content.onGitHubSettings = { [weak manager] in manager?.showGitHubSettings() }
        content.onGallery = { [weak manager] in manager?.widgetWindows?.showGallery(bar: barID, at: $0) }
        content.onEditWidget = { [weak manager] in manager?.widgetWindows?.edit($0, bar: barID) }
        content.onDragging = { [weak self] dragging in self?.setDragging(dragging) }
        content.onDragOutside = { [weak self] pointer in
            guard let self else { return }
            self.manager.dragOver(from: self, at: pointer)
        }
        content.onDropOutside = { [weak self] id, copy in
            guard let self else { return }
            self.manager.dropDragged(id, from: self, copy: copy)
        }
        content.onNewBar = { [weak self] screen, point in
            guard let self else { return }
            self.manager.newBar(like: self, on: screen, at: point)
        }
        content.onFolder = { [weak self] id, toggle in
            guard let self else { return }
            self.manager.showFolder(id, of: self, toggle: toggle)
        }
        content.onHover = { [weak self] entry in
            guard let self else { return }
            self.manager.showDetails(for: entry, of: self)
        }
        content.onMoving = { [weak self] moving in self?.setMoving(moving) }
        content.onOtherClick = { [weak manager] in manager?.closePopups() }
        content.onMenu = { [weak manager] menu in manager?.register(menu, of: barID) }
        content.onWidgetsChanged = { [weak manager] in manager?.widgetsChanged() }
        content.runningApps = { [weak manager] in manager?.runningApps ?? [] }
    }

    /// Baut alles ab, was die Leiste noch am Leben halten oder verändern könnte.
    func remove() {
        isRemoved = true
        timer?.invalidate()
        timer = nil
        // Beendet Ziehen, Weiterscrollen und das Aufspringen von Ordnern.
        content.abortDrag()
        holds = []
        isShown = false
        state.setVisible(false)
        state.release()
        panel.orderOut(nil)
        panel.contentView = nil
        panel.close()
    }

    // MARK: - Einstellungen

    func apply() {
        guard let bar = state.bar else { return }
        panel.appearance = DockStyle.appearance(for: manager.model.document.theme(for: bar))
        if bar.settings.position != position {
            position = bar.settings.position
            // Die Leiste soll an die neue Seite wandern; die gemerkten Stellen passen nicht mehr.
            if !bar.settings.floatingPositions.isEmpty {
                state.updateBar { $0.settings.floatingPositions = [:] }
            }
            visibility = DockVisibility()
            manager.closeFolder(of: barID)
        }
        if bar.settings.mode != mode {
            mode = bar.settings.mode
            visibility = DockVisibility()
            manager.closeFolder(of: barID)
        }
    }

    /// Setzt den Bildschirm, den die Auflösung vorgibt.
    private func resolveScreen() {
        let screens = NSScreen.screens
        switch manager.target(for: barID) {
        case let .screen(index, _):
            screen = screens.indices.contains(index) ? screens[index] : nil
        case .automatic:
            // Nach Änderungen an den Bildschirmen denselben wiederfinden.
            if let current = screen, !screens.contains(current) {
                screen = screens.first { $0.identifier == current.identifier }
            }
        case .hidden:
            screen = nil
        }
    }

    /// Nach Änderungen an Dokument oder Bildschirmen alles neu setzen.
    func update() {
        resolveScreen()
        updateLevel()
        // Vor `evaluate`, das die Fenstergröße braucht.
        updateLayout()
        evaluate()
        if isShown {
            layoutPanel()
            state.refresh()
        }
    }

    // MARK: - Sichtbarkeit

    var isVisible: Bool { visibility.isVisible }

    /// Schwebend hinter anderen Fenstern.
    var isCovered: Bool { isShown && !panel.staysOnTop && panel.isCovered }

    func bringToFront() {
        panel.orderFrontRegardless()
    }

    /// Das Tastenkürzel wurde gedrückt.
    func toggle() {
        if !visibility.isVisible {
            if mode.staysAtEdge, appleDockToAlign == nil, manager.target(for: barID) == .automatic {
                screen = manager.screenUnderPointer()
            }
            updateLayout()
        }
        visibility.toggle(input())
        render()
    }

    /// Zeigt die Leiste, auf dem Bildschirm `preferred`, falls sie dem Zeiger folgt.
    func reveal(on preferred: NSScreen?) {
        if manager.target(for: barID) == .automatic { screen = preferred }
        updateLayout()
        visibility.reveal(input())
        render()
        if isShown {
            layoutPanel()
            panel.orderFrontRegardless()
        }
    }

    func evaluate() {
        guard !isRemoved else { return }
        if mode.staysAtEdge, manager.target(for: barID) == .automatic {
            let pointer = NSEvent.mouseLocation
            var wanted: NSScreen?
            if let apple = appleDockToAlign {
                // Mit dem Apple-Dock auf dessen Bildschirm.
                wanted = apple.isAutoHidden
                    ? visibility.isVisible ? nil : NSScreen.screens.first { apple.isAtEdge(pointer, screen: $0.frame) }
                    : manager.appleDockScreen()
            } else if !visibility.isVisible {
                wanted = NSScreen.screens.first { isAtEdge(pointer, on: $0) }
            }
            if let wanted, wanted != screen {
                screen = wanted
                updateLayout()
                if isShown { layoutPanel() }
            }
        }
        visibility.update(input(), now: now)
        render()
    }

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// Berührt der Zeiger den Rand dort, wo diese Leiste oder eine andere am selben Rand erscheint?
    /// Leisten am selben Rand erscheinen gemeinsam.
    private func isAtEdge(_ point: CGPoint, on screen: NSScreen) -> Bool {
        let group = manager.edgeGroup(of: barID, on: screen)
        guard !group.isEmpty else { return false }
        let others = NSScreen.screens.map(\.frame)
        let excluded = position == .top ? manager.notchTriggerAreas() : []
        return group.contains {
            DockGeometry.isAtEdge(
                point, screen: screen.frame, position: position, span: $0.placement.triggerSpan,
                others: others, excluding: excluded
            )
        }
    }

    /// Über dieser Leiste oder einer anderen desselben Rands, samt Streifen bis zum Rand.
    private func isInKeepArea(_ point: CGPoint, on screen: NSScreen) -> Bool {
        let excluded = position == .top ? manager.notchExpandedFrames() : []
        let frames = [panelFrame(on: screen)] + manager.edgeGroup(of: barID, on: screen).map(\.frame)
        return frames.contains {
            DockGeometry.isInKeepArea(point, panel: $0, screen: screen.frame, position: position, excluding: excluded)
        }
    }

    private func input() -> DockVisibility.Input {
        guard state.bar?.settings.enabled == true, manager.target(for: barID) != .hidden,
              let screen = screen ?? NSScreen.main
        else { return .init(isBlocked: true) }
        self.screen = screen
        // Bleibt stehen, bis das Kürzel es ausblendet.
        func persistent() -> DockVisibility.Input {
            .init(isHeld: !holds.isEmpty, isBlocked: manager.isFullScreen(screen, lifetime: 2), isPersistent: true)
        }
        if mode == .floating {
            guard let apple = appleDockToFollow else { return persistent() }
            return following(apple, on: screen)
        }
        if mode == .appleDock, let apple = appleDockToAlign {
            // Wie das Apple-Dock: dauerhaft oder zusammen mit ihm.
            return apple.isAutoHidden ? following(apple, on: screen) : persistent()
        }
        if mode == .edge, state.settings.alwaysVisible { return persistent() }
        let pointer = NSEvent.mouseLocation
        let atEdge = isAtEdge(pointer, on: screen)
        let inKeepArea = visibility.isVisible && isInKeepArea(pointer, on: screen)
        // Die Fensterliste nur abfragen, wenn es darauf ankommt.
        let needsCheck = atEdge || visibility.isVisible
        return .init(
            atEdge: atEdge,
            inKeepArea: inKeepArea,
            isHeld: !holds.isEmpty,
            isBlocked: needsCheck && manager.isFullScreen(screen, lifetime: 0.5),
            showDelay: atEdge ? DockGeometry.showDelay(
                at: pointer, screen: screen.frame, others: NSScreen.screens.map(\.frame), position: position
            ) : DockVisibility.showDelay
        )
    }

    /// Erscheint und verschwindet zusammen mit dem ausgeblendeten Apple-Dock.
    private func following(_ apple: AppleDockInfo, on screen: NSScreen) -> DockVisibility.Input {
        let pointer = NSEvent.mouseLocation
        let screens = NSScreen.screens.map(\.frame)
        let atEdge = screens.contains { apple.isAtEdge(pointer, screen: $0) }
        let overDock = visibility.isVisible && (mode.staysAtEdge
            ? isInKeepArea(pointer, on: screen)
            : panelFrame(on: screen)
                .insetBy(dx: -DockGeometry.keepTolerance, dy: -DockGeometry.keepTolerance)
                .contains(pointer))
        let overAppleDock = visibility.isVisible
            && screens.contains { apple.isInStrip(pointer, screen: $0) }
        return .init(
            atEdge: atEdge,
            inKeepArea: overDock || overAppleDock,
            isHeld: !holds.isEmpty,
            isBlocked: (atEdge || visibility.isVisible) && manager.isFullScreen(screen, lifetime: 2)
        )
    }

    // MARK: - Ziehen zwischen Leisten

    /// Stelle entlang des Docks, an der ein Punkt auf dem Bildschirm liegt.
    func alongPosition(ofScreenPoint point: NSPoint) -> CGFloat {
        content.position(ofScreenPoint: point)
    }

    // MARK: - Offenhalten

    var isHeld: Bool { !holds.isEmpty }

    func setHold(_ id: ObjectIdentifier, _ held: Bool) {
        guard !isRemoved, holds.contains(id) != held else { return }
        if held {
            manager.hideHover(of: barID)
            holds.insert(id)
        } else {
            holds.remove(id)
        }
        evaluate()
    }

    private func setDragging(_ dragging: Bool) {
        guard !isRemoved else { return }
        setHold(ObjectIdentifier(content), dragging)
        // Die Reihenfolge ist neu, die Größe kann sich beim Loslassen ändern.
        if !dragging { manager.relayout() }
    }

    private func setMoving(_ moving: Bool) {
        isMoving = moving
        if moving {
            manager.closeFolder(of: barID)
            setHold(ObjectIdentifier(panel), true)
            return
        }
        defer { setHold(ObjectIdentifier(panel), false) }
        guard mode == .floating else { return }
        let screens = NSScreen.screens
        guard var index = FloatingPlacement.screenIndex(for: panel.frame, screens: screens.map(\.frame))
        else { return }
        var isFallback = false
        // Beim Ausweichen bleibt die Wahl des Bildschirms.
        if case let .screen(fallback, true) = manager.target(for: barID), screens.indices.contains(fallback) {
            index = fallback
            isFallback = true
        }
        let target = screens[index]
        screen = target
        let anchor = FloatingPlacement.anchor(
            for: panel.frame, visible: manager.floatingBounds(of: target, position: position)
        )
        state.updateBar {
            $0.settings.rememberFloatingMove(to: target.identifier, anchor: anchor, isFallback: isFallback)
        }
        manager.screensResolved()
        layoutPanel()
    }

    /// Bricht laufende Züge ab, ohne etwas zu speichern.
    func abortDrag() {
        content.abortDrag()
        if isMoving {
            isMoving = false
            setHold(ObjectIdentifier(panel), false)
        }
    }

    // MARK: - Anzeige

    /// Das Apple-Dock, mit dem die schwebende Leiste erscheinen soll. Ist es dauerhaft zu sehen
    /// oder unterdrückt, gibt es nichts zu folgen.
    private var appleDockToFollow: AppleDockInfo? {
        let settings = manager.model.document.settings
        guard settings.showWithAppleDock, settings.appleDock != .suppressed,
              let info = manager.appleDock?.info, info.isAutoHidden
        else { return nil }
        return info
    }

    /// Im Modus „Am Apple-Dock“ das Apple-Dock, an dem sich die Leiste ausrichtet. Ist es
    /// unterdrückt, verhält sie sich wie am Rand.
    private var appleDockToAlign: AppleDockInfo? {
        mode == .appleDock ? manager.appleDockToAlign : nil
    }

    /// Das dauerhaft stehende, schwebende Dock dürfen andere Fenster überdecken. Was am Rand steht
    /// oder nur kurz erscheint, bleibt darüber.
    private func updateLevel() {
        let staysOnTop = mode.staysAtEdge || appleDockToFollow != nil
        if panel.staysOnTop != staysOnTop { panel.staysOnTop = staysOnTop }
    }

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
            manager.barDidHide(barID)
            fade(to: 0) { [weak self] in
                guard let self, !isShown else { return }
                panel.orderOut(nil)
            }
        }
        manager.visibilityChanged()
    }

    private func fade(to alpha: CGFloat, completion: (@MainActor () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            panel.animator().alphaValue = alpha
        } completionHandler: {
            MainActor.assumeIsolated { completion?() }
        }
    }

    /// Passt die Maße an Bildschirm und zugeteilte Länge an.
    private func updateLayout() {
        guard let screen = screen ?? NSScreen.main else { return }
        state.update(
            screenSize: manager.layoutSize(of: screen),
            allottedLength: manager.placement(of: barID, on: screen)?.maxLength
        )
    }

    private func panelFrame(on screen: NSScreen) -> CGRect {
        manager.placement(of: barID, on: screen)?.fit(state.size) ?? panel.frame
    }

    /// Der Eintrag in Bildschirmkoordinaten, quer zur Leiste so dick wie das ganze Fenster.
    func anchor(for frame: CGRect) -> CGRect {
        position.isHorizontal
            ? CGRect(
                x: panel.frame.minX + frame.minX, y: panel.frame.minY,
                width: frame.width, height: panel.frame.height
            )
            : CGRect(
                x: panel.frame.minX, y: panel.frame.maxY - frame.maxY,
                width: panel.frame.width, height: frame.height
            )
    }

    func layoutPanel() {
        guard !isMoving, !isRemoved, let screen else { return }
        updateLayout()
        panel.setFrame(panelFrame(on: screen), display: true)
        panel.invalidateShadow()
    }
}

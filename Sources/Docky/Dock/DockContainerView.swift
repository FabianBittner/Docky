import AppKit
import DockyCore
import SwiftUI

/// Nimmt alle Mausereignisse des Docks entgegen; die SwiftUI-Ansicht darunter zeichnet nur.
final class DockContainerView: NSView {
    private static let autoScrollZone: CGFloat = 28

    let state: DockState
    /// Die laufenden Apps für den Ordner „Aktive Apps“.
    var runningApps: () -> [RunningApp] = { [] }
    private var pressed: (id: DockEntry.ID, position: CGFloat, point: NSPoint)?
    private var autoScrollTimer: Timer?
    /// Beginn und Ende eines Ziehvorgangs.
    var onDragging: ((Bool) -> Void)?
    /// Ordner anklicken (`toggle`) oder beim Verweilen aufspringen lassen.
    var onFolder: ((DockItem.ID, _ toggle: Bool) -> Void)?
    var onSettings: (() -> Void)?
    /// Galerie öffnen; neue Widgets landen an dieser Stelle.
    var onGallery: ((Int) -> Void)?
    var onEditWidget: ((DockItem.ID) -> Void)?
    /// Der Token fehlt oder taugt nicht.
    var onGitHubSettings: (() -> Void)?
    /// Der Zeiger steht über einem Eintrag, `nil` beim Verlassen.
    var onHover: ((DockEntry?) -> Void)?
    /// Der Zeiger hat sich über der flachen Leiste bewegt.
    var onPointer: (() -> Void)?
    /// Klick auf etwas anderes als einen Ordner.
    var onOtherClick: (() -> Void)?
    /// Das Fenster wurde am Griff verschoben: `true` beim Beginn, `false` beim Loslassen.
    var onMoving: ((Bool) -> Void)?
    /// Der Zeiger ist beim Ziehen eines Eintrags aus dem Fenster heraus (Bildschirmposition) oder
    /// zurück (`nil`).
    var onDragOutside: ((NSPoint?) -> Void)?
    /// Beim Loslassen außerhalb: Eintrag und ob kopiert wird.
    var onDropOutside: ((DockItem.ID, Bool) -> Void)?
    private var isOutside = false
    /// „Neue Leiste hier“: Bildschirm und Stelle des Klicks.
    var onNewBar: ((NSScreen, NSPoint) -> Void)?
    /// Ein Menü dieser Leiste öffnet sich gleich.
    var onMenu: ((NSMenu) -> Void)?
    /// Etwas hat Widgets in allen Leisten verändert.
    var onWidgetsChanged: (() -> Void)?
    /// Abstand des Zeigers zur Fensterecke, während am Griff gezogen wird.
    private var moveOffset: CGSize?
    private var spring: (id: DockItem.ID, timer: Timer)?

    init(state: DockState) {
        self.state = state
        super.init(frame: .zero)
        let hosting = NSHostingView(rootView: DockView(state: state))
        // Die Größe gibt das Fenster vor.
        hosting.sizingOptions = []
        hosting.autoresizingMask = [.width, .height]
        addSubview(hosting)
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        // `.activeAlways`, weil das Fenster nie aktiv wird.
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    override func mouseMoved(with event: NSEvent) {
        // In der flachen Leiste entscheidet der `DockController`, dessen Fenster sich mitbewegt.
        guard !state.isSlim else {
            onPointer?()
            return
        }
        let entry = state.entry(at: position(of: event))
        state.hovered = entry?.id
        onHover?(entry)
    }

    override func mouseExited(with event: NSEvent) {
        guard !state.isSlim else {
            onPointer?()
            return
        }
        state.hovered = nil
        onHover?(nil)
    }

    /// Das Fenster wird nie aktiv, deshalb muss schon der erste Klick zählen.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Stelle entlang des Docks: von links, im senkrechten Dock von oben.
    func position(of event: NSEvent) -> CGFloat {
        position(convert(event.locationInWindow, from: nil))
    }

    private func position(_ point: NSPoint) -> CGFloat {
        (state.isVertical ? bounds.height - point.y : point.x) - slimMargin
    }

    /// In der flachen Leiste der Abstand vom Rand, an dem sie liegt, sonst `nil`.
    private func across(_ point: NSPoint) -> CGFloat? {
        guard state.isSlim else { return nil }
        return switch state.settings.position {
        case .left: point.x
        case .right: bounds.width - point.x
        case .top: bounds.height - point.y
        case .bottom: point.y
        }
    }

    /// Der Eintrag unter dem Zeiger; in der flachen Leiste die Karte, wenn er darauf steht.
    func entry(at event: NSEvent) -> DockEntry? {
        let point = convert(event.locationInWindow, from: nil)
        return state.entry(at: position(point), across: across(point))
    }

    /// Ausgeklappt ragt das Fenster der flachen Leiste an beiden Enden gleich weit über den Streifen.
    private var slimMargin: CGFloat {
        guard state.isSlim else { return 0 }
        return state.isVertical
            ? (bounds.height - state.size.height) / 2 : (bounds.width - state.size.width) / 2
    }

    /// Eine Fläche der flachen Leiste in Fensterkoordinaten, Ursprung oben links.
    private func slimRect(along: ClosedRange<CGFloat>, from base: CGFloat = 0, to depth: CGFloat) -> CGRect {
        let start = along.lowerBound + slimMargin, length = along.upperBound - along.lowerBound
        let thick = depth - base
        return switch state.settings.position {
        case .left: CGRect(x: base, y: start, width: thick, height: length)
        case .right: CGRect(x: bounds.width - depth, y: start, width: thick, height: length)
        case .top: CGRect(x: start, y: base, width: length, height: thick)
        case .bottom: CGRect(x: start, y: bounds.height - depth, width: length, height: thick)
        }
    }

    /// Was von einem Eintrag zu sehen ist, in Fensterkoordinaten mit Ursprung oben links: in der
    /// flachen Leiste die Karte, sonst der Rahmen.
    func visibleFrame(of id: DockEntry.ID) -> CGRect? {
        guard let frame = state.frame(of: id) else { return nil }
        guard state.isSlim else { return frame }
        if state.expanded?.id == id, let card = state.expansion?.card {
            return slimRect(along: card, from: state.thickness + SlimBar.cardGap, to: state.depth)
        }
        let along = state.layout.along(frame)
        return slimRect(along: along.minX...along.maxX, to: state.thickness)
    }

    /// Stelle entlang des Docks für einen Punkt in Bildschirmkoordinaten.
    func position(ofScreenPoint point: NSPoint) -> CGFloat {
        guard let window else { return 0 }
        return position(convert(window.convertPoint(fromScreen: point), from: nil))
    }

    private var length: CGFloat {
        if state.isSlim { return state.isVertical ? state.size.height : state.size.width }
        return state.isVertical ? bounds.height : bounds.width
    }

    override func mouseDown(with event: NSEvent) {
        cancelDrag()
        onHover?(nil)
        if event.modifierFlags.contains(.control) {
            rightMouseDown(with: event)
            return
        }
        let position = position(of: event)
        if position < state.handleLength, let window {
            let pointer = NSEvent.mouseLocation
            moveOffset = CGSize(
                width: pointer.x - window.frame.minX, height: pointer.y - window.frame.minY
            )
            onMoving?(true)
            return
        }
        pressed = entry(at: event).map { ($0.id, position, event.locationInWindow) }
    }

    override func mouseDragged(with event: NSEvent) {
        if let moveOffset {
            let pointer = NSEvent.mouseLocation
            window?.setFrameOrigin(NSPoint(
                x: pointer.x - moveOffset.width, y: pointer.y - moveOffset.height
            ))
            return
        }
        let position = position(of: event)
        if state.drag != nil {
            updateOutside(modifiers: event.modifierFlags)
            state.moveDrag(to: position)
        } else if let pressed, DockDragResolver.isDrag(from: pressed.point, to: event.locationInWindow) {
            // Auch wenn sich der Eintrag nicht verschieben lässt, ist es kein Klick mehr.
            self.pressed = nil
            guard state.beginDrag(pressed.id, at: pressed.position) else { return }
            state.moveDrag(to: position)
            onDragging?(true)
            startAutoScroll()
            updateOutside(modifiers: event.modifierFlags)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if moveOffset != nil {
            finishMove()
            return
        }
        if isOutside, let id = state.drag?.id {
            // Das eigene Ziehen endet ohne Speichern, danach wandert der Eintrag.
            onDropOutside?(id, event.modifierFlags.contains(.option))
            finishDrag(commit: false)
        } else {
            finishDrag(commit: true)
        }
        if let pressed, let entry = entry(at: event), entry.id == pressed.id {
            click(entry, at: convert(event.locationInWindow, from: nil))
        }
        pressed = nil
    }

    /// Klick ins Musik-Widget: je nach Stelle steuern; läuft nichts, den Player öffnen.
    private func clickMusic(_ options: MusicOptions, entry: DockEntry, at point: NSPoint) {
        let music = state.widgets.music
        guard let track = music.current else {
            music.openPlayer()
            return
        }
        guard let inTile = pointInTile(point, entry: entry) else { return }
        if let command = MusicWidgetGeometry.command(
            at: inTile, style: options.style, duration: track.duration
        ) {
            music.perform(command)
        }
    }

    private func clickPomodoro(_ options: PomodoroOptions, entry: DockEntry, at point: NSPoint) {
        guard let inTile = pointInTile(point, entry: entry) else { return }
        let size = state.tileSize
        if let command = PomodoroWidgetGeometry.command(
            at: CGPoint(x: inTile.x * size, y: inTile.y * size), style: options.style, size: size
        ) {
            state.widgets.pomodoro.perform(command)
        }
    }

    private func clickDispatch(_ options: DispatchOptions, id: DockItem.ID, entry: DockEntry, at point: NSPoint) {
        let size = state.tileSize
        let inTile = pointInTile(point, entry: entry).map { CGPoint(x: $0.x * size, y: $0.y * size) }
        let action = DispatchClick.action(
            state.widgets.dispatch.display(options), style: options.style, at: inTile, size: size
        )
        switch action {
        case .editWidget: onEditWidget?(id)
        case .openSettings: onGitHubSettings?()
        case let .open(url): NSWorkspace.shared.open(url)
        case .nothing: break
        }
    }

    /// In Vielfachen der Kachelhöhe, von oben links gemessen.
    private func pointInTile(_ point: NSPoint, entry: DockEntry) -> CGPoint? {
        guard let frame = visibleFrame(of: entry.id) else { return nil }
        let size = state.tileSize
        if state.isSlim {
            guard state.expanded?.id == entry.id else { return nil }
            let padding = SlimBar.cardPadding
            return CGPoint(
                x: (point.x - frame.minX - padding) / size,
                y: (bounds.height - point.y - frame.minY - padding) / size
            )
        }
        // Mit Namen oder im senkrechten Dock kann der Eintrag breiter sein als die Kachel darin.
        let tileWidth = size * (entry.widthFactor(
            hasTrack: state.widgets.music.current != nil, isVertical: state.isVertical
        ) ?? 1)
        let left = frame.minX + (frame.width - tileWidth) / 2
        return CGPoint(x: (point.x - left) / size, y: (bounds.height - point.y - frame.minY) / size)
    }

    private func click(_ entry: DockEntry, at point: NSPoint) {
        if entry.folderID == nil { onOtherClick?() }
        if let app = entry.app {
            AppActions.open(bundleID: app.bundleID, path: app.path)
        } else if case let .item(item) = entry.content, case let .file(path) = item.kind {
            NSWorkspace.shared.open(URL(filePath: path))
        } else if let folderID = entry.folderID {
            onFolder?(folderID, true)
        } else if case let .item(item) = entry.content, case let .widget(.dispatch(options)) = item.kind {
            // Eigener Zweig: Ein Klick löst hier genau eine Aktion aus.
            clickDispatch(options, id: item.id, entry: entry, at: point)
        } else if let widget = entry.widget, case let .item(item) = entry.content {
            if widget.needsSetup { onEditWidget?(item.id) }
            if case let .music(options) = widget { clickMusic(options, entry: entry, at: point) }
            if case let .pomodoro(options) = widget { clickPomodoro(options, entry: entry, at: point) }
            if case let .system(options) = widget { ActivityMonitor.open(options.metric) }
            if case let .toolbar(options) = widget, let inTile = pointInTile(point, entry: entry) {
                let size = state.tileSize
                if let action = options.action(at: CGPoint(x: inTile.x * size, y: inTile.y * size), size: size) {
                    state.widgets.controls.perform(action, music: state.widgets.music)
                    onWidgetsChanged?()
                }
            }
            if case let .shortcut(options) = widget, let name = options.name { state.widgets.shortcuts.run(name) }
            // Ohne Inhalt hat `needsSetup` das Fenster schon geöffnet.
            if !widget.needsSetup, widget.kind == .note || widget.kind == .dayCount { onEditWidget?(item.id) }
            if widget == .wallpaper {
                // Ausgeschaltet führt der Klick zu den Einstellungen, sonst zum nächsten Motiv.
                if state.model.document.settings.wallpaper.isActive {
                    let settings = state.model.document.settings.wallpaper
                    state.model.document.settings.wallpaper.design =
                        (settings.design + 1) % GlowDesign.designs(settings.set).count
                } else {
                    onEditWidget?(item.id)
                }
            }
            if case let .calendar(options) = widget {
                let calendar = state.widgets.calendar
                if options.style.needsEvents, calendar.access != .granted {
                    calendar.requestAccess()
                } else {
                    calendar.openCalendarApp()
                }
            }
        } else if entry.id == .runningFolder, let frame = visibleFrame(of: entry.id) {
            let menu = NSMenu()
            addRunningAppItems(to: menu)
            // Zur Bildschirmmitte hin aufklappen: Die Position gilt für die linke obere Ecke.
            let top = bounds.height - frame.minY
            let origin = switch state.settings.position {
            case .bottom: NSPoint(x: frame.minX, y: bounds.height + menu.size.height + 4)
            case .left: NSPoint(x: bounds.width + 4, y: top)
            case .right: NSPoint(x: -menu.size.width - 4, y: top)
            case .top: NSPoint(x: frame.minX, y: -4)
            }
            onMenu?(menu)
            menu.popUp(positioning: nil, at: origin, in: self)
        }
    }

    private func finishMove() {
        guard moveOffset != nil else { return }
        moveOffset = nil
        onMoving?(false)
    }

    func cancelDrag() {
        finishMove()
        finishDrag(commit: false)
        pressed = nil
    }

    /// Bricht alles ab, ohne etwas zu speichern, etwa wenn sich die Bildschirme ändern oder die
    /// Leiste verschwindet.
    func abortDrag() {
        moveOffset = nil
        cancelSpring()
        state.dropTarget = nil
        finishDrag(commit: false)
        pressed = nil
    }

    /// Meldet, wenn der Zeiger beim Ziehen das eigene Fenster verlässt oder wieder betritt.
    private func updateOutside(modifiers: NSEvent.ModifierFlags) {
        guard let window else { return }
        let pointer = NSEvent.mouseLocation
        let outside = !window.frame.contains(pointer)
        if outside {
            if !isOutside {
                isOutside = true
                state.setDragOutside(true)
            }
            onDragOutside?(pointer)
            (modifiers.contains(.option) ? NSCursor.dragCopy : NSCursor.arrow).set()
        } else if isOutside {
            endOutside()
        }
    }

    private func endOutside() {
        if isOutside {
            isOutside = false
            state.setDragOutside(false)
        }
        onDragOutside?(nil)
        NSCursor.arrow.set()
    }

    private func finishDrag(commit: Bool) {
        autoScrollTimer?.invalidate()
        autoScrollTimer = nil
        if isOutside { endOutside() }
        guard state.drag != nil else { return }
        state.endDrag(commit: commit)
        onDragging?(false)
    }

    /// Scrollt weiter, solange beim Ziehen der Zeiger am Rand steht.
    private func startAutoScroll() {
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isOutside, let position = self.state.drag?.position else { return }
                if position < Self.autoScrollZone {
                    self.state.scroll(by: -6)
                } else if position > self.length - Self.autoScrollZone {
                    self.state.scroll(by: 6)
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        autoScrollTimer = timer
    }

    override func scrollWheel(with event: NSEvent) {
        // Wischen in beide Richtungen und das Mausrad scrollen das Dock.
        var delta = abs(event.scrollingDeltaX) >= abs(event.scrollingDeltaY)
            ? event.scrollingDeltaX : event.scrollingDeltaY
        if !event.hasPreciseScrollingDeltas { delta *= 16 }
        state.scroll(by: -delta)
    }

    // MARK: - Dateien von außen

    static func fileURLs(_ info: any NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []
    }

    /// Die Quelle darf nie glauben, die Datei sei verschoben worden.
    static func operation(for info: any NSDraggingInfo) -> NSDragOperation {
        let allowed = info.draggingSourceOperationMask
        return [NSDragOperation.generic, .copy, .link].first { allowed.contains($0) } ?? []
    }

    private func drop(for info: any NSDraggingInfo) -> (action: DockDrop?, position: CGFloat) {
        let position = position(convert(info.draggingLocation, from: nil))
        let entry = state.entry(at: position)
        let onCenter = entry.flatMap { state.frame(of: $0.id) }
            .map { DockDragResolver.isOnCenter(position, of: state.layout.along($0)) } ?? false
        let action = DockDrop.action(for: Self.fileURLs(info), target: entry, onCenter: onCenter)
        return (action, position)
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        onDragging?(true)
        return draggingUpdated(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let (action, position) = drop(for: sender)
        if position < Self.autoScrollZone {
            state.scroll(by: -6)
        } else if position > length - Self.autoScrollZone {
            state.scroll(by: 6)
        }
        switch action {
        case let .open(_, target): state.dropTarget = target
        case let .merge(_, target): state.dropTarget = .item(target)
        case .trash: state.dropTarget = state.entry(at: position)?.id
        case .add, nil: state.dropTarget = nil
        }
        updateSpring(at: position)
        return action == nil ? [] : Self.operation(for: sender)
    }

    /// Wer mit einer Datei auf einem Ordner verweilt, öffnet ihn.
    private func updateSpring(at position: CGFloat) {
        let folderID = state.entry(at: position)?.folderID
        guard folderID != spring?.id else { return }
        cancelSpring()
        guard let folderID else { return }
        let timer = Timer(timeInterval: 0.7, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.onFolder?(folderID, false) }
        }
        RunLoop.main.add(timer, forMode: .common)
        spring = (folderID, timer)
    }

    private func cancelSpring() {
        spring?.timer.invalidate()
        spring = nil
    }

    private func endExternalDrag() {
        cancelSpring()
        state.dropTarget = nil
        onDragging?(false)
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        endExternalDrag()
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        endExternalDrag()
    }

    override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) {
        endExternalDrag()
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let (action, position) = drop(for: sender)
        switch action {
        case let .add(urls):
            let index = state.insertionIndex(at: position)
            let apps = urls.compactMap(DockItem.app(at:))
            state.updateBar {
                let next = $0.addApps(apps, at: index)
                $0.insert(urls.compactMap(DockItem.folder(at:)), at: next)
            }
        case let .merge(urls, target):
            state.updateBar {
                $0.merge(
                    urls.compactMap(DockItem.app(at:)), into: target,
                    folderName: AppActions.newFolderName
                )
            }
        case let .open(urls, target):
            guard let app = state.entries.first(where: { $0.id == target })?.app else { return false }
            AppActions.open(bundleID: app.bundleID, path: app.path, files: urls)
        case let .trash(urls):
            SystemActions.moveToTrash(urls)
            state.refreshTiles()
        case nil:
            return false
        }
        return true
    }
}

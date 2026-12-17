import AppKit
import DockyCore
import SwiftUI

/// Fenster oben am Bildschirm, über der Menüleiste.
final class NotchPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Eine Notch auf einem Bildschirm.
@MainActor
final class NotchWindow {
    let state: NotchState
    let panel = NotchPanel()
    private(set) var screen: NSScreen
    private var cutout: CGRect
    private var visibility = NotchVisibility()
    private var fileDrag = FileDragDetector()
    private var timer: Timer?
    private var holds: Set<ObjectIdentifier> = []
    /// Ausgeblendet wegen Vollbild.
    var isSuppressed = false { didSet { if isSuppressed != oldValue { apply() } } }

    init(model: AppModel, screen: NSScreen, cutout: CGRect) {
        state = NotchState(model: model, screenID: screen.identifier)
        self.screen = screen
        self.cutout = cutout
        state.showPlayer = { [weak self] in
            self?.collapse()
            model.showPlayer()
        }
        panel.contentView = FirstMouseHostingView(rootView: NotchView(state: state, onClick: { [weak self] in
            self?.expand()
        }))
    }

    func move(to screen: NSScreen, cutout: CGRect) {
        self.screen = screen
        self.cutout = cutout
        apply()
    }

    func close() {
        state.releaseWidgets()
        timer?.invalidate()
        panel.orderOut(nil)
        panel.contentView = nil
    }

    func apply() {
        state.cutout = cutout.size
        panel.sharingType = state.settings.hidesFromCapture ? .none : .readOnly
        guard !isSuppressed else {
            visibility.collapse()
            state.isExpanded = false
            state.releaseWidgets()
            panel.orderOut(nil)
            return
        }
        layout()
        panel.orderFrontRegardless()
    }

    private var expandedFrame: CGRect {
        NotchGeometry.expanded(
            cutout: cutout, screen: screen.frame, width: state.settings.width, height: state.settings.height
        )
    }

    private var collapsedFrame: CGRect {
        state.model.notices.current != nil
            ? NotchGeometry.notice(cutout: cutout)
            : NotchGeometry.collapsed(cutout: cutout, showsWings: state.showsWings)
    }

    func layout() {
        let frame = visibility.isExpanded ? expandedFrame : collapsedFrame
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    func expand() {
        visibility.expand()
        render()
    }

    func collapse() {
        visibility.collapse()
        render()
    }

    func hold(_ id: ObjectIdentifier, _ held: Bool) {
        if held { holds.insert(id) } else { holds.remove(id) }
        evaluate()
    }

    /// Eine Maustaste wurde gedrückt.
    func mouseDown() {
        fileDrag.press(changeCount: NSPasteboard(name: .drag).changeCount)
    }

    func evaluate() {
        guard !isSuppressed else { return }
        let pointer = NSEvent.mouseLocation
        // Der obere Rand gehört dazu.
        let collapsed = collapsedFrame.insetBy(dx: -2, dy: -1)
        let overExpanded = expandedFrame.insetBy(dx: -12, dy: -12).contains(pointer)
        // Mit gedrückter Taste (Datei ziehen) auch ohne Hover-Modus aufklappen.
        let pasteboard = NSPasteboard(name: .drag)
        let buttonDown = NSEvent.pressedMouseButtons != 0
        let dragsFiles = fileDrag.isDragging(
            buttonDown: buttonDown, changeCount: pasteboard.changeCount,
            // Fragt einen anderen Prozess: nicht bei jeder Mausbewegung.
            hasFiles: buttonDown && pasteboard.types?.contains(.fileURL) == true
        )
        visibility.update(.init(
            overCollapsed: collapsed.contains(pointer), overExpanded: overExpanded,
            isHeld: !holds.isEmpty, opensOnHover: state.settings.opensOnHover || dragsFiles
        ), now: ProcessInfo.processInfo.systemUptime)
        // Beim Loslassen erst das Ziel bedienen, dann umschalten.
        let files = dragsFiles && overExpanded
        if files {
            state.isDraggingFiles = true
        } else if state.isDraggingFiles {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak state] in
                if NSEvent.pressedMouseButtons == 0 || !overExpanded { state?.isDraggingFiles = false }
            }
        }
        render()
    }

    private func render() {
        defer { if !visibility.isExpanded { layout() } }
        timer?.invalidate()
        timer = nil
        if let deadline = visibility.deadline {
            let timer = Timer(timeInterval: max(deadline - ProcessInfo.processInfo.systemUptime, 0) + 0.01, repeats: false) {
                [weak self] _ in MainActor.assumeIsolated { self?.evaluate() }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
        guard visibility.isExpanded != state.isExpanded else { return }
        if visibility.isExpanded {
            layout()
            state.isExpanded = true
            state.refresh()
        } else {
            state.isExpanded = false
            state.releaseWidgets()
            layout()
        }
    }
}

/// Nimmt auch den ersten Klick an, obwohl die App nicht vorne ist.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Hält die Notch-Fenster passend zu Einstellungen und Bildschirmen.
@MainActor
final class NotchController {
    private let model: AppModel
    private(set) var windows: [String: NotchWindow] = [:]
    private var monitors: [Any] = []
    private var ticker: Timer?
    private var ticks = 0

    init(model: AppModel) {
        self.model = model
        model.observe { [weak self] in
            DispatchQueue.main.async { self?.apply() }
        }
        _ = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.apply() }
        }
        for (name, begins) in [(NSMenu.didBeginTrackingNotification, true), (NSMenu.didEndTrackingNotification, false)] {
            _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let id = (note.object as AnyObject?).map(ObjectIdentifier.init)
                MainActor.assumeIsolated {
                    guard let self, let id else { return }
                    // Nur Menüs aus der aufgeklappten Notch halten sie offen.
                    self.windows.values.filter { $0.state.isExpanded || !begins }.forEach { $0.hold(id, begins) }
                }
            }
        }
        apply()
    }

    /// Wo auf diesem Bildschirm eine Notch oder Pille liegt, `nil` für gar nicht.
    static func placement(on screen: NSScreen, settings: NotchSettings) -> (frame: CGRect, isIsland: Bool)? {
        let cutout = NotchGeometry.cutout(
            screen: screen.frame, topInset: screen.safeAreaInsets.top,
            leftArea: screen.auxiliaryTopLeftArea, rightArea: screen.auxiliaryTopRightArea
        )
        return NotchGeometry.placement(
            screenID: screen.identifier, screen: screen.frame, cutout: cutout,
            menuBarHeight: screen.frame.maxY - screen.visibleFrame.maxY, settings: settings
        )
    }

    /// Bildschirme, die eine Notch oder Pille bekommen, samt Lage.
    private func targets() -> [(screen: NSScreen, frame: CGRect, isIsland: Bool)] {
        let settings = model.document.settings.notch
        return NSScreen.screens.compactMap { screen in
            Self.placement(on: screen, settings: settings).map { (screen, $0.frame, $0.isIsland) }
        }
    }

    /// Die Fenster der gerade aufgeklappten Notches.
    var expandedFrames: [CGRect] {
        windows.values.filter { $0.state.isExpanded }.map(\.panel.frame)
    }

    func apply() {
        let targets = targets()
        let wanted = Set(targets.map(\.screen.identifier))
        for (id, window) in windows where !wanted.contains(id) {
            window.close()
            windows[id] = nil
        }
        for (screen, cutout, isIsland) in targets {
            if let window = windows[screen.identifier] {
                window.state.isIsland = isIsland
                window.move(to: screen, cutout: cutout)
            } else {
                let window = NotchWindow(model: model, screen: screen, cutout: cutout)
                window.state.isIsland = isIsland
                windows[screen.identifier] = window
                window.apply()
            }
        }
        model.notices.apply(enabled: !windows.isEmpty)
        watch(!windows.isEmpty)
        checkFullScreen()
    }

    private func watch(_ wanted: Bool) {
        guard wanted != (ticker != nil) else { return }
        if !wanted {
            ticker?.invalidate()
            ticker = nil
            monitors.forEach(NSEvent.removeMonitor)
            monitors = []
            return
        }
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseUp, .leftMouseDown]
        let evaluate: @MainActor (NSEvent) -> Void = { [weak self] event in
            self?.windows.values.forEach {
                if event.type == .leftMouseDown { $0.mouseDown() }
                $0.evaluate()
            }
        }
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { event in
            MainActor.assumeIsolated { evaluate(event) }
        }) {
            monitors.append(monitor)
        }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { event in
            MainActor.assumeIsolated { evaluate(event) }
            return event
        }) {
            monitors.append(monitor)
        }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func tick() {
        ticks += 1
        // Der Timer läuft auch, wenn niemand die Notch ansieht.
        _ = model.countdown
        for window in windows.values {
            // Zugeklappt seltener nachsehen.
            if window.state.isExpanded ? ticks % 4 == 0 : ticks % 10 == 0 { window.state.refresh() }
            if !window.state.isExpanded { window.layout() }
        }
        if ticks % 4 == 0 { checkFullScreen() }
    }

    private func checkFullScreen() {
        let hides = model.document.settings.notch.hidesInFullScreen
        for window in windows.values {
            window.isSuppressed = hides && FullScreenMonitor.isFullScreen(
                window.screen, appleDockHidden: model.appleDock?.info.isAutoHidden == true
            )
        }
    }
}

import AppKit
import DockyCore
import SwiftUI

/// Nimmt alle Mausereignisse des Docks entgegen; die SwiftUI-Ansicht darunter zeichnet nur.
final class DockContainerView: NSView {
    /// Ab dieser Strecke gilt ein Klick als Ziehen.
    private static let dragThreshold: CGFloat = 4
    private static let autoScrollZone: CGFloat = 28

    private let state: DockState
    private var pressed: (id: DockItem.ID, x: CGFloat)?
    private var autoScrollTimer: Timer?
    /// Beginn und Ende eines Ziehvorgangs.
    var onDragging: ((Bool) -> Void)?

    init(state: DockState) {
        self.state = state
        super.init(frame: .zero)
        let hosting = NSHostingView(rootView: DockView(state: state))
        // Die Größe gibt das Fenster vor.
        hosting.sizingOptions = []
        hosting.autoresizingMask = [.width, .height]
        addSubview(hosting)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    /// Das Fenster wird nie aktiv, deshalb muss schon der erste Klick zählen.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func x(of event: NSEvent) -> CGFloat {
        convert(event.locationInWindow, from: nil).x
    }

    override func mouseDown(with event: NSEvent) {
        cancelDrag()
        if event.modifierFlags.contains(.control) {
            rightMouseDown(with: event)
            return
        }
        let x = x(of: event)
        pressed = state.item(at: x).map { ($0.id, x) }
    }

    override func mouseDragged(with event: NSEvent) {
        let x = x(of: event)
        if state.drag != nil {
            state.moveDrag(to: x)
        } else if let pressed, abs(x - pressed.x) >= Self.dragThreshold {
            state.beginDrag(pressed.id, at: pressed.x)
            state.moveDrag(to: x)
            onDragging?(true)
            startAutoScroll()
        }
    }

    override func mouseUp(with event: NSEvent) {
        finishDrag(commit: true)
        pressed = nil
    }

    func cancelDrag() {
        finishDrag(commit: false)
        pressed = nil
    }

    private func finishDrag(commit: Bool) {
        autoScrollTimer?.invalidate()
        autoScrollTimer = nil
        guard state.drag != nil else { return }
        state.endDrag(commit: commit)
        onDragging?(false)
    }

    /// Scrollt weiter, solange beim Ziehen der Zeiger am Rand steht.
    private func startAutoScroll() {
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let x = self.state.drag?.x else { return }
                if x < Self.autoScrollZone {
                    self.state.scroll(by: -6)
                } else if x > self.bounds.width - Self.autoScrollZone {
                    self.state.scroll(by: 6)
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        autoScrollTimer = timer
    }

    override func scrollWheel(with event: NSEvent) {
        // Trackpad wischt waagerecht, das Mausrad dreht senkrecht; beides scrollt das Dock.
        var delta = abs(event.scrollingDeltaX) >= abs(event.scrollingDeltaY)
            ? event.scrollingDeltaX : event.scrollingDeltaY
        if !event.hasPreciseScrollingDeltas { delta *= 16 }
        state.scroll(by: -delta)
    }

    // MARK: - Kontextmenü

    override func menu(for event: NSEvent) -> NSMenu? {
        let x = x(of: event)
        let menu = NSMenu()
        if let item = state.item(at: x), item.kind == .separator {
            menu.addItem(ActionMenuItem("menu.removeSeparator") { [state] in
                state.model.document.removeItem(item.id)
            })
        }
        let index = state.insertionIndex(at: x)
        menu.addItem(ActionMenuItem("menu.addSeparator") { [state] in
            state.model.document.insert([DockItem(kind: .separator)], at: index)
        })
        return menu
    }
}

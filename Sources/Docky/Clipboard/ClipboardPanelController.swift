import AppKit
import DockyCore
import SwiftUI

/// Das Fenster mit Verlauf und Screenshots. Es nimmt Tastatureingaben an, ohne Docky nach
/// vorn zu holen.
@MainActor
final class ClipboardPanelController {
    private final class Panel: NSPanel {
        var onCancel: (() -> Void)?
        var onResign: (() -> Void)?
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) { onCancel?() }
        override func resignKey() {
            super.resignKey()
            onResign?()
        }
    }

    private let model: AppModel
    private let panel = Panel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered, defer: true
    )
    private(set) var isOpen = false
    /// Seite, an der das Dock steht; das Fenster öffnet zur Mitte hin.
    var side = DockPosition.bottom
    var onOpenChange: ((Bool) -> Void)?
    var showSettings: () -> Void = {}

    init(model: AppModel) {
        self.model = model
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.onCancel = { [weak self] in self?.close() }
        // Ein Klick woanders schließt das Fenster.
        panel.onResign = { [weak self] in self?.close() }
    }

    /// - Parameter anchor: Der Dock-Eintrag, über dem das Fenster erscheint; ohne ihn mittig unten.
    func toggle(anchor: CGRect?, screen: NSScreen) {
        guard !isOpen else {
            close()
            return
        }
        isOpen = true
        let theme = model.document.settings.theme
        panel.appearance = DockStyle.appearance(for: theme)
        let service = model.widgets.clipboard
        service.refreshAccess()
        let view = ClipboardView(
            model: model, state: ClipboardPanelState(),
            close: { [weak self] in self?.close() },
            showSettings: showSettings
        )
        .dockBackground(radius: DockStyle.panelRadius, theme: theme)
        panel.contentView = NSHostingView(rootView: view)
        let visible = screen.visibleFrame
        // Ohne Eintrag immer mittig unten.
        let dock = anchor == nil ? .bottom : side
        let anchor = anchor ?? CGRect(x: visible.midX, y: visible.minY, width: 0, height: 60)
        panel.setFrame(
            DockGeometry.popupFrame(size: ClipboardView.size, anchor: anchor, visible: visible, dock: dock),
            display: true
        )
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()
        onOpenChange?(true)
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        panel.orderOut(nil)
        panel.contentView = nil
        onOpenChange?(false)
    }
}

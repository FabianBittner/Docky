import AppKit
import DockyCore
import Observation
import SwiftUI

/// Zeigt den aktuellen Hinweis als kleine Pille unter der Menüleiste und beobachtet das System
/// nur, solange irgendeine Art eingeschaltet ist.
@MainActor
final class NoticeController {
    private static let size = CGSize(width: 360, height: 40)
    private static let gap: CGFloat = 8

    private let model: AppModel
    private var panel: NSPanel?
    private var shown: Notice?

    init(model: AppModel) {
        self.model = model
        model.observe { [weak self] in
            DispatchQueue.main.async { self?.model.notices.apply(enabled: true) }
        }
        model.notices.apply(enabled: true)
        track()
    }

    /// Meldet sich bei jeder Änderung des aktuellen Hinweises neu an.
    private func track() {
        withObservationTracking {
            _ = model.notices.current
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                self?.sync()
                self?.track()
            }
        }
        sync()
    }

    private func sync() {
        let notice = model.notices.current
        guard notice != shown else { return }
        shown = notice
        guard let notice else {
            hide()
            return
        }
        show(notice)
    }

    private func show(_ notice: Notice) {
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) }) ?? NSScreen.main
        else { return }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.contentView = FirstMouseHostingView(rootView: NoticeView(notice: notice) { [weak self] in
            guard let self else { return }
            NoticeView.open(notice.message, model: model)
            model.notices.dismiss()
        })
        let size = Self.size
        panel.setFrame(
            CGRect(
                x: screen.frame.midX - size.width / 2,
                y: screen.visibleFrame.maxY - size.height - Self.gap,
                width: size.width, height: size.height
            ),
            display: true
        )
        if !panel.isVisible { panel.alphaValue = 0 }
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.2; panel.animator().alphaValue = 1 }
    }

    private func hide() {
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.2; panel.animator().alphaValue = 0 }, completionHandler: {
            MainActor.assumeIsolated {
                // Inzwischen kann schon der nächste Hinweis da sein.
                if self.shown == nil { panel.orderOut(nil) }
            }
        })
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: CGRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        return panel
    }
}

/// Nimmt auch den ersten Klick an, obwohl die App nicht vorne ist.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

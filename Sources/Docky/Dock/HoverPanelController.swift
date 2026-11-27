import AppKit
import DockyCore
import SwiftUI

/// Das kleine Fenster mit Einzelheiten über einem Eintrag. Es nimmt keine Mausereignisse an.
@MainActor
final class HoverPanelController {
    private static let delay: TimeInterval = 0.35

    private let panel = DockPanel()
    private var id: DockEntry.ID?
    private var timer: Timer?

    var appearance: NSAppearance? {
        get { panel.appearance }
        set { panel.appearance = newValue }
    }

    init() {
        panel.ignoresMouseEvents = true
    }

    /// `content` wird erst beim Erscheinen gebaut.
    func schedule(
        _ id: DockEntry.ID, anchor: CGRect, visible: CGRect,
        theme: DockTheme, side: DockPosition, content: @escaping @MainActor () -> AnyView?
    ) {
        guard id != self.id else { return }
        hide()
        self.id = id
        let timer = Timer(timeInterval: Self.delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let view = content() else { return }
                self.show(view, anchor: anchor, visible: visible, theme: theme, side: side)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func show(_ view: AnyView, anchor: CGRect, visible: CGRect, theme: DockTheme, side: DockPosition) {
        let hosting = NSHostingView(rootView: view.dockBackground(radius: DockStyle.panelRadius, theme: theme))
        let size = hosting.fittingSize
        guard size.width > 0, size.height > 0 else { return }
        panel.contentView = hosting
        panel.setFrame(
            DockGeometry.popupFrame(size: size, anchor: anchor, visible: visible, dock: side),
            display: true
        )
        panel.orderFrontRegardless()
        panel.invalidateShadow()
    }

    func hide() {
        timer?.invalidate()
        timer = nil
        id = nil
        panel.orderOut(nil)
        panel.contentView = nil
    }
}

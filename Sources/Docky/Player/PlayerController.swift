import AppKit
import DockyCore
import SwiftUI

/// Der Vollbild-Player und der Leuchtrand.
@MainActor
final class PlayerController {
    private let model: AppModel
    private let window = LauncherWindow()
    private var refresh: Task<Void, Never>?
    private var glowWindows: [NSPanel] = []
    private var glowScreens: [CGRect] = []

    init(model: AppModel) {
        self.model = model
        window.onCancel = { [weak self] in self?.close() }
        model.observe { [weak self] in
            DispatchQueue.main.async { self?.applyGlow() }
        }
        _ = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyGlow() }
        }
        applyGlow()
    }

    var isOpen: Bool { window.isVisible }

    func open() {
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) })
            ?? NSScreen.main
        else { return }
        window.contentView = FirstMouseHostingView(
            rootView: PlayerView(model: model, close: { [weak self] in self?.close() })
        )
        window.setFrame(screen.frame, display: true)
        window.makeKeyAndOrderFront(nil)
        refresh?.cancel()
        refresh = Task { [weak self] in
            while !Task.isCancelled, let self {
                model.widgets.music.refresh()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func close() {
        refresh?.cancel()
        refresh = nil
        window.orderOut(nil)
        window.contentView = nil
    }

    /// Je Bildschirm ein durchklickbares Fenster, solange der Leuchtrand an ist.
    private func applyGlow() {
        let enabled = model.document.settings.player.glow.isEnabled
        model.audioMeter.use("glow", enabled)
        let screens = enabled ? NSScreen.screens.map(\.frame) : []
        guard screens != glowScreens else { return }
        glowScreens = screens
        glowWindows.forEach { $0.orderOut(nil) }
        glowWindows = screens.map { frame in
            let panel = NSPanel(
                contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
            )
            // Auch über dem Vollbild-Player.
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.contentView = NSHostingView(rootView: GlowView(model: model))
            panel.setFrame(frame, display: false)
            panel.orderFrontRegardless()
            return panel
        }
    }
}

private struct GlowView: View {
    let model: AppModel

    var body: some View {
        let glow = model.document.settings.player.glow
        let level = min(model.audioMeter.level * glow.strength, 1)
        if level > 0 {
            let colors = glow.colors.map { Color($0) }
            Rectangle()
                .strokeBorder(
                    AngularGradient(colors: colors + [colors[0]], center: .center),
                    lineWidth: glow.thickness * (0.35 + 0.65 * level)
                )
                .blur(radius: glow.thickness * 0.45)
                .opacity(level)
                .ignoresSafeArea()
        }
    }
}

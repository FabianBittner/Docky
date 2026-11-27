import AppKit
import DockyCore
import SwiftUI

/// Öffnet und schließt den Launcher: Kürzel, Bildschirmecke, Menü und Dock-Eintrag.
@MainActor
final class LauncherController {
    private let model: AppModel
    private let state: LauncherState
    private let window = LauncherWindow()
    private let hotKey = HotKeyCenter(id: 3)
    private var corner = HotCornerDetector()
    private var monitors: [Any] = []
    private var observers: [any NSObjectProtocol] = []

    init(model: AppModel) {
        self.model = model
        state = LauncherState(model: model)
        state.close = { [weak self] in self?.close() }
        window.onCancel = { [weak state] in state?.cancel() }
        hotKey.onPress = { [weak self] in self?.toggle() }
        model.observe { [weak self] in
            DispatchQueue.main.async { self?.apply() }
        }
        observers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.resignedKey() }
        })
        apply()
    }

    var isOpen: Bool { window.isVisible }

    private func apply() {
        let settings = model.document.settings.launcher
        let key = model.isRecordingHotKey ? nil : settings.activeHotKey
        let unavailable = !hotKey.register(key)
        if model.launcherHotKeyUnavailable != unavailable, !model.isRecordingHotKey {
            model.launcherHotKeyUnavailable = unavailable
        }
        if !settings.isEnabled { close() }
        watchCorner(settings.isEnabled && settings.corner != .none)
    }

    private func watchCorner(_ wanted: Bool) {
        guard wanted != !monitors.isEmpty else { return }
        if !wanted {
            monitors.forEach(NSEvent.removeMonitor)
            monitors = []
            return
        }
        let check: @MainActor () -> Void = { [weak self] in
            guard let self else { return }
            if corner.update(
                NSEvent.mouseLocation, corner: model.document.settings.launcher.corner,
                screens: NSScreen.screens.map(\.frame)
            ), NSEvent.pressedMouseButtons == 0 {
                toggle()
            }
        }
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: { _ in
            MainActor.assumeIsolated { check() }
        }) {
            monitors.append(monitor)
        }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved, handler: { event in
            MainActor.assumeIsolated { check() }
            return event
        }) {
            monitors.append(monitor)
        }
    }

    func toggle() {
        isOpen ? close() : open()
    }

    func open() {
        guard model.document.settings.launcher.isEnabled else { return }
        // Auf dem Bildschirm unter dem Zeiger.
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) })
            ?? NSScreen.main
        else { return }
        state.topInset = screen.frame.maxY - screen.visibleFrame.maxY
        state.prepare()
        window.contentView = NSHostingView(rootView: LauncherView(state: state))
        window.setFrame(screen.frame, display: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        guard isOpen else { return }
        window.orderOut(nil)
        // Nichts weiterzeichnen, solange er zu ist.
        window.contentView = nil
    }

    private func resignedKey() {
        // Eigene Dialoge, Menüs und Popovers behalten den Launcher offen.
        DispatchQueue.main.async { [weak self] in
            guard let self, isOpen, !window.isKeyWindow, NSApp.modalWindow == nil else { return }
            if let key = NSApp.keyWindow, key !== window, key.parent === window || key.sheetParent === window {
                return
            }
            if NSApp.keyWindow == nil || NSApp.keyWindow?.level.rawValue ?? 0 < window.level.rawValue {
                close()
            }
        }
    }
}

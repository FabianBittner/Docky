import AppKit
import Carbon.HIToolbox
import DockyCore
import SwiftUI

/// Knopf, der nach dem Anklicken das nächste Tastenkürzel übernimmt. Esc bricht ab.
struct HotKeyRecorder: View {
    @Bindable var model: AppModel

    var body: some View {
        HStack {
            Button {
                model.isRecordingHotKey ? stop() : start()
            } label: {
                if !model.isRecordingHotKey {
                    Text(verbatim: model.document.settings.hotKey.displayName)
                } else {
                    Text("general.hotKey.record", bundle: .docky)
                }
            }
            Button {
                stop()
                model.document.settings.hotKey = .defaultToggleDock
            } label: {
                Text("general.hotKey.reset", bundle: .docky)
            }
            .disabled(model.document.settings.hotKey == .defaultToggleDock)
        }
        .onDisappear { stop() }
        // Beim Schließen oder Verlassen des Fensters nicht weiter aufnehmen.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            stop()
        }
    }

    private func start() {
        model.isRecordingHotKey = true
        model.hotKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let keyCode = event.keyCode
            let flags = event.modifierFlags
            MainActor.assumeIsolated { record(keyCode: keyCode, flags: flags) }
            return nil
        }
    }

    private func record(keyCode: UInt16, flags: NSEvent.ModifierFlags) {
        var modifiers: HotKey.Modifiers = []
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }

        if Int(keyCode) == kVK_Escape, modifiers.isEmpty {
            stop()
            return
        }
        let hotKey = HotKey(keyCode: keyCode, modifiers: modifiers)
        guard hotKey.isValid else {
            NSSound.beep()
            return
        }
        model.document.settings.hotKey = hotKey
        stop()
    }

    private func stop() {
        guard let monitor = model.hotKeyMonitor else { return }
        NSEvent.removeMonitor(monitor)
        model.hotKeyMonitor = nil
        model.isRecordingHotKey = false
    }
}

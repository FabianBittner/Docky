import AppKit
import Carbon.HIToolbox
import DockyCore
import SwiftUI

/// Knopf, der nach dem Anklicken das nächste Tastenkürzel übernimmt. Esc bricht ab.
struct HotKeyRecorder: View {
    @Bindable var model: AppModel
    var hotKey: WritableKeyPath<DockySettings, HotKey> = \.hotKey
    var standard = HotKey.defaultToggleDock

    private var isRecording: Bool { model.recordingHotKey == hotKey }

    var body: some View {
        HStack {
            Button {
                isRecording ? stop() : start()
            } label: {
                if !isRecording {
                    Text(verbatim: model.document.settings[keyPath: hotKey].displayName)
                } else {
                    Text("general.hotKey.record", bundle: .docky)
                }
            }
            Button {
                stop()
                model.document.settings[keyPath: hotKey] = standard
            } label: {
                Text("general.hotKey.reset", bundle: .docky)
            }
            .disabled(model.document.settings[keyPath: hotKey] == standard)
        }
        .onDisappear { stop() }
        // Beim Schließen oder Verlassen des Fensters nicht weiter aufnehmen.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            stop()
        }
    }

    private func start() {
        // Eine andere laufende Aufnahme zuerst beenden.
        if let monitor = model.hotKeyMonitor { NSEvent.removeMonitor(monitor) }
        model.recordingHotKey = hotKey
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
        let recorded = HotKey(keyCode: keyCode, modifiers: modifiers)
        guard recorded.isValid else {
            NSSound.beep()
            return
        }
        model.document.settings[keyPath: hotKey] = recorded
        stop()
    }

    private func stop() {
        // Nur die eigene Aufnahme.
        guard isRecording, let monitor = model.hotKeyMonitor else { return }
        NSEvent.removeMonitor(monitor)
        model.hotKeyMonitor = nil
        model.recordingHotKey = nil
    }
}

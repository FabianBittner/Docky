import Carbon.HIToolbox
import DockyCore

/// Meldet ein globales Tastenkürzel an. Die Carbon-Funktion ist öffentlich
/// und braucht im Gegensatz zum Mitlesen der Tastatur keine Berechtigung.
@MainActor
final class HotKeyCenter {
    var onPress: (() -> Void)?

    private var registration: EventHotKeyRef?
    private var registered: HotKey?
    private var handlerInstalled = false
    /// Unterscheidet die Kürzel; jede Instanz braucht eine eigene Nummer.
    private let id: UInt32

    init(id: UInt32 = 1) {
        self.id = id
    }

    /// `nil` meldet nur ab. Liefert `false`, wenn macOS das Kürzel ablehnt.
    @discardableResult
    func register(_ hotKey: HotKey?) -> Bool {
        if hotKey == registered, hotKey == nil || registration != nil { return true }
        if let registration { UnregisterEventHotKey(registration) }
        registration = nil
        registered = hotKey
        guard let hotKey else { return true }
        guard installHandler() else { return false }

        var modifiers = 0
        if hotKey.modifiers.contains(.control) { modifiers |= controlKey }
        if hotKey.modifiers.contains(.option) { modifiers |= optionKey }
        if hotKey.modifiers.contains(.shift) { modifiers |= shiftKey }
        if hotKey.modifiers.contains(.command) { modifiers |= cmdKey }
        let status = RegisterEventHotKey(
            UInt32(hotKey.keyCode),
            UInt32(modifiers),
            EventHotKeyID(signature: 0x444B_5921, id: id),
            GetApplicationEventTarget(),
            0,
            &registration
        )
        return status == noErr
    }

    private func installHandler() -> Bool {
        if handlerInstalled { return true }
        var event = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let userData else { return OSStatus(eventNotHandledErr) }
                var pressed = EventHotKeyID()
                guard GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed
                ) == noErr else { return OSStatus(eventNotHandledErr) }
                let number = pressed.id
                // Carbon ruft auf dem Haupt-Thread auf.
                return MainActor.assumeIsolated {
                    let center = Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
                    // Fremde Kürzel an die nächste Instanz weiterreichen.
                    guard number == center.id else { return OSStatus(eventNotHandledErr) }
                    center.onPress?()
                    return noErr
                }
            },
            1,
            &event,
            Unmanaged.passUnretained(self).toOpaque(),
            nil
        )
        handlerInstalled = status == noErr
        return handlerInstalled
    }
}

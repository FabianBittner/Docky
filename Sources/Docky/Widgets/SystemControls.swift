import AppKit
import ApplicationServices
import AudioToolbox
import CoreAudio
import DockyCore
import Observation

/// Lautstärke des Standardausgangs über CoreAudio.
enum OutputVolume {
    private static func device() -> AudioDeviceID? {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id
        )
        return status == noErr && id != 0 ? id : nil
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain
        )
    }

    private static func read<T>(_ selector: AudioObjectPropertySelector, _ initial: T) -> T? {
        guard let device = device() else { return nil }
        var address = address(selector)
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(device, &address, 0, nil, &size, $0)
        }
        return status == noErr ? value : nil
    }

    private static func write<T>(_ selector: AudioObjectPropertySelector, _ value: T) {
        guard let device = device() else { return }
        var address = address(selector)
        var value = value
        _ = withUnsafePointer(to: &value) {
            AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<T>.size), $0)
        }
    }

    /// `nil`, wenn das Gerät keine Lautstärke anbietet (etwa manche Bildschirme).
    static var volume: Double? {
        read(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(0)).map(Double.init)
    }

    static func set(volume: Double) {
        write(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(volume))
    }

    static var isMuted: Bool { read(kAudioDevicePropertyMute, UInt32(0)) == 1 }

    static func set(muted: Bool) { write(kAudioDevicePropertyMute, UInt32(muted ? 1 : 0)) }
}

/// Führt die Schnellschalter aus und hält ihren Zustand.
@MainActor @Observable
final class SystemControls {
    private(set) var volume: Double?
    private(set) var isMuted = false
    private(set) var isDark = false

    func refresh() {
        let volume = OutputVolume.volume, muted = OutputVolume.isMuted
        let dark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
        if self.volume != volume { self.volume = volume }
        if isMuted != muted { isMuted = muted }
        if isDark != dark { isDark = dark }
    }

    func perform(_ action: ToolAction, music: MusicService) {
        switch action {
        case .volumeDown, .volumeUp:
            guard let volume = OutputVolume.volume else { return NSSound.beep() }
            if action == .volumeUp, OutputVolume.isMuted { OutputVolume.set(muted: false) }
            OutputVolume.set(volume: VolumeStep.next(from: volume, up: action == .volumeUp))
        case .mute:
            OutputVolume.set(muted: !OutputVolume.isMuted)
        case .previous, .playPause, .next:
            if music.current == nil {
                // Verbinden nur auf ausdrücklichen Klick.
                if let source = MusicSource.allCases.first(where: { music.statuses[$0] == .needsPermission }) {
                    music.connect(source)
                }
                return
            }
            music.perform(action == .previous ? .previous : action == .next ? .next : .playPause)
        case .lockScreen: lockScreen()
        case .screenshot:
            NSWorkspace.shared.openApplication(
                at: URL(filePath: "/System/Applications/Utilities/Screenshot.app"),
                configuration: NSWorkspace.OpenConfiguration()
            )
        case .darkMode: toggleDarkMode()
        }
        refresh()
    }

    /// Sendet ⌃⌘Q; dafür braucht Docky die Bedienungshilfen.
    private func lockScreen() {
        guard AXIsProcessTrusted() else {
            Self.explain("tool.lock.permission", settings: "Privacy_Accessibility")
            return
        }
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: 12, keyDown: down)
            event?.flags = [.maskCommand, .maskControl]
            event?.post(tap: .cghidEventTap)
        }
    }

    private func toggleDarkMode() {
        let source = """
        tell application "System Events" to tell appearance preferences to set dark mode to not dark mode
        """
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        if error != nil { Self.explain("tool.darkMode.permission", settings: "Privacy_Automation") }
    }

    private static func explain(_ key: String, settings: String) {
        let alert = NSAlert()
        alert.messageText = String(localized: "tool.permission.title", bundle: .docky)
        alert.informativeText = Bundle.docky.localizedString(forKey: key, value: nil, table: nil)
        alert.addButton(withTitle: String(localized: "calendar.openSettings", bundle: .docky))
        alert.addButton(withTitle: String(localized: "common.cancel", bundle: .docky))
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(settings)") {
            NSWorkspace.shared.open(url)
        }
    }
}

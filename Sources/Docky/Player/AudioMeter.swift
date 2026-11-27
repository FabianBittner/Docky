import AppKit
import DockyCore
import Observation

/// Der geglättete Pegel, solange ihn jemand braucht.
@MainActor @Observable
final class AudioMeter {
    private(set) var level = 0.0
    /// Der Abgriff ließ sich nicht anlegen.
    private(set) var failed = false
    /// Seit einer Weile nur Stille, obwohl er läuft – meist fehlt die Berechtigung.
    private(set) var isSilent = false

    @ObservationIgnored private var tap: AudioTap?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastSound = Date()
    @ObservationIgnored private var users: Set<String> = []

    func use(_ user: String, _ wanted: Bool) {
        if wanted { users.insert(user) } else { users.remove(user) }
        users.isEmpty ? stop() : start()
    }

    private func start() {
        guard tap == nil, !failed else { return }
        // Ohne Begründung im Info.plist (z. B. `swift run`) bliebe der Ton stumm.
        guard Bundle.main.object(forInfoDictionaryKey: "NSAudioCaptureUsageDescription") != nil,
              let tap = AudioTap()
        else {
            failed = true
            return
        }
        self.tap = tap
        lastSound = Date()
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        tap = nil
        level = 0
        failed = false
        isSilent = false
    }

    private func tick() {
        guard let tap else { return }
        let rms = tap.rms
        if rms > 0.000_1 { lastSound = Date() }
        let silent = Date().timeIntervalSince(lastSound) > 6
        if silent != isSilent { isSilent = silent }
        var next = AudioLevel.smoothed(level, toward: AudioLevel.normalized(rms: rms), elapsed: 1.0 / 30)
        if next < 0.005 { next = 0 }
        // Bei Stille nichts neu zeichnen.
        if next != level { level = next }
    }

    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}

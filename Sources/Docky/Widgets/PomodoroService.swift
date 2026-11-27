import AppKit
import DockyCore
import Foundation
import Observation

/// Führt die Pomodoro-Sitzung, auch bei verstecktem Dock, und legt sie auf die Platte.
@MainActor @Observable
final class PomodoroService {
    private(set) var session: PomodoroSession
    /// Läuft die Uhr, ändert sich dieser Wert jede Sekunde.
    private(set) var now = Date()

    @ObservationIgnored var settings: () -> PomodoroSettings = { PomodoroSettings() }
    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private var ticker: Foundation.Timer?

    init(fileURL: URL) {
        self.fileURL = fileURL
        session = (try? JSONDecoder().decode(PomodoroSession.self, from: Data(contentsOf: fileURL)))
            ?? PomodoroSession()
        schedule()
    }

    var currentSettings: PomodoroSettings { settings() }
    var remaining: TimeInterval { session.remaining(currentSettings, now: now) }
    var progress: Double { session.progress(currentSettings, now: now) }

    func perform(_ command: PomodoroCommand) {
        now = Date()
        session.advance(settings: currentSettings, now: now)
        session.perform(command, settings: currentSettings, now: now)
        save()
        schedule()
    }

    private func schedule() {
        ticker?.invalidate()
        ticker = nil
        guard session.isRunning else { return }
        let timer = Foundation.Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.2
        // Auch während Menüs und beim Ziehen.
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func tick() {
        now = Date()
        var next = session
        guard next.advance(settings: currentSettings, now: now) != nil else { return }
        session = next
        save()
        schedule()
        playSound()
    }

    func playSound() {
        let settings = currentSettings
        guard settings.playsSound, let sound = NSSound(named: "Glass") else { return }
        sound.volume = Float(settings.volume)
        sound.play()
    }

    private func save() {
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? JSONEncoder().encode(session).write(to: fileURL, options: .atomic)
    }

    static func title(_ phase: PomodoroPhase) -> String {
        switch phase {
        case .focus: String(localized: "pomodoro.focus", bundle: .docky)
        case .shortBreak: String(localized: "pomodoro.shortBreak", bundle: .docky)
        case .longBreak: String(localized: "pomodoro.longBreak", bundle: .docky)
        }
    }
}

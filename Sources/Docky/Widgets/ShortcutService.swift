import DockyCore
import Foundation
import Observation

/// Startet Kurzbefehle über das Programm `shortcuts` von macOS, nur auf Klick.
@MainActor @Observable
final class ShortcutService {
    enum Phase: Equatable { case running, done, failed }

    /// Je Kurzbefehl, was gerade oder zuletzt geschah; verschwindet nach kurzer Zeit.
    private(set) var phases: [String: Phase] = [:]
    /// `nil`, solange nicht gelesen wurde.
    private(set) var names: [String]?
    private(set) var listFailed = false

    @ObservationIgnored private let runner: any CommandRunner

    init(runner: any CommandRunner = ProcessCommandRunner()) {
        self.runner = runner
    }

    func run(_ name: String) {
        // Ein zweiter Klick startet keinen zweiten Lauf.
        guard phases[name] != .running else { return }
        phases[name] = .running
        Task {
            let result = try? await runner.run(ShortcutsTool.run(name))
            let phase: Phase = result?.status == 0 ? .done : .failed
            phases[name] = phase
            try? await Task.sleep(for: .seconds(phase == .done ? 2 : 5))
            if phases[name] == phase { phases[name] = nil }
        }
    }

    /// Für die Auswahl im Bearbeiten-Fenster.
    func loadNames() async {
        guard let result = try? await runner.run(ShortcutsTool.list), result.status == 0 else {
            if !Task.isCancelled { listFailed = true }
            return
        }
        listFailed = false
        names = ShortcutsTool.names(from: result.output)
    }
}

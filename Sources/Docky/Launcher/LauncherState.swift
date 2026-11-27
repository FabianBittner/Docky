import AppKit
import DockyCore
import Observation

/// Was der geöffnete Launcher zeigt; kein `@State`, siehe CLAUDE.md.
@MainActor @Observable
final class LauncherState {
    @ObservationIgnored let model: AppModel
    @ObservationIgnored var close: () -> Void = {}
    /// Höhe von Menüleiste bzw. Kameraaussparung.
    var topInset: CGFloat = 0

    init(model: AppModel) {
        self.model = model
    }

    /// Beim Öffnen.
    func prepare() {}

    /// Esc: erst Untergeordnetes schließen, dann den Launcher.
    func cancel() { close() }
}

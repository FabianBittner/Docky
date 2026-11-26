import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private(set) lazy var settings = SettingsWindow(model: model)
    private var dockController: DockController?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Auch ohne .app-Bundle (swift run) kein Dock-Symbol zeigen.
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        dockController = DockController(model: model)
    }

    /// Die laufende App wurde erneut geöffnet (Finder, Spotlight, `open`).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        settings.show()
        return false
    }

    func resetDockPosition() {
        dockController?.resetPositionAndShow()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.flush()
    }
}

import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var dockController: DockController?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Auch ohne .app-Bundle (swift run) kein Dock-Symbol zeigen.
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        dockController = DockController(model: model)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.flush()
    }
}

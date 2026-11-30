import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private(set) lazy var settings = SettingsWindow(model: model)
    private(set) lazy var widgets = WidgetWindows(model: model)
    private var docks: DockManager?
    private var launcher: LauncherController?
    private var notch: NotchController?
    private var player: PlayerController?
    private var appleDock: AppleDockController?
    private var signalSources: [any DispatchSourceSignal] = []

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Auch ohne .app-Bundle (swift run) kein Dock-Symbol zeigen.
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let appleDock = AppleDockController(model: model)
        self.appleDock = appleDock
        model.appleDock = appleDock
        docks = DockManager(
            model: model,
            appleDock: appleDock,
            showSettings: { [weak self] in self?.settings.show() },
            widgets: widgets,
            showLauncher: { [weak self] in self?.launcher?.toggle() },
            notchExpandedFrames: { [weak self] in self?.notch?.expandedFrames ?? [] }
        )
        launcher = LauncherController(model: model)
        let player = PlayerController(model: model)
        self.player = player
        model.showPlayer = { [weak player] in player?.open() }
        notch = NotchController(model: model)
        terminateOnSignals()
        model.updates.start()
    }

    /// Auch bei `kill` oder Ctrl+C regulär beenden, damit das Apple-Dock zurückgesetzt wird.
    private func terminateOnSignals() {
        for number in [SIGTERM, SIGINT, SIGHUP] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler {
                MainActor.assumeIsolated { NSApp.terminate(nil) }
            }
            source.resume()
            signalSources.append(source)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        appleDock?.restoreForTermination()
        return .terminateNow
    }

    /// Die laufende App wurde erneut geöffnet (Finder, Spotlight, `open`).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        settings.show()
        return false
    }

    func showClipboard() {
        docks?.showClipboard()
    }

    func showLauncher() {
        launcher?.open()
    }

    func resetDockPosition() {
        docks?.resetPositionAndShow()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.flush()
        // Bricht Suche und Bau ab. Der Helfer für den Tausch läuft weiter.
        model.updates.cancel()
    }
}

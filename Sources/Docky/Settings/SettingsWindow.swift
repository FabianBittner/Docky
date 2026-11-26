import AppKit
import SwiftUI

/// Das Einstellungsfenster. Ein eigenes `NSWindow`, weil es sich auch aus dem `AppDelegate`
/// öffnen lassen muss; eine SwiftUI-`Window`-Szene geht nur aus einer View heraus auf.
@MainActor
final class SettingsWindow {
    private let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) {
        self.model = model
    }

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(
            rootView: SettingsView(model: model)
        ))
        window.title = String(localized: "settings.title", bundle: .docky)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}

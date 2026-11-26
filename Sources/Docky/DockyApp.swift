import SwiftUI

@main
struct DockyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra(
            String(localized: "app.name", bundle: .docky),
            systemImage: "menubar.dock.rectangle"
        ) {
            MenuBarContent(model: appDelegate.model)
        }

        Window(String(localized: "settings.title", bundle: .docky), id: SettingsView.windowID) {
            SettingsView(model: appDelegate.model)
        }
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .windowResizability(.contentSize)
    }
}

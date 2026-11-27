import SwiftUI

@main
struct DockyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra(
            String(localized: "app.name", bundle: .docky),
            systemImage: "menubar.dock.rectangle"
        ) {
            MenuBarContent(
                model: appDelegate.model,
                showSettings: { appDelegate.settings.show() },
                showWidgets: { appDelegate.widgets.showGallery() },
                showClipboard: { appDelegate.showClipboard() },
                showLauncher: { appDelegate.showLauncher() },
                resetPosition: { appDelegate.resetDockPosition() }
            )
        }
    }
}

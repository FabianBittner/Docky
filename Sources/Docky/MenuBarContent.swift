import SwiftUI

struct MenuBarContent: View {
    @Bindable var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Toggle(isOn: $model.document.settings.dockEnabled) {
            Text("menu.dockEnabled", bundle: .docky)
        }
        Divider()
        Button {
            openWindow(id: SettingsView.windowID)
            NSApp.activate()
        } label: {
            Text("menu.settings", bundle: .docky)
        }
        .keyboardShortcut(",")
        Divider()
        Button {
            NSApp.terminate(nil)
        } label: {
            Text("menu.quit", bundle: .docky)
        }
        .keyboardShortcut("q")
    }
}

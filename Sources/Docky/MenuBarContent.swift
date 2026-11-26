import SwiftUI

struct MenuBarContent: View {
    @Bindable var model: AppModel
    let showSettings: () -> Void

    var body: some View {
        Toggle(isOn: $model.document.settings.dockEnabled) {
            Text("menu.dockEnabled", bundle: .docky)
        }
        Divider()
        Button {
            showSettings()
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

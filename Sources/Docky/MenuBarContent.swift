import SwiftUI

struct MenuBarContent: View {
    @Bindable var model: AppModel
    let showSettings: () -> Void
    let showWidgets: () -> Void
    let showClipboard: () -> Void
    let showLauncher: () -> Void
    let resetPosition: () -> Void

    var body: some View {
        Toggle(isOn: $model.document.primaryBar.settings.enabled) {
            Text("menu.dockEnabled", bundle: .docky)
        }
        if model.appleDockError != nil {
            Button {
                model.appleDock?.retry()
            } label: {
                Text("menu.appleDockRetry", bundle: .docky)
            }
        }
        if model.document.primaryBar.settings.mode == .floating {
            Button {
                resetPosition()
            } label: {
                Text("menu.resetPosition", bundle: .docky)
            }
        }
        Divider()
        Button {
            showLauncher()
        } label: {
            Text("menu.launcher", bundle: .docky)
        }
        .disabled(!model.document.settings.launcher.isEnabled)
        Button {
            model.showPlayer()
        } label: {
            Text("menu.player", bundle: .docky)
        }
        Button {
            showClipboard()
        } label: {
            Text("menu.clipboard", bundle: .docky)
        }
        Button {
            showWidgets()
        } label: {
            Text("menu.widgets", bundle: .docky)
        }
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

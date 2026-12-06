import SwiftUI

struct GeneralTab: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Toggle(isOn: $model.document.primaryBar.settings.enabled) {
                Text("menu.dockEnabled", bundle: .docky)
            }

            let login = model.loginItem
            Toggle(isOn: Binding(get: { login.isEnabled }, set: { login.set($0) })) {
                Text("general.launchAtLogin", bundle: .docky)
            }
            if login.needsApproval {
                Text("general.launchAtLogin.approval", bundle: .docky)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button {
                    login.openSystemSettings()
                } label: {
                    Text("general.launchAtLogin.open", bundle: .docky)
                }
            }
            if let message = login.errorMessage {
                Label {
                    Text(verbatim: message).textSelection(.enabled)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
            }

            LabeledContent {
                HotKeyRecorder(model: model)
            } label: {
                Text("general.hotKey", bundle: .docky)
            }

            if model.hotKeyUnavailable {
                Label {
                    Text("general.hotKey.unavailable", bundle: .docky)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { model.loginItem.refresh() }
    }
}

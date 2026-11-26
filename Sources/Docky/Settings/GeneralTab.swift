import SwiftUI

struct GeneralTab: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Toggle(isOn: $model.document.settings.dockEnabled) {
                Text("menu.dockEnabled", bundle: .docky)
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
    }
}

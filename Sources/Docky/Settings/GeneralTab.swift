import SwiftUI

struct GeneralTab: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Toggle(isOn: $model.document.settings.dockEnabled) {
                Text("menu.dockEnabled", bundle: .docky)
            }
        }
        .formStyle(.grouped)
    }
}

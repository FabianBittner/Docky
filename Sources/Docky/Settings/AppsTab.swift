import DockyCore
import SwiftUI

struct AppsTab: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Picker(selection: $model.document.settings.runningApps) {
                ForEach(RunningAppsDisplay.allCases, id: \.self) { display in
                    title(for: display).tag(display)
                }
            } label: {
                Text("apps.running", bundle: .docky)
            }
            .pickerStyle(.inline)

            Toggle(isOn: $model.document.primaryBar.settings.showLabels) {
                Text("apps.showLabels", bundle: .docky)
            }

            Button {
                AppActions.chooseApps(for: model)
            } label: {
                Text("menu.addApp", bundle: .docky)
            }
        }
        .formStyle(.grouped)
    }

    private func title(for display: RunningAppsDisplay) -> Text {
        switch display {
        case .inDock: Text("apps.running.inDock", bundle: .docky)
        case .folder: Text("apps.running.folder", bundle: .docky)
        case .off: Text("apps.running.off", bundle: .docky)
        }
    }
}

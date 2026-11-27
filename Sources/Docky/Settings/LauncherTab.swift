import DockyCore
import SwiftUI

struct LauncherTab: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            let settings = $model.document.settings.launcher
            Section {
                Toggle(isOn: settings.isEnabled) { Text("launcher.enabled", bundle: .docky) }
                Toggle(isOn: settings.hotKeyEnabled) { Text("launcher.hotKeyEnabled", bundle: .docky) }
                if settings.wrappedValue.hotKeyEnabled {
                    LabeledContent {
                        HotKeyRecorder(model: model, hotKey: \.launcher.hotKey, standard: LauncherSettings.defaultHotKey)
                    } label: {
                        Text("general.hotKey", bundle: .docky)
                    }
                    if model.launcherHotKeyUnavailable {
                        Label { Text("general.hotKey.unavailable", bundle: .docky) } icon: {
                            Image(systemName: "exclamationmark.triangle")
                        }
                    }
                    Text("launcher.hotKey.hint", bundle: .docky).font(.caption).foregroundStyle(.secondary)
                }
                Picker(selection: settings.corner) {
                    ForEach(ScreenCorner.allCases, id: \.self) { corner in
                        Text(verbatim: AppearanceTab.name("corner.\(corner.rawValue)")).tag(corner)
                    }
                } label: {
                    Text("launcher.corner", bundle: .docky)
                }
            } footer: {
                Text("launcher.gesture.hint", bundle: .docky)
            }
        }
        .formStyle(.grouped)
    }
}

import AppKit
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
            Section {
                Picker(selection: settings.folderColumns) {
                    ForEach(Array(LauncherSettings.folderColumnsRange), id: \.self) { Text(verbatim: "\($0)").tag($0) }
                } label: {
                    Text("launcher.folderColumns", bundle: .docky)
                }
                Picker(selection: settings.folderRows) {
                    ForEach(Array(LauncherSettings.folderRowsRange), id: \.self) { Text(verbatim: "\($0)").tag($0) }
                } label: {
                    Text("launcher.folderRows", bundle: .docky)
                }
            } header: {
                Text("launcher.folderGrid", bundle: .docky)
            }
            Section {
                ForEach(settings.wrappedValue.extraFolders, id: \.self) { path in
                    LabeledContent {
                        Button {
                            model.document.settings.launcher.extraFolders.removeAll { $0 == path }
                        } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                    } label: {
                        Text(verbatim: path).truncationMode(.middle)
                    }
                }
                Button { addFolder() } label: { Text("launcher.addAppFolder", bundle: .docky) }
            } header: {
                Text("launcher.appFolders", bundle: .docky)
            }
        }
        .formStyle(.grouped)
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            let path = url.path(percentEncoded: false)
            if !model.document.settings.launcher.extraFolders.contains(path) {
                model.document.settings.launcher.extraFolders.append(path)
            }
        }
    }
}

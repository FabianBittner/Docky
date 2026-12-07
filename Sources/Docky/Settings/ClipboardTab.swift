import AppKit
import DockyCore
import SwiftUI
import UniformTypeIdentifiers

struct ClipboardTab: View {
    @Bindable var model: AppModel

    private var settings: ClipboardSettings { model.document.settings.clipboard }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $model.document.settings.clipboard.isEnabled) {
                    Text("clipboard.settings.enabled", bundle: .docky)
                }
                LabeledContent {
                    HotKeyRecorder(
                        model: model, hotKey: \.settings.clipboard.hotKey,
                        standard: ClipboardSettings.defaultHotKey
                    )
                } label: {
                    Text("clipboard.settings.hotKey", bundle: .docky)
                }
                if model.clipboardHotKeyUnavailable {
                    Label {
                        Text("general.hotKey.unavailable", bundle: .docky)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle")
                    }
                }
                HotKeyConflictNotice(model: model, owner: .clipboard)
                Picker(selection: $model.document.settings.clipboard.limit) {
                    ForEach(Array(Set([50, 100, 200, 500, 1000, settings.limit])).sorted(), id: \.self) {
                        Text(verbatim: "\($0)").tag($0)
                    }
                } label: {
                    Text("clipboard.settings.limit", bundle: .docky)
                }
                Button {
                    model.widgets.clipboard.confirmRemoveAll()
                } label: {
                    Text("clipboard.clear", bundle: .docky)
                }
                .disabled(model.widgets.clipboard.history.entries.isEmpty)
            } footer: {
                Text("clipboard.settings.privacy", bundle: .docky)
            }
            Section {
                ForEach(settings.excludedApps, id: \.self) { bundleID in
                    LabeledContent {
                        Button {
                            model.document.settings.clipboard.excludedApps.removeAll { $0 == bundleID }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .accessibilityLabel(Text("clipboard.settings.removeApp", bundle: .docky))
                    } label: {
                        Text(verbatim: name(of: bundleID))
                    }
                }
                Button {
                    addExcludedApps()
                } label: {
                    Text("menu.addApp", bundle: .docky)
                }
            } header: {
                Text("clipboard.settings.excluded", bundle: .docky)
            }
            Section {
                LabeledContent {
                    Text(verbatim: ScreenshotFolder.url(settings.screenshotFolder).path(percentEncoded: false))
                        .lineLimit(1).truncationMode(.middle)
                } label: {
                    Text("clipboard.settings.screenshots", bundle: .docky)
                }
                HStack {
                    Button {
                        chooseFolder()
                    } label: {
                        Text("panel.choose", bundle: .docky)
                    }
                    Button {
                        model.document.settings.clipboard.screenshotFolder = nil
                    } label: {
                        Text("general.hotKey.reset", bundle: .docky)
                    }
                    .disabled(settings.screenshotFolder == nil)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func name(of bundleID: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            .map { AppActions.name(path: $0.path(percentEncoded: false)) } ?? bundleID
    }

    private func addExcludedApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.directoryURL = SystemActions.applicationsURL
        panel.prompt = String(localized: "panel.add", bundle: .docky)
        guard panel.runModal() == .OK else { return }
        let new = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
            .filter { !settings.excludedApps.contains($0) }
        model.document.settings.clipboard.excludedApps += new
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = String(localized: "panel.choose", bundle: .docky)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.document.settings.clipboard.screenshotFolder = url.path(percentEncoded: false)
    }
}

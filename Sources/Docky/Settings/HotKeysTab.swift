import DockyCore
import SwiftUI

/// Alle Tastenkürzel an einer Stelle, damit Überschneidungen auffallen.
struct HotKeysTab: View {
    @Bindable var model: AppModel

    var body: some View {
        SettingsPage(tab: .hotKeys) {
            Section {
                Toggle(isOn: $model.document.settings.allBarsHotKeyEnabled) {
                    Text("general.allBarsHotKey", bundle: .docky)
                }
                if model.document.settings.allBarsHotKeyEnabled {
                    recorder(
                        \.settings.allBarsHotKey, standard: DockySettings.defaultAllBarsHotKey,
                        unavailable: model.allBarsHotKeyUnavailable, owner: .allBars
                    )
                }
                ForEach(Array(model.document.bars.enumerated()), id: \.element.id) { index, bar in
                    Toggle(isOn: Binding(
                        get: { model.document.bar(id: bar.id)?.settings.hotKeyEnabled ?? false },
                        set: { on in model.document.updateBar(id: bar.id) { $0.settings.hotKeyEnabled = on } }
                    )) {
                        Text("hotKeys.bar \(BarName.string(bar, index: index))", bundle: .docky)
                    }
                    if bar.settings.hotKeyEnabled {
                        recorder(
                            \.[hotKeyOf: bar.id], standard: HotKey.defaultToggleDock,
                            unavailable: model.unavailableBarHotKeys.contains(bar.id), owner: .bar(bar.id)
                        )
                    }
                }
            } header: {
                Text("hotKeys.section.bars", bundle: .docky)
            } footer: {
                Footnote("hotKeys.bars.hint")
            }

            Section {
                Toggle(isOn: $model.document.settings.launcher.hotKeyEnabled) {
                    Text("hotKeys.launcher", bundle: .docky)
                }
                if model.document.settings.launcher.hotKeyEnabled {
                    recorder(
                        \.settings.launcher.hotKey, standard: LauncherSettings.defaultHotKey,
                        unavailable: model.launcherHotKeyUnavailable, owner: .launcher
                    )
                }
                LabeledContent {
                    HotKeyRecorder(
                        model: model, hotKey: \.settings.clipboard.hotKey, standard: ClipboardSettings.defaultHotKey
                    )
                } label: {
                    Text("clipboard.settings.hotKey", bundle: .docky)
                }
                if model.clipboardHotKeyUnavailable { WarningRow("general.hotKey.unavailable") }
                HotKeyConflictNotice(model: model, owner: .clipboard)
            } header: {
                Text("hotKeys.section.features", bundle: .docky)
            } footer: {
                Footnote("launcher.hotKey.hint")
            }
        }
    }

    @ViewBuilder private func recorder(
        _ hotKey: WritableKeyPath<DockyDocument, HotKey>, standard: HotKey, unavailable: Bool, owner: HotKeyOwner
    ) -> some View {
        LabeledContent {
            HotKeyRecorder(model: model, hotKey: hotKey, standard: standard)
        } label: {
            Text("hotKeys.keys", bundle: .docky).foregroundStyle(.secondary)
        }
        if unavailable { WarningRow("general.hotKey.unavailable") }
        HotKeyConflictNotice(model: model, owner: owner)
    }
}

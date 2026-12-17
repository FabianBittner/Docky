import DockyCore
import SwiftUI

struct GeneralTab: View {
    @Bindable var model: AppModel

    var body: some View {
        SettingsPage(tab: .general) {
            Section {
                let login = model.loginItem
                Toggle(isOn: Binding(get: { login.isEnabled }, set: { login.set($0) })) {
                    Text("general.launchAtLogin", bundle: .docky)
                }
                if login.needsApproval {
                    RowHint("general.launchAtLogin.approval")
                    Button {
                        login.openSystemSettings()
                    } label: {
                        Text("general.launchAtLogin.open", bundle: .docky)
                    }
                }
                if let message = login.errorMessage {
                    WarningRow(verbatim: message)
                }
            } header: {
                Text("general.section.start", bundle: .docky)
            }

            Section {
                FeatureRow(tab: .dock, isOn: barsEnabled) { model.settingsTab = .dock }
                FeatureRow(tab: .launcher, isOn: $model.document.settings.launcher.isEnabled) {
                    model.settingsTab = .launcher
                }
                FeatureRow(tab: .notch, isOn: $model.document.settings.notch.isEnabled) {
                    model.settingsTab = .notch
                }
                FeatureRow(tab: .clipboard, isOn: $model.document.settings.clipboard.isEnabled) {
                    model.settingsTab = .clipboard
                }
                FeatureRow(tab: .wallpaper, isOn: $model.document.settings.wallpaper.isActive) {
                    model.settingsTab = .wallpaper
                }
            } header: {
                Text("general.section.features", bundle: .docky)
            } footer: {
                Footnote("general.features.hint")
            }
        }
        .onAppear { model.loginItem.refresh() }
    }

    /// An, solange eine Leiste an ist; schaltet alle zusammen.
    private var barsEnabled: Binding<Bool> {
        Binding(
            get: { model.document.bars.contains { $0.settings.enabled } },
            set: { on in
                for bar in model.document.bars {
                    model.document.updateBar(id: bar.id) { $0.settings.enabled = on }
                }
            }
        )
    }
}

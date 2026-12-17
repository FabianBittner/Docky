import DockyCore
import SwiftUI

struct AppleDockTab: View {
    @Bindable var model: AppModel

    var body: some View {
        let settings = model.document.settings
        let hasFloatingBar = model.document.bars.contains { $0.settings.mode == .floating }
        SettingsPage(tab: .appleDock) {
            Section {
                Picker(selection: $model.document.settings.appleDock) {
                    ForEach(AppleDockMode.allCases, id: \.self) { mode in
                        title(for: mode).tag(mode)
                    }
                } label: {
                    Text("appleDock.mode", bundle: .docky)
                }
                .pickerStyle(.radioGroup)
            } header: {
                Text("appleDock.mode", bundle: .docky)
            } footer: {
                Footnote("appleDock.restartHint")
            }

            Section {
                if hasFloatingBar {
                    Toggle(isOn: $model.document.settings.showWithAppleDock) {
                        Text("appleDock.showWith", bundle: .docky)
                        Text("appleDock.showWith.hint", bundle: .docky)
                    }
                    .disabled(settings.appleDock == .suppressed)
                }

                Toggle(isOn: Binding(
                    get: { model.document.settings.importsAppleDockApps },
                    set: { model.appleDock?.setImportsApps($0) }
                )) {
                    Text("appleDock.import", bundle: .docky)
                    Text("appleDock.import.hint", bundle: .docky)
                }

                if let error = model.appleDockError {
                    WarningRow(verbatim: error)
                    Button {
                        model.appleDock?.retry()
                    } label: {
                        Text("appleDock.retry", bundle: .docky)
                    }
                }
            } header: {
                Text("appleDock.section.together", bundle: .docky)
            }
        }
    }

    private func title(for mode: AppleDockMode) -> Text {
        switch mode {
        case .parallel: Text("appleDock.mode.parallel", bundle: .docky)
        case .autoHide: Text("appleDock.mode.autoHide", bundle: .docky)
        case .suppressed: Text("appleDock.mode.suppressed", bundle: .docky)
        }
    }
}

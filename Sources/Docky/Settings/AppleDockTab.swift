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

                if model.document.bars.count > 1 {
                    Picker(selection: Binding(
                        get: { importTarget },
                        set: { model.appleDock?.setImportTarget($0) }
                    )) {
                        Text("appleDock.import.allBars", bundle: .docky).tag(BarTarget.all)
                        ForEach(Array(model.document.bars.enumerated()), id: \.element.id) { index, bar in
                            BarName(bar: bar, index: index).tag(BarTarget.bar(bar.id))
                        }
                    } label: {
                        Text("appleDock.import.target", bundle: .docky)
                    }
                    .disabled(!settings.importsAppleDockApps)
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

    /// Eine gelöschte Leiste fällt auf „alle“ zurück.
    private var importTarget: BarTarget {
        if case let .bar(id) = model.document.settings.appleDockImportTarget,
           model.document.bars.contains(where: { $0.id == id }) {
            return .bar(id)
        }
        return .all
    }

    private func title(for mode: AppleDockMode) -> Text {
        switch mode {
        case .parallel: Text("appleDock.mode.parallel", bundle: .docky)
        case .autoHide: Text("appleDock.mode.autoHide", bundle: .docky)
        case .suppressed: Text("appleDock.mode.suppressed", bundle: .docky)
        }
    }
}

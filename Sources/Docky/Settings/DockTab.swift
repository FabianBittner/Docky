import DockyCore
import SwiftUI

struct DockTab: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Picker(selection: $model.document.settings.mode) {
                Text("dock.mode.edge", bundle: .docky).tag(DockMode.edge)
                Text("dock.mode.floating", bundle: .docky).tag(DockMode.floating)
            } label: {
                Text("dock.mode", bundle: .docky)
            }

            Picker(selection: $model.document.settings.theme) {
                Text("dock.theme.dark", bundle: .docky).tag(DockTheme.dark)
                Text("dock.theme.system", bundle: .docky).tag(DockTheme.system)
            } label: {
                Text("dock.theme", bundle: .docky)
            }

            Picker(selection: $model.document.settings.position) {
                ForEach(DockPosition.allCases, id: \.self) { position in
                    title(for: position).tag(position)
                }
            } label: {
                Text("dock.position", bundle: .docky)
            }
            .pickerStyle(.segmented)

            LabeledContent {
                HStack {
                    // Ohne `step`, sonst zeichnet macOS für jeden Wert eine Markierung.
                    Slider(value: iconSize, in: DockySettings.iconSizeRange) {
                        Text("dock.iconSize", bundle: .docky)
                    }
                    .labelsHidden()
                    Text(verbatim: "\(Int(model.document.settings.iconSize))")
                        .monospacedDigit()
                        .frame(width: 48, alignment: .trailing)
                }
            } label: {
                Text("dock.iconSize", bundle: .docky)
            }

            Toggle(isOn: $model.document.settings.autoFit) {
                Text("dock.autoFit", bundle: .docky)
            }

            LabeledContent {
                HStack {
                    Slider(value: maxLengthPercent, in: percentRange) {
                        Text("dock.maxLength", bundle: .docky)
                    }
                    .labelsHidden()
                    Text(verbatim: "\(Int(maxLengthPercent.wrappedValue)) %")
                        .monospacedDigit()
                        .frame(width: 48, alignment: .trailing)
                }
            } label: {
                Text("dock.maxLength", bundle: .docky)
            }

            LabeledContent {
                HStack {
                    Slider(value: bottomMargin, in: DockySettings.bottomMarginRange) {
                        Text("dock.bottomMargin", bundle: .docky)
                    }
                    .labelsHidden()
                    Text(verbatim: "\(Int(model.document.settings.bottomMargin))")
                        .monospacedDigit()
                        .frame(width: 48, alignment: .trailing)
                }
            } label: {
                Text("dock.bottomMargin", bundle: .docky)
            }
            .disabled(model.document.settings.mode == .floating)

            Button {
                model.document.items.append(DockItem(kind: .separator))
            } label: {
                Text("menu.addSeparator", bundle: .docky)
            }
        }
        .formStyle(.grouped)
    }

    /// Nur ganze Punktwerte.
    private var iconSize: Binding<Double> {
        Binding(
            get: { model.document.settings.iconSize },
            set: { model.document.settings.iconSize = $0.rounded() }
        )
    }

    private var percentRange: ClosedRange<Double> {
        DockySettings.maxLengthRange.lowerBound * 100...DockySettings.maxLengthRange.upperBound * 100
    }

    private var maxLengthPercent: Binding<Double> {
        Binding(
            get: { (model.document.settings.maxLength * 100).rounded() },
            set: { model.document.settings.maxLength = $0.rounded() / 100 }
        )
    }

    private var bottomMargin: Binding<Double> {
        Binding(
            get: { model.document.settings.bottomMargin },
            set: { model.document.settings.bottomMargin = $0.rounded() }
        )
    }

    private func title(for position: DockPosition) -> Text {
        switch position {
        case .bottom: Text("dock.position.bottom", bundle: .docky)
        case .left: Text("dock.position.left", bundle: .docky)
        case .right: Text("dock.position.right", bundle: .docky)
        }
    }
}

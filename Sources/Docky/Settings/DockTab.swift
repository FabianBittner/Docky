import DockyCore
import SwiftUI

struct DockTab: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Picker(selection: $model.document.primaryBar.settings.mode) {
                Text("dock.mode.edge", bundle: .docky).tag(DockMode.edge)
                Text("dock.mode.floating", bundle: .docky).tag(DockMode.floating)
            } label: {
                Text("dock.mode", bundle: .docky)
            }

            Picker(selection: $model.document.primaryBar.settings.position) {
                ForEach(DockPosition.allCases, id: \.self) { position in
                    title(for: position).tag(position)
                }
            } label: {
                Text("dock.position", bundle: .docky)
            }
            .pickerStyle(.segmented)
            if model.document.primaryBar.settings.position != .bottom {
                Text("dock.position.hint", bundle: .docky).font(.caption).foregroundStyle(.secondary)
            }

            LabeledContent {
                HStack {
                    // Ohne `step`, sonst zeichnet macOS für jeden Wert eine Markierung.
                    Slider(value: iconSize, in: DockBarSettings.iconSizeRange) {
                        Text("dock.iconSize", bundle: .docky)
                    }
                    .labelsHidden()
                    Text(verbatim: "\(Int(model.document.primaryBar.settings.iconSize))")
                        .monospacedDigit()
                        .frame(width: 48, alignment: .trailing)
                }
            } label: {
                Text("dock.iconSize", bundle: .docky)
            }

            Toggle(isOn: $model.document.primaryBar.settings.autoFit) {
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
                    Slider(value: bottomMargin, in: DockBarSettings.bottomMarginRange) {
                        Text("dock.bottomMargin", bundle: .docky)
                    }
                    .labelsHidden()
                    Text(verbatim: "\(Int(model.document.primaryBar.settings.bottomMargin))")
                        .monospacedDigit()
                        .frame(width: 48, alignment: .trailing)
                }
            } label: {
                Text("dock.bottomMargin", bundle: .docky)
            }
            .disabled(model.document.primaryBar.settings.mode == .floating)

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
            get: { model.document.primaryBar.settings.iconSize },
            set: { model.document.primaryBar.settings.iconSize = $0.rounded() }
        )
    }

    private var percentRange: ClosedRange<Double> {
        DockBarSettings.maxLengthRange.lowerBound * 100...DockBarSettings.maxLengthRange.upperBound * 100
    }

    private var maxLengthPercent: Binding<Double> {
        Binding(
            get: { (model.document.primaryBar.settings.maxLength * 100).rounded() },
            set: { model.document.primaryBar.settings.maxLength = $0.rounded() / 100 }
        )
    }

    private var bottomMargin: Binding<Double> {
        Binding(
            get: { model.document.primaryBar.settings.bottomMargin },
            set: { model.document.primaryBar.settings.bottomMargin = $0.rounded() }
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

import DockyCore
import SwiftUI

struct DockTab: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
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
                        .frame(width: 32, alignment: .trailing)
                }
            } label: {
                Text("dock.iconSize", bundle: .docky)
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

    private func title(for position: DockPosition) -> Text {
        switch position {
        case .bottom: Text("dock.position.bottom", bundle: .docky)
        case .left: Text("dock.position.left", bundle: .docky)
        case .right: Text("dock.position.right", bundle: .docky)
        }
    }
}

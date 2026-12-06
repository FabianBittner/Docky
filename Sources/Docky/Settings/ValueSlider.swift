import SwiftUI

/// Schieberegler mit Zahl rechts, wie im Dock-Tab. Nur ganze Werte.
struct ValueSlider: View {
    let title: LocalizedStringKey
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        LabeledContent {
            HStack {
                // Ohne `step`, sonst zeichnet macOS für jeden Wert eine Markierung.
                Slider(value: Binding(get: { value }, set: { value = $0.rounded() }), in: range) {
                    Text(title, bundle: .docky)
                }
                .labelsHidden()
                Text(verbatim: "\(Int(value))")
                    .monospacedDigit()
                    .frame(width: 48, alignment: .trailing)
            }
        } label: {
            Text(title, bundle: .docky)
        }
    }
}

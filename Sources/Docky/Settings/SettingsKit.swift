import DockyCore
import SwiftUI

// Bausteine aller Einstellungsseiten. Jede Seite ist eine `SettingsPage`: oben Symbol, Titel und ein
// Satz, wofür die Seite da ist; darunter Abschnitte mit Überschrift. Erklärungen stehen als
// `Footnote` unter dem Abschnitt oder als `RowHint` in der Zeile, Probleme als `WarningRow`.
// Schieberegler zeigen immer ihren Wert (`ValueSlider`).

/// Eine Seite der Einstellungen.
struct SettingsPage<Content: View>: View {
    let tab: SettingsTab
    @ViewBuilder let content: Content

    var body: some View {
        Form {
            Section { PageHeader(tab: tab) }
            content
        }
        .formStyle(.grouped)
    }
}

/// Symbol, Titel und Zweck einer Seite.
struct PageHeader: View {
    let tab: SettingsTab

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            IconTile(tab: tab, size: 44)
            VStack(alignment: .leading, spacing: 3) {
                tab.title.font(.title2.weight(.semibold))
                Text(tab.summary, bundle: .docky)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }
}

/// Farbiges Symbol wie in den Systemeinstellungen.
struct IconTile: View {
    let symbol: String
    let color: Color
    let size: CGFloat

    init(tab: SettingsTab, size: CGFloat) {
        symbol = tab.symbol
        color = tab.color
        self.size = size
    }

    init(symbol: String, color: Color, size: CGFloat) {
        self.symbol = symbol
        self.color = color
        self.size = size
    }

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
            .fill(color.gradient)
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)
    }
}

/// Erklärung unter einem Abschnitt, linksbündig wie der Abschnitt selbst.
struct Footnote: View {
    let key: LocalizedStringKey

    init(_ key: LocalizedStringKey) { self.key = key }

    var body: some View {
        Text(key, bundle: .docky)
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Erklärung als eigene Zeile in einem Abschnitt.
struct RowHint: View {
    let text: Text

    init(_ key: LocalizedStringKey) { text = Text(key, bundle: .docky) }
    init(verbatim: String) { text = Text(verbatim: verbatim) }

    var body: some View {
        text
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Ein Problem oder eine Einschränkung, die man beachten sollte.
struct WarningRow: View {
    let text: Text

    init(_ key: LocalizedStringKey) { text = Text(key, bundle: .docky) }
    init(_ text: Text) { self.text = text }
    init(verbatim: String) { text = Text(verbatim: verbatim) }

    var body: some View {
        Label {
            text.textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
        .font(.callout)
    }
}

/// Wie `ValueSlider` den Wert anzeigt.
enum SliderFormat {
    /// Ganze Zahl, auf ganze Werte gerundet.
    case number
    /// Ganze Zahl mit „pt“.
    case points
    /// 0…1 als Prozent.
    case percent

    func text(_ value: Double) -> String {
        switch self {
        case .number: "\(Int(value.rounded()))"
        case .points: "\(Int(value.rounded())) pt"
        case .percent: "\(Int((value * 100).rounded())) %"
        }
    }

    func snap(_ value: Double) -> Double {
        switch self {
        case .number, .points: value.rounded()
        case .percent: (value * 100).rounded() / 100
        }
    }
}

/// Schieberegler mit Titel links und Wert rechts.
struct ValueSlider: View {
    let title: Text
    @Binding var value: Double
    let range: ClosedRange<Double>
    var format = SliderFormat.number

    init(_ title: LocalizedStringKey, value: Binding<Double>, in range: ClosedRange<Double>, format: SliderFormat = .number) {
        self.title = Text(title, bundle: .docky)
        _value = value
        self.range = range
        self.format = format
    }

    init(title: LocalizedStringKey, value: Binding<Double>, range: ClosedRange<Double>) {
        self.init(title, value: value, in: range)
    }

    var body: some View {
        LabeledContent {
            HStack(spacing: 10) {
                // Ohne `step`, sonst zeichnet macOS für jeden Wert eine Markierung.
                Slider(value: Binding(get: { value }, set: { value = format.snap($0) }), in: range) { title }
                    .labelsHidden()
                Text(verbatim: format.text(value))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 54, alignment: .trailing)
            }
            .frame(minWidth: 240)
        } label: {
            title
        }
    }
}

/// Eine Wahl als Karten mit Bild, Titel und einem Satz Erklärung.
struct ChoiceCards<Value: Hashable>: View {
    struct Option {
        let value: Value
        let title: LocalizedStringKey
        let detail: LocalizedStringKey?
        let picture: AnyView
    }

    @Binding var selection: Value
    let options: [Option]
    var isEnabled: (Value) -> Bool = { _ in true }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                card(option)
            }
        }
        .padding(.vertical, 2)
    }

    private func card(_ option: Option) -> some View {
        let isSelected = option.value == selection
        let enabled = isEnabled(option.value)
        return Button {
            selection = option.value
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                option.picture
                    .frame(maxWidth: .infinity)
                    .frame(height: 62)
                    .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                HStack(spacing: 5) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    Text(option.title, bundle: .docky).font(.callout.weight(.medium))
                }
                if let detail = option.detail {
                    Text(detail, bundle: .docky)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator),
                        lineWidth: isSelected ? 2 : 1
                    )
            }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Eine Funktion zum Ein- und Ausschalten, mit Symbol, Erklärung und Weg zu ihrer Seite.
struct FeatureRow: View {
    let tab: SettingsTab
    @Binding var isOn: Bool
    let open: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            IconTile(tab: tab, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                tab.title
                Text(tab.summary, bundle: .docky)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Toggle(isOn: $isOn) { tab.title }
                .labelsHidden()
                .toggleStyle(.switch)
            Button(action: open) {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(.borderless)
            .help(Text("settings.openPage", bundle: .docky))
        }
    }
}

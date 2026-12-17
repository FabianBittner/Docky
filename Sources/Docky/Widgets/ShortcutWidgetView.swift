import AppKit
import DockyCore
import SwiftUI

/// Eine Taste, die einen Kurzbefehl startet.
struct ShortcutWidgetView: View {
    let options: ShortcutOptions
    let size: CGFloat
    /// `nil` in der Vorschau.
    let service: ShortcutService?
    let design: WidgetDesign

    var body: some View {
        let phase = options.name.flatMap { service?.phases[$0] }
        VStack(spacing: size * 0.06) {
            Image(systemName: Self.symbol(phase) ?? options.symbol)
                .resizable()
                .scaledToFit()
                .symbolEffect(.pulse, isActive: phase == .running)
                .frame(width: size * 0.3, height: size * 0.3)
                .frame(width: size * 0.54, height: size * 0.54)
                .foregroundStyle(design == .classic ? AnyShapeStyle(.white) : AnyShapeStyle(.instrument(.ink)))
                .background(
                    design == .classic
                        ? AnyShapeStyle(phase == .failed ? Color.red : Color(options.color))
                        : AnyShapeStyle(.instrument(.fill)),
                    in: RoundedRectangle(cornerRadius: size * 0.16, style: .continuous)
                )
            let name = options.name ?? String(localized: "shortcut.choose", bundle: .docky)
            if design == .classic {
                Text(verbatim: name)
                    .font(.system(size: size * 0.135, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            } else {
                InstrumentLabel(name, tile: size)
            }
        }
        .padding(.horizontal, size * 0.07)
        .accessibilityElement(children: .combine)
    }

    static func symbol(_ phase: ShortcutService.Phase?) -> String? {
        switch phase {
        case .running: "hourglass"
        case .done: "checkmark"
        case .failed: "exclamationmark.triangle.fill"
        case nil: nil
        }
    }
}

struct ShortcutEditor: View {
    let options: Binding<ShortcutOptions>
    let service: ShortcutService
    let design: WidgetDesign

    var body: some View {
        Section {
            if let names = service.names, !names.isEmpty || options.wrappedValue.name != nil {
                Picker(selection: options.name) {
                    Text(verbatim: "–").tag(String?.none)
                    ForEach(names, id: \.self) { Text(verbatim: $0).tag(String?.some($0)) }
                    // Umbenannt oder gelöscht: weiter zeigen, was eingestellt ist.
                    if let name = options.wrappedValue.name, !names.contains(name) {
                        Text(verbatim: name).tag(String?.some(name))
                    }
                } label: {
                    Text("widget.shortcut", bundle: .docky)
                }
            } else if service.names != nil {
                Text("shortcut.none", bundle: .docky).foregroundStyle(.secondary)
            } else if service.listFailed {
                Text("shortcut.listFailed", bundle: .docky).foregroundStyle(.secondary)
            }
            HStack {
                Button {
                    NSWorkspace.shared.open(URL(filePath: "/System/Applications/Shortcuts.app"))
                } label: {
                    Text("shortcut.openApp", bundle: .docky)
                }
                Button { Task { await service.loadNames() } } label: { Text("shortcut.reload", bundle: .docky) }
            }
        } footer: {
            Text("shortcut.hint", bundle: .docky)
        }
        .task { await service.loadNames() }
        Section {
            Picker(selection: options.symbol) {
                ForEach(ShortcutOptions.symbols, id: \.self) { Image(systemName: $0).tag($0) }
            } label: {
                Text("shortcut.symbol", bundle: .docky)
            }
            if design == .classic {
                ColorPicker(selection: color, supportsOpacity: false) { Text("shortcut.color", bundle: .docky) }
            }
        }
    }

    private var color: Binding<Color> {
        Binding(
            get: { Color(options.wrappedValue.color) },
            set: { options.wrappedValue.color = RGBA($0) }
        )
    }
}

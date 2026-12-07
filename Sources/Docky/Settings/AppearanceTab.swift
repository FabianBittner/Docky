import AppKit
import DockyCore
import SwiftUI
import UniformTypeIdentifiers

/// Zustand der Seite „Aussehen“; kein `@State`, siehe CLAUDE.md.
@MainActor @Observable
final class AppearanceState {
    /// Vorschläge aus dem gewählten Foto, leer ohne Auswahl.
    var suggestions: [ColorPalette] = []
    var selected: String?
    var photoFailed = false
    var pendingPreset: Preset?
    var presetTarget = PresetTarget.all
}

struct AppearanceTab: View {
    @Bindable var model: AppModel

    var body: some View {
        let state = model.appearanceState
        Form {
            Section {
                Picker(selection: $model.document.settings.theme) {
                    Text("theme.dark", bundle: .docky).tag(DockTheme.dark)
                    Text("theme.light", bundle: .docky).tag(DockTheme.light)
                    Text("theme.system", bundle: .docky).tag(DockTheme.system)
                } label: {
                    Text("dock.theme", bundle: .docky)
                }
                .pickerStyle(.segmented)
            }
            Section {
                Picker(selection: $model.document.settings.widgetDesign) {
                    Text("design.classic", bundle: .docky).tag(WidgetDesign.classic)
                    Text("design.instrument", bundle: .docky).tag(WidgetDesign.instrument)
                } label: {
                    Text("appearance.style", bundle: .docky)
                }
                .pickerStyle(.segmented)
                designPreview
            } header: {
                Text("appearance.widgetDesign", bundle: .docky)
            }
            Section {
                SurfaceEditor(model: model, background: $model.document.settings.appearance.dock)
            } header: {
                Text("appearance.dockBackground", bundle: .docky)
            }
            Section {
                SurfaceEditor(model: model, background: $model.document.settings.appearance.widgets)
            } header: {
                Text("appearance.widgetBackground", bundle: .docky)
            }
            WallpaperEditor(model: model)
            Section {
                swatches(ColorPalette.builtIn, selected: nil) { model.document.settings.apply($0) }
                Button { choosePhoto() } label: { Text("appearance.fromPhoto", bundle: .docky) }
                if state.photoFailed {
                    Text("appearance.photoFailed", bundle: .docky).font(.caption).foregroundStyle(.red)
                }
                if !state.suggestions.isEmpty { suggestions(state) }
            } header: {
                Text("appearance.palettes", bundle: .docky)
            }
            Section {
                if model.document.bars.count > 1 { presetTargetPicker }
                ForEach(Preset.builtIn) { preset in
                    LabeledContent {
                        Button { state.pendingPreset = preset } label: { Text("appearance.apply", bundle: .docky) }
                    } label: {
                        Text(verbatim: Self.name("preset.\(preset.id)"))
                        Text(verbatim: preset.widgets.map { WidgetView.name($0.kind) }.joined(separator: ", "))
                    }
                }
            } header: {
                Text("appearance.presets", bundle: .docky)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(
            Text("preset.confirm.title", bundle: .docky),
            isPresented: Binding(
                get: { state.pendingPreset != nil },
                set: { if !$0 { state.pendingPreset = nil } }
            ),
            presenting: state.pendingPreset
        ) { preset in
            Button(role: .destructive) { model.document.apply(preset, to: presetTarget) } label: {
                Text("appearance.apply", bundle: .docky)
            }
            Button(role: .cancel) {} label: { Text("common.cancel", bundle: .docky) }
        } message: { _ in
            Text("preset.confirm.message", bundle: .docky)
        }
    }

    /// Ein paar Widgets mit Beispieldaten im gewählten Design und Hintergrund.
    private var designPreview: some View {
        let widgets: [DockWidget] = [
            .system(SystemOptions(metric: .cpu)), .weather(WeatherOptions(style: .compact)),
            .clock(ClockOptions(style: .standard)),
        ]
        return HStack(spacing: 10) {
            ForEach(Array(widgets.enumerated()), id: \.offset) { _, widget in
                WidgetView(
                    widget: widget, size: 56, context: nil,
                    previewBackground: model.document.settings.appearance.widgets,
                    previewDesign: model.document.settings.widgetDesign
                )
            }
        }
        .frame(maxWidth: .infinity)
        .allowsHitTesting(false)
    }

    /// Die Wahl gilt nur, solange es mehrere Leisten gibt und die gewählte noch dabei ist.
    private var presetTarget: PresetTarget {
        let bars = model.document.bars
        guard bars.count > 1, case let .bar(id) = model.appearanceState.presetTarget,
              bars.contains(where: { $0.id == id })
        else { return .all }
        return .bar(id)
    }

    private var presetTargetPicker: some View {
        Picker(selection: Binding(
            get: { presetTarget },
            set: { model.appearanceState.presetTarget = $0 }
        )) {
            Text("preset.target.all", bundle: .docky).tag(PresetTarget.all)
            ForEach(Array(model.document.bars.enumerated()), id: \.element.id) { index, bar in
                BarName(bar: bar, index: index).tag(PresetTarget.bar(bar.id))
            }
        } label: {
            Text("preset.target", bundle: .docky)
        }
    }

    static func name(_ key: String) -> String {
        Bundle.docky.localizedString(forKey: key, value: nil, table: nil)
    }

    private func swatches(
        _ palettes: [ColorPalette], selected: String?, action: @escaping (ColorPalette) -> Void
    ) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 10)], spacing: 10) {
            ForEach(palettes) { palette in
                Button { action(palette) } label: {
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(palette.dock))
                            .frame(height: 36)
                            .overlay {
                                HStack(spacing: 5) {
                                    ForEach(0..<3, id: \.self) { _ in
                                        RoundedRectangle(cornerRadius: 5)
                                            .fill(Color(palette.widget))
                                            .frame(width: 18, height: 22)
                                    }
                                }
                            }
                            .overlay {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(
                                        selected == palette.id ? Color.accentColor : .primary.opacity(0.2),
                                        lineWidth: selected == palette.id ? 3 : 1
                                    )
                            }
                        Text(verbatim: Self.name("palette.\(palette.id)")).font(.caption)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private func suggestions(_ state: AppearanceState) -> some View {
        swatches(state.suggestions, selected: state.selected) { state.selected = $0.id }
        HStack {
            Spacer()
            Button { state.suggestions = [] } label: { Text("common.cancel", bundle: .docky) }
            Button {
                if let palette = state.suggestions.first(where: { $0.id == state.selected }) {
                    model.document.settings.apply(palette)
                }
                state.suggestions = []
            } label: {
                Text("appearance.apply", bundle: .docky)
            }
            .buttonStyle(.borderedProminent)
            .disabled(state.selected == nil)
        }
    }

    private func choosePhoto() {
        guard let url = ImageChooser.choose() else { return }
        let pixels = ImageChooser.pixels(of: url)
        let state = model.appearanceState
        state.suggestions = PaletteGenerator.Variant.allCases.compactMap {
            PaletteGenerator.palette($0, from: pixels)
        }
        state.selected = state.suggestions.first?.id
        state.photoFailed = state.suggestions.isEmpty
    }
}

/// Der Name einer Leiste, ohne eigenen nach ihrer Stelle nummeriert.
struct BarName: View {
    let bar: DockBar
    let index: Int

    /// Als Zeichenkette, etwa für Hinweise.
    static func string(_ bar: DockBar, index: Int) -> String {
        bar.name.isEmpty ? String(localized: "bar.defaultName \(index + 1)", bundle: .docky) : bar.name
    }

    var body: some View {
        if bar.name.isEmpty {
            Text("bar.defaultName \(index + 1)", bundle: .docky)
        } else {
            Text(verbatim: bar.name)
        }
    }
}

private struct SurfaceEditor: View {
    let model: AppModel
    @Binding var background: SurfaceBackground

    var body: some View {
        Picker(selection: $background.kind) {
            ForEach(BackgroundKind.allCases, id: \.self) { kind in
                Text(verbatim: AppearanceTab.name("background.\(kind.rawValue)")).tag(kind)
            }
        } label: {
            Text("appearance.kind", bundle: .docky)
        }
        if background.kind.usesColor {
            ColorPicker(selection: color, supportsOpacity: false) {
                Text("appearance.color", bundle: .docky)
            }
        }
        if background.kind.usesOpacity {
            Slider(value: $background.opacity, in: SurfaceBackground.opacityRange) {
                Text("appearance.opacity", bundle: .docky)
            }
        }
        if background.kind == .image {
            LabeledContent {
                Button { chooseImage() } label: { Text("appearance.chooseImage", bundle: .docky) }
            } label: {
                Text("appearance.image", bundle: .docky)
                if BackgroundImages.image(background.image, in: model.backgrounds) == nil {
                    Text("appearance.noImage", bundle: .docky)
                }
            }
        }
    }

    private var color: Binding<Color> {
        Binding(get: { Color(background.color) }, set: { background.color = RGBA($0) })
    }

    private func chooseImage() {
        guard let url = ImageChooser.choose() else { return }
        if let name = try? model.backgrounds.add(copyOf: url) { background.image = name }
    }
}

@MainActor
enum ImageChooser {
    static func choose() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .heic, .heif]
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Das Bild auf 64×64 verkleinert, das genügt für die Farben.
    static func pixels(of url: URL) -> [RGBA] {
        let side = 64
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: side,
              ] as CFDictionary),
              let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return [] }
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                bytesPerRow: side * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return [] }
        return stride(from: 0, to: bytes.count, by: 4).map { i in
            RGBA(
                Double(bytes[i]) / 255, Double(bytes[i + 1]) / 255, Double(bytes[i + 2]) / 255,
                alpha: Double(bytes[i + 3]) / 255
            )
        }
    }
}

import AppKit
import DockyCore
import SwiftUI

extension Color {
    init(_ color: RGBA) {
        self.init(.sRGB, red: color.red, green: color.green, blue: color.blue, opacity: color.alpha)
    }
}

extension RGBA {
    init(_ color: Color) {
        let srgb = NSColor(color).usingColorSpace(.sRGB) ?? .black
        self.init(srgb.redComponent, srgb.greenComponent, srgb.blueComponent)
    }
}

/// Hält geladene Hintergrundbilder, damit nicht bei jedem Zeichnen gelesen wird.
@MainActor
enum BackgroundImages {
    private static let cache = NSCache<NSURL, NSImage>()

    static func image(_ name: String?, in store: IconStore?) -> NSImage? {
        guard let name, let url = store?.url(for: name) else { return nil }
        if let cached = cache.object(forKey: url as NSURL) { return cached }
        guard let image = NSImage(contentsOf: url) else { return nil }
        cache.setObject(image, forKey: url as NSURL)
        return image
    }
}

/// Das gewählte Bild, passend zugeschnitten.
private struct BackgroundImage: View {
    let background: SurfaceBackground
    let images: IconStore?

    var body: some View {
        if let image = BackgroundImages.image(background.image, in: images) {
            Color.clear.overlay {
                Image(nsImage: image).resizable().scaledToFill()
            }
            .opacity(background.opacity)
            .clipped()
        } else {
            // Das Bild fehlt: lieber dunkel als unsichtbar.
            Color(DesignTokens.standardSurface)
        }
    }
}

extension View {
    /// Hintergrund des Docks.
    func dockSurface(
        radius: CGFloat, theme: DockTheme, background: SurfaceBackground, images: IconStore?
    ) -> some View {
        dockSurface(
            in: RoundedRectangle(cornerRadius: radius, style: .continuous),
            theme: theme, background: background, images: images
        )
    }

    @ViewBuilder func dockSurface(
        in shape: some InsettableShape, theme: DockTheme, background: SurfaceBackground, images: IconStore?
    ) -> some View {
        let content = modifier(ForcedTextColor(dark: background.prefersDarkText))
        switch background.kind {
        case .standard:
            dockBackground(in: shape, theme: theme)
        case .systemGlass:
            content.dockBackground(in: shape, theme: .system)
        case .clearGlass:
            if #available(macOS 26, *) {
                content.glassEffect(.clear, in: shape)
            } else {
                content.background(.ultraThinMaterial, in: shape).overlay(shape.strokeBorder(.separator))
            }
        case .tintedGlass:
            let tint = Color(background.color).opacity(background.opacity)
            if #available(macOS 26, *) {
                content.background(tint, in: shape).glassEffect(.regular, in: shape)
            } else {
                content.background(tint, in: shape).background(.regularMaterial, in: shape)
                    .overlay(shape.strokeBorder(.separator))
            }
        case .color:
            content.background(Color(background.color).opacity(background.opacity), in: shape)
                .overlay(shape.strokeBorder(.primary.opacity(0.12)))
        case .image:
            content.background { BackgroundImage(background: background, images: images).clipShape(shape) }
                .overlay(shape.strokeBorder(.primary.opacity(0.15)))
        }
    }
}

/// Erzwingt helle oder dunkle Darstellung, wenn der Hintergrund sie vorgibt.
private struct ForcedTextColor: ViewModifier {
    @Environment(\.colorScheme) private var systemScheme
    let dark: Bool?

    func body(content: Content) -> some View {
        content.environment(\.colorScheme, dark.map { $0 ? .light : .dark } ?? systemScheme)
    }
}

/// Kachel eines Widgets mit dem gewählten Hintergrund.
struct WidgetSurface: ViewModifier {
    @Environment(\.colorScheme) private var systemScheme
    let size: CGFloat
    let background: SurfaceBackground
    let images: IconStore?
    let design: WidgetDesign

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: DockStyle.tileRadius(size), style: .continuous)
        // Über einem Bild bleibt die Schrift weiß, darunter liegt ein Schleier.
        let darkText = background.kind == .image ? false : background.prefersDarkText
        let scheme: ColorScheme = darkText.map { $0 ? .light : .dark } ?? systemScheme
        let isInstrument = design == .instrument
        content
            .foregroundStyle(
                isInstrument ? AnyShapeStyle(.instrument(.ink))
                    : AnyShapeStyle(scheme == .dark ? Color.white : Color.black)
            )
            .background {
                ZStack {
                    fill
                    // Dämpft den Hintergrund bei „Kontrast erhöhen“.
                    if isInstrument { Rectangle().fill(.instrument(.veil)) }
                }
            }
            .clipShape(shape)
            .overlay {
                if isInstrument {
                    shape.strokeBorder(.instrument(.line), lineWidth: 1).allowsHitTesting(false)
                }
            }
            .environment(\.colorScheme, scheme)
    }

    @ViewBuilder private var fill: some View {
        switch background.kind {
        case .standard: Color(DesignTokens.standardSurface)
        case .clearGlass: Color.primary.opacity(0.06)
        case .systemGlass: Rectangle().fill(.regularMaterial)
        case .tintedGlass:
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Color(background.color).opacity(background.opacity)
            }
        case .color: Color(background.color).opacity(background.opacity)
        case .image:
            ZStack {
                BackgroundImage(background: background, images: images)
                Color(DesignTokens.imageScrim)
            }
        }
    }
}

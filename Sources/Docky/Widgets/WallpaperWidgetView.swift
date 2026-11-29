import DockyCore
import SwiftUI

/// Kleine Vorschau des gewählten Hintergrunds; ein Klick wechselt zum nächsten.
struct WallpaperWidgetView: View {
    let size: CGFloat
    let settings: WallpaperSettings

    var body: some View {
        let design = GlowDesign.design(settings)
        // Auf dem Bild immer helle Zeichen, unabhängig von der Kachel.
        let mark = Color(DesignTokens.colors(.dark).ink)
        ZStack {
            Color(design.base)
            ForEach(Array(design.spots.enumerated()), id: \.offset) { _, spot in
                RadialGradient(
                    colors: [Color(spot.color), Color(spot.color).opacity(0)],
                    center: UnitPoint(x: spot.x, y: spot.y), startRadius: 0, endRadius: size * spot.radius * 1.6
                )
            }
            if settings.kind == .ring {
                Circle().strokeBorder(mark.opacity(0.85), lineWidth: size * 0.05).padding(size * 0.2)
                Circle().strokeBorder(mark.opacity(0.5), lineWidth: size * 0.03).padding(size * 0.32)
            }
            if !settings.isActive {
                Image(systemName: "photo.on.rectangle")
                    .font(.system(size: size * 0.3, weight: .semibold))
                    .foregroundStyle(mark)
                    .shadow(radius: 3)
            }
        }
        .accessibilityLabel(Text("widget.wallpaper", bundle: .docky))
    }
}

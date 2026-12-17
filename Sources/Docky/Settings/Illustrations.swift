import DockyCore
import SwiftUI

/// Kleine Bilder für die Wahlkarten: ein Bildschirm, darauf die Leiste so, wie sie aussehen wird.
struct ScreenSketch<Content: View>: View {
    @ViewBuilder let content: (CGSize) -> Content

    var body: some View {
        let size = CGSize(width: 104, height: 54)
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(LinearGradient(
                    colors: [Color.accentColor.opacity(0.28), Color.accentColor.opacity(0.1)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ))
                .overlay {
                    RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.primary.opacity(0.25))
                }
            // Menüleiste
            Rectangle().fill(.primary.opacity(0.18)).frame(width: size.width, height: 4)
            content(size)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Kacheln oder flacher Streifen.
struct StyleSketch: View {
    let style: BarStyle

    var body: some View {
        ScreenSketch { size in
            switch style {
            case .tiles:
                HStack(spacing: 3) {
                    ForEach(0..<5, id: \.self) { index in
                        RoundedRectangle(cornerRadius: 2.5)
                            .fill(index == 3 ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.55)))
                            .frame(width: 9, height: 9)
                    }
                }
                .padding(4)
                .background(.primary.opacity(0.2), in: RoundedRectangle(cornerRadius: 5))
                .position(x: size.width / 2, y: size.height - 11)
            case .slim:
                // Der Streifen am Rand; über dem Eintrag unter dem Zeiger geht die Karte auf.
                RoundedRectangle(cornerRadius: 2)
                    .fill(.primary.opacity(0.3))
                    .frame(width: 70, height: 5)
                    .position(x: size.width / 2, y: size.height - 2.5)
                HStack(spacing: 6) {
                    ForEach(0..<7, id: \.self) { index in
                        Circle().fill(.primary.opacity(index == 4 ? 0 : 0.6)).frame(width: 2.5, height: 2.5)
                    }
                }
                .position(x: size.width / 2, y: size.height - 2.5)
                RoundedRectangle(cornerRadius: 4)
                    .fill(.tint)
                    .frame(width: 30, height: 18)
                    .position(x: size.width / 2 + 13, y: size.height - 17)
            }
        }
    }
}

/// Wo die Leiste steht.
struct ModeSketch: View {
    let mode: DockMode

    var body: some View {
        ScreenSketch { size in
            switch mode {
            case .edge:
                bar.position(x: size.width / 2, y: size.height - 6)
            case .floating:
                HStack(spacing: 2) {
                    Capsule().fill(.primary.opacity(0.5)).frame(width: 2, height: 7)
                    bar
                }
                .position(x: size.width * 0.42, y: size.height * 0.5)
            case .appleDock:
                RoundedRectangle(cornerRadius: 2)
                    .fill(.primary.opacity(0.35))
                    .frame(width: 44, height: 7)
                    .position(x: size.width / 2, y: size.height - 5)
                bar.position(x: size.width / 2, y: size.height - 15)
            }
        }
    }

    private var bar: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(.tint)
            .frame(width: 46, height: 8)
    }
}

/// Hell, dunkel oder wie macOS.
struct ThemeSketch: View {
    let theme: DockTheme

    var body: some View {
        HStack(spacing: 0) {
            switch theme {
            case .dark: half(.black)
            case .light: half(.white)
            case .system:
                half(.white)
                half(.black)
            }
        }
        .frame(width: 104, height: 54)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.primary.opacity(0.25)) }
        .accessibilityHidden(true)
    }

    private func half(_ base: Color) -> some View {
        let dark = base == .black
        return ZStack {
            Rectangle().fill(dark ? Color(white: 0.16) : Color(white: 0.93))
            RoundedRectangle(cornerRadius: 3)
                .fill(dark ? Color(white: 0.3) : Color(white: 0.82))
                .frame(height: 9)
                .padding(.horizontal, 6)
                .overlay {
                    Capsule().fill(dark ? Color.white : Color.black).frame(width: 18, height: 2)
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 5)
        }
    }
}

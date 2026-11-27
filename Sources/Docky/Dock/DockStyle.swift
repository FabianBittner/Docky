import AppKit
import DockyCore
import SwiftUI

/// Gemeinsame Formen und Farben von Dock, Kacheln und den Fenstern darüber.
enum DockStyle {
    static func tileRadius(_ size: CGFloat) -> CGFloat { size * 0.26 }
    /// Passt zur Kachel plus Rand, damit die Rundungen gleich laufen.
    static func dockRadius(_ size: CGFloat) -> CGFloat { tileRadius(size) + DockLayout.padding * 0.8 }
    static let panelRadius: CGFloat = 22

    /// `nil` folgt dem System.
    @MainActor static func appearance(for theme: DockTheme) -> NSAppearance? {
        switch theme {
        case .dark: NSAppearance(named: .darkAqua)
        case .light: NSAppearance(named: .aqua)
        case .system: nil
        }
    }
}

/// Die abgerundete Fläche hinter jedem Eintrag.
struct DockTile: View {
    let size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DockStyle.tileRadius(size), style: .continuous)
        shape
            .fill(.primary.opacity(0.07))
            .overlay(shape.strokeBorder(.primary.opacity(0.09), lineWidth: 1))
    }
}

extension View {
    /// Liquid Glass ab macOS 26, sonst ein Material; im dunklen Thema abgedunkelt.
    @ViewBuilder func dockBackground(radius: CGFloat, theme: DockTheme) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let tint = theme == .dark ? Color.black.opacity(0.45) : Color.clear
        if #available(macOS 26, *) {
            background(tint, in: shape)
                .glassEffect(.regular, in: shape)
        } else {
            background(tint, in: shape)
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.separator))
        }
    }
}

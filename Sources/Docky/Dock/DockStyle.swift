import AppKit
import DockyCore
import SwiftUI

/// Gemeinsame Formen und Farben von Dock, Kacheln und den Fenstern darüber.
enum DockStyle {
    static func tileRadius(_ size: CGFloat) -> CGFloat { Radius.tile(size) }
    static func dockRadius(_ size: CGFloat) -> CGFloat { Radius.dock(size) }
    static let panelRadius = Radius.panel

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
    let design: WidgetDesign

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DockStyle.tileRadius(size), style: .continuous)
        switch design {
        case .classic:
            shape
                .fill(.primary.opacity(0.07))
                .overlay(shape.strokeBorder(.primary.opacity(0.09), lineWidth: 1))
        case .instrument:
            shape
                .fill(.instrument(.fill))
                .overlay(shape.strokeBorder(.instrument(.line), lineWidth: 1))
        }
    }
}

extension View {
    /// Liquid Glass ab macOS 26, sonst ein Material; im dunklen Thema abgedunkelt.
    func dockBackground(radius: CGFloat, theme: DockTheme) -> some View {
        dockBackground(in: RoundedRectangle(cornerRadius: radius, style: .continuous), theme: theme)
    }

    @ViewBuilder func dockBackground(in shape: some InsettableShape, theme: DockTheme) -> some View {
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

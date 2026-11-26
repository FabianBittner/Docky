import AppKit
import DockyCore
import SwiftUI

/// Der Inhalt des Docks. Positionen kommen aus `DockLayout`.
struct DockView: View {
    let state: DockState

    var body: some View {
        let layout = state.layout
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(zip(state.items, layout.frames)), id: \.0.id) { item, frame in
                let isDragged = state.drag?.id == item.id
                // Der gezogene Eintrag folgt dem Zeiger.
                let x = if isDragged, let drag = state.drag {
                    drag.x - drag.grabOffset
                } else {
                    frame.minX - state.scrollOffset
                }
                DockItemView(item: item, size: layout.iconSize)
                    .frame(width: frame.width, height: frame.height)
                    .scaleEffect(isDragged ? 1.08 : 1)
                    .offset(x: x, y: frame.minY)
                    .zIndex(isDragged ? 1 : 0)
                    .animation(isDragged ? nil : .snappy(duration: 0.18), value: frame)
            }
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .dockBackground()
    }
}

private struct DockItemView: View {
    let item: DockItem
    let size: Double

    var body: some View {
        switch item.kind {
        case let .app(_, path), let .folder(path):
            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                .resizable()
                .frame(width: size, height: size)
        case .separator:
            Capsule()
                .fill(.secondary.opacity(0.5))
                .frame(width: 1, height: size * 0.8)
        case let .system(system):
            switch system {
            case .trash: symbol("trash", label: "dock.item.trash")
            case .downloads: symbol("arrow.down.circle", label: "dock.item.downloads")
            case .applications: symbol("square.grid.2x2", label: "dock.item.applications")
            }
        case .widget:
            symbol("square.dashed", label: "dock.item.widget")
        }
    }

    private func symbol(_ name: String, label: LocalizedStringKey) -> some View {
        Image(systemName: name)
            .resizable()
            .scaledToFit()
            .padding(size * 0.18)
            .frame(width: size, height: size)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: size * 0.22))
            .accessibilityLabel(Text(label, bundle: .docky))
    }
}

extension View {
    /// Liquid Glass ab macOS 26, sonst ein Material.
    @ViewBuilder fileprivate func dockBackground() -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        if #available(macOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.separator))
        }
    }
}

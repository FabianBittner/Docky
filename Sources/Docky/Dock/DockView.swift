import AppKit
import DockyCore
import SwiftUI

/// Der Inhalt des Docks.
struct DockView: View {
    let model: AppModel

    var body: some View {
        let size = model.document.settings.iconSize
        HStack(spacing: 8) {
            ForEach(model.document.items) { item in
                DockItemView(item: item, size: size)
            }
        }
        .frame(minWidth: size, minHeight: size)
        .padding(10)
        .dockBackground()
        .fixedSize()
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

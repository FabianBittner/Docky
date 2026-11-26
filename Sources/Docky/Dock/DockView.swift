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
            ForEach(Array(zip(state.entries, layout.frames)), id: \.0.id) { entry, frame in
                let drag = state.drag.flatMap { entry.id == .item($0.id) ? $0 : nil }
                // Der gezogene Eintrag folgt dem Zeiger.
                let x = drag.map { $0.x - state.handleWidth - $0.grabOffset }
                    ?? frame.minX - state.scrollOffset
                DockEntryView(
                    entry: entry,
                    size: layout.iconSize,
                    showLabel: state.model.document.settings.showLabels,
                    icons: state.model.icons
                )
                .frame(width: frame.width, height: frame.height)
                .overlay(alignment: .bottom) {
                    if entry.isRunning {
                        Circle()
                            .fill(.primary.opacity(0.7))
                            .frame(width: 4, height: 4)
                            .offset(y: 7)
                    }
                }
                .background {
                    if state.dropTarget == entry.id
                        || state.drag?.mergeTarget.map(DockEntry.ID.item) == entry.id {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(.tint.opacity(0.35))
                            .padding(-4)
                    }
                }
                .scaleEffect(drag == nil ? 1 : 1.08)
                .offset(x: x, y: frame.minY)
                .zIndex(drag == nil ? 0 : 1)
                .animation(drag == nil ? .snappy(duration: 0.18) : nil, value: frame)
            }
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.leading, state.handleWidth)
        .overlay(alignment: .leading) {
            if state.handleWidth > 0 {
                Capsule()
                    .fill(.secondary.opacity(0.6))
                    .frame(width: 5, height: layout.size.height * 0.45)
                    .frame(width: state.handleWidth)
                    .padding(.leading, 3)
                    .accessibilityLabel(Text("dock.handle", bundle: .docky))
            }
        }
        .dockBackground()
    }
}

private struct DockEntryView: View {
    let entry: DockEntry
    let size: CGFloat
    let showLabel: Bool
    let icons: IconStore

    var body: some View {
        if entry.isSeparator {
            Capsule()
                .fill(.secondary.opacity(0.5))
                .frame(width: 1, height: size * 0.8)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, size * 0.1)
        } else {
            VStack(spacing: 0) {
                icon.frame(width: size, height: size)
                if showLabel {
                    Text(verbatim: name)
                        .font(.system(size: 11))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, minHeight: DockLayout.labelHeight)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: name))
        }
    }

    @ViewBuilder private var icon: some View {
        if let custom = customIcon {
            Image(nsImage: custom).resizable().scaledToFit()
        } else if let app = entry.app {
            if let url = AppActions.url(bundleID: app.bundleID, path: app.path) {
                fileIcon(url.path(percentEncoded: false))
            } else {
                // Die App ist verschwunden.
                symbol("questionmark.app")
            }
        } else {
            switch entry.content {
            case let .item(item):
                switch item.kind {
                case let .folder(path): fileIcon(path)
                case .system(.trash): symbol("trash")
                case .system(.downloads): symbol("arrow.down.circle")
                case .system(.applications): symbol("square.grid.2x2")
                case .widget: symbol("square.dashed")
                case let .appFolder(_, apps): folderIcon(apps)
                case .app, .separator: EmptyView()
                }
            case .runningFolder: symbol("square.stack.3d.up")
            case .running, .runningSeparator: EmptyView()
            }
        }
    }

    private var customIcon: NSImage? {
        guard case let .item(item) = entry.content,
              let name = item.customIcon,
              let url = icons.url(for: name)
        else { return nil }
        return NSImage(contentsOf: url)
    }

    private var name: String {
        if let app = entry.app {
            return AppActions.name(path: app.path)
        }
        switch entry.content {
        case let .item(item):
            switch item.kind {
            case let .folder(path): return FileManager.default.displayName(atPath: path)
            case .system(.trash): return localized("dock.item.trash")
            case .system(.downloads): return localized("dock.item.downloads")
            case .system(.applications): return localized("dock.item.applications")
            case .widget: return localized("dock.item.widget")
            case let .appFolder(name, _): return name
            case .app, .separator: return ""
            }
        case .runningFolder: return localized("dock.item.runningApps")
        case .running, .runningSeparator: return ""
        }
    }

    private func localized(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: .docky)
    }

    /// Die ersten vier Apps als kleines Raster.
    private func folderIcon(_ apps: [DockItem]) -> some View {
        let cell = size * 0.34
        return LazyVGrid(
            columns: Array(repeating: GridItem(.fixed(cell), spacing: size * 0.04), count: 2),
            spacing: size * 0.04
        ) {
            ForEach(apps.prefix(4)) { app in
                Image(nsImage: AppActions.icon(for: app, icons: icons))
                    .resizable()
                    .scaledToFit()
                    .frame(width: cell, height: cell)
            }
        }
        .frame(width: size * 0.86, height: size * 0.86)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: size * 0.22))
    }

    private func fileIcon(_ path: String) -> some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable()
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .resizable()
            .scaledToFit()
            .padding(size * 0.18)
            .frame(width: size, height: size)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: size * 0.22))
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

import AppKit
import DockyCore
import SwiftUI

/// Der Inhalt des Docks. Positionen kommen aus `DockLayout`.
struct DockView: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let state: DockState

    var body: some View {
        if state.isSlim { SlimDockView(state: state) } else { tiles }
    }

    private var tiles: some View {
        let layout = state.layout
        let settings = state.settings
        let bar = state.bar ?? DockBar()
        return ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(zip(state.entries, layout.frames)), id: \.0.id) { entry, frame in
                let drag = state.drag.flatMap { entry.id == .item($0.id) ? $0 : nil }
                // Der gezogene Eintrag folgt dem Zeiger.
                let along = drag.map { $0.position - state.handleLength - $0.grabOffset }
                    ?? layout.along(frame).minX - state.scrollOffset
                DockEntryView(
                    entry: entry,
                    size: layout.iconSize,
                    showLabel: settings.showLabels,
                    icons: state.model.icons,
                    systemTiles: state.systemTiles,
                    runningIcons: entry.id == .runningFolder
                        ? state.runningApps.prefix(9).map { NSWorkspace.shared.icon(forFile: $0.path) }
                        : [],
                    state: state
                )
                .frame(width: frame.width, height: frame.height)
                .overlay(alignment: layout.isVertical ? .center : settings.position == .top ? .top : .bottom) {
                    if entry.isRunning {
                        // Am Rand zum Bildschirm hin.
                        let length = layout.iconSize * 0.24
                        Capsule()
                            .fill(.primary.opacity(0.75))
                            .frame(width: layout.isVertical ? 3 : length, height: layout.isVertical ? length : 3)
                            .offset(runningDotOffset(layout))
                    }
                }
                .background {
                    if state.dropTarget == entry.id
                        || state.drag?.mergeTarget.map(DockEntry.ID.item) == entry.id {
                        RoundedRectangle(
                            cornerRadius: DockStyle.tileRadius(layout.iconSize) + 3, style: .continuous
                        )
                        .fill(.tint.opacity(0.45))
                        .padding(-3)
                    }
                }
                .scaleEffect(drag == nil ? 1 : 1.08)
                .offset(x: layout.isVertical ? frame.minX : along, y: layout.isVertical ? along : frame.minY)
                .zIndex(drag == nil ? 0 : 1)
                .animation(
                    drag == nil ? Motion.quick.animation(reducedMotion: reducesMotion) : nil, value: frame
                )
            }
        }
        .overlay(alignment: .topLeading) {
            if let incoming = state.incoming {
                // Die Einfügemarke einer Leiste, auf die ein Eintrag gezogen wird.
                let along = layout.insertionMarker(for: incoming) - state.scrollOffset - 1.5
                Capsule()
                    .fill(.tint)
                    .frame(
                        width: layout.isVertical ? layout.size.width - 2 * DockLayout.padding : 3,
                        height: layout.isVertical ? 3 : layout.size.height - 2 * DockLayout.padding
                    )
                    .offset(
                        x: layout.isVertical ? DockLayout.padding : along,
                        y: layout.isVertical ? along : DockLayout.padding
                    )
                    .allowsHitTesting(false)
            }
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
        .clipShape(RoundedRectangle(
            cornerRadius: DockStyle.dockRadius(layout.iconSize), style: .continuous
        ))
        .padding(layout.isVertical ? .top : .leading, state.handleLength)
        .overlay(alignment: layout.isVertical ? .top : .leading) {
            if state.handleLength > 0 {
                let length = (layout.isVertical ? layout.size.width : layout.size.height) * 0.45
                Capsule()
                    .fill(.secondary.opacity(0.6))
                    .frame(width: layout.isVertical ? length : 5, height: layout.isVertical ? 5 : length)
                    .frame(
                        width: layout.isVertical ? nil : state.handleLength,
                        height: layout.isVertical ? state.handleLength : nil
                    )
                    .padding(layout.isVertical ? .top : .leading, 3)
                    .accessibilityLabel(Text("dock.handle", bundle: .docky))
            }
        }
        .dockSurface(
            radius: DockStyle.dockRadius(layout.iconSize),
            theme: state.model.document.theme(for: bar),
            background: state.model.document.dockBackground(for: bar),
            images: state.model.backgrounds
        )
    }

    /// Senkrecht steht der Punkt neben dem Symbol, zum Bildschirmrand hin.
    private func runningDotOffset(_ layout: DockLayout) -> CGSize {
        let settings = state.settings
        guard layout.isVertical else {
            return CGSize(width: 0, height: settings.position == .top ? -7 : 7)
        }
        let beside = layout.iconSize / 2 + 5.5
        return CGSize(
            width: settings.position == .left ? -beside : beside,
            height: settings.showLabels ? -DockLayout.labelHeight / 2 : 0
        )
    }
}

struct DockEntryView: View {
    let entry: DockEntry
    let size: CGFloat
    let showLabel: Bool
    let icons: IconStore
    let systemTiles: SystemTiles
    /// Symbole für die Kachel „Aktive Apps“.
    let runningIcons: [NSImage]
    let state: DockState
    /// Die flache Leiste zeigt nur das Symbol.
    var showsTile = true

    var body: some View {
        if entry.isSeparator, state.isVertical {
            Capsule()
                .fill(.secondary.opacity(0.5))
                .frame(height: 1)
                .padding(.horizontal, size * 0.1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if entry.isSeparator {
            Capsule()
                .fill(.secondary.opacity(0.5))
                .frame(width: 1, height: size * 0.8)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, size * 0.1)
        } else {
            VStack(spacing: 0) {
                tile
                    .frame(
                        width: size * (entry.widthFactor(
                            hasTrack: state.widgets.music.current != nil, isVertical: state.isVertical
                        ) ?? 1),
                        height: size
                    )
                    .background {
                        if showsTile {
                            DockTile(size: size, design: state.model.document.settings.widgetDesign)
                        }
                    }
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

    @ViewBuilder private var tile: some View {
        if let widget = entry.widget {
            WidgetView(
                widget: widget, size: size,
                context: WidgetContext(model: state.model, isActive: state.isVisible),
                isHovered: state.hovered == entry.id,
                keepsWidth: state.isVertical
            )
        } else {
            icon
        }
    }

    @ViewBuilder private var icon: some View {
        if let custom = customIcon {
            Image(nsImage: custom).resizable().scaledToFit()
        } else if let app = entry.app {
            if let url = AppActions.url(bundleID: app.bundleID, path: app.path) {
                fileIcon(url.path(percentEncoded: false))
                    .padding(size * 0.04)
            } else {
                // Die App ist verschwunden.
                symbol("questionmark.app")
            }
        } else {
            switch entry.content {
            case let .item(item):
                switch item.kind {
                case let .folder(path), let .file(path): fileIcon(path)
                case .system(.clipboard): symbol("doc.on.clipboard.fill")
                case .system(.launcher): symbol("square.grid.3x3.fill")
                case .system(.trash): trashIcon
                case .system(.downloads): DownloadsStack(images: systemTiles.downloads, size: size)
                case .system(.applications):
                    fileIcon(SystemActions.applicationsURL.path(percentEncoded: false))
                        .padding(size * 0.06)
                case .widget: EmptyView()
                case let .appFolder(_, apps): folderIcon(apps)
                case .app, .separator: EmptyView()
                }
            case .runningFolder:
                if runningIcons.isEmpty {
                    symbol("square.stack.3d.up")
                } else {
                    miniGrid(runningIcons)
                }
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

    var name: String { Self.name(of: entry) }

    static func name(of entry: DockEntry) -> String {
        if let app = entry.app {
            return AppActions.name(path: app.path)
        }
        switch entry.content {
        case let .item(item):
            switch item.kind {
            case let .folder(path), let .file(path): return FileManager.default.displayName(atPath: path)
            case .system(.clipboard): return localized("dock.item.clipboard")
            case .system(.launcher): return localized("dock.item.launcher")
            case .system(.trash): return localized("dock.item.trash")
            case .system(.downloads): return localized("dock.item.downloads")
            case .system(.applications): return localized("dock.item.applications")
            case let .widget(widget): return WidgetView.name(widget.kind)
            case let .appFolder(name, _): return name
            case .app, .separator: return ""
            }
        case .runningFolder: return localized("dock.item.runningApps")
        case .running, .runningSeparator: return ""
        }
    }

    private static func localized(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: .docky)
    }

    /// Die ersten neun Apps als kleines Raster auf der Kachel.
    private func folderIcon(_ apps: [DockItem]) -> some View {
        miniGrid(apps.prefix(9).map { AppActions.icon(for: $0, icons: icons) })
    }

    private func miniGrid(_ images: [NSImage]) -> some View {
        let columns = images.count > 4 ? 3 : 2
        let cell = size * (columns == 3 ? 0.25 : 0.36)
        let spacing = size * 0.035
        return LazyVGrid(
            columns: Array(repeating: GridItem(.fixed(cell), spacing: spacing), count: columns),
            spacing: spacing
        ) {
            ForEach(Array(images.enumerated()), id: \.offset) { _, image in
                Image(nsImage: image).resizable().scaledToFit().frame(width: cell, height: cell)
            }
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder private var trashIcon: some View {
        if let image = NSImage(named: systemTiles.trashIsFull ? NSImage.trashFullName : NSImage.trashEmptyName) {
            Image(nsImage: image).resizable().scaledToFit().padding(size * 0.08)
        } else {
            symbol("trash")
        }
    }

    private func fileIcon(_ path: String) -> some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable()
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .resizable()
            .scaledToFit()
            .padding(size * 0.24)
            .frame(width: size, height: size)
    }
}


/// Die neuesten Downloads als Blätter, die aus einer Glasschale ragen.
private struct DownloadsStack: View {
    let images: [NSImage]
    let size: CGFloat

    var body: some View {
        ZStack(alignment: .bottom) {
            // Hinten das älteste.
            ForEach(Array(images.enumerated().reversed()), id: \.offset) { index, image in
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size * (0.62 - 0.07 * CGFloat(index)), height: size * 0.42)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.07, style: .continuous))
                    .shadow(radius: 1.5)
                    .offset(y: -size * (0.24 + 0.11 * CGFloat(index)))
            }
            let tray = RoundedRectangle(cornerRadius: size * 0.14, style: .continuous)
            tray
                .fill(.ultraThinMaterial)
                .overlay(tray.strokeBorder(.white.opacity(0.25)))
                .overlay {
                    Image(systemName: "arrow.down")
                        .font(.system(size: size * 0.2, weight: .semibold))
                }
                .frame(width: size * 0.76, height: size * 0.4)
                .padding(.bottom, size * 0.09)
        }
        .frame(width: size, height: size, alignment: .bottom)
    }
}

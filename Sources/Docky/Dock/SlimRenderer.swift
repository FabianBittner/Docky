import AppKit
import DockyCore
import SwiftUI

/// Zeichnet die flache Leiste in Bilder (`--render-slim <Ordner>`): ruhend und mit offenen Karten.
/// Das Dokument liegt in einem temporären Ordner, echte Daten und System bleiben unberührt.
@MainActor
enum SlimRenderer {
    static func render(to folder: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let temporary = manager.temporaryDirectory.appending(path: "docky-slim-\(UUID().uuidString)")
        try manager.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: temporary) }
        for design in WidgetDesign.allCases {
            for position in DockPosition.allCases {
                let model = AppModel(store: DocumentStore(fileURL: temporary.appending(
                    path: "\(design.rawValue)-\(position.rawValue).json"
                )))
                let sheet = SlimSheet(
                    states: states(model, position: position, design: design), position: position, scheme: .dark
                )
                try write(sheet, appearance: .darkAqua, to: folder.appending(
                    path: "slim-\(design.rawValue)-\(position.rawValue).png"
                ))
            }
            // Hell und dunkel mit jedem Hintergrund, damit die Schrift überall lesbar bleibt.
            let backgrounds: [(String, SurfaceBackground)] = [
                ("standard", SurfaceBackground()),
                ("glass", SurfaceBackground(kind: .systemGlass)),
                ("dark", SurfaceBackground(kind: .color, color: RGBA(hex: 0x141621), opacity: 0.9)),
                ("light", SurfaceBackground(kind: .color, color: RGBA(hex: 0xF2F2F5), opacity: 0.9)),
            ]
            for theme in [DockTheme.light, .dark] {
                for (name, background) in backgrounds {
                    let model = AppModel(store: DocumentStore(fileURL: temporary.appending(
                        path: "\(design.rawValue)-\(theme.rawValue)-\(name).json"
                    )))
                    let states = states(model, position: .bottom, design: design, open: [nil, 0, 4, 6, 9])
                    model.document.settings.theme = theme
                    model.document.settings.appearance.dock = background
                    model.document.settings.appearance.widgets = background
                    let sheet = SlimSheet(states: states, position: .bottom, scheme: theme == .light ? .light : .dark)
                    try write(
                        sheet, appearance: theme == .light ? .aqua : .darkAqua,
                        to: folder.appending(path: "theme-\(design.rawValue)-\(theme.rawValue)-\(name).png")
                    )
                }
            }
        }
    }

    private static func write(_ sheet: SlimSheet, appearance: NSAppearance.Name, to url: URL) throws {
        // Über eine Fensteransicht: `ImageRenderer` schneidet verschachtelte Formen falsch zu.
        let hosting = NSHostingView(rootView: sheet)
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: hosting.fittingSize), styleMask: .borderless,
            backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds)
        else { throw CocoaError(.fileWriteUnknown) }
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url, options: .atomic)
        print(url.path(percentEncoded: false))
    }

    private static func states(
        _ model: AppModel, position: DockPosition, design: WidgetDesign, open: [Int?]? = nil
    ) -> [DockState] {
        let items = [
            DockItem(kind: .app(bundleID: "com.apple.finder", path: "/System/Library/CoreServices/Finder.app")),
            DockItem(kind: .app(bundleID: "com.apple.Safari", path: "/Applications/Safari.app")),
            DockItem(kind: .system(.trash)),
            DockItem(kind: .separator),
        ] + WidgetKind.allCases.compactMap { kind in
            WidgetTemplate.templates(kind).first.map { DockItem(kind: .widget($0.widget)) }
        }
        model.document.settings.widgetDesign = design
        model.document.settings.runningApps = .inDock
        // Glas lässt sich ohne Fenster nicht zeichnen.
        model.document.settings.appearance.dock = SurfaceBackground(
            kind: .color, color: RGBA(hex: 0x1B1E26), opacity: 0.92
        )
        model.document.primaryBar.items = items
        model.document.primaryBar.settings = DockBarSettings(
            position: position, iconSize: 80, maxLength: 1, style: .slim
        )
        let open = open ?? [nil, 0, 1, 4, 5, 6, 7, items.count - 1]
        return open.map { index in
            let state = DockState(model: model, barID: model.document.primaryBar.id, systemTiles: SystemTiles())
            state.update(runningApps: [RunningApp(bundleID: "com.apple.finder", path: "")])
            state.update(screenSize: CGSize(width: 1600, height: 1000), allottedLength: nil)
            state.hovered = index.map { .item(items[$0].id) }
            return state
        }
    }
}

private struct SlimSheet: View {
    let states: [DockState]
    let position: DockPosition
    let scheme: ColorScheme

    var body: some View {
        let layout = position.isHorizontal
            ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(spacing: 14))
        layout {
            ForEach(Array(states.enumerated()), id: \.offset) { _, state in
                let reach = state.slimReach
                SlimDockView(state: state, isPreview: true)
                    .frame(
                        width: position.isHorizontal ? state.size.width + 120 : reach.across + 16,
                        height: position.isHorizontal ? reach.across + 16 : state.size.height + 120
                    )
                    .background(Color(RGBA(hex: 0x7F93A8)))
            }
        }
        .padding(14)
        .background(scheme == .dark ? Color.black : Color(white: 0.93))
        .environment(\.colorScheme, scheme)
    }
}

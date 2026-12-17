import AppKit
import DockyCore
import SwiftUI

@main
enum DockyMain {
    @MainActor static func main() {
        let arguments = CommandLine.arguments
        if let flag = arguments.firstIndex(of: "--render-settings") {
            guard arguments.indices.contains(flag + 1) else { fail("Aufruf: Docky --render-settings <Ordner>") }
            do {
                try SettingsRenderer.render(to: URL(filePath: arguments[flag + 1], directoryHint: .isDirectory))
            } catch {
                fail("\(error)")
            }
            exit(0)
        }
        if let flag = arguments.firstIndex(of: "--render-slim") {
            guard arguments.indices.contains(flag + 1) else { fail("Aufruf: Docky --render-slim <Ordner>") }
            do {
                try SlimRenderer.render(to: URL(filePath: arguments[flag + 1], directoryHint: .isDirectory))
            } catch {
                fail(error.localizedDescription)
            }
            exit(0)
        }
        guard let flag = arguments.firstIndex(of: "--render-widgets") else { return DockyApp.main() }
        // Nur zeichnen: Ohne `AppDelegate` und `AppModel` werden weder Daten noch System berührt.
        guard arguments.indices.contains(flag + 1) else {
            fail("Aufruf: Docky --render-widgets <Ordner>")
        }
        do {
            try WidgetRenderer.render(to: URL(filePath: arguments[flag + 1], directoryHint: .isDirectory))
        } catch {
            fail(error.localizedDescription)
        }
        exit(0)
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }
}

/// Zeichnet alle Vorlagen der Galerie in Übersichtsbilder, je Design hell und dunkel.
@MainActor
private enum WidgetRenderer {
    static func render(to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let sand = ColorPalette.builtIn.first { $0.id == "sand" }
        var light = DockySettings()
        if let sand { light.apply(sand) }
        for design in WidgetDesign.allCases {
            try write(
                Sheet(design: design, background: SurfaceBackground(), ground: RGBA(hex: 0x3A3D42), scheme: .dark),
                to: folder.appending(path: "widgets-\(design.rawValue)-dark.png")
            )
            try write(
                Sheet(
                    design: design, background: light.appearance.widgets, ground: light.appearance.dock.color,
                    scheme: .light
                ),
                to: folder.appending(path: "widgets-\(design.rawValue)-light.png")
            )
        }
    }

    private static func write(_ sheet: Sheet, to url: URL) throws {
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url, options: .atomic)
        print(url.path(percentEncoded: false))
    }
}

private struct Sheet: View {
    let design: WidgetDesign
    let background: SurfaceBackground
    let ground: RGBA
    let scheme: ColorScheme

    private static let columns = 5
    private static let tile: CGFloat = 64

    var body: some View {
        let templates = WidgetTemplate.all
        let rows = stride(from: 0, to: templates.count, by: Self.columns).map {
            Array(templates[$0..<min($0 + Self.columns, templates.count)])
        }
        // Kein Grid mit verzögertem Aufbau: Ohne Fenster würde es leer bleiben.
        Grid(horizontalSpacing: 16, verticalSpacing: 14) {
            ForEach(rows, id: \.first?.id) { row in
                GridRow {
                    ForEach(row) { template in
                        VStack(spacing: 5) {
                            WidgetView(
                                widget: template.widget, size: Self.tile, context: nil,
                                previewBackground: background, previewDesign: design
                            )
                            Text(verbatim: template.title)
                                .font(.system(size: 10))
                                .foregroundStyle(.instrument(.secondaryInk))
                        }
                    }
                }
            }
        }
        .padding(24)
        .background(Color(ground))
        .environment(\.colorScheme, scheme)
    }
}

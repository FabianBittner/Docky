import AppKit
import DockyCore
import SwiftUI

/// Zeichnet jede Seite der Einstellungen in ein Bild (`--render-settings <Ordner>`), hell und dunkel.
/// Das Dokument liegt in einem temporären Ordner, echte Daten und System bleiben unberührt.
@MainActor
enum SettingsRenderer {
    static func render(to folder: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let temporary = manager.temporaryDirectory.appending(path: "docky-settings-\(UUID().uuidString)")
        try manager.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: temporary) }
        let model = AppModel(store: DocumentStore(fileURL: temporary.appending(path: "docky.json")))
        for (name, page) in pages(model) {
            for scheme in [ColorScheme.light, .dark] {
                let view = page
                    .frame(width: 640, height: 1600, alignment: .top)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .environment(\.colorScheme, scheme)
                let hosting = NSHostingView(rootView: view)
                let window = NSWindow(
                    contentRect: CGRect(origin: .zero, size: CGSize(width: 640, height: 1600)),
                    styleMask: .borderless, backing: .buffered, defer: true
                )
                window.isReleasedWhenClosed = false
                window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
                window.contentView = hosting
                hosting.layoutSubtreeIfNeeded()
                guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds)
                else { throw CocoaError(.fileWriteUnknown) }
                hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
                guard let data = bitmap.representation(using: .png, properties: [:])
                else { throw CocoaError(.fileWriteUnknown) }
                let url = folder.appending(path: "settings-\(name)-\(scheme == .dark ? "dark" : "light").png")
                try data.write(to: url, options: .atomic)
                print(url.path(percentEncoded: false))
            }
        }
    }

    private static func pages(_ model: AppModel) -> [(String, AnyView)] {
        SettingsTab.allCases.map { tab in ("\(tab)", AnyView(SettingsPageView(model: model, tab: tab))) }
    }
}

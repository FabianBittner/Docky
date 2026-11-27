import Foundation
import os

/// Alles, was Docky dauerhaft speichert.
public struct DockyDocument: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 4

    public var schemaVersion: Int
    public var items: [DockItem]
    public var settings: DockySettings

    public init(
        schemaVersion: Int = DockyDocument.currentSchemaVersion,
        items: [DockItem] = DockyDocument.defaultItems(),
        settings: DockySettings = DockySettings()
    ) {
        self.schemaVersion = schemaVersion
        self.items = items
        self.settings = settings
    }

    public static func defaultItems() -> [DockItem] {
        [
            DockItem(kind: .app(
                bundleID: "com.apple.finder",
                path: "/System/Library/CoreServices/Finder.app"
            )),
            DockItem(kind: .separator),
            DockItem(kind: .system(.trash)),
        ]
    }

    /// Fehlende `items` oder `settings` fallen auf die Defaults zurück.
    /// Einzelne unlesbare Einträge (z. B. unbekannter Typ) werden übersprungen.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        if let tolerant = try container.decodeIfPresent([TolerantDockItem].self, forKey: .items) {
            items = tolerant.compactMap(\.item)
        } else {
            items = Self.defaultItems()
        }
        settings = try container.decodeIfPresent(DockySettings.self, forKey: .settings)
            ?? DockySettings()
    }
}

private let logger = Logger(subsystem: "local.docky.Docky", category: "document")

/// Liest einen Eintrag oder gibt ihn auf, ohne die übrige Liste zu verlieren.
struct TolerantDockItem: Decodable {
    let item: DockItem?

    init(from decoder: any Decoder) {
        do {
            item = try DockItem(from: decoder)
        } catch {
            logger.warning("Dock-Eintrag übersprungen: \(String(describing: error), privacy: .public)")
            item = nil
        }
    }
}

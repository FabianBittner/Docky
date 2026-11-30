import Foundation
import os

/// Alles, was Docky dauerhaft speichert.
public struct DockyDocument: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 5

    public var schemaVersion: Int
    /// Alle Leisten, nie leer. Die erste ist die Hauptleiste.
    public var bars: [DockBar] {
        didSet { if bars.isEmpty { bars = [DockBar()] } }
    }
    public var settings: DockySettings

    public init(
        schemaVersion: Int = DockyDocument.currentSchemaVersion,
        bars: [DockBar] = [DockBar()],
        settings: DockySettings = DockySettings()
    ) {
        self.schemaVersion = schemaVersion
        self.bars = bars.isEmpty ? [DockBar()] : bars
        self.settings = settings
    }

    /// Ein Dokument mit einer einzigen Leiste.
    public init(
        items: [DockItem],
        bar: DockBarSettings = DockBarSettings(),
        settings: DockySettings = DockySettings()
    ) {
        self.init(bars: [DockBar(items: items, settings: bar)], settings: settings)
    }

    public func bar(id: DockBar.ID) -> DockBar? {
        bars.first { $0.id == id }
    }

    /// Ändert genau diese Leiste; eine unbekannte ID bewirkt nichts.
    public mutating func updateBar(id: DockBar.ID, _ change: (inout DockBar) -> Void) {
        guard let index = bars.firstIndex(where: { $0.id == id }) else { return }
        var bar = bars[index]
        change(&bar)
        bar.id = id
        bars[index] = bar
    }

    /// Eintrags-IDs sind nur innerhalb ihrer Leiste eindeutig.
    public func item(_ itemID: DockItem.ID, in barID: DockBar.ID) -> DockItem? {
        bar(id: barID)?.items.first { $0.id == itemID }
    }

    public mutating func updateItem(
        _ itemID: DockItem.ID, in barID: DockBar.ID, _ change: (inout DockItem) -> Void
    ) {
        updateBar(id: barID) { bar in
            guard let index = bar.items.firstIndex(where: { $0.id == itemID }) else { return }
            change(&bar.items[index])
        }
    }

    /// Die Hauptleiste.
    public var primaryBar: DockBar {
        get { bars[0] }
        set { bars[0] = newValue }
    }

    /// Die Einträge der Hauptleiste.
    public var items: [DockItem] {
        get { primaryBar.items }
        set { primaryBar.items = newValue }
    }

    public var isAnyBarEnabled: Bool { bars.contains { $0.settings.enabled } }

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

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, bars, settings
    }

    /// Fehlende oder unbrauchbare `bars` ergeben eine Default-Leiste, fehlende `settings` die Defaults.
    /// Einzelne unlesbare Leisten werden übersprungen, doppelte Leisten-IDs ersetzt.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        var seen: Set<DockBar.ID> = []
        let bars = container.tolerant(.bars, [TolerantDockBar]()).compactMap(\.bar).map { bar in
            var bar = bar
            if !seen.insert(bar.id).inserted {
                bar.id = UUID()
                seen.insert(bar.id)
            }
            return bar
        }
        let settings = try container.decodeIfPresent(DockySettings.self, forKey: .settings)
            ?? DockySettings()
        self.init(schemaVersion: schemaVersion, bars: bars, settings: settings)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(bars, forKey: .bars)
        try container.encode(settings, forKey: .settings)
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

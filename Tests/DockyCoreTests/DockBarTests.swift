import Foundation
import Testing
@testable import DockyCore

/// Jeder Test arbeitet in einem eigenen temporären Verzeichnis, nie im echten Application Support.
@Suite final class DockBarTests {
    private let directory: URL
    private let fileURL: URL
    private var folder: URL { fileURL.deletingLastPathComponent() }

    init() {
        directory = URL.temporaryDirectory.appending(path: "DockyTests-\(UUID().uuidString)")
        fileURL = directory.appending(path: "Docky/docky.json")
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    private func write(_ text: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: fileURL)
    }

    private func backups() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasPrefix("docky.v4-backup-") && $0.hasSuffix(".json") }
    }

    private func decode(_ json: String) throws -> DockyDocument {
        try JSONDecoder().decode(DockyDocument.self, from: Data(json.utf8))
    }

    /// Das Format von Version 4, wörtlich: Kein Wert entspricht dem Default.
    private static let version4 = """
    {"schemaVersion": 4, "items": [
        {"id": "00000000-0000-0000-0000-000000000001", "type": "app",
         "bundleID": "com.example.app", "path": "/Applications/Example.app",
         "customIcon": "eigen.png", "imported": true},
        {"id": "00000000-0000-0000-0000-000000000002", "type": "appFolder", "name": "Werkzeug", "apps": [
            {"id": "00000000-0000-0000-0000-000000000003", "type": "app",
             "bundleID": "com.example.tool", "path": "/Applications/Tool.app"}
        ]},
        {"id": "00000000-0000-0000-0000-000000000004", "type": "separator"},
        {"id": "00000000-0000-0000-0000-000000000005", "type": "widget", "widget": "clock",
         "options": {"style": "flip"}}
    ], "settings": {
        "dockEnabled": false, "position": "left", "mode": "floating",
        "floatingPositions": {"A": {"x": 0.2, "y": 0.8}}, "floatingScreen": "A",
        "iconSize": 96, "maxLength": 0.5, "bottomMargin": 33, "autoFit": false, "showLabels": true,
        "hotKey": {"keyCode": 3, "modifiers": 12},
        "runningApps": "folder", "appleDock": "autoHide", "showWithAppleDock": true,
        "importsAppleDockApps": true, "theme": "light",
        "appearance": {"dock": {"kind": "color"}, "widgets": {"kind": "clearGlass"}},
        "clipboard": {"isEnabled": true, "limit": 50},
        "pomodoro": {"focusMinutes": 33},
        "wallpaper": {"isActive": true},
        "launcher": {"isEnabled": false},
        "notch": {"width": 500, "notices": {"duration": 9}},
        "player": {"style": "vinyl"}
    }}
    """

    @Test func version4BecomesFirstBarWithoutLoss() throws {
        try write(Self.version4)
        let document = DocumentStore(fileURL: fileURL).load().document

        #expect(document.schemaVersion == DockyDocument.currentSchemaVersion)
        #expect(document.bars.count == 1)
        let bar = document.primaryBar
        #expect(bar.name.isEmpty)
        #expect(bar.items.map(\.id.uuidString) == (1...5).filter { $0 != 3 }.map {
            "00000000-0000-0000-0000-00000000000\($0)"
        })
        #expect(bar.items[0].kind == .app(bundleID: "com.example.app", path: "/Applications/Example.app"))
        #expect(bar.items[0].customIcon == "eigen.png")
        #expect(bar.items[0].isImported)
        #expect(document.folderApps(bar.items[1].id).map(\.kind)
            == [.app(bundleID: "com.example.tool", path: "/Applications/Tool.app")])
        guard case let .appFolder(name, _) = bar.items[1].kind else {
            Issue.record("Ordner fehlt")
            return
        }
        #expect(name == "Werkzeug")
        #expect(bar.items[2].kind == .separator)
        #expect(bar.items[3].kind == .widget(.clock(ClockOptions(style: .flip))))
        #expect(bar.settings == DockBarSettings(
            enabled: false, position: .left, iconSize: 96, maxLength: 0.5, bottomMargin: 33,
            autoFit: false, hotKey: HotKey(keyCode: 3, modifiers: [.shift, .command]), showLabels: true,
            runningApps: .folder, mode: .floating, floatingPositions: ["A": DockAnchor(x: 0.2, y: 0.8)], floatingScreen: "A"
        ))

        let global = document.settings
        #expect(global.appleDock == .autoHide)
        #expect(global.showWithAppleDock)
        #expect(global.importsAppleDockApps)
        #expect(global.theme == .light)
        #expect(global.appearance.dock.kind == .color)
        #expect(global.appearance.widgets.kind == .clearGlass)
        #expect(global.clipboard.isEnabled)
        #expect(global.clipboard.limit == 50)
        #expect(global.pomodoro.focusMinutes == 33)
        #expect(!global.launcher.isEnabled)
        #expect(global.notices.duration == 9)
        #expect(global.player.style == .vinyl)
    }

    @Test func olderFilesKeepRunningAppsOnlyInFirstBar() throws {
        let json = """
        {"schemaVersion": 5, "settings": {"runningApps": "folder"}, "bars": [
            {"id": "00000000-0000-0000-0000-0000000000A1", "name": "", "items": [], "settings": {}},
            {"id": "00000000-0000-0000-0000-0000000000A2", "name": "", "items": [], "settings": {}}
        ]}
        """
        try write(json)
        let document = DocumentStore(fileURL: fileURL).load().document
        #expect(document.schemaVersion == 6)
        #expect(document.bars.map(\.settings.runningApps) == [.folder, .off])
    }

    @Test func newBarsShowNoRunningApps() {
        var document = DockyDocument()
        let added = document.addBar(after: nil)
        #expect(document.bar(id: added)?.settings.runningApps == .off)
        let copy = document.duplicateBar(document.primaryBar.id, name: "Kopie")
        #expect(copy.flatMap { document.bar(id: $0) }?.settings.runningApps == .off)
        #expect(document.primaryBar.settings.runningApps == .inDock)
    }

    @Test func migrationMovesBarKeysOutOfGlobalSettings() throws {
        let json = try #require(
            JSONSerialization.jsonObject(with: Data(Self.version4.utf8)) as? [String: Any]
        )
        let result = try Migrator().migrate(json)
        #expect(result["items"] == nil)
        let settings = try #require(result["settings"] as? [String: Any])
        let bar = try #require((result["bars"] as? [[String: Any]])?.first)
        let barSettings = try #require(bar["settings"] as? [String: Any])
        #expect(barSettings.count == 12)
        #expect(Set(barSettings.keys).isDisjoint(with: settings.keys))
        #expect(settings.count == 11)
    }

    @Test func migrationKeepsByteIdenticalBackup() throws {
        try write(Self.version4)
        let status = DocumentStore(fileURL: fileURL).load().status

        guard case let .migrated(from: 4, backupURL) = status else {
            Issue.record("Unerwarteter Status: \(status)")
            return
        }
        #expect(!status.isReadOnly)
        #expect(try backups() == [backupURL.lastPathComponent])
        #expect(!backupURL.lastPathComponent.contains(":"))
        #expect(try Data(contentsOf: backupURL) == Data(Self.version4.utf8))
        // Erst das Speichern ändert die Datei.
        #expect(try Data(contentsOf: fileURL) == Data(Self.version4.utf8))
    }

    @Test func secondStartNeedsNoMigration() throws {
        try write(Self.version4)
        let store = DocumentStore(fileURL: fileURL)
        let first = store.load().document
        try store.save(first)
        let (second, status) = DocumentStore(fileURL: fileURL).load()

        #expect(status == .ok)
        #expect(second == first)
        #expect(second.bars[0].id == first.bars[0].id)
        #expect(try backups().count == 1)
    }

    @Test func failedBackupLeavesFileUntouched() throws {
        try write(Self.version4)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        }
        let store = DocumentStore(fileURL: fileURL)
        let (document, status) = store.load()

        #expect(status == .readOnlyInaccessible)
        #expect(document.primaryBar.settings.iconSize == 96)
        #expect(document.items.count == 4)
        #expect(throws: DocumentStore.SaveError.readOnly) { try store.save(document) }
        #expect(try Data(contentsOf: fileURL) == Data(Self.version4.utf8))
        #expect(try backups().isEmpty)
    }

    @Test func fileWithoutSchemaVersionMovesIntoFirstBar() throws {
        try write(#"{"settings": {"dockEnabled": false}}"#)
        let (document, status) = DocumentStore(fileURL: fileURL).load()

        guard case .migrated(from: 1, _) = status else {
            Issue.record("Unerwarteter Status: \(status)")
            return
        }
        #expect(document.schemaVersion == DockyDocument.currentSchemaVersion)
        #expect(document.bars.count == 1)
        #expect(!document.bars[0].settings.enabled)
        #expect(!document.isAnyBarEnabled)
        #expect(document.items.map(\.kind) == DockyDocument.defaultItems().map(\.kind))
    }

    @Test(arguments: [
        #"{"schemaVersion": 4, "items": 5}"#,
        #"{"schemaVersion": 4, "settings": 5}"#,
    ])
    func corruptOldFileLeavesNoMigrationBackup(content: String) throws {
        try write(content)
        let status = DocumentStore(fileURL: fileURL).load().status

        guard case .recoveredFromCorrupt = status else {
            Issue.record("Unerwarteter Status: \(status)")
            return
        }
        #expect(try backups().isEmpty)
    }

    @Test func unreadableItemsAndBarsAreSkipped() throws {
        try write("""
        {"schemaVersion": 6, "bars": [
            {"id": "00000000-0000-0000-0000-00000000000A", "name": "Eins", "items": [
                {"id": "00000000-0000-0000-0000-000000000001", "type": "separator"},
                {"id": "00000000-0000-0000-0000-000000000002", "type": "hologram"}
            ]},
            "keine Leiste",
            {"id": "kaputt", "name": "Zwei", "items": []}
        ]}
        """)
        let (document, status) = DocumentStore(fileURL: fileURL).load()

        #expect(status == .ok)
        #expect(document.bars.map(\.name) == ["Eins", "Zwei"])
        #expect(document.bars[0].id.uuidString == "00000000-0000-0000-0000-00000000000A")
        #expect(document.bars[0].items.map(\.kind) == [.separator])
        #expect(document.bars[1].items.isEmpty)
    }

    @Test(arguments: [
        #"{"schemaVersion": 6}"#,
        #"{"schemaVersion": 6, "bars": []}"#,
        #"{"schemaVersion": 6, "bars": 3}"#,
        #"{"schemaVersion": 6, "bars": null}"#,
        #"{"schemaVersion": 6, "bars": ["nichts", 7]}"#,
    ])
    func unusableBarsGiveOneDefaultBar(json: String) throws {
        let document = try decode(json)
        #expect(document.bars.count == 1)
        #expect(document.bars[0].settings == DockBarSettings())
        #expect(document.items.map(\.kind) == DockyDocument.defaultItems().map(\.kind))
    }

    @Test func barSettingsDecodeTolerantly() throws {
        let document = try decode("""
        {"schemaVersion": 6, "bars": [{"settings": {
            "iconSize": 1000, "position": "oben", "screen": 7, "appearance": "bunt",
            "hotKey": {"keyCode": 2, "modifiers": 0}
        }}]}
        """)
        let settings = document.primaryBar.settings
        #expect(settings.iconSize == 128)
        #expect(settings.position == .bottom)
        #expect(settings.screen == nil)
        #expect(settings.appearance == nil)
        #expect(settings.hotKey == .defaultToggleDock)
        #expect(document.items.map(\.kind) == DockyDocument.defaultItems().map(\.kind))
    }

    @Test func severalBarsSurviveSaving() throws {
        let appearance = BarAppearance(theme: .light, dock: SurfaceBackground(kind: .color))
        let document = DockyDocument(bars: [
            DockBar(name: "Eins"),
            DockBar(name: "Zwei", items: [], settings: DockBarSettings(screen: "B", appearance: appearance)),
        ])
        try DocumentStore(fileURL: fileURL).save(document)
        #expect(DocumentStore(fileURL: fileURL).load().document == document)
        #expect(try String(contentsOf: fileURL, encoding: .utf8).contains(#""dockEnabled" : true"#))
    }

    @Test func documentNeverLosesItsLastBar() {
        var document = DockyDocument(bars: [])
        #expect(document.bars.count == 1)
        document.bars.removeAll()
        #expect(document.bars.count == 1)
    }

    @Test func effectiveAppearancePrefersOverride() {
        let own = BarAppearance(theme: .light, dock: SurfaceBackground(kind: .clearGlass))
        let document = DockyDocument(
            bars: [DockBar(), DockBar(settings: DockBarSettings(appearance: own))]
        )
        #expect(document.theme(for: document.bars[0]) == .dark)
        #expect(document.dockBackground(for: document.bars[0]) == document.settings.appearance.dock)
        #expect(document.theme(for: document.bars[1]) == .light)
        #expect(document.dockBackground(for: document.bars[1]) == own.dock)
    }


    // MARK: - Leisten-ID, Rand, Ausrichtung, Bildschirm

    @Test func missingPlacementFieldsGetDefaultsWithoutMigration() throws {
        try write(#"{"schemaVersion": 6, "bars": [{"settings": {"position": "left", "screen": "A"}}]}"#)
        let (document, status) = DocumentStore(fileURL: fileURL).load()
        #expect(status == .ok)
        #expect(document.primaryBar.settings.alignment == .center)
        #expect(document.primaryBar.settings.missingScreen == .fallback)
        #expect(document.primaryBar.settings.screen == "A")
        #expect(try backups().isEmpty)
    }

    @Test func topAlignmentAndScreenRuleSurviveSaving() throws {
        let settings = DockBarSettings(position: .top, screen: "B", alignment: .end, missingScreen: .hide)
        let document = DockyDocument(bars: [DockBar(settings: settings)])
        try DocumentStore(fileURL: fileURL).save(document)
        let loaded = DocumentStore(fileURL: fileURL).load().document
        #expect(loaded == document)
        #expect(loaded.schemaVersion == DockyDocument.currentSchemaVersion)
    }

    @Test func unknownPlacementValuesFallBack() throws {
        let document = try decode("""
        {"schemaVersion": 6, "bars": [{"settings": {
            "position": "diagonal", "alignment": "quer", "missingScreen": 4
        }}]}
        """)
        let settings = document.primaryBar.settings
        #expect(settings.position == .bottom)
        #expect(settings.alignment == .center)
        #expect(settings.missingScreen == .fallback)
    }

    @Test func alwaysVisibleAndAppleDockModeSurviveSaving() throws {
        let settings = DockBarSettings(mode: .appleDock, alwaysVisible: true)
        let document = DockyDocument(bars: [DockBar(settings: settings)])
        try DocumentStore(fileURL: fileURL).save(document)
        let loaded = DocumentStore(fileURL: fileURL).load().document
        #expect(loaded.primaryBar.settings.alwaysVisible)
        #expect(loaded.primaryBar.settings.mode == .appleDock)
        #expect(DockBarSettings.newBar(like: settings, screen: "A", anchor: nil).alwaysVisible)
    }

    @Test func missingOrUnknownAlwaysVisibleIsOff() throws {
        let missing = try decode(#"{"schemaVersion": 6, "bars": [{"settings": {"mode": "edge"}}]}"#)
        #expect(!missing.primaryBar.settings.alwaysVisible)
        let unknown = try decode(#"{"schemaVersion": 6, "bars": [{"settings": {"alwaysVisible": "ja", "mode": "neu"}}]}"#)
        #expect(!unknown.primaryBar.settings.alwaysVisible)
        #expect(unknown.primaryBar.settings.mode == .edge)
    }

    @Test func duplicateBarIDsAreReplaced() throws {
        let id = "00000000-0000-0000-0000-00000000000A"
        let document = try decode("""
        {"schemaVersion": 6, "bars": [
            {"id": "\(id)", "name": "Eins"}, {"id": "\(id)", "name": "Zwei"}, {"id": "\(id)", "name": "Drei"}
        ]}
        """)
        #expect(document.bars.map(\.name) == ["Eins", "Zwei", "Drei"])
        #expect(Set(document.bars.map(\.id)).count == 3)
        #expect(document.bars[0].id.uuidString == id)
    }

    /// Zwei Leisten mit denselben Eintrags-IDs.
    private func twins() -> (DockyDocument, [DockItem]) {
        let items = [
            DockItem(kind: .app(bundleID: "a", path: "/A.app")),
            DockItem(kind: .appFolder(name: "Ordner", apps: [DockItem(kind: .app(bundleID: "b", path: "/B.app"))])),
            DockItem(kind: .system(.trash)),
        ]
        return (DockyDocument(bars: [DockBar(items: items), DockBar(items: items)]), items)
    }

    @Test func commandsByBarIDChangeOnlyThatBar() {
        let (start, items) = twins()
        let second = start.bars[1].id
        var document = start
        document.updateBar(id: second) {
            $0.moveItem(items[2].id, to: 0)
            $0.renameFolder(items[1].id, to: "Neu")
            $0.removeItem(items[0].id)
            $0.insert([DockItem(kind: .separator)], at: 0)
        }
        document.updateItem(items[2].id, in: second) { $0.customIcon = "eigen.png" }
        #expect(document.bars[0] == start.bars[0])
        #expect(document.bars[1] != start.bars[1])
        #expect(document.item(items[2].id, in: second)?.customIcon == "eigen.png")
        #expect(document.item(items[2].id, in: start.bars[0].id)?.customIcon == nil)
        #expect(document.bar(id: second) == document.bars[1])
    }

    @Test func unknownIDsChangeNothing() {
        let (start, items) = twins()
        var document = start
        document.updateBar(id: UUID()) { $0.items = [] }
        document.updateItem(items[0].id, in: UUID()) { $0.customIcon = "x" }
        document.updateItem(UUID(), in: start.bars[0].id) { $0.customIcon = "x" }
        #expect(document == start)
        #expect(document.bar(id: UUID()) == nil)
        #expect(document.item(items[0].id, in: UUID()) == nil)
    }

    @Test func updatingKeepsTheBarID() {
        var document = DockyDocument()
        let id = document.primaryBar.id
        document.updateBar(id: id) { $0 = DockBar(name: "Andere") }
        #expect(document.primaryBar.id == id)
        #expect(document.primaryBar.name == "Andere")
    }
    // MARK: - Presets

    private func twoBars() -> DockyDocument {
        let own = BarAppearance(theme: .system)
        let place = WeatherPlace(name: "Berlin", latitude: 52.5, longitude: 13.4)
        return DockyDocument(bars: [
            DockBar(items: [
                DockItem(kind: .separator), DockItem(kind: .widget(.clock(ClockOptions()))),
            ], settings: DockBarSettings(appearance: own)),
            DockBar(items: [
                DockItem(kind: .widget(.weather(WeatherOptions(place: place)))),
                DockItem(kind: .system(.trash)),
            ]),
        ])
    }

    @Test func presetForAllBarsSetsGlobalsAndClearsOverrides() throws {
        let preset = try #require(Preset.builtIn.first { $0.id == "daylight" })
        var document = twoBars()
        document.apply(preset, to: .all)

        #expect(document.settings.theme == preset.theme)
        #expect(document.settings.appearance == preset.appearance)
        #expect(document.bars.allSatisfy { $0.settings.appearance == nil })
        for bar in document.bars {
            #expect(bar.items.count == 1 + preset.widgets.count)
        }
        // Jede Leiste behält ihren eigenen Wetter-Ort.
        let places = document.bars.map { bar in
            bar.items.compactMap { item -> String? in
                if case let .widget(.weather(options)) = item.kind { options.place?.name ?? "-" } else { nil }
            }
        }
        #expect(places == [["-"], ["Berlin"]])
    }

    @Test func presetForAllWithOneBarReplacesWidgetsAndColors() throws {
        let preset = try #require(Preset.builtIn.first { $0.id == "monitor" })
        let start = DockyDocument(items: DockyDocument.defaultItems())
        var document = start
        document.apply(preset, to: .all)

        #expect(document.items.map(\.kind)
            == DockyDocument.defaultItems().map(\.kind) + preset.widgets.map { .widget($0) })
        #expect(document.settings == DockySettings(theme: preset.theme, appearance: preset.appearance))
        #expect(document.primaryBar.settings == DockBarSettings())
        #expect(document.primaryBar.id == start.primaryBar.id)
    }

    @Test func presetForOneBarLeavesEverythingElse() throws {
        let preset = try #require(Preset.builtIn.first { $0.id == "daylight" })
        let start = twoBars()
        var document = start
        document.apply(preset, to: .bar(start.bars[1].id))

        #expect(document.settings == start.settings)
        #expect(document.bars[0] == start.bars[0])
        #expect(document.bars[1].settings.appearance
            == BarAppearance(theme: preset.theme, dock: preset.appearance.dock))
        #expect(document.bars[1].items.count == 1 + preset.widgets.count)
        #expect(document.bars[1].items.last == start.bars[1].items.last)

        var unchanged = start
        unchanged.apply(preset, to: .bar(UUID()))
        #expect(unchanged == start)
    }

    @Test func oldFilesLoadWithHotKeyDefaults() throws {
        let doc = try decode(#"{"schemaVersion": 6, "bars": [{"id": "00000000-0000-0000-0000-0000000000A1"}]}"#)
        #expect(doc.bars[0].settings.hotKeyEnabled)
        #expect(doc.bars[0].settings.hotKey == .defaultToggleDock)
        #expect(doc.settings.allBarsHotKeyEnabled == false)
        #expect(doc.settings.allBarsHotKey == DockySettings.defaultAllBarsHotKey)
        #expect(DockySettings.defaultAllBarsHotKey.keyCode == 11)
    }

    @Test func newHotKeyFieldsSurviveRoundtrip() throws {
        var doc = DockyDocument()
        doc.bars[0].settings.hotKeyEnabled = false
        doc.settings.allBarsHotKeyEnabled = true
        doc.settings.allBarsHotKey = HotKey(keyCode: 5, modifiers: [.command, .shift])
        let data = try JSONEncoder().encode(doc)
        #expect(try JSONDecoder().decode(DockyDocument.self, from: data) == doc)
    }

    @Test func invalidAllBarsHotKeyFallsBack() throws {
        let doc = try decode(#"{"schemaVersion": 6, "settings": {"allBarsHotKey": {"keyCode": 3, "modifiers": 4}}}"#)
        #expect(doc.settings.allBarsHotKey == DockySettings.defaultAllBarsHotKey)
    }
}

@Suite struct PaletteSelectionTests {
    @Test func appliedPaletteIsRecognized() {
        var settings = DockySettings()
        #expect(ColorPalette.builtIn.allSatisfy { !$0.isApplied(to: settings) })
        for palette in ColorPalette.builtIn {
            settings.apply(palette)
            #expect(ColorPalette.builtIn.filter { $0.isApplied(to: settings) } == [palette])
        }
        // Eine eigene Änderung hebt die Auswahl auf.
        settings.appearance.dock.opacity = 0.5
        #expect(ColorPalette.builtIn.allSatisfy { !$0.isApplied(to: settings) })
    }

    @Test func noticesMoveOutOfTheOldNotchSettings() throws {
        let old = #"{"notch": {"notices": {"duration": 7, "lowBattery": 30}}}"#
        let settings = try JSONDecoder().decode(DockySettings.self, from: Data(old.utf8))
        #expect(settings.notices.duration == 7)
        #expect(settings.notices.lowBattery == 30)
        let encoded = String(decoding: try JSONEncoder().encode(settings), as: UTF8.self)
        #expect(!encoded.contains("\"notch\""))
    }
}

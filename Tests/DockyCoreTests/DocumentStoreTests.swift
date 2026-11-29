import Foundation
import Testing
@testable import DockyCore

/// Jeder Test arbeitet in einem eigenen temporären Verzeichnis, nie im echten Application Support.
@Suite final class DocumentStoreTests {
    private let directory: URL
    private let fileURL: URL

    init() {
        directory = URL.temporaryDirectory.appending(path: "DockyTests-\(UUID().uuidString)")
        fileURL = directory.appending(path: "Docky/docky.json")
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    private func write(_ text: String) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(text.utf8).write(to: fileURL)
    }

    private func isDefault(_ document: DockyDocument) -> Bool {
        document.schemaVersion == DockyDocument.currentSchemaVersion
            && document.settings == DockySettings()
            && document.bars.map(\.settings) == [DockBarSettings()]
            && document.items.map(\.kind) == DockyDocument.defaultItems().map(\.kind)
    }

    private func expectMigratedFromOne(_ status: DocumentStatus) {
        guard case .migrated(from: 1, _) = status else {
            Issue.record("Unerwarteter Status: \(status)")
            return
        }
    }

    @Test func defaultFileURLPointsIntoApplicationSupport() {
        #expect(DocumentStore.defaultFileURL.path.hasSuffix("/Library/Application Support/Docky/docky.json"))
    }

    @Test func missingFileGivesDefaults() {
        let (document, status) = DocumentStore(fileURL: fileURL).load()
        #expect(status == .created)
        #expect(isDefault(document))
        #expect(!FileManager.default.fileExists(atPath: fileURL.path))
    }

    @Test(arguments: [
        "{ kaputt",
        "",
        "[1, 2]",
        #"{"schemaVersion": "eins"}"#,
        #"{"schemaVersion": true}"#,
        #"{"schemaVersion": 0}"#,
        #"{"schemaVersion": 1, "items": 5}"#,
    ])
    func corruptFileIsBackedUp(content: String) throws {
        try write(content)
        let store = DocumentStore(fileURL: fileURL)
        let (document, status) = store.load()

        guard case let .recoveredFromCorrupt(backupURL) = status else {
            Issue.record("Unerwarteter Status: \(status)")
            return
        }
        #expect(isDefault(document))
        #expect(backupURL.deletingLastPathComponent().path == fileURL.deletingLastPathComponent().path)
        #expect(backupURL.lastPathComponent.hasPrefix("docky.corrupt-"))
        #expect(backupURL.pathExtension == "json")
        #expect(!backupURL.lastPathComponent.contains(":"))
        #expect(try Data(contentsOf: backupURL) == Data(content.utf8))
        #expect(!FileManager.default.fileExists(atPath: fileURL.path))

        try store.save(document)
        #expect(DocumentStore(fileURL: fileURL).load().status == .ok)
    }

    @Test func existingBackupIsNotOverwritten() throws {
        let date = Date(timeIntervalSince1970: 0)
        var backups: [URL] = []
        for content in ["erstes", "zweites"] {
            try write(content)
            let status = DocumentStore(fileURL: fileURL, now: { date }).load().status
            guard case let .recoveredFromCorrupt(backupURL) = status else {
                Issue.record("Unerwarteter Status: \(status)")
                return
            }
            backups.append(backupURL)
        }
        #expect(try String(contentsOf: backups[0], encoding: .utf8) == "erstes")
        #expect(try String(contentsOf: backups[1], encoding: .utf8) == "zweites")
    }

    @Test(arguments: [
        #"{"schemaVersion": 6, "items": [], "settings": {"iconSize": 64}, "neu": true}"#,
        #"{"schemaVersion": 99, "items": "ganz anderes Format"}"#,
    ])
    func newerVersionStaysUnchanged(content: String) throws {
        try write(content)
        let store = DocumentStore(fileURL: fileURL)
        let (document, status) = store.load()

        #expect(status == .readOnlyNewerVersion)
        #expect(throws: DocumentStore.SaveError.readOnly) { try store.save(document) }
        #expect(try Data(contentsOf: fileURL) == Data(content.utf8))
        let files = try FileManager.default.contentsOfDirectory(
            atPath: fileURL.deletingLastPathComponent().path
        )
        #expect(files == ["docky.json"])
    }

    @Test func saveWithoutLoadRespectsNewerVersion() throws {
        let content = #"{"schemaVersion": 6}"#
        try write(content)
        #expect(throws: DocumentStore.SaveError.readOnly) {
            try DocumentStore(fileURL: fileURL).save(DockyDocument())
        }
        #expect(try Data(contentsOf: fileURL) == Data(content.utf8))
    }

    @Test func missingSettingsFieldsGetDefaults() throws {
        try write(#"{"schemaVersion": 1, "items": [], "settings": {"iconSize": 64}}"#)
        let (document, status) = DocumentStore(fileURL: fileURL).load()

        expectMigratedFromOne(status)
        #expect(document.schemaVersion == DockyDocument.currentSchemaVersion)
        #expect(document.items.isEmpty)
        #expect(document.primaryBar.settings == DockBarSettings(iconSize: 64))
        #expect(document.settings == DockySettings())
    }

    @Test func missingSettingsAndItemsGetDefaults() throws {
        try write(#"{"schemaVersion": 1}"#)
        let (document, status) = DocumentStore(fileURL: fileURL).load()

        expectMigratedFromOne(status)
        #expect(isDefault(document))
    }

    @Test func unknownItemTypeIsSkipped() throws {
        try write("""
        {"schemaVersion": 1, "items": [
            {"id": "00000000-0000-0000-0000-000000000001", "type": "separator"},
            {"id": "00000000-0000-0000-0000-000000000002", "type": "hologram"},
            {"id": "00000000-0000-0000-0000-000000000003", "type": "widget", "widget": "unbekannt"},
            "kein Objekt",
            {"id": "00000000-0000-0000-0000-000000000004", "type": "system", "system": "trash"}
        ]}
        """)
        let (document, status) = DocumentStore(fileURL: fileURL).load()

        expectMigratedFromOne(status)
        #expect(document.items.map(\.kind) == [.separator, .system(.trash)])
    }

    @Test func saveAndLoadGiveSameDocument() throws {
        let document = DockyDocument(
            items: [
                DockItem(kind: .app(bundleID: "com.example.app", path: "/Applications/Example.app")),
                DockItem(kind: .folder(path: "/tmp/Ordner")),
                DockItem(kind: .separator),
                DockItem(kind: .system(.downloads)),
                DockItem(kind: .widget(.clock(ClockOptions(style: .flip)))),
            ],
            bar: DockBarSettings(enabled: false, position: .left, iconSize: 96)
        )
        try DocumentStore(fileURL: fileURL).save(document)
        let (loaded, status) = DocumentStore(fileURL: fileURL).load()

        #expect(status == .ok)
        #expect(loaded == document)
        let text = try String(contentsOf: fileURL, encoding: .utf8)
        #expect(text.contains(#""schemaVersion" : 5"#))
    }

    @Test func fileWithoutSchemaVersionIsVersionOne() throws {
        try write(#"{"items": [], "settings": {"dockEnabled": false}}"#)
        let (document, status) = DocumentStore(fileURL: fileURL).load()

        expectMigratedFromOne(status)
        #expect(document.schemaVersion == DockyDocument.currentSchemaVersion)
        #expect(!document.primaryBar.settings.enabled)
    }

    @Test func migratorAppliesStepsInOrder() throws {
        let migrator = Migrator(targetVersion: 3, steps: [
            .init(from: 2) { json in
                var json = json
                json["log"] = (json["log"] as? String ?? "") + "b"
                return json
            },
            .init(from: 1) { json in
                var json = json
                json["log"] = "a"
                return json
            },
        ])
        let result = try migrator.migrate([:])

        #expect(result["log"] as? String == "ab")
        #expect(result["schemaVersion"] as? Int == 3)
        #expect(throws: Migrator.Failure.missingStep(from: 1)) {
            try Migrator(targetVersion: 2, steps: []).migrate([:])
        }
    }
}

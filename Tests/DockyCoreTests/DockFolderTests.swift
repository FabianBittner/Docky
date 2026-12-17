import CoreGraphics
import Foundation
import Testing
@testable import DockyCore

private func app(_ name: String) -> DockItem {
    DockItem(kind: .app(bundleID: "com.example.\(name)", path: "/Applications/\(name).app"))
}

@Suite struct DockFolderTests {
    private let a = app("a"), b = app("b"), c = app("c")

    private func folder(in document: DockyDocument) throws -> (id: UUID, name: String, apps: [DockItem]) {
        for item in document.items {
            if case let .appFolder(name, apps) = item.kind { return (item.id, name, apps) }
        }
        throw CocoaError(.fileNoSuchFile)
    }

    @Test func draggingAppOntoAppCreatesFolder() throws {
        var document = DockyDocument(items: [a, b, c])
        document.merge([a], into: b.id, folderName: "Ordner")
        let result = try folder(in: document)
        #expect(result.name == "Ordner")
        #expect(result.apps == [b, a])
        #expect(result.id != b.id)
        #expect(document.items.map(\.id) == [result.id, c.id])
    }

    @Test func addingToFolderKeepsNameAndSkipsDuplicates() throws {
        var document = DockyDocument(items: [a, b, c])
        document.merge([a], into: b.id, folderName: "Alt")
        let id = try folder(in: document).id
        document.merge([c, app("a")], into: id, folderName: "Neu")
        let result = try folder(in: document)
        #expect(result.name == "Alt")
        #expect(result.apps == [b, a, c])
        #expect(document.items.count == 1)
    }

    @Test func nothingMergesOntoItselfOrSeparators() {
        let separator = DockItem(kind: .separator)
        var document = DockyDocument(items: [a, separator])
        document.merge([a], into: a.id, folderName: "x")
        document.merge([a], into: separator.id, folderName: "x")
        document.merge([separator], into: a.id, folderName: "x")
        #expect(document.items == [a, separator])
    }

    @Test func draggingAcrossTheBarCountsAsDrag() {
        let start = CGPoint(x: 50, y: 30)
        #expect(!DockDragResolver.isDrag(from: start, to: CGPoint(x: 52, y: 32)))
        #expect(DockDragResolver.isDrag(from: start, to: CGPoint(x: 54, y: 30)))
        #expect(DockDragResolver.isDrag(from: start, to: CGPoint(x: 50, y: 130)))
    }

    /// Dieselbe App noch einmal, etwa aus dem Finder auf ihr Symbol gezogen.
    @Test func sameAppOntoItselfIsNoFolder() {
        var document = DockyDocument(items: [a, b])
        document.merge([app("a")], into: a.id, folderName: "x")
        #expect(document.items == [a, b])
    }

    @Test func renamingSortingRemovingAndDissolving() throws {
        var document = DockyDocument(items: [a, b, c])
        document.merge([b, c], into: a.id, folderName: "x")
        let id = try folder(in: document).id

        document.renameFolder(id, to: "  Büro ")
        document.renameFolder(id, to: "   ")
        #expect(try folder(in: document).name == "Büro")

        document.moveInFolder(id, app: c.id, to: 0)
        #expect(document.folderApps(id) == [c, a, b])

        document.removeFromFolder(id, app: a.id, toDock: true)
        #expect(document.items.map(\.id) == [id, a.id])
        document.removeFromFolder(id, app: c.id, toDock: false)
        #expect(document.folderApps(id) == [b])

        document.dissolveFolder(id)
        #expect(document.items == [b, a])
    }

    @Test func versionOneFilesAreMigrated() throws {
        let migrated = try Migrator().migrate(["schemaVersion": 1, "items": []])
        #expect(migrated["schemaVersion"] as? Int == DockyDocument.currentSchemaVersion)
    }

    @Test func dragResolution() {
        let frames = [0, 60, 120].map { CGRect(x: $0, y: 0, width: 48, height: 48) }
        func resolve(_ center: CGFloat, mergeable: Bool = true) -> DockDragResolver.Result {
            DockDragResolver.resolve(
                center: center, frames: frames, current: 0,
                mergeable: [false, mergeable, mergeable]
            )
        }
        #expect(resolve(24) == .move(0))
        #expect(resolve(65) == .move(0))
        #expect(resolve(84) == .merge(1))
        #expect(resolve(100) == .move(1))
        #expect(resolve(500) == .move(2))
        #expect(resolve(90, mergeable: false) == .move(1))
        #expect(DockDragResolver.resolve(
            center: -10, frames: frames, current: 2, mergeable: [true, true, false]
        ) == .move(0))
    }

    @Test func popupStaysOnScreen() {
        let visible = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let size = CGSize(width: 300, height: 200)
        let above = DockGeometry.popupFrame(
            size: size, anchor: CGRect(x: 980, y: 10, width: 20, height: 48), visible: visible
        )
        #expect(above == CGRect(x: 700, y: 68, width: 300, height: 200))
        let below = DockGeometry.popupFrame(
            size: size, anchor: CGRect(x: 0, y: 740, width: 48, height: 48), visible: visible
        )
        #expect(below == CGRect(x: 0, y: 530, width: 300, height: 200))
    }

    @Test func folderListingSortsAndHidesDotFiles() throws {
        let directory = URL.temporaryDirectory.appending(path: "DockyTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for name in ["Datei 10", "Datei 2", ".versteckt", "anfang"] {
            try Data().write(to: directory.appending(path: name))
        }
        let listing = try FolderListing.load(directory)
        #expect(listing.files.map(\.lastPathComponent) == ["anfang", "Datei 2", "Datei 10"])
        #expect(try FolderListing.load(directory, limit: 2).omitted == 1)
        #expect(throws: (any Error).self) {
            try FolderListing.load(directory.appending(path: "fehlt"))
        }
        #expect(DockItem.folder(at: directory) != nil)
        #expect(DockItem.folder(at: directory.appending(path: "anfang")) == nil)
    }
}

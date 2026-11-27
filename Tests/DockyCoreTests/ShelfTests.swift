import Foundation
import Testing
@testable import DockyCore

struct ShelfTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "shelf-\(UUID().uuidString)")

    private func file(_ name: String) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: name)
        try Data(name.utf8).write(to: url)
        return url
    }

    @Test func addsOnceAndNeverTouchesFiles() throws {
        let a = try file("a"), b = try file("b")
        var shelf = Shelf()
        shelf.add([a, b, directory.appending(path: "fehlt"), URL(string: "https://example.org")!])
        #expect(shelf.entries.map { URL(filePath: $0.path).lastPathComponent } == ["a", "b"])
        shelf.add([b])
        #expect(shelf.entries.map { URL(filePath: $0.path).lastPathComponent } == ["b", "a"])
        shelf.remove(shelf.entries[0].id)
        shelf.removeAll()
        #expect(FileManager.default.fileExists(atPath: a.path))
        #expect(FileManager.default.fileExists(atPath: b.path))
    }

    @Test func followsRenamedFileAndSurvivesRestart() throws {
        let a = try file("a")
        var shelf = Shelf()
        shelf.add([a])
        let store = directory.appending(path: "shelf.json")
        try shelf.save(to: store)
        try FileManager.default.moveItem(at: a, to: directory.appending(path: "neu"))
        let loaded = Shelf.load(from: store)
        #expect(loaded.entries.first?.url?.lastPathComponent == "neu")
        try Data("kaputt".utf8).write(to: store)
        #expect(Shelf.load(from: store).entries.isEmpty)
    }
}

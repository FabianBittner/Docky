import Foundation
import Testing
@testable import DockyCore

/// Launcher, Zwischenablage und Ablage überschreiben nichts, was sie nicht lesen konnten.
@Suite struct SetAsideTests {
    private func withFolder(_ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "aside-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder)
    }

    /// Legt die Datei gesperrt ab, lädt und speichert: Der alte Inhalt muss noch da sein.
    private func expectKept(_ name: String, loadAndSave: (URL) throws -> Void) throws {
        try withFolder { folder in
            let file = folder.appending(path: name)
            try Data("wichtig".utf8).write(to: file)
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
            try loadAndSave(folder)
            let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            for file in files {
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            }
            let contents = try files.map { try Data(contentsOf: $0) }
            #expect(contents.contains(Data("wichtig".utf8)))
        }
    }

    @Test func lockedFilesAreKept() throws {
        try expectKept("launcher.json") {
            let store = LauncherStore(fileURL: $0.appending(path: "launcher.json"))
            #expect(store.load() == LauncherLayout())
            try store.save(LauncherLayout())
        }
        try expectKept("history.json") {
            let store = ClipboardStore(directory: $0)
            #expect(store.load().entries.isEmpty)
            try store.save(ClipHistory())
        }
        try expectKept("shelf.json") {
            let file = $0.appending(path: "shelf.json")
            #expect(Shelf.load(from: file).entries.isEmpty)
            try Shelf().save(to: file)
        }
    }

    /// Auch zwei kaputte Dateien in derselben Sekunde verdrängen einander nicht.
    @Test func everyCorruptFileIsKept() throws {
        try withFolder { folder in
            let store = LauncherStore(fileURL: folder.appending(path: "launcher.json"))
            for text in ["eins", "zwei", "drei"] {
                try Data(text.utf8).write(to: store.fileURL)
                #expect(store.load() == LauncherLayout())
            }
            let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            let texts = try files.map { String(decoding: try Data(contentsOf: $0), as: UTF8.self) }
            #expect(Set(texts) == ["eins", "zwei", "drei"])
        }
    }

    @Test func missingFileLeavesNothingBehind() throws {
        try withFolder { folder in
            #expect(LauncherStore(fileURL: folder.appending(path: "launcher.json")).load() == LauncherLayout())
            let left = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            #expect(left.isEmpty)
        }
    }
}

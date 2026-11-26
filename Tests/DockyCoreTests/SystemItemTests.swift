import Foundation
import Testing
@testable import DockyCore

/// Baut eine kleine `.DS_Store` mit einem Blatt oder mit Wurzel und zwei Blättern.
private func makeDSStore(_ records: [(String, String, String)], split: Bool = false) -> Data {
    func be(_ value: Int) -> [UInt8] {
        [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: value >> $0) }
    }
    func utf16(_ text: String) -> [UInt8] {
        be(text.utf16.count) + text.utf16.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xFF)] }
    }
    func record(_ r: (String, String, String)) -> [UInt8] {
        utf16(r.0) + Array(r.1.utf8) + Array("ustr".utf8) + utf16(r.2)
    }
    func leaf(_ list: [(String, String, String)]) -> [UInt8] {
        be(0) + be(list.count) + list.flatMap(record)
    }
    // Blöcke: 0 Verwaltung, 1 Baumkopf, 2 Wurzel, 3 und 4 Blätter.
    let offsets = [2048, 32, 64, 4096, 8192]
    var file = [UInt8](repeating: 0, count: 16384)
    func put(_ bytes: [UInt8], at offset: Int) {
        file.replaceSubrange(offset + 4..<offset + 4 + bytes.count, with: bytes)
    }
    file.replaceSubrange(0..<12, with: be(1) + Array("Bud1".utf8) + be(offsets[0]))
    var root = be(offsets.count) + be(0) + offsets.flatMap { be($0 | 5) }
    root += [UInt8](repeating: 0, count: (256 - offsets.count) * 4)
    root += be(1) + [4] + Array("DSDB".utf8) + be(1)
    put(root, at: offsets[0])
    put(be(2), at: offsets[1])
    if split {
        let middle = records.count / 2
        put(be(4) + be(1) + be(3) + record(records[middle]), at: offsets[2])
        put(leaf(Array(records[..<middle])), at: offsets[3])
        put(leaf(Array(records[(middle + 1)...])), at: offsets[4])
    } else {
        put(leaf(records), at: offsets[2])
    }
    return Data(file)
}

private func temporaryFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "docky-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func touch(_ url: URL, _ text: String = "x") throws {
    try Data(text.utf8).write(to: url)
}

struct SystemItemTests {
    @Test func downloadsHideIncompleteAndSortNewestFirst() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["alt.txt", "a.zip.crdownload", "b.part", "b", "c.download", ".versteckt"] {
            try touch(folder.appending(path: name))
        }
        Thread.sleep(forTimeInterval: 1.1)
        try touch(folder.appending(path: "neu.txt"))
        let listing = try DownloadsListing.load(folder)
        #expect(listing.files.map(\.lastPathComponent) == ["neu.txt", "alt.txt"])
        #expect(try DownloadsListing.load(folder, limit: 1).omitted == 1)
    }

    @Test(arguments: [false, true]) func dsStoreRecordsAreRead(split: Bool) throws {
        let data = makeDSStore(
            [("a.txt", "ptbL", "Users/x/Desktop/"), ("b ü.txt", "ptbL", "tmp/"),
             ("b ü.txt", "ptbN", "b.txt")],
            split: split
        )
        let result = try DSStore.strings(in: data)
        #expect(result["a.txt"] == ["ptbL": "Users/x/Desktop/"])
        #expect(result["b ü.txt"] == ["ptbL": "tmp/", "ptbN": "b.txt"])
    }

    @Test func brokenDSStoreThrows() {
        #expect(throws: DSStore.Invalid.self) { try DSStore.strings(in: Data("Unsinn".utf8)) }
        let data = makeDSStore([("a", "ptbL", "b/")])
        for length in [8, 40, 2100] {
            #expect(throws: DSStore.Invalid.self) { try DSStore.strings(in: data.prefix(length)) }
        }
    }

    @Test func putBackRestoresWithoutOverwriting() throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let bin = root.appending(path: "bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try touch(bin.appending(path: "notiz 2.txt"), "alt")
        try touch(bin.appending(path: "fremd.txt"))
        try makeDSStore([
            ("notiz 2.txt", "ptbL", "ziel/"), ("notiz 2.txt", "ptbN", "notiz.txt"),
        ]).write(to: bin.appending(path: ".DS_Store"))
        let trash = Trash(directory: bin, volumeRoot: root)

        let entries = try trash.entries()
        #expect(Set(entries.map(\.url.lastPathComponent)) == ["notiz 2.txt", "fremd.txt"])
        let known = try #require(entries.first { $0.originalURL != nil })
        let target = root.appending(path: "ziel/notiz.txt")
        #expect(known.originalURL?.path == target.path)

        let unknown = try #require(entries.first { $0.originalURL == nil })
        #expect(throws: Trash.Failure.originUnknown) { try trash.putBack(unknown) }

        try FileManager.default.createDirectory(
            at: root.appending(path: "ziel"), withIntermediateDirectories: true
        )
        try touch(target, "neu")
        #expect(throws: Trash.Failure.targetExists) { try trash.putBack(known) }
        #expect(try String(contentsOf: target, encoding: .utf8) == "neu")

        try FileManager.default.removeItem(at: target)
        try trash.putBack(known)
        #expect(try String(contentsOf: target, encoding: .utf8) == "alt")
    }

    @Test func originOutsideVolumeIsIgnored() throws {
        let bin = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: bin) }
        try touch(bin.appending(path: "x"))
        try makeDSStore([("x", "ptbL", "a/../../etc/")]).write(to: bin.appending(path: ".DS_Store"))
        #expect(try Trash(directory: bin).entries().map(\.originalURL) == [nil])
    }

    @Test func deleteStaysInsideTrash() throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let bin = root.appending(path: "bin")
        try FileManager.default.createDirectory(
            at: bin.appending(path: "ordner"), withIntermediateDirectories: true
        )
        let outside = root.appending(path: "wichtig.txt")
        try touch(outside)
        let trash = Trash(directory: bin)
        for url in [outside, bin, bin.appending(path: ".."), bin.appending(path: "ordner/../..")] {
            #expect(throws: Trash.Failure.outsideTrash) { try trash.delete(url) }
        }
        let confirmed = try trash.entries()
        try touch(bin.appending(path: "später.txt"))
        try trash.delete(confirmed)
        #expect(try trash.entries().map(\.url.lastPathComponent) == ["später.txt"])
        #expect(FileManager.default.fileExists(atPath: outside.path))
    }
}

struct SystemEntryTests {
    @Test func filesOnTrashCenterAreTrashed() {
        let trash = DockEntry(.item(DockItem(kind: .system(.trash))))
        let urls = [URL(filePath: "/tmp/a.txt")]
        #expect(DockDrop.action(for: urls, target: trash, onCenter: true) { _ in .file } == .trash(urls))
        #expect(DockDrop.action(for: urls, target: trash, onCenter: false) { _ in .file } == nil)
    }

    @Test func systemItemsOpenAPanel() {
        for system in SystemItemKind.allCases {
            let item = DockItem(kind: .system(system))
            #expect(DockEntry(.item(item)).folderID == item.id)
        }
    }
}

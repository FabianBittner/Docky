import Foundation
import Testing
@testable import DockyCore

private func entry(_ text: String, kind: ClipKind = .text, favorite: Bool = false) -> ClipEntry {
    ClipEntry(kind: kind, text: text, fingerprint: text, isFavorite: favorite)
}

private func temporaryFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "docky-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

struct ClipboardTests {
    @Test(arguments: [
        ("#fff", ClipKind.color), ("#A1B2C3", .color), ("#A1B2C3FF", .color), ("rgb(1, 2, 3)", .color),
        ("hsl(120 50% 40%)", .color), (" https://example.com/a?b=1 \n", .link), ("mailto:a@b.de", .link),
        ("#1234", .text), ("#hashtag", .text), ("siehe https://example.com", .text),
        ("file:///etc/passwd", .text), ("https://", .text), ("rgb(rot)", .text),
    ])
    func kinds(text: String, kind: ClipKind) {
        #expect(ClipRules.kind(of: text) == kind)
    }

    @Test func colorComponents() {
        #expect(ClipRules.components(ofColor: "#f00") == [1, 0, 0, 1])
        #expect(ClipRules.components(ofColor: "#00ff0000") == [0, 1, 0, 0])
        #expect(ClipRules.components(ofColor: "rgba(0, 0, 255, 0.5)") == [0, 0, 1, 0.5])
        #expect(ClipRules.components(ofColor: "hsl(1, 2%, 3%)") == nil)
    }

    @Test func confidentialAndExcludedContentIsRejected() {
        let text = "public.utf8-plain-text"
        #expect(ClipRules.allows(types: [text], apps: ["com.apple.Safari"], excluded: []))
        for type in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "com.agilebits.onepassword"] {
            #expect(!ClipRules.allows(types: [text, type], apps: [], excluded: []))
        }
        #expect(!ClipRules.allows(types: [text], apps: ["com.apple.passwords"], excluded: ClipboardSettings.defaultExcludedApps))
    }

    @Test func limitKeepsFavorites() {
        var history = ClipHistory()
        _ = history.add(entry("fav", favorite: true), limit: 2)
        _ = history.add(entry("a"), limit: 2)
        _ = history.add(entry("b"), limit: 2)
        let removed = history.add(entry("c"), limit: 2)
        #expect(removed.map(\.text) == ["a"])
        #expect(history.entries.map(\.text) == ["c", "b", "fav"])
        #expect(history.prune(limit: 0).map(\.text) == ["c", "b"])
        #expect(history.entries.map(\.text) == ["fav"])
    }

    @Test func repeatedContentMovesUpAndStaysFavorite() {
        var history = ClipHistory()
        _ = history.add(entry("a"), limit: 10)
        _ = history.add(entry("b"), limit: 10)
        let id = history.entries[1].id
        history.toggleFavorite(id)
        let removed = history.add(entry("a"), limit: 10)
        #expect(removed.isEmpty)
        #expect(history.entries.map(\.text) == ["a", "b"])
        #expect(history.entries[0].id == id)
        #expect(history.entries[0].isFavorite)
    }

    @Test func filtersAndSearch() {
        var history = ClipHistory()
        _ = history.add(entry("Über uns"), limit: 10)
        _ = history.add(entry("https://example.com", kind: .link), limit: 10)
        _ = history.add(ClipEntry(kind: .files, files: ["/tmp/Rechnung.pdf"], fingerprint: "f"), limit: 10)
        #expect(history.filtered(.recent).count == 3)
        #expect(history.filtered(.links).map(\.text) == ["https://example.com"])
        #expect(history.filtered(.files, query: "rechn").count == 1)
        #expect(history.filtered(.files, query: "tmp").isEmpty)
        #expect(history.filtered(.recent, query: "uber").map(\.text) == ["Über uns"])
        #expect(history.filtered(.screenshots).isEmpty)
        #expect(history.filtered(.favorites).isEmpty)
    }

    @Test func storeSavesPrivatelyAndRemovesOnlyOwnImages() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ClipboardStore(directory: folder.appending(path: "Clipboard"))
        let name = try store.addImage(Data([1, 2, 3]))
        let image = ClipEntry(kind: .image, imageName: name, fingerprint: "i")
        let history = ClipHistory(entries: [image])
        try store.save(history)
        #expect(store.load() == history)
        let mode = try FileManager.default.attributesOfItem(atPath: store.historyURL.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)

        let foreign = folder.appending(path: "wichtig.png")
        try Data([1]).write(to: foreign)
        store.discardImages(of: [image, ClipEntry(kind: .image, imageName: "../wichtig.png", fingerprint: "x")])
        #expect(!FileManager.default.fileExists(atPath: store.imageURL(name)!.path))
        #expect(FileManager.default.fileExists(atPath: foreign.path))
    }

    @Test func corruptHistoryIsSetAside() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ClipboardStore(directory: folder)
        try Data("kaputt".utf8).write(to: store.historyURL)
        #expect(store.load().entries.isEmpty)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(names.contains { $0.hasPrefix("history.corrupt-") })
    }

    @Test func screenshotsAreRecognized() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["Bildschirmfoto 1.png", "Urlaub.jpg", "markiert.png", "Screenshot.txt"] {
            try Data([1]).write(to: folder.appending(path: name))
        }
        let marked = folder.appending(path: "markiert.png").path
        setxattr(marked, "com.apple.metadata:kMDItemIsScreenCapture", "1", 1, 0, 0)
        let only = try ScreenshotListing.load(folder, onlyScreenshots: true)
        #expect(Set(only.map(\.lastPathComponent)) == ["Bildschirmfoto 1.png", "markiert.png"])
        #expect(try ScreenshotListing.load(folder, onlyScreenshots: false).count == 3)
    }

    @Test func settingsAreTolerant() throws {
        let settings = try JSONDecoder().decode(
            DockySettings.self, from: Data(#"{"clipboard":{"isEnabled":true,"limit":5}}"#.utf8)
        )
        #expect(settings.clipboard.isEnabled)
        #expect(settings.clipboard.limit == 10)
        #expect(settings.clipboard.excludedApps == ClipboardSettings.defaultExcludedApps)
        #expect(!DockySettings().clipboard.isEnabled)
    }
}

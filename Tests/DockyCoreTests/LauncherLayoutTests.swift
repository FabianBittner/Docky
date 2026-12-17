import Foundation
import Testing
@testable import DockyCore

struct LauncherLayoutTests {
    private func app(_ name: String, _ category: String = "") -> InstalledApp {
        InstalledApp(path: "/A/\(name).app", name: name, categoryType: category)
    }

    private func layout(_ names: [String]) -> LauncherLayout {
        LauncherLayout(items: names.map { .app($0) })
    }

    private func ids(_ layout: LauncherLayout) -> [String] {
        layout.items.map { item in
            if case let .folder(folder) = item { "\(folder.name)(\(folder.apps.joined(separator: ",")))" } else { item.id }
        }
    }

    @Test func newAppsAppendOnce() {
        var l = LauncherLayout()
        l.add([app("b"), app("a")])
        l.add([app("a"), app("c")])
        #expect(l.items.count == 3)
        l.hide(["/A/c.app"])
        l.add([app("c")])
        #expect(l.items.count == 2)
        #expect(l.visible(installed: ["/A/a.app"]).map(\.id) == ["/A/a.app"])
        l.restore("/A/c.app")
        #expect(l.items.count == 3)
        #expect(l.hidden.isEmpty)
    }

    @Test func moveKeepsOrderOfSelection() {
        var l = layout(["a", "b", "c", "d"])
        l.move(["a", "c"], next: "d", after: true)
        #expect(ids(l) == ["b", "d", "a", "c"])
        l.move(["c"], next: "b", after: false)
        #expect(ids(l) == ["c", "b", "d", "a"])
        l.move(["c"], next: "c", after: false)
        #expect(ids(l) == ["c", "b", "d", "a"])
    }

    @Test func foldersFormAndDissolve() throws {
        var l = layout(["a", "b", "c"])
        let made = l.combine(["c"], onto: "a", folderName: "F")
        let id = try #require(made)
        l.combine(["b"], onto: id, folderName: "")
        #expect(ids(l) == ["F(a,c,b)"])
        l.moveInFolder(id, app: "b", next: "a", after: false)
        #expect(ids(l) == ["F(b,a,c)"])
        l.sortFolder(id) { $0 }
        #expect(ids(l) == ["F(a,b,c)"])
        l.removeFromFolder(id, app: "b")
        #expect(ids(l) == ["F(a,c)", "b"])
        l.removeFromFolder(id, app: "a")
        #expect(ids(l) == ["c", "a", "b"])
    }

    @Test func groupSelectionAndHideFromFolder() throws {
        var l = layout(["a", "b", "c", "d"])
        let made = l.group(["b", "d"], folderName: "G")
        let id = try #require(made)
        #expect(ids(l) == ["a", "G(b,d)", "c"])
        #expect(l.group(["a"], folderName: "x") == nil)
        l.hide(["d"])
        #expect(ids(l) == ["a", "b", "c"])
        #expect(l.hidden == ["d"])
        l.dissolve(id)
        #expect(ids(l) == ["a", "b", "c"])
    }

    @Test func renameOnlyInLauncher() {
        var l = layout(["a"])
        l.rename("a", to: "  Mail ")
        #expect(l.names["a"] == "Mail")
        l.rename("a", to: "")
        #expect(l.names["a"] == nil)
    }

    @Test func sortAndAutoGroup() {
        let apps = [
            app("Zed", "public.app-category.developer-tools"), app("Ant", "public.app-category.developer-tools"),
            app("Mail", "public.app-category.productivity"), app("Foo"),
        ]
        var l = LauncherLayout()
        l.add(apps)
        l.sortByName { URL(filePath: $0).deletingPathExtension().lastPathComponent }
        #expect(l.items.map(\.id) == ["/A/Ant.app", "/A/Foo.app", "/A/Mail.app", "/A/Zed.app"])
        l.groupAutomatically(apps) { $0.rawValue }
        #expect(ids(l) == ["development(/A/Ant.app,/A/Zed.app)", "/A/Mail.app", "/A/Foo.app"])
    }

    @Test func recentCombinesSources() {
        var l = LauncherLayout()
        let apps = [app("a"), app("b"), app("c")]
        l.recordOpen("/A/a.app", at: Date(timeIntervalSince1970: 100))
        let recent = l.recent(apps, system: ["/A/b.app": Date(timeIntervalSince1970: 200)])
        #expect(recent.map(\.name) == ["b", "a"])
    }

    @Test func categoriesAndPages() {
        #expect(AppCategory(type: "public.app-category.puzzle-games") == .games)
        #expect(AppCategory(type: "") == .other)
        #expect(LauncherLayout.pages([1, 2, 3, 4, 5], size: 2) == [[1, 2], [3, 4], [5]])
        #expect(LauncherLayout.pages([Int](), size: 2) == [[]])
    }

    @Test func unreadableEntriesDoNotCostTheRest() throws {
        let note = LauncherWidget(column: 1, size: .small, content: .image(file: "x.png"))
        let json = """
        {"items": [{"app": {"_0": "/A/a.app"}}, {"stack": {}}, {"app": {"_0": "/A/b.app"}}],
         "widgets": [
            {"id": "\(UUID().uuidString)", "content": {"fax": {}}, "size": "small", "page": 0, "column": 0, "row": 0},
            \(String(decoding: try JSONEncoder().encode(note), as: UTF8.self))
         ]}
        """
        let loaded = try JSONDecoder().decode(LauncherLayout.self, from: Data(json.utf8))
        #expect(loaded.items == [.app("/A/a.app"), .app("/A/b.app")])
        #expect(loaded.widgets == [note])
    }

    @Test func storeRoundTripAndCorruptFile() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "launcher-\(UUID().uuidString)/launcher.json")
        let store = LauncherStore(fileURL: url)
        var l = layout(["a", "b"])
        l.group(["a", "b"], folderName: "F")
        l.recordOpen("a", at: Date(timeIntervalSince1970: 5))
        try store.save(l)
        #expect(store.load() == l)
        try Data("kaputt".utf8).write(to: url)
        #expect(store.load() == LauncherLayout())
        let files = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
        #expect(files.contains { $0.contains("corrupt") })
    }

    @Test func scannerFindsAppsInSubfolders() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "scan-\(UUID().uuidString)")
        func make(_ path: String, _ info: [String: Any]) throws {
            let contents = root.appending(path: path).appending(path: "Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                .write(to: contents.appending(path: "Info.plist"))
        }
        try make("B.app", ["CFBundleIdentifier": "b"])
        try make("Sub/A.app", ["CFBundleIdentifier": "a"])
        try make("Sub/Deeper/C.app", ["CFBundleIdentifier": "c"])
        try make("Helper.app", ["LSBackgroundOnly": true])
        let found = AppScanner.scan([root, root])
        #expect(found.map(\.bundleID) == ["a", "b"])
    }
}

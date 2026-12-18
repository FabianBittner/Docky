import CoreGraphics
import Foundation
import Testing
@testable import DockyCore

private func app(_ name: String) -> DockItem {
    DockItem(kind: .app(bundleID: "com.example.\(name)", path: "/Applications/\(name).app"))
}

private func running(_ name: String) -> RunningApp {
    RunningApp(bundleID: "com.example.\(name)", path: "/Applications/\(name).app")
}

@Suite struct DockAppsTests {
    private let items = [app("a"), app("b")]

    @Test func runningAppsInDock() {
        let entries = DockEntry.entries(
            items: items, running: [running("c"), running("b"), running("c")], display: .inDock
        )
        #expect(entries.map(\.id) == [
            .item(items[0].id), .item(items[1].id), .runningSeparator, .running("com.example.c"),
        ])
        #expect(entries.map(\.isRunning) == [false, true, false, true])
    }

    @Test func noSeparatorWithoutUnpinnedApps() {
        let entries = DockEntry.entries(items: items, running: [running("a")], display: .inDock)
        #expect(entries.count == 2)
    }

    @Test(arguments: [(RunningAppsDisplay.folder, 4), (.off, 2)])
    func folderAndOffShowNoSingleRunningApps(display: RunningAppsDisplay, count: Int) {
        let entries = DockEntry.entries(
            items: items, running: [running("a"), running("c")], display: display
        )
        #expect(entries.count == count)
        #expect(entries.allSatisfy { !$0.isRunning })
    }

    @Test func appsWithoutBundleIDMatchByPath() {
        let tool = RunningApp(bundleID: "", path: "/tmp/Tool.app")
        #expect(tool.matches(bundleID: "", path: "/tmp/Tool.app"))
        #expect(!tool.matches(bundleID: "", path: "/tmp/Other.app"))
    }

    @Test func addingAppsMovesDuplicates() {
        var document = DockyDocument(items: items)
        let c = app("c")
        document.addApps([app("a"), c], at: 2)
        #expect(document.items == [items[1], items[0], c])
    }

    /// Apps und Ordner zusammen abgelegt: Die Ordner gehören direkt hinter die Apps.
    @Test func addingAppsReportsWhereTheyEnd() {
        let c = app("c")
        var bar = DockBar(items: items + [c])
        #expect(bar.addApps([app("a")], at: 2) == 2)
        #expect(bar.items == [items[1], items[0], c])
        #expect(bar.addApps([app("d")], at: 0) == 1)
    }

    @Test func dropDecisions() {
        let appURL = URL(filePath: "/Applications/X.app")
        let file = URL(filePath: "/tmp/file.txt")
        let folder = URL(filePath: "/tmp/folder")
        let target = DockEntry(.item(items[0]))
        let separator = DockEntry(.item(DockItem(kind: .separator)))
        func action(_ urls: [URL], _ target: DockEntry?, center: Bool = false) -> DockDrop? {
            DockDrop.action(for: urls, target: target, onCenter: center) {
                $0 == appURL ? .app : $0 == folder ? .folder : .file
            }
        }

        #expect(action([appURL], target) == .add([appURL]))
        // Nie zusammenlegen: Eine App auf einer App wird nur angeheftet.
        #expect(action([appURL], target, center: true) == .add([appURL]))
        #expect(action([appURL], separator, center: true) == .add([appURL]))
        #expect(action([file], target) == .open([file], with: target.id))
        #expect(action([folder], target) == .open([folder], with: target.id))
        #expect(action([folder], nil) == .add([folder]))
        #expect(action([file], separator) == nil)
        #expect(action([file], nil) == nil)
        #expect(action([file, appURL], nil) == .add([appURL]))
        #expect(action([], target) == nil)
    }

    @Test func appItemFromBundle() throws {
        let directory = URL.temporaryDirectory.appending(path: "DockyTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let bundle = directory.appending(path: "Demo.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: bundle.appending(path: "Contents"), withIntermediateDirectories: true
        )
        let plist = ["CFBundleIdentifier": "com.example.demo"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: bundle.appending(path: "Contents/Info.plist"))

        let item = try #require(DockItem.app(at: bundle))
        guard case let .app(bundleID, path) = item.kind else {
            Issue.record("Keine App")
            return
        }
        #expect(bundleID == "com.example.demo")
        #expect(path.hasSuffix("/Demo.app"))
        #expect(DockItem.app(at: directory) == nil)
        #expect(DockItem.app(at: directory.appending(path: "Fehlt.app")) == nil)
    }

    @Test func customIconAndNewSettingsSurviveSaving() throws {
        var item = app("a")
        item.customIcon = "x.png"
        let document = DockyDocument(
            items: [item], bar: DockBarSettings(showLabels: true, runningApps: .folder),
            settings: DockySettings(appleDockImportTarget: .all)
        )
        let data = try JSONEncoder().encode(document)
        #expect(try JSONDecoder().decode(DockyDocument.self, from: data) == document)
    }

    @Test func labelsMakeTheDockLarger() {
        let layout = DockLayout(
            isSeparator: [false, true], iconSize: 48, maxLength: 500, autoFit: true, showLabels: true
        )
        #expect(layout.frames.map(\.width) == [68, 12])
        #expect(layout.size == CGSize(width: 108, height: 84))
    }
}

@Suite struct IconStoreTests {
    @Test func copiesAndRejectsPaths() throws {
        let directory = URL.temporaryDirectory.appending(path: "DockyTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let source = directory.appending(path: "bild.PNG")
        try Data("x".utf8).write(to: source)

        let store = IconStore(directory: directory.appending(path: "Icons"))
        let name = try store.add(copyOf: source)
        #expect(name.hasSuffix(".png"))
        #expect(try Data(contentsOf: #require(store.url(for: name))) == Data("x".utf8))
        #expect(FileManager.default.fileExists(atPath: source.path))
        #expect(store.url(for: "../docky.json") == nil)
        #expect(store.url(for: "..") == nil)
    }
}

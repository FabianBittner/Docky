import CoreGraphics
import Foundation
import Testing
@testable import DockyCore

private final class FakePreferences: AppleDockPreferences {
    struct RestartError: Error {}

    var values: [String: PreferenceValue]
    var restarts = 0
    var writes = 0
    var failSynchronize = false
    var failRestart = false
    var ignoreWrites = false

    init(_ values: [String: PreferenceValue] = [:]) {
        self.values = values
    }

    func value(for key: String) throws -> PreferenceValue? { values[key] }

    func set(_ value: PreferenceValue?, for key: String) {
        writes += 1
        if !ignoreWrites { values[key] = value }
    }

    func synchronize() -> Bool { !failSynchronize }

    func restartDock() throws {
        if failRestart { throw RestartError() }
        restarts += 1
    }
}

@Suite final class AppleDockManagerTests {
    private let directory = URL.temporaryDirectory.appending(path: "DockyTests-\(UUID().uuidString)")
    private var backupURL: URL { directory.appending(path: "apple-dock-backup.json") }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    private func manager(_ preferences: FakePreferences) -> AppleDockManager {
        AppleDockManager(preferences: preferences, backupURL: backupURL)
    }

    static let originals: [[String: PreferenceValue]] = [
        [:],
        ["autohide": .bool(false)],
        ["autohide": .int(1), "autohide-delay": .double(0.2)],
        ["autohide-delay": .int(0)],
    ]

    @Test(arguments: originals)
    func restoresExactly(original: [String: PreferenceValue]) throws {
        for mode in [AppleDockMode.autoHide, .suppressed] {
            let preferences = FakePreferences(original)
            try manager(preferences).apply(mode)
            #expect(preferences.values["autohide"] == .bool(true))
            try manager(preferences).apply(.parallel)
            #expect(preferences.values == original)
            #expect(!manager(preferences).hasBackup)
        }
    }

    @Test func parallelWithoutBackupTouchesNothing() throws {
        let preferences = FakePreferences(["autohide": .bool(true)])
        try manager(preferences).apply(.parallel)
        #expect(preferences.writes == 0)
        #expect(preferences.restarts == 0)
        #expect(!manager(preferences).hasBackup)
    }

    @Test func suppressingSetsDelayAndSwitchingBackRestoresIt() throws {
        let preferences = FakePreferences(["autohide-delay": .double(0.5)])
        try manager(preferences).apply(.suppressed)
        #expect(preferences.values["autohide-delay"] == .double(1000))
        try manager(preferences).apply(.autoHide)
        #expect(preferences.values["autohide-delay"] == .double(0.5))
        try manager(preferences).apply(.parallel)
        #expect(preferences.values == ["autohide-delay": .double(0.5)])
    }

    @Test func repeatedApplyDoesNotRestartAgain() throws {
        let preferences = FakePreferences()
        try manager(preferences).apply(.autoHide)
        try manager(preferences).apply(.autoHide)
        #expect(preferences.restarts == 1)
    }

    /// Nach einem Absturz sind die Werte noch geändert. Der nächste Start darf sie nicht für
    /// die ursprünglichen halten.
    @Test func crashKeepsOriginalValues() throws {
        let preferences = FakePreferences(["autohide": .bool(false)])
        try manager(preferences).apply(.suppressed)

        try manager(preferences).apply(.suppressed)
        try manager(preferences).apply(.parallel)
        #expect(preferences.values == ["autohide": .bool(false)])
    }

    @Test func failedRestartIsRetried() throws {
        let preferences = FakePreferences(["autohide": .bool(false)])
        preferences.failRestart = true
        #expect(throws: FakePreferences.RestartError.self) {
            try manager(preferences).apply(.autoHide)
        }
        preferences.failRestart = false
        try manager(preferences).apply(.autoHide)
        #expect(preferences.restarts == 1)

        preferences.failRestart = true
        #expect(throws: FakePreferences.RestartError.self) {
            try manager(preferences).apply(.parallel)
        }
        #expect(manager(preferences).hasBackup)
        preferences.failRestart = false
        try manager(preferences).apply(.parallel)
        #expect(preferences.restarts == 2)
        #expect(!manager(preferences).hasBackup)
    }

    @Test func failedWriteKeepsBackup() throws {
        let preferences = FakePreferences(["autohide": .bool(false)])
        try manager(preferences).apply(.autoHide)
        preferences.ignoreWrites = true
        #expect(throws: AppleDockManager.Failure.writeFailed) {
            try manager(preferences).apply(.parallel)
        }
        preferences.ignoreWrites = false
        preferences.failSynchronize = true
        #expect(throws: AppleDockManager.Failure.writeFailed) {
            try manager(preferences).apply(.parallel)
        }
        #expect(manager(preferences).hasBackup)
        preferences.failSynchronize = false
        try manager(preferences).apply(.parallel)
        #expect(preferences.values == ["autohide": .bool(false)])
    }

    @Test(arguments: [AppleDockMode.parallel, .autoHide])
    func damagedBackupChangesNothing(mode: AppleDockMode) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("kaputt".utf8).write(to: backupURL)
        let preferences = FakePreferences(["autohide": .bool(true)])
        #expect(throws: AppleDockManager.Failure.backupUnreadable) {
            try manager(preferences).apply(mode)
        }
        #expect(preferences.writes == 0)
        #expect(try Data(contentsOf: backupURL) == Data("kaputt".utf8))
    }
}

@Suite struct AppleDockLayoutTests {
    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
    private let visible = CGRect(x: 0, y: 70, width: 1000, height: 700)

    @Test func reservedSpace() {
        let shown = AppleDockInfo()
        #expect(shown.reservedBottom(screen: screen, visible: visible, isSuppressed: false) == 70)
        let hidden = AppleDockInfo(isAutoHidden: true, tileSize: 40)
        #expect(hidden.reservedBottom(screen: screen, visible: screen, isSuppressed: false) == 60)
        #expect(hidden.reservedBottom(screen: screen, visible: screen, isSuppressed: true) == 0)
        let left = AppleDockInfo(edge: .left)
        #expect(left.reservedBottom(screen: screen, visible: visible, isSuppressed: false) == 0)
    }

    @Test(arguments: [
        (DockPosition.bottom, CGPoint(x: 500, y: 0)),
        (.left, CGPoint(x: 0, y: 400)),
        (.right, CGPoint(x: 999, y: 400)),
    ])
    func edges(edge: DockPosition, point: CGPoint) {
        let info = AppleDockInfo(edge: edge)
        #expect(info.isAtEdge(point, screen: screen))
        #expect(info.isInStrip(point, screen: screen))
        #expect(!info.isAtEdge(CGPoint(x: 500, y: 400), screen: screen))
        #expect(!info.isAtEdge(CGPoint(x: -500, y: 0), screen: screen))
    }

    @Test(arguments: [
        (String?.none, DockPosition.bottom), ("bottom", .bottom), ("left", .left), ("right", .right),
        ("top", .bottom), ("schief", .bottom),
    ])
    func appleDockNeverSitsAtTheTop(orientation: String?, edge: DockPosition) {
        #expect(AppleDockInfo.edge(orientation: orientation) == edge)
    }

    @Test func topBarNeedsNoRoomForTheAppleDock() {
        for hidden in [true, false] {
            let info = AppleDockInfo(isAutoHidden: hidden)
            #expect(info.reserved(at: .top, screen: screen, visible: visible, isSuppressed: false) == 0)
        }
    }

    @Test func readsPinnedApps() {
        func tile(_ address: String, id: String?) -> [String: Any] {
            var data: [String: Any] = ["file-data": ["_CFURLString": address]]
            data["bundle-identifier"] = id
            return ["tile-data": data]
        }
        let items = AppleDockApps.items(from: [
            tile("file:///Applications/Mit%20Leer.app/", id: "com.example.a"),
            tile("/Applications/Alt.app", id: nil),
            tile("file:///Users/test/Dokument.pdf", id: nil),
            ["tile-type": "spacer-tile"],
            "unbrauchbar",
        ] as [Any])
        #expect(items.map(\.kind) == [
            .app(bundleID: "com.example.a", path: "/Applications/Mit Leer.app"),
            .app(bundleID: "", path: "/Applications/Alt.app"),
        ])
        #expect(AppleDockApps.items(from: nil).isEmpty)
    }

    @Test func removingImportedKeepsEverythingElse() throws {
        func app(_ name: String) -> DockItem {
            DockItem(kind: .app(bundleID: "com.example.\(name)", path: "/Applications/\(name).app"))
        }
        let own = app("own"), inFolder = app("folder")
        var document = DockyDocument(items: [own, inFolder, app("x")])
        document.merge([inFolder], into: own.id, folderName: "F")
        document.importApps([app("own"), app("new"), app("later"), app("new")])
        #expect(document.items.count == 4)
        #expect(document.items.map(\.isImported) == [false, false, true, true])

        // Ein übernommener Eintrag, der in einen Ordner gewandert ist.
        document.merge([document.items[3]], into: document.items[0].id, folderName: "F")
        let data = try JSONEncoder().encode(document)
        document = try JSONDecoder().decode(DockyDocument.self, from: data)

        document.removeImportedApps()
        #expect(document.items.count == 2)
        #expect(document.folderApps(document.items[0].id).map(\.id) == [own.id, inFolder.id])
    }

    @Test func importGoesToTheChosenBars() {
        func app(_ name: String) -> DockItem {
            DockItem(kind: .app(bundleID: "com.example.\(name)", path: "/Applications/\(name).app"))
        }
        var document = DockyDocument(items: [])
        let second = document.addBar(after: nil)
        document.importApps([app("a")], to: .bar(second))
        #expect(document.primaryBar.items.isEmpty)
        #expect(document.bar(id: second)?.items.count == 1)
        document.importApps([app("a")], to: .all)
        #expect(document.primaryBar.items.count == 1)
        #expect(document.bar(id: second)?.items.count == 1)
        // Eine gelöschte Leiste fällt auf die erste zurück.
        var other = DockyDocument(items: [])
        other.importApps([app("b")], to: .bar(UUID()))
        #expect(other.primaryBar.items.count == 1)
    }

    /// Übernommene Apps dürfen in eine andere Leiste gewandert sein.
    @Test func removingImportedCoversEveryBar() {
        func app(_ name: String) -> DockItem {
            DockItem(kind: .app(bundleID: "com.example.\(name)", path: "/Applications/\(name).app"))
        }
        let own = app("own")
        var document = DockyDocument(items: [app("x")])
        document.importApps([app("new")])
        let moved = document.items.removeLast()
        document.bars.append(DockBar(items: [own, moved]))
        document.removeImportedApps()
        #expect(document.bars.last?.items == [own])
    }

    @Test func fullScreenWithHiddenAppleDockNeedsBackdrop() {
        let window = FullScreenDetector.Window(frame: screen)
        let backdrop = FullScreenDetector.Window(
            frame: screen, layer: FullScreenDetector.backdropLayer, owner: "WindowManager"
        )
        func detect(_ windows: [FullScreenDetector.Window]) -> Bool {
            FullScreenDetector.isFullScreen(
                windows: windows, screen: screen, topInset: 0, requiresBackdrop: true
            )
        }
        #expect(!detect([window]))
        #expect(!detect([backdrop]))
        #expect(detect([window, backdrop]))
    }
}

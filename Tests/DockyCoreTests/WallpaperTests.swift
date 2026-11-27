import Foundation
import Testing
@testable import DockyCore

@MainActor private final class FakeDesktop: DesktopImages {
    var screens = ["a", "b"]
    var images = ["a": DesktopImage(path: "/orig/a.heic", scaling: 3), "b": DesktopImage(path: "/orig/b.heic")]
    var fails: Set<String> = []
    struct Failed: Error {}
    func current(screen: String) -> DesktopImage? { images[screen] }
    func set(_ image: DesktopImage, screen: String) throws {
        if fails.contains(screen) { throw Failed() }
        images[screen] = image
    }
}

@MainActor struct WallpaperTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "wp-\(UUID().uuidString)")
    private var backup: URL { directory.appending(path: "wallpaper-backup.json") }
    private var own: URL { directory.appending(path: "Wallpapers") }
    private var mine: DesktopImage { DesktopImage(path: own.appending(path: "1.png").path) }

    @Test func keepsFirstOriginalAndRestores() throws {
        let desktop = FakeDesktop()
        let manager = WallpaperManager(desktop: desktop, backupURL: backup, ownDirectory: own)
        try manager.apply(mine, screen: "a")
        try manager.apply(DesktopImage(path: own.appending(path: "2.png").path), screen: "a")
        #expect(try manager.backup() == ["a": DesktopImage(path: "/orig/a.heic", scaling: 3)])
        try manager.restore()
        #expect(desktop.images["a"] == DesktopImage(path: "/orig/a.heic", scaling: 3))
        #expect(!manager.hasBackup)
    }

    @Test func absentOrFailingScreensStayRemembered() throws {
        let desktop = FakeDesktop()
        let manager = WallpaperManager(desktop: desktop, backupURL: backup, ownDirectory: own)
        try manager.apply(mine, screen: "a")
        try manager.apply(mine, screen: "b")
        desktop.screens = ["a"]
        try manager.restore()
        #expect(try manager.backup().keys.sorted() == ["b"])
        desktop.screens = ["a", "b"]
        desktop.fails = ["b"]
        #expect(throws: FakeDesktop.Failed.self) { try manager.restore() }
        #expect(manager.hasBackup)
    }

    @Test func refusesWithoutKnownOriginal() throws {
        let desktop = FakeDesktop()
        desktop.images["a"] = mine
        let manager = WallpaperManager(desktop: desktop, backupURL: backup, ownDirectory: own)
        #expect(throws: WallpaperManager.Failure.originalUnknown) { try manager.apply(mine, screen: "a") }
        #expect(throws: WallpaperManager.Failure.originalUnknown) { try manager.apply(mine, screen: "weg") }
    }

    @Test func brokenBackupBlocksChanges() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("kaputt".utf8).write(to: backup)
        let desktop = FakeDesktop()
        let manager = WallpaperManager(desktop: desktop, backupURL: backup, ownDirectory: own)
        #expect(throws: WallpaperManager.Failure.unreadableBackup) { try manager.apply(mine, screen: "a") }
        #expect(desktop.images["a"]?.path == "/orig/a.heic")
    }

    @Test func brightnessFollowsTheDay() {
        var settings = WallpaperSettings(brightness: 1, autoBrightness: true)
        #expect(settings.effectiveBrightness(hour: 13) > settings.effectiveBrightness(hour: 19))
        #expect(abs(settings.effectiveBrightness(hour: 1) - 0.55) < 1e-9)
        #expect(abs(settings.effectiveBrightness(hour: 13) - 1) < 1e-9)
        settings.autoBrightness = false
        #expect(settings.effectiveBrightness(hour: 1) == 1)
        #expect(GlowDesign.design(WallpaperSettings(design: 5)) == GlowDesign.designs(.bright)[1])
        #expect(!WallpaperSettings().isActive)
    }
}

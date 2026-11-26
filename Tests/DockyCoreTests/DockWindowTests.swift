import CoreGraphics
import Foundation
import Testing
@testable import DockyCore

@Suite struct DockWindowTests {
    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)

    @Test func panelIsCenteredAtBottom() {
        let frame = DockGeometry.panelFrame(
            size: CGSize(width: 200, height: 60),
            screen: CGRect(x: -1000, y: 100, width: 1000, height: 800),
            bottomMargin: 8
        )
        #expect(frame == CGRect(x: -600, y: 108, width: 200, height: 60))
    }

    @Test func edgeAndKeepArea() {
        let panel = CGRect(x: 400, y: 8, width: 200, height: 60)
        #expect(DockGeometry.isAtBottomEdge(CGPoint(x: 5, y: 0), screen: screen))
        #expect(!DockGeometry.isAtBottomEdge(CGPoint(x: 5, y: 10), screen: screen))
        #expect(!DockGeometry.isAtBottomEdge(CGPoint(x: 1200, y: 0), screen: screen))
        #expect(DockGeometry.isInKeepArea(CGPoint(x: 500, y: 2), panel: panel, screen: screen))
        #expect(DockGeometry.isInKeepArea(CGPoint(x: 500, y: 75), panel: panel, screen: screen))
        #expect(!DockGeometry.isInKeepArea(CGPoint(x: 500, y: 100), panel: panel, screen: screen))
        #expect(!DockGeometry.isInKeepArea(CGPoint(x: 300, y: 30), panel: panel, screen: screen))
    }

    @Test(arguments: [
        (CGRect(x: 0, y: 0, width: 1000, height: 800), 0.0, true),
        (CGRect(x: 0, y: 32, width: 1000, height: 768), 32.0, true),
        // Maximiert unter der Menüleiste
        (CGRect(x: 0, y: 25, width: 1000, height: 775), 0.0, false),
        // Mit Kameraaussparung beginnt Vollbild einen Punkt unter ihr
        (CGRect(x: 0, y: 33, width: 1000, height: 767), 32.0, true),
        (CGRect(x: 0, y: 37, width: 1000, height: 763), 32.0, false),
        (CGRect(x: 0, y: 0, width: 500, height: 800), 0.0, false),
    ])
    func fullScreenDetection(frame: CGRect, inset: Double, expected: Bool) {
        let result = FullScreenDetector.isFullScreen(
            windows: [.init(frame: frame)], screen: screen, topInset: inset
        )
        #expect(result == expected)
    }

    @Test func maximizedWindowBelowAppleDockIsNotFullScreen() {
        let windows: [FullScreenDetector.Window] = [
            .init(frame: CGRect(x: 0, y: 33, width: 1000, height: 767)),
            .init(frame: screen, layer: 20, owner: "Dock"),
        ]
        #expect(!FullScreenDetector.isFullScreen(windows: windows, screen: screen, topInset: 32))
    }

    @Test func overlaysAndInvisibleWindowsAreIgnored() {
        let windows: [FullScreenDetector.Window] = [
            .init(frame: screen, layer: 25), .init(frame: screen, alpha: 0),
        ]
        #expect(!FullScreenDetector.isFullScreen(windows: windows, screen: screen, topInset: 0))
    }

    @Test func hotKeySettingFallsBackToDefault() throws {
        let invalid = Data(#"{"hotKey": {"keyCode": 2, "modifiers": 0}}"#.utf8)
        #expect(try JSONDecoder().decode(DockySettings.self, from: invalid).hotKey == .defaultToggleDock)

        let custom = DockySettings(hotKey: HotKey(keyCode: 3, modifiers: [.command, .shift]))
        let data = try JSONEncoder().encode(custom)
        #expect(try JSONDecoder().decode(DockySettings.self, from: data) == custom)
        #expect(HotKey.defaultToggleDock.modifiers.symbols == "⌃⌥⌘")
    }
}

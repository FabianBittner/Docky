import CoreGraphics
import Foundation
import Testing
@testable import DockyCore

struct LauncherTests {
    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)

    @Test func cornersMatchTheirPoint() {
        let points: [ScreenCorner: CGPoint] = [
            .topLeft: CGPoint(x: 0, y: 800), .topRight: CGPoint(x: 1000, y: 800),
            .bottomLeft: .zero, .bottomRight: CGPoint(x: 999, y: 1),
        ]
        for (corner, point) in points {
            for other in ScreenCorner.allCases {
                #expect(other.contains(point, screen: screen, size: 3) == (other == corner))
            }
        }
    }

    @Test func detectorFiresOncePerVisit() {
        var detector = HotCornerDetector()
        let path: [(CGFloat, CGFloat)] = [(0, 800), (1, 799), (20, 780), (0, 800), (200, 400), (0, 800)]
        let fired = path.map { point in
            detector.update(CGPoint(x: point.0, y: point.1), corner: .topLeft, screens: [screen])
        }
        #expect(fired == [true, false, false, false, false, true])
        var none = HotCornerDetector()
        let never = none.update(CGPoint(x: 0, y: 800), corner: .none, screens: [screen])
        #expect(!never)
    }

    @Test func hotKeyDefaultsAndSwitches() throws {
        #expect(LauncherSettings().activeHotKey == HotKey(keyCode: 21, modifiers: .command))
        #expect(LauncherSettings(hotKeyEnabled: false).activeHotKey == nil)
        #expect(LauncherSettings(isEnabled: false).activeHotKey == nil)
        let json = #"{"hotKey": {"keyCode": 1, "modifiers": 0}, "corner": "mitte"}"#
        let loaded = try JSONDecoder().decode(LauncherSettings.self, from: Data(json.utf8))
        #expect(loaded == LauncherSettings())
    }
}

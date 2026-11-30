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
        #expect(DockGeometry.isAtEdge(CGPoint(x: 5, y: 0), screen: screen))
        #expect(!DockGeometry.isAtEdge(CGPoint(x: 5, y: 10), screen: screen))
        #expect(!DockGeometry.isAtEdge(CGPoint(x: 1200, y: 0), screen: screen))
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
        #expect(try JSONDecoder().decode(DockBarSettings.self, from: invalid).hotKey == .defaultToggleDock)

        let custom = DockBarSettings(hotKey: HotKey(keyCode: 3, modifiers: [.command, .shift]))
        let data = try JSONEncoder().encode(custom)
        #expect(try JSONDecoder().decode(DockBarSettings.self, from: data) == custom)
        #expect(HotKey.defaultToggleDock.modifiers.symbols == "⌃⌥⌘")
    }

    // MARK: - Strecke, obere Kante, Innenränder

    @Test(arguments: DockPosition.allCases)
    func singleBarTriggersOnlyAlongItsLength(position: DockPosition) {
        let size = position.isHorizontal ? CGSize(width: 200, height: 60) : CGSize(width: 60, height: 200)
        let frame = DockGeometry.panelFrame(size: size, screen: screen, bottomMargin: 8, position: position)
        let span = BarArrangement.Placement(frame: frame, maxLength: 200, position: position).triggerSpan
        func triggers(_ along: CGFloat) -> Bool {
            let point = switch position {
            case .bottom: CGPoint(x: along, y: 0)
            case .top: CGPoint(x: along, y: 800)
            case .left: CGPoint(x: 0, y: along)
            case .right: CGPoint(x: 999, y: along)
            }
            return DockGeometry.isAtEdge(point, screen: screen, position: position, span: span)
        }
        let low = position.isHorizontal ? frame.minX : frame.minY
        let high = position.isHorizontal ? frame.maxX : frame.maxY
        let tolerance = DockGeometry.keepTolerance
        #expect(triggers(low) && triggers(high))
        #expect(triggers(low - tolerance) && triggers(high + tolerance))
        #expect(!triggers(low - tolerance - 1) && !triggers(high + tolerance + 1))
    }

    @Test func topTriggerSparesNotchAndIsland() throws {
        let cutout = CGRect(x: 410, y: 768, width: 180, height: 32)
        for placed in [
            NotchGeometry.placement(
                screenID: "A", screen: screen, cutout: cutout, menuBarHeight: 32, settings: NotchSettings()
            ),
            NotchGeometry.placement(
                screenID: "A", screen: screen, cutout: nil, menuBarHeight: 24, settings: NotchSettings()
            ),
        ] {
            let frame = try #require(placed).frame
            let excluded = NotchGeometry.collapsed(cutout: frame, showsWings: true)
            func triggers(_ x: CGFloat) -> Bool {
                DockGeometry.isAtEdge(
                    CGPoint(x: x, y: 800), screen: screen, position: .top, excluding: [excluded]
                )
            }
            for x in stride(from: excluded.minX, through: excluded.maxX, by: 1) { #expect(!triggers(x)) }
            #expect(triggers(excluded.minX - 1) && triggers(excluded.maxX + 1))
        }
        // Unter der Menüleiste ist nicht die Kante.
        #expect(!DockGeometry.isAtEdge(CGPoint(x: 50, y: 776), screen: screen, position: .top))
    }

    @Test func topKeepAreaReachesThroughTheMenuBar() {
        let panel = CGRect(x: 300, y: 708, width: 400, height: 60)
        let notch = CGRect(x: 420, y: 640, width: 160, height: 160)
        func keeps(_ x: CGFloat, _ y: CGFloat) -> Bool {
            DockGeometry.isInKeepArea(
                CGPoint(x: x, y: y), panel: panel, screen: screen, position: .top, excluding: [notch]
            )
        }
        #expect(keeps(320, 800))
        #expect(!keeps(500, 795))
        // Das Dock selbst zählt immer.
        #expect(keeps(500, 730))
        #expect(!keeps(320, 650))
    }

    @Test func topPopupsOpenDownwards() {
        let size = CGSize(width: 200, height: 100)
        let atTop = CGRect(x: 400, y: 700, width: 50, height: 70)
        #expect(DockGeometry.popupFrame(size: size, anchor: atTop, visible: screen, dock: .top).maxY == 690)
        // Schwebend ganz unten: nach oben.
        let atBottom = CGRect(x: 400, y: 20, width: 50, height: 70)
        #expect(DockGeometry.popupFrame(size: size, anchor: atBottom, visible: screen, dock: .top).minY == 100)
    }

    /// Der obere Bildschirm ist nach rechts versetzt.
    private let stacked = CGRect(x: 600, y: 800, width: 1000, height: 800)

    @Test func sharedEdgesAreRecognisedBySegment() {
        func shared(_ x: CGFloat, _ y: CGFloat, _ screen: CGRect, _ other: CGRect, _ position: DockPosition) -> Bool {
            DockGeometry.isSharedEdge(CGPoint(x: x, y: y), screen: screen, others: [screen, other], position: position)
        }
        #expect(shared(700, 800, screen, stacked, .top))
        #expect(!shared(500, 800, screen, stacked, .top))
        #expect(shared(700, 801, stacked, screen, .bottom))
        #expect(!shared(1200, 801, stacked, screen, .bottom))
        let beside = CGRect(x: 1000, y: 300, width: 1000, height: 800)
        #expect(shared(999, 400, screen, beside, .right))
        #expect(!shared(999, 200, screen, beside, .right))
        #expect(shared(1000, 400, beside, screen, .left))
        #expect(!shared(1000, 900, beside, screen, .left))
        #expect(!shared(700, 800, screen, screen, .top))
    }

    @Test func dwellTimeDependsOnTheSegment() {
        let screens = [screen, stacked]
        func delay(_ x: CGFloat, _ y: CGFloat, _ own: CGRect, _ position: DockPosition) -> TimeInterval {
            DockGeometry.showDelay(
                at: CGPoint(x: x, y: y), screen: own, others: screens, position: position
            )
        }
        #expect(delay(700, 801, stacked, .bottom) == DockVisibility.longShowDelay)
        #expect(delay(1200, 801, stacked, .bottom) == DockVisibility.showDelay)
        #expect(delay(500, 0, screen, .bottom) == DockVisibility.showDelay)
        #expect(delay(999, 400, screen, .right) == DockVisibility.showDelay)
        // Oben liegt die Menüleiste, auch ohne zweiten Bildschirm.
        #expect(delay(500, 800, screen, .top) == DockVisibility.longShowDelay)

        // Ein Durchqueren am gemeinsamen Abschnitt zeigt nichts.
        var dock = DockVisibility()
        dock.update(.init(atEdge: true, showDelay: delay(700, 801, stacked, .bottom)), now: 0)
        dock.update(.init(), now: DockVisibility.showDelay + 0.05)
        #expect(!dock.isVisible && dock.nextDeadline == nil)
    }

    @Test func atSharedEdgesOnlyOwnPointsCount() {
        let screens = [screen, stacked]
        func atEdge(_ x: CGFloat, _ y: CGFloat, _ own: CGRect, _ position: DockPosition) -> Bool {
            DockGeometry.isAtEdge(CGPoint(x: x, y: y), screen: own, position: position, others: screens)
        }
        // y = 800 gehört zum unteren, y = 801 zum oberen Bildschirm.
        #expect(atEdge(700, 801, stacked, .bottom))
        #expect(!atEdge(700, 800, stacked, .bottom))
        #expect(atEdge(700, 800, screen, .top))
        #expect(!atEdge(700, 801, screen, .top))
        // An freien Abschnitten bleibt das Spiel von einem Punkt.
        #expect(atEdge(1200, 800, stacked, .bottom))
        #expect(atEdge(500, 801, screen, .top))
    }
}

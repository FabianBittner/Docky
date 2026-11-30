import CoreGraphics
import Foundation
import Testing
@testable import DockyCore

struct ToolBarTests {
    @Test func noDuplicatesAndUnknownSkipped() throws {
        #expect(ToolBarOptions(actions: [.mute, .mute, .next]).actions == [.mute, .next])
        let json = #"{"actions": ["mute", "laser", "next"]}"#
        #expect(try JSONDecoder().decode(ToolBarOptions.self, from: Data(json.utf8)).actions == [.mute, .next])
    }

    @Test func enableAndReorder() {
        var options = ToolBarOptions(actions: [.mute])
        options.set(.next, enabled: true)
        options.set(.next, enabled: true)
        options.move(.next, by: -1)
        options.move(.next, by: -1)
        #expect(options.actions == [.next, .mute])
        options.set(.next, enabled: false)
        #expect(options.actions == [.mute])
    }

    @Test func keysAreHit() {
        let options = ToolBarOptions()
        let frames = options.frames(size: 50)
        #expect(frames.count == options.actions.count)
        #expect(frames.last!.maxX <= options.widthFactor * 50)
        for (action, frame) in zip(options.actions, frames) {
            #expect(options.action(at: CGPoint(x: frame.midX, y: frame.midY), size: 50) == action)
        }
        #expect(options.action(at: .zero, size: 50) == nil)
        #expect(ToolBarOptions(actions: []).widthFactor == 1)
    }

    @Test(arguments: 0...ToolAction.allCases.count)
    func allKeysFitSideBySide(count: Int) {
        let options = ToolBarOptions(actions: Array(ToolAction.allCases.prefix(count)))
        #expect(options.widthFactor == (count > 1 ? WidgetWidth.wide : WidgetWidth.square))
        let frames = options.frames(size: 50)
        let tile = CGRect(x: 0, y: 0, width: options.widthFactor * 50, height: 50)
        for (index, frame) in frames.enumerated() {
            #expect(tile.contains(frame))
            #expect(frame.width > 0 && frame.height > 0)
            #expect(!frames.dropFirst(index + 1).contains { $0.intersects(frame) })
        }
    }

    @Test func volumeSteps() {
        #expect(VolumeStep.next(from: 0.5, up: true) == 0.5625)
        #expect(VolumeStep.next(from: 0.01, up: false) == 0)
        #expect(VolumeStep.next(from: 0.99, up: true) == 1)
    }
}

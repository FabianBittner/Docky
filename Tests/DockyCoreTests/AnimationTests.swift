import CoreGraphics
import Foundation
import Testing
@testable import DockyCore

struct AnimationTests {
    @Test func limits() {
        #expect(GIFLimits.check(bytes: 1000, width: 480, height: 270, frames: 20) == nil)
        #expect(GIFLimits.check(bytes: GIFLimits.maxBytes + 1, width: 1, height: 1, frames: 1) == .fileTooLarge)
        #expect(GIFLimits.check(bytes: 1, width: 4000, height: 3000, frames: 1) == .resolutionTooHigh)
        #expect(GIFLimits.check(bytes: 1, width: .max, height: .max, frames: 1) == .resolutionTooHigh)
        #expect(GIFLimits.check(bytes: 1, width: 10, height: 10, frames: 301) == .tooManyFrames)
        #expect(GIFLimits.check(bytes: 1, width: 0, height: 10, frames: 1) == .unreadable)
    }

    @Test func timelinePicksFrameAndLoops() {
        let timeline = FrameTimeline(delays: [0.2, 0, 0.3])
        #expect(abs(timeline.duration - 0.6) < 1e-9)
        #expect(timeline.index(at: 0) == 0)
        #expect(timeline.index(at: 0.25) == 1)
        #expect(timeline.index(at: 0.45) == 2)
        #expect(timeline.index(at: 0.65) == 0)
        #expect(timeline.interval >= 0.05)
        #expect(FrameTimeline(delays: []).index(at: 5) == 0)
    }

    @Test func focusMovesTheCrop() {
        var options = GIFOptions(format: .square, focusX: 0)
        let image = CGSize(width: 200, height: 100), tile = CGSize(width: 50, height: 50)
        #expect(options.imageFrame(image: image, tile: tile) == CGRect(x: 0, y: 0, width: 100, height: 50))
        options.focusX = 1
        #expect(options.imageFrame(image: image, tile: tile).minX == -50)
        options.focusX = 7
        #expect(options.focusX == 1)
    }

    @Test func catMovesOverTime() {
        #expect(CatMotion(time: 100, pose: .sleeping).eyesClosed)
        #expect(!CatMotion(time: 1, pose: .sitting).eyesClosed)
        #expect(CatMotion(time: 3, pose: .walking).walk == 0.5)
        #expect(CatMotion(time: 9, pose: .walking).facesLeft)
    }

    @Test func formerPanoramaBecomesWide() throws {
        let json = #"{"format": "panorama", "file": "x.gif"}"#
        #expect(try JSONDecoder().decode(GIFOptions.self, from: Data(json.utf8)).format == .wide)
    }

    @Test func widgetsRoundTrip() throws {
        let items = [
            DockItem(kind: .widget(.gif(GIFOptions(format: .wide, file: "x.gif", focusX: 0.2)))),
            DockItem(kind: .widget(.cat(CatOptions(color: .grey, pose: .walking)))),
        ]
        let data = try JSONEncoder().encode(items)
        #expect(try JSONDecoder().decode([DockItem].self, from: data) == items)
    }
}

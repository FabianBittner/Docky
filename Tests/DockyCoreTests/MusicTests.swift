import Foundation
import Testing
@testable import DockyCore

private func track(_ source: MusicSource, playing: Bool) -> MusicStatus {
    .track(NowPlaying(
        source: source, trackID: "1", title: "T", artist: "A", duration: 200, position: 10,
        isPlaying: playing, sampled: Date(timeIntervalSince1970: 0)
    ))
}

struct MusicTests {
    @Test func outputIsParsed() throws {
        let line = ["1", "spotify:track:x", "Lied & \"Mehr\"", "Band", "Album", "215000", "5500", "https://i.example/c.jpg"]
            .joined(separator: "\u{1F}")
        let status = MusicScript.parse(line, source: .spotify, now: Date(timeIntervalSince1970: 7))
        let now = try #require(status.nowPlaying)
        #expect(now.title == "Lied & \"Mehr\"")
        #expect(now.duration == 215)
        #expect(now.position == 5.5)
        #expect(now.isPlaying)
        #expect(now.artworkURL?.host == "i.example")
    }

    @Test func unusableOutputIsIdle() {
        for output in ["", "1\u{1F}nur", ["1", "i", "t", "a", "b", "viel", "0", ""].joined(separator: "\u{1F}")] {
            #expect(MusicScript.parse(output, source: .appleMusic, now: .now) == .idle)
        }
        let local = ["0", "i", "t", "a", "b", "0", "0", "file:///etc/passwd"].joined(separator: "\u{1F}")
        #expect(MusicScript.parse(local, source: .spotify, now: .now).nowPlaying?.artworkURL == nil)
    }

    @Test func positionAdvancesOnlyWhilePlaying() throws {
        let playing = try #require(track(.spotify, playing: true).nowPlaying)
        let paused = try #require(track(.spotify, playing: false).nowPlaying)
        let later = Date(timeIntervalSince1970: 30)
        #expect(playing.position(at: later) == 40)
        #expect(paused.position(at: later) == 10)
        #expect(playing.position(at: later + 1000) == 200)
        #expect(playing.progress(at: later) == 0.2)
    }

    @Test func playingBeatsPausedThenSpotifyFirst() {
        #expect(MusicSelection.current([.spotify: track(.spotify, playing: false), .appleMusic: track(.appleMusic, playing: true)])?.source == .appleMusic)
        #expect(MusicSelection.current([.spotify: track(.spotify, playing: true), .appleMusic: track(.appleMusic, playing: true)])?.source == .spotify)
        #expect(MusicSelection.current([.spotify: .denied, .appleMusic: track(.appleMusic, playing: false)])?.source == .appleMusic)
        #expect(MusicSelection.current([.spotify: .idle]) == nil)
    }

    @Test func seekUsesDecimalPoint() {
        #expect(MusicScript.command(.seek(61.5), for: .spotify).contains("set player position to 61.50"))
        #expect(MusicScript.command(.seek(-3), for: .appleMusic).contains("position to 0.00"))
        #expect(MusicScript.command(.next, for: .appleMusic).contains("com.apple.Music"))
    }
}

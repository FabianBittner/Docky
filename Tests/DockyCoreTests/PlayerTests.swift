import Foundation
import Testing
@testable import DockyCore

struct PlayerTests {
    private func level(_ samples: [Float]) -> Double {
        samples.withUnsafeBufferPointer { AudioLevel.normalized(rms: AudioLevel.rms($0)) }
    }

    @Test func levels() {
        #expect(level([]) == 0)
        #expect(level([0, 0, 0]) == 0)
        #expect(level([1, -1, 1, -1]) == 1)
        let quiet = level([0.02, -0.02]), loud = level([0.2, -0.2])
        #expect(quiet > 0 && quiet < loud && loud < 1)
        #expect(level([.nan, 0.5]) > 0)
    }

    @Test func smoothingRisesFasterThanItFalls() {
        let up = AudioLevel.smoothed(0, toward: 1, elapsed: 0.05)
        let down = AudioLevel.smoothed(1, toward: 0, elapsed: 0.05)
        #expect(up > 0.75 && down > 0.75)
        #expect(AudioLevel.smoothed(0.4, toward: 1, elapsed: 0) == 0.4)
    }

    @Test func settings() throws {
        let s = PlayerSettings(style: .waveVinyl, glow: GlowSettings(isEnabled: true, strength: 9, thickness: 1, colors: []))
        #expect(s.glow.strength == 2 && s.glow.thickness == 6 && s.glow.colors == GlowSettings.defaultColors)
        #expect(try JSONDecoder().decode(PlayerSettings.self, from: JSONEncoder().encode(s)) == s)
        #expect(!DockySettings().player.glow.isEnabled)
    }
}

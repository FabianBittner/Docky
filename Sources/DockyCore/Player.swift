import Foundation

public enum PlayerStyle: String, Codable, CaseIterable, Sendable {
    case cover, graphic, vinyl, coloredVinyl, waveVinyl, particles
}

public struct GlowSettings: Codable, Equatable, Sendable {
    public static let strengthRange: ClosedRange<Double> = 0.3...2
    public static let thicknessRange: ClosedRange<Double> = 6...60

    public var isEnabled: Bool
    public var strength: Double
    public var thickness: Double
    /// Farben im Umlauf, mindestens eine.
    public var colors: [RGBA]

    public static let defaultColors = [RGBA(hex: 0xFF4D8D), RGBA(hex: 0x7C5CFF), RGBA(hex: 0x2FD6C3)]

    public init(isEnabled: Bool = false, strength: Double = 1, thickness: Double = 20, colors: [RGBA] = GlowSettings.defaultColors) {
        func clamp(_ v: Double, _ r: ClosedRange<Double>) -> Double { min(max(v, r.lowerBound), r.upperBound) }
        self.isEnabled = isEnabled
        self.strength = clamp(strength, Self.strengthRange)
        self.thickness = clamp(thickness, Self.thicknessRange)
        self.colors = colors.isEmpty ? Self.defaultColors : colors
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = GlowSettings()
        self.init(
            isEnabled: c.tolerant(.isEnabled, d.isEnabled), strength: c.tolerant(.strength, d.strength),
            thickness: c.tolerant(.thickness, d.thickness), colors: c.tolerant(.colors, d.colors)
        )
    }
}

public struct PlayerSettings: Codable, Equatable, Sendable {
    public var style: PlayerStyle
    public var glow: GlowSettings

    public init(style: PlayerStyle = .cover, glow: GlowSettings = GlowSettings()) {
        self.style = style
        self.glow = glow
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(style: c.tolerant(.style, .cover), glow: c.tolerant(.glow, GlowSettings()))
    }
}

/// Aus Abtastwerten wird ein Pegel von 0 bis 1. Die Werte selbst werden nicht aufbewahrt.
public enum AudioLevel {
    public static func rms(_ samples: UnsafeBufferPointer<Float>) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Float = 0
        for sample in samples where sample.isFinite { sum += sample * sample }
        return (sum / Float(samples.count)).squareRoot()
    }

    /// −45 dB und leiser ergibt 0, −6 dB und lauter 1.
    public static func normalized(rms: Float) -> Double {
        guard rms > 0 else { return 0 }
        let decibel = 20 * log10(Double(rms))
        return min(max((decibel + 45) / 39, 0), 1)
    }

    /// Schnell ansteigend, langsam abklingend.
    public static func smoothed(_ previous: Double, toward target: Double, elapsed: Double) -> Double {
        let time = target > previous ? 0.03 : 0.25
        let share = 1 - exp(-max(elapsed, 0) / time)
        return previous + (target - previous) * share
    }
}

import Foundation

/// Gewinnt aus den Bildpunkten eines Fotos passende Farbpaare.
public enum PaletteGenerator {
    public enum Variant: String, CaseIterable, Sendable {
        case balanced, dark, soft
    }

    /// Die häufigste und die auffälligste Farbe eines Bilds.
    public static func keyColors(_ pixels: [RGBA]) -> (dominant: RGBA, vivid: RGBA)? {
        struct Bucket { var count = 0; var red = 0.0, green = 0.0, blue = 0.0 }
        var buckets: [Int: Bucket] = [:]
        for pixel in pixels where pixel.alpha > 0.5 {
            // Acht Stufen je Kanal.
            let key = min(Int(pixel.red * 8), 7) * 64 + min(Int(pixel.green * 8), 7) * 8
                + min(Int(pixel.blue * 8), 7)
            var bucket = buckets[key, default: Bucket()]
            bucket.count += 1
            bucket.red += pixel.red
            bucket.green += pixel.green
            bucket.blue += pixel.blue
            buckets[key] = bucket
        }
        // Gleich häufige in fester Reihenfolge, damit dasselbe Bild dieselbe Palette ergibt.
        let colors = buckets.sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }.map { entry in
            let b = entry.value
            let n = Double(b.count)
            return (color: RGBA(b.red / n, b.green / n, b.blue / n), count: b.count)
        }
        guard let dominant = colors.first?.color else { return nil }
        func score(_ item: (color: RGBA, count: Int)) -> Double {
            let hsl = item.color.hsl
            // Die Häufigkeit zählt nur schwach, sonst gewinnt immer die Hauptfarbe.
            return hsl.saturation * (1 - abs(hsl.lightness - 0.5)) * pow(Double(item.count), 0.25)
        }
        let vivid = colors.max { score($0) < score($1) }?.color ?? dominant
        return (dominant, vivid)
    }

    public static func palette(_ variant: Variant, from pixels: [RGBA]) -> ColorPalette? {
        guard let key = keyColors(pixels) else { return nil }
        let base = key.dominant.hsl
        let accent = key.vivid.hsl
        func color(_ source: (hue: Double, saturation: Double, lightness: Double), _ saturation: ClosedRange<Double>, _ lightness: Double) -> RGBA {
            // Graue Bilder bleiben grau.
            let s = source.saturation < 0.05
                ? source.saturation
                : min(max(source.saturation, saturation.lowerBound), saturation.upperBound)
            return RGBA(hue: source.hue, saturation: s, lightness: lightness)
        }
        let id = "photo.\(variant.rawValue)"
        return switch variant {
        case .balanced:
            ColorPalette(id: id, dock: color(base, 0.25...0.6, 0.30), widget: color(accent, 0.35...0.7, 0.42))
        case .dark:
            ColorPalette(id: id, dock: color(base, 0.2...0.5, 0.11), widget: color(accent, 0.25...0.55, 0.22))
        case .soft:
            ColorPalette(id: id, dock: color(base, 0.2...0.45, 0.82), widget: color(accent, 0.25...0.5, 0.91))
        }
    }
}

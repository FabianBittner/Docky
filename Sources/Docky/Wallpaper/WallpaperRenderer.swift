import CoreGraphics
import DockyCore
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Erzeugt die Hintergrundbilder selbst.
enum WallpaperRenderer {
    static func image(
        _ settings: WallpaperSettings, size: CGSize, brightness: Double, ring: CGImage?
    ) -> CGImage? {
        let width = max(1, Int(size.width)), height = max(1, Int(size.height))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              )
        else { return nil }
        let full = CGRect(x: 0, y: 0, width: width, height: height)
        let design = GlowDesign.design(settings)
        context.setFillColor(color(design.base))
        context.fill(full)
        for spot in design.spots {
            let colors = [color(spot.color, alpha: 0.95), color(spot.color, alpha: 0)] as CFArray
            guard let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1]) else { continue }
            // CoreGraphics zählt von unten.
            let center = CGPoint(x: spot.x * full.width, y: (1 - spot.y) * full.height)
            context.drawRadialGradient(
                gradient, startCenter: center, startRadius: 0, endCenter: center,
                endRadius: spot.radius * max(full.width, full.height), options: []
            )
        }
        if settings.kind == .ring, let ring {
            drawRings(ring, in: context, full: full, size: settings.ringSize, accent: design.spots.map(\.color))
        }
        // Unter 1 wird abgedunkelt, darüber aufgehellt.
        if brightness != 1 {
            let gray: CGFloat = brightness < 1 ? 0 : 1
            context.setFillColor(CGColor(srgbRed: gray, green: gray, blue: gray, alpha: abs(1 - brightness)))
            context.fill(full)
        }
        if settings.grain > 0, let noise = noise(side: 256) {
            context.saveGState()
            context.setBlendMode(.overlay)
            context.setAlpha(settings.grain * 0.35)
            context.draw(noise, in: CGRect(x: 0, y: 0, width: 256, height: 256), byTiling: true)
            context.restoreGState()
        }
        return context.makeImage()
    }

    private static func drawRings(
        _ image: CGImage, in context: CGContext, full: CGRect, size: Double, accent: [RGBA]
    ) {
        let diameter = full.height * size
        let center = CGPoint(x: full.midX, y: full.midY)
        func circle(_ d: CGFloat) -> CGRect { CGRect(x: center.x - d / 2, y: center.y - d / 2, width: d, height: d) }
        for (index, factor) in [1.0, 0.86, 0.74].enumerated() {
            context.setStrokeColor(color(accent[index % max(accent.count, 1)], alpha: 0.5 + 0.2 * Double(index)))
            context.setLineWidth(diameter * (0.012 + 0.006 * Double(index)))
            context.strokeEllipse(in: circle(diameter * factor))
        }
        let inner = circle(diameter * 0.64)
        context.saveGState()
        context.addEllipse(in: inner)
        context.clip()
        let scale = max(inner.width / CGFloat(image.width), inner.height / CGFloat(image.height))
        let drawn = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        context.draw(image, in: CGRect(
            x: center.x - drawn.width / 2, y: center.y - drawn.height / 2, width: drawn.width, height: drawn.height
        ))
        context.restoreGState()
    }

    private static func color(_ color: RGBA, alpha: Double = 1) -> CGColor {
        CGColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: alpha)
    }

    private static func noise(side: Int) -> CGImage? {
        var generator = SystemRandomNumberGenerator()
        var bytes = [UInt8](repeating: 0, count: side * side)
        for index in bytes.indices { bytes[index] = UInt8.random(in: 0...255, using: &generator) }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: side,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )
    }

    static func load(_ url: URL, maxSide: Int = 2400) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
        ] as CFDictionary)
    }

    static func writeJPEG(_ image: CGImage, to url: URL) -> Bool {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { return false }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        return CGImageDestinationFinalize(destination)
    }
}

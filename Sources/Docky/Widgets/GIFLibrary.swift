import AppKit
import DockyCore
import ImageIO

/// Ein geladenes GIF: verkleinerte Einzelbilder und ihre Zeiten.
struct GIFAnimation {
    let frames: [CGImage]
    let timeline: FrameTimeline
    let size: CGSize
}

/// Prüft, kopiert und lädt GIFs. Geladene Animationen bleiben im Zwischenspeicher.
@MainActor
enum GIFLibrary {
    private final class Box { let value: GIFAnimation?; init(_ value: GIFAnimation?) { self.value = value } }
    private static let cache: NSCache<NSURL, Box> = {
        let cache = NSCache<NSURL, Box>()
        cache.countLimit = 8
        return cache
    }()

    static func check(_ url: URL) -> GIFLimits.Violation? {
        guard let bytes = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else { return .unreadable }
        // Erst die Größe, damit keine riesige Datei gelesen wird.
        if bytes > GIFLimits.maxBytes { return .fileTooLarge }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return .unreadable }
        return GIFLimits.check(bytes: bytes, width: width, height: height, frames: CGImageSourceGetCount(source))
    }

    static func animation(_ name: String?, in store: IconStore?) -> GIFAnimation? {
        guard let name, let url = store?.url(for: name) else { return nil }
        if let box = cache.object(forKey: url as NSURL) { return box.value }
        let loaded = load(url)
        cache.setObject(Box(loaded), forKey: url as NSURL)
        return loaded
    }

    private static func load(_ url: URL) -> GIFAnimation? {
        guard check(url) == nil, let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        var frames: [CGImage] = []
        var delays: [Double] = []
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: GIFLimits.decodedPixels,
        ] as CFDictionary
        for index in 0..<CGImageSourceGetCount(source) {
            guard let frame = CGImageSourceCreateThumbnailAtIndex(source, index, options) else { continue }
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            frames.append(frame)
            delays.append(
                gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double
                    ?? gif?[kCGImagePropertyGIFDelayTime] as? Double ?? 0.1
            )
        }
        guard let first = frames.first else { return nil }
        return GIFAnimation(
            frames: frames, timeline: FrameTimeline(delays: delays),
            size: CGSize(width: first.width, height: first.height)
        )
    }
}

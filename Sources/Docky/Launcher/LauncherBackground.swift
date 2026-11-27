import AVFoundation
import AppKit
import DockyCore
import ImageIO
import SwiftUI

/// Der Hintergrund des Launchers samt Tönung, Glas und Schnee.
struct LauncherBackground: View {
    @Environment(\.accessibilityReduceMotion) private var systemReducesMotion
    @Environment(\.colorScheme) private var scheme
    let state: LauncherState

    var body: some View {
        let appearance = state.model.document.settings.launcher.appearance
        let still = appearance.reducesMotion || systemReducesMotion
        ZStack {
            content(appearance, still: still)
                .blur(radius: appearance.background == .desktop ? 0 : appearance.blur, opaque: true)
            if appearance.glass, appearance.background == .desktop {
                Rectangle().fill(.ultraThinMaterial)
            }
            Color(appearance.tint)
                .opacity(appearance.background == .desktop && !appearance.glass
                    ? max(appearance.tintOpacity, 0.75) : appearance.tintOpacity)
            if appearance.snow, !still {
                Particles(kind: .snow)
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder private func content(_ appearance: LauncherAppearance, still: Bool) -> some View {
        let store = state.model.launcherBackgrounds
        switch appearance.background {
        case .desktop:
            Color.clear
        case .image:
            if let name = appearance.image, let url = store.url(for: name),
               let image = LauncherImage.load(url, hour: Sky.hour(of: Date()), isDark: scheme == .dark) {
                filled(image)
            } else {
                Color.black
            }
        case .video:
            if let name = appearance.video, let url = store.url(for: name) {
                LoopingVideo(url: url, isPaused: still)
            } else {
                Color.black
            }
        case .sky:
            TimelineView(.everyMinute) { context in
                gradient(Sky.colors(hour: Sky.hour(of: context.date)))
            }
        case .weather:
            weather(appearance, still: still)
        case .cover:
            if let artwork = state.model.widgets.music.artwork {
                filled(artwork).blur(radius: 30, opaque: true)
            } else {
                gradient(Sky.colors(hour: 1))
            }
        }
    }

    private func filled(_ image: NSImage) -> some View {
        Color.clear.overlay { Image(nsImage: image).resizable().scaledToFill() }.clipped()
    }

    private func gradient(_ colors: (top: RGBA, bottom: RGBA)) -> some View {
        LinearGradient(colors: [Color(colors.top), Color(colors.bottom)], startPoint: .top, endPoint: .bottom)
    }

    @ViewBuilder private func weather(_ appearance: LauncherAppearance, still: Bool) -> some View {
        if let place = appearance.weatherPlace, let report = state.model.widgets.weather.report(for: place) {
            let condition = WeatherCondition(code: report.code)
            ZStack {
                gradient(Sky.weather(condition, isDay: report.isDay))
                let precipitation = Sky.precipitation(condition)
                if precipitation != .none, !still { Particles(kind: precipitation) }
            }
        } else {
            TimelineView(.everyMinute) { gradient(Sky.colors(hour: Sky.hour(of: $0.date))) }
        }
    }
}

private struct Particles: View {
    let kind: Sky.Precipitation

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            Canvas { graphics, size in
                let time = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000)
                for index in 0..<(kind == .snow ? 140 : 200) {
                    let p = Particle.position(
                        index, time: time, speed: kind == .snow ? 0.04 : 0.55, sway: kind == .snow ? 0.02 : 0
                    )
                    let point = CGPoint(x: p.x * size.width, y: p.y * size.height)
                    let rect = kind == .snow
                        ? CGRect(x: point.x, y: point.y, width: p.size * 7, height: p.size * 7)
                        : CGRect(x: point.x, y: point.y, width: 1.2, height: p.size * 22)
                    graphics.fill(
                        Path(roundedRect: rect, cornerRadius: rect.width / 2),
                        with: .color(.white.opacity(0.25 + p.size * 0.45))
                    )
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Lädt ein Hintergrundbild, bei dynamischen HEICs die zur Tageszeit passende Aufnahme.
@MainActor
enum LauncherImage {
    private static let cache = NSCache<NSString, NSImage>()

    static func load(_ url: URL, hour: Double, isDark: Bool) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let index = DynamicImage.frame(count: CGImageSourceGetCount(source), hour: hour, isDark: isDark)
        let key = "\(url.path)#\(index)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 3200,
        ] as CFDictionary) else { return nil }
        let result = NSImage(cgImage: image, size: .zero)
        cache.setObject(result, forKey: key)
        return result
    }
}

/// Stummes Video in Endlosschleife; steht still, solange das Fenster verdeckt ist.
private struct LoopingVideo: NSViewRepresentable {
    let url: URL
    let isPaused: Bool

    func makeNSView(context: Context) -> VideoView { VideoView(url: url) }

    func updateNSView(_ view: VideoView, context: Context) {
        view.show(url)
        view.isPaused = isPaused
    }

    static func dismantleNSView(_ view: VideoView, coordinator: ()) { view.stop() }

    final class VideoView: NSView {
        private let player = AVQueuePlayer()
        private var looper: AVPlayerLooper?
        private var url: URL?
        private var observer: (any NSObjectProtocol)?
        var isPaused = false { didSet { update() } }

        init(url: URL) {
            super.init(frame: .zero)
            let layer = AVPlayerLayer(player: player)
            layer.videoGravity = .resizeAspectFill
            self.layer = layer
            wantsLayer = true
            player.isMuted = true
            player.preventsDisplaySleepDuringVideoPlayback = false
            show(url)
        }

        required init?(coder: NSCoder) { fatalError() }

        func show(_ url: URL) {
            guard url != self.url else { return }
            self.url = url
            player.removeAllItems()
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
            update()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = window.map { window in
                NotificationCenter.default.addObserver(
                    forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated { self?.update() }
                }
            }
            update()
        }

        private func update() {
            let visible = window?.occlusionState.contains(.visible) == true
            if visible, !isPaused { player.play() } else { player.pause() }
        }

        func stop() {
            player.pause()
            looper?.disableLooping()
            looper = nil
            player.removeAllItems()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
        }
    }
}

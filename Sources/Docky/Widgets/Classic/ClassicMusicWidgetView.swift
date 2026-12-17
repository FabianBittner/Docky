import AppKit
import DockyCore
import SwiftUI

/// Klassisches Design.
struct ClassicMusicWidgetView: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let options: MusicOptions
    let size: CGFloat
    /// `nil` in der Vorschau.
    let service: MusicService?
    let isActive: Bool
    let isHovered: Bool

    var body: some View {
        if let service {
            if let track = service.current {
                content(track, artwork: service.artwork, tint: service.tint)
            } else {
                idle(service)
            }
        } else {
            content(
                NowPlaying(
                    source: .spotify, trackID: "", title: String(localized: "music.sample.title", bundle: .docky),
                    artist: String(localized: "music.sample.artist", bundle: .docky),
                    duration: 227, position: 84, isPlaying: false
                ),
                artwork: nil, tint: NSColor(red: 0.35, green: 0.22, blue: 0.55, alpha: 1)
            )
        }
    }

    /// Nichts läuft: eine kleine Kachel.
    private func idle(_ service: MusicService) -> some View {
        let needsPermission = service.statuses.values.contains(.needsPermission)
        return VStack(spacing: size * 0.04) {
            Image(systemName: "music.note").font(.system(size: size * 0.34, weight: .semibold))
            if needsPermission {
                text(String(localized: "music.connect", bundle: .docky), 0.15).opacity(0.7)
            }
        }
        .foregroundStyle(.pink)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(needsPermission ? "music.connect" : "music.nothing", bundle: .docky))
    }

    private func content(_ track: NowPlaying, artwork: NSImage?, tint: NSColor?) -> some View {
        // Nur der Fortschritt muss regelmäßig neu gezeichnet werden.
        TimelineView(.periodic(from: .now, by: isActive && track.isPlaying ? 1 : 3600)) { context in
            let progress = track.progress(at: context.date)
            Group {
                switch options.style {
                case .compact: compact(track, artwork, progress)
                case .player: player(track, artwork, progress, now: context.date)
                case .cover: cover(artwork).overlay { toggleOverlay(track) }
                case .wideCover: wideCover(track, artwork, progress)
                case .vinyl: vinyl(track, artwork, progress)
                }
            }
            .frame(width: size * options.style.widthFactor, height: size)
            .background { background(tint) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(track.title), \(track.artist)"))
    }

    private func background(_ tint: NSColor?) -> LinearGradient {
        let base = Color(nsColor: tint?.blended(withFraction: 0.45, of: .black) ?? .clear)
        return LinearGradient(colors: [base, base.opacity(0.55)], startPoint: .leading, endPoint: .trailing)
    }

    private func text(_ string: String, _ scale: CGFloat, _ weight: Font.Weight = .semibold) -> some View {
        Text(verbatim: string)
            .font(.system(size: size * scale, weight: weight, design: .rounded))
            .lineLimit(1)
            .truncationMode(.tail)
    }

    @ViewBuilder private func cover(_ artwork: NSImage?) -> some View {
        if let artwork {
            Image(nsImage: artwork).resizable().aspectRatio(contentMode: .fill)
                .frame(width: size, height: size).clipped()
        } else {
            ZStack {
                LinearGradient(colors: [.pink, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "music.note").font(.system(size: size * 0.4, weight: .semibold))
            }
            .frame(width: size, height: size)
        }
    }

    private func bar(_ progress: Double, width: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.22))
            Capsule().fill(.white).frame(width: width * progress)
        }
        .frame(width: width, height: max(size * MusicWidgetGeometry.progress.height, 2))
    }

    @ViewBuilder private func toggleOverlay(_ track: NowPlaying) -> some View {
        if isHovered {
            ZStack {
                Color.black.opacity(0.45)
                Image(systemName: track.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: size * 0.34))
            }
        }
    }

    private func titles(_ track: NowPlaying) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            text(track.title, 0.2, .bold)
            text(track.artist, 0.17).opacity(0.7)
        }
    }

    private func compact(_ track: NowPlaying, _ artwork: NSImage?, _ progress: Double) -> some View {
        HStack(spacing: size * 0.1) {
            cover(artwork)
                .scaleEffect(0.72)
                .frame(width: size * 0.72, height: size * 0.72)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.14, style: .continuous))
            VStack(alignment: .leading, spacing: size * 0.08) {
                titles(track)
                bar(progress, width: size * 1.9)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, size * 0.12)
        .overlay { toggleOverlay(track) }
    }

    /// Alle Teile liegen genau dort, wo `MusicWidgetGeometry` die Klicks erwartet.
    private func player(_ track: NowPlaying, _ artwork: NSImage?, _ progress: Double, now: Date) -> some View {
        let geometry = MusicWidgetGeometry.progress
        return ZStack(alignment: .topLeading) {
            Color.clear
            cover(artwork)
                .scaleEffect(0.76)
                .frame(width: size * 0.76, height: size * 0.76)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.14, style: .continuous))
                .offset(x: size * 0.14, y: size * 0.12)
            if isHovered {
                let symbols = ["backward.fill", track.isPlaying ? "pause.fill" : "play.fill", "forward.fill"]
                ForEach(Array(zip(symbols, MusicWidgetGeometry.buttons).enumerated()), id: \.offset) { _, button in
                    Image(systemName: button.0)
                        .font(.system(size: size * 0.2))
                        .frame(width: size * button.1.height * 0.9, height: size * button.1.height * 0.9)
                        .background(.white.opacity(0.14), in: Circle())
                        .frame(width: size * button.1.width, height: size * button.1.height)
                        .offset(x: size * button.1.minX, y: size * button.1.minY)
                }
            } else {
                titles(track)
                    .frame(width: size * geometry.width, alignment: .leading)
                    .offset(x: size * geometry.minX, y: size * 0.09)
                HStack {
                    text(MusicWidgetGeometry.timeText(track.position(at: now)), 0.15)
                    Spacer()
                    if track.duration > 0 { text(MusicWidgetGeometry.timeText(track.duration), 0.15) }
                }
                .monospacedDigit()
                .frame(width: size * geometry.width)
                .offset(x: size * geometry.minX, y: size * 0.55)
            }
            bar(progress, width: size * geometry.width)
                .offset(x: size * geometry.minX, y: size * geometry.minY)
        }
    }

    private func wideCover(_ track: NowPlaying, _ artwork: NSImage?, _ progress: Double) -> some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let artwork {
                    Image(nsImage: artwork).resizable().aspectRatio(contentMode: .fill)
                } else {
                    LinearGradient(colors: [.pink, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            .frame(width: size * options.style.widthFactor, height: size)
            .clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: size * 0.05) {
                titles(track)
                bar(progress, width: size * 2.7)
            }
            .padding(size * 0.15)
        }
        .overlay { toggleOverlay(track) }
    }

    private func vinyl(_ track: NowPlaying, _ artwork: NSImage?, _ progress: Double) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            // Die Platte dreht sich nur bei laufender Wiedergabe und sichtbarem Dock.
            TimelineView(.animation(
                minimumInterval: 1.0 / 60, paused: !isActive || !track.isPlaying || reducesMotion
            )) { context in
                let seconds = reducesMotion ? 0 : service?.spin.seconds(at: context.date) ?? 0
                record(artwork)
                    .rotationEffect(.degrees((seconds * 60).truncatingRemainder(dividingBy: 360)))
            }
            .offset(x: size * 1.9, y: size * 0.06)
            VStack(alignment: .leading, spacing: size * 0.1) {
                titles(track)
                bar(progress, width: size * 1.5)
            }
            .frame(width: size * 1.6, height: size, alignment: .leading)
            .offset(x: size * 0.16)
        }
        .overlay { skipOverlay(track) }
    }

    /// Die Tasten liegen dort, wo `MusicWidgetGeometry` die Klicks erwartet.
    @ViewBuilder private func skipOverlay(_ track: NowPlaying) -> some View {
        if isHovered {
            let symbols = ["backward.fill", track.isPlaying ? "pause.fill" : "play.fill", "forward.fill"]
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.45)
                ForEach(Array(zip(symbols, MusicWidgetGeometry.vinylButtons).enumerated()), id: \.offset) { _, button in
                    Image(systemName: button.0)
                        .font(.system(size: size * 0.22))
                        .frame(width: size * button.1.width * 0.85, height: size * button.1.width * 0.85)
                        .background(.white.opacity(0.16), in: Circle())
                        .frame(width: size * button.1.width, height: size * button.1.height)
                        .offset(x: size * button.1.minX, y: size * button.1.minY)
                }
            }
        }
    }

    private func record(_ artwork: NSImage?) -> some View {
        let diameter = size * 0.98
        return ZStack {
            Circle().fill(Color(white: 0.06))
            ForEach(0..<4, id: \.self) { ring in
                Circle().strokeBorder(.white.opacity(0.1), lineWidth: 0.7)
                    .padding(size * (0.05 + 0.055 * CGFloat(ring)))
            }
            // Ein Glanzstreifen, damit man die Drehung auch ohne Cover sieht.
            Circle()
                .trim(from: 0.02, to: 0.13)
                .stroke(.white.opacity(0.22), lineWidth: size * 0.14)
                .padding(size * 0.14)
            cover(artwork)
                .scaleEffect(0.46)
                .frame(width: size * 0.46, height: size * 0.46)
                .clipShape(Circle())
            Circle().fill(.black).frame(width: size * 0.06)
        }
        .frame(width: diameter, height: diameter)
    }
}

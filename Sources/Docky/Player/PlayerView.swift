import AppKit
import DockyCore
import SwiftUI

struct PlayerView: View {
    @Bindable var model: AppModel
    let close: () -> Void

    var body: some View {
        let music = model.widgets.music
        ZStack {
            background(music)
            if let track = music.current {
                VStack(spacing: 28) {
                    Spacer()
                    PlayerArtwork(model: model, track: track)
                        .frame(maxWidth: .infinity, maxHeight: 520)
                    VStack(spacing: 4) {
                        Text(verbatim: track.title).font(.system(size: 30, weight: .bold))
                        Text(verbatim: track.artist).font(.system(size: 18)).opacity(0.7)
                    }
                    .lineLimit(1)
                    .padding(.horizontal, 40)
                    progress(track, music)
                    controls(track, music)
                    Spacer()
                }
            } else {
                VStack(spacing: 16) {
                    Image(systemName: "music.note").font(.system(size: 60))
                    Text("player.nothing", bundle: .docky).font(.title2)
                    if let source = music.preferredPlayer {
                        Button {
                            close()
                            music.openPlayer()
                        } label: { Text("music.open \(source.appName)", bundle: .docky) }
                    }
                }
            }
            toolbar
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }

    private func background(_ music: MusicService) -> some View {
        ZStack {
            Color.black
            if let tint = music.tint {
                RadialGradient(
                    colors: [Color(nsColor: tint).opacity(0.7), .black], center: .center,
                    startRadius: 40, endRadius: 1100
                )
            }
        }
    }

    private var toolbar: some View {
        VStack {
            HStack(spacing: 12) {
                Picker(selection: $model.document.settings.player.style) {
                    ForEach(PlayerStyle.allCases, id: \.self) {
                        Text(verbatim: AppearanceTab.name("player.style.\($0.rawValue)")).tag($0)
                    }
                } label: {
                    EmptyView()
                }
                .pickerStyle(.segmented)
                .fixedSize()
                Toggle(isOn: $model.document.settings.player.glow.isEnabled) {
                    Text("player.glow", bundle: .docky)
                }
                .toggleStyle(.button)
                Button(action: close) { Image(systemName: "xmark") }
                    .accessibilityLabel(Text("common.close", bundle: .docky))
            }
            .controlSize(.large)
            if model.document.settings.player.glow.isEnabled { GlowHint(meter: model.audioMeter) }
            Spacer()
        }
        .padding(.top, 50)
    }

    private func progress(_ track: NowPlaying, _ music: MusicService) -> some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let position = track.position(at: context.date)
            HStack(spacing: 12) {
                Text(verbatim: MusicWidgetGeometry.timeText(position))
                Slider(value: Binding(
                    get: { min(position, max(track.duration, 1)) },
                    set: { music.perform(.seek($0)) }
                ), in: 0...max(track.duration, 1))
                .tint(.white)
                .disabled(track.duration <= 0)
                Text(verbatim: MusicWidgetGeometry.timeText(track.duration))
            }
            .font(.system(size: 13).monospacedDigit())
            .frame(width: 560)
        }
    }

    private func controls(_ track: NowPlaying, _ music: MusicService) -> some View {
        HStack(spacing: 44) {
            button("backward.fill", 28, "tool.previous") { music.perform(.previous) }
            button(track.isPlaying ? "pause.fill" : "play.fill", 42, "tool.playPause") { music.perform(.playPause) }
            button("forward.fill", 28, "tool.next") { music.perform(.next) }
        }
    }

    private func button(_ symbol: String, _ size: CGFloat, _ key: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size)).frame(width: 60, height: 60).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: AppearanceTab.name(key)))
    }
}

/// Hinweis, wenn der Leuchtrand nichts hört.
struct GlowHint: View {
    let meter: AudioMeter

    var body: some View {
        if meter.failed || meter.isSilent {
            HStack {
                Text(meter.failed ? "player.glow.failed" : "player.glow.silent", bundle: .docky)
                    .font(.callout)
                Button { AudioMeter.openSettings() } label: { Text("calendar.openSettings", bundle: .docky) }
            }
        }
    }
}

/// Die große Darstellung in der gewählten Art.
private struct PlayerArtwork: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let model: AppModel
    let track: NowPlaying

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let style = model.document.settings.player.style
            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduceMotion || style == .cover)) { context in
                let time = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000)
                // Ohne Tonmessung ein ruhiger Puls.
                let level = model.document.settings.player.glow.isEnabled
                    ? model.audioMeter.level
                    : track.isPlaying ? 0.35 + 0.15 * sin(time * 4) : 0
                // Die Platte dreht sich mit der Wiedergabe.
                let angle = reduceMotion ? 0 : model.widgets.music.spin.seconds(at: context.date) * 40
                ZStack {
                    switch style {
                    case .cover:
                        cover(side * 0.92, radius: side * 0.06).shadow(radius: 30)
                    case .graphic:
                        bars(side: side, time: time, level: level)
                        cover(side * 0.46, radius: side * 0.23)
                    case .vinyl:
                        disc(side * 0.94, color: Color(white: 0.07), angle: angle)
                    case .coloredVinyl:
                        disc(side * 0.94, color: model.widgets.music.tint.map { Color(nsColor: $0) } ?? .purple, angle: angle)
                    case .waveVinyl:
                        ForEach(0..<4, id: \.self) { ring in
                            let phase = (time * 0.5 + Double(ring) / 4).truncatingRemainder(dividingBy: 1)
                            Circle()
                                .stroke(.white.opacity((1 - phase) * (0.15 + level * 0.5)), lineWidth: 2 + level * 6)
                                .frame(width: side * (0.62 + 0.38 * phase))
                        }
                        disc(side * 0.62, color: Color(white: 0.07), angle: angle)
                    case .particles:
                        particles(time: time, level: level)
                        cover(side * 0.5, radius: side * 0.05)
                            .scaleEffect(1 + level * 0.05)
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
    }

    @ViewBuilder private func cover(_ side: CGFloat, radius: CGFloat) -> some View {
        Group {
            if let artwork = model.widgets.music.artwork {
                Image(nsImage: artwork).resizable().scaledToFill()
            } else {
                ZStack {
                    Color(white: 0.2)
                    Image(systemName: "music.note").font(.system(size: side * 0.3))
                }
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    private func disc(_ side: CGFloat, color: Color, angle: Double) -> some View {
        ZStack {
            Circle().fill(color)
            ForEach(0..<9, id: \.self) { groove in
                Circle().strokeBorder(.white.opacity(0.09), lineWidth: 1)
                    .padding(side * (0.025 + 0.028 * CGFloat(groove)))
            }
            // Zwei Lichtreflexe, die stehen bleiben, zeigen die Drehung des Rests.
            Circle().fill(AngularGradient(
                colors: [.clear, .white.opacity(0.14), .clear, .clear, .white.opacity(0.14), .clear, .clear],
                center: .center
            ))
            cover(side * 0.42, radius: side * 0.21).rotationEffect(.degrees(angle))
            Circle().fill(.black).frame(width: side * 0.03)
        }
        .frame(width: side, height: side)
    }

    private func bars(side: CGFloat, time: Double, level: Double) -> some View {
        Canvas { graphics, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            for index in 0..<72 {
                let angle = Double(index) / 72 * 2 * .pi
                let wave = abs(sin(time * 2.3 + Double(index) * 0.7) * cos(time * 1.1 + Double(index) * 0.23))
                let inner = side * 0.27, outer = inner + side * (0.02 + 0.2 * level * (0.35 + wave))
                var path = Path()
                path.move(to: CGPoint(x: center.x + cos(angle) * inner, y: center.y + sin(angle) * inner))
                path.addLine(to: CGPoint(x: center.x + cos(angle) * outer, y: center.y + sin(angle) * outer))
                graphics.stroke(
                    path, with: .color(Color(hue: Double(index) / 72, saturation: 0.55, brightness: 1)),
                    style: StrokeStyle(lineWidth: side * 0.012, lineCap: .round)
                )
            }
        }
    }

    private func particles(time: Double, level: Double) -> some View {
        Canvas { graphics, size in
            for index in 0..<180 {
                let p = Particle.position(index, time: -time, speed: 0.03, sway: 0.04)
                let diameter = p.size * (4 + level * 12)
                graphics.fill(
                    Path(ellipseIn: CGRect(x: p.x * size.width, y: p.y * size.height, width: diameter, height: diameter)),
                    with: .color(.white.opacity(0.15 + level * 0.6 * p.size))
                )
            }
        }
    }
}

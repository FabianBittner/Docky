import AppKit
import DockyCore
import SwiftUI

/// Cover, Titel, Steuerung und Fortschritt des laufenden Titels.
struct NotchMusicView: View {
    let state: NotchState

    var body: some View {
        let music = state.model.widgets.music
        if let track = music.current {
            HStack(spacing: 12) {
                cover(music)
                VStack(alignment: .leading, spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: track.title).font(.system(size: 13, weight: .semibold))
                        Text(verbatim: track.artist).font(.system(size: 11)).opacity(0.65)
                    }
                    .lineLimit(1)
                    progress(track, music)
                    HStack(spacing: 18) {
                        control("backward.fill", "tool.previous") { music.perform(.previous) }
                        control(track.isPlaying ? "pause.fill" : "play.fill", "tool.playPause") {
                            music.perform(.playPause)
                        }
                        control("forward.fill", "tool.next") { music.perform(.next) }
                        if let showPlayer = state.showPlayer {
                            Spacer()
                            control("arrow.up.left.and.arrow.down.right", "player.open", action: showPlayer)
                        }
                    }
                }
                .frame(width: 180)
            }
        } else if let source = MusicSource.allCases.first(where: { music.statuses[$0] == .needsPermission }) {
            Button { music.connect(source) } label: {
                VStack(spacing: 6) {
                    Image(systemName: "music.note").font(.system(size: 26))
                    Text("notch.music.connect", bundle: .docky).font(.system(size: 11))
                }
                .frame(width: 90, height: 90)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private func cover(_ music: MusicService) -> some View {
        Group {
            if let artwork = music.artwork {
                Image(nsImage: artwork).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note").font(.system(size: 30))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white.opacity(0.12))
            }
        }
        .frame(width: 92, height: 92)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func control(_ symbol: String, _ key: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15)).frame(width: 24, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: AppearanceTab.name(key)))
    }

    private func progress(_ track: NowPlaying, _ music: MusicService) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let position = track.position(at: context.date)
            VStack(spacing: 2) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.2))
                        Capsule().fill(.white)
                            .frame(width: proxy.size.width * (track.duration > 0 ? min(position / track.duration, 1) : 0))
                    }
                    .frame(height: 4)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    // Spulen mit einem Klick.
                    .onTapGesture { location in
                        guard track.duration > 0 else { return }
                        music.perform(.seek(min(max(location.x / proxy.size.width, 0), 1) * track.duration))
                    }
                }
                .frame(height: 10)
                HStack {
                    Text(verbatim: MusicWidgetGeometry.timeText(position))
                    Spacer()
                    Text(verbatim: MusicWidgetGeometry.timeText(track.duration))
                }
                .font(.system(size: 10).monospacedDigit())
                .opacity(0.6)
            }
        }
    }
}

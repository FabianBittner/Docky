import DockyCore
import SwiftUI

/// Zugriff auf die Player erlauben und prüfen, was Docky von ihnen sieht.
struct MusicTab: View {
    let model: AppModel

    private var music: MusicService { model.widgets.music }

    var body: some View {
        Form {
            ForEach(MusicSource.allCases, id: \.self) { source in
                LabeledContent {
                    status(source)
                } label: {
                    Text(verbatim: source.appName)
                }
            }
            if let track = music.current {
                Section {
                    LabeledContent {
                        Text(verbatim: track.artist)
                    } label: {
                        Text(verbatim: track.title)
                    }
                    HStack(spacing: 18) {
                        button("backward.fill", "music.previous", .previous)
                        button(track.isPlaying ? "pause.fill" : "play.fill", "music.playPause", .playPause)
                        button("forward.fill", "music.next", .next)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Section {
            } footer: {
                Text("music.otherSources", bundle: .docky)
            }
        }
        .formStyle(.grouped)
        .task {
            while !Task.isCancelled {
                music.refresh()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    @ViewBuilder private func status(_ source: MusicSource) -> some View {
        switch music.statuses[source] ?? .notRunning {
        case .notRunning:
            HStack {
                Text("music.notRunning", bundle: .docky).foregroundStyle(.secondary)
                connect(source)
            }
        case .needsPermission:
            connect(source)
        case .denied:
            HStack {
                Text("music.denied", bundle: .docky).foregroundStyle(.secondary)
                Button {
                    SystemActions.openPrivacy("Privacy_Automation")
                } label: {
                    Text("folder.openPrivacy", bundle: .docky)
                }
            }
        case .idle, .track:
            Text("music.connected", bundle: .docky).foregroundStyle(.secondary)
        }
    }

    private func connect(_ source: MusicSource) -> some View {
        Button {
            music.connect(source)
        } label: {
            Text("music.connect", bundle: .docky)
        }
    }

    private func button(_ symbol: String, _ label: LocalizedStringKey, _ command: MusicCommand) -> some View {
        Button {
            music.perform(command)
        } label: {
            Image(systemName: symbol)
        }
        .accessibilityLabel(Text(label, bundle: .docky))
    }
}

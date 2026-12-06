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
            Text("music.otherSources", bundle: .docky)
                .font(.caption)
                .foregroundStyle(.secondary)
            PlayerSection(model: model)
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

private struct PlayerSection: View {
    @Bindable var model: AppModel

    var body: some View {
        let player = $model.document.settings.player
        let glow = player.wrappedValue.glow
        Section {
            Button { model.showPlayer() } label: { Text("menu.player", bundle: .docky) }
            Picker(selection: player.style) {
                ForEach(PlayerStyle.allCases, id: \.self) {
                    Text(verbatim: AppearanceTab.name("player.style.\($0.rawValue)")).tag($0)
                }
            } label: {
                Text("widget.style", bundle: .docky)
            }
        } header: {
            Text("player.open", bundle: .docky)
        }
        Section {
            Toggle(isOn: player.glow.isEnabled) { Text("player.glow", bundle: .docky) }
            if glow.isEnabled {
                GlowHint(meter: model.audioMeter)
                Slider(value: player.glow.strength, in: GlowSettings.strengthRange) {
                    Text("player.glow.strength", bundle: .docky)
                }
                Slider(value: player.glow.thickness, in: GlowSettings.thicknessRange) {
                    Text("player.glow.thickness", bundle: .docky)
                }
                LabeledContent {
                    HStack {
                        ForEach(glow.colors.indices, id: \.self) { index in
                            ColorPicker(selection: Binding(
                                get: { Color(glow.colors.indices.contains(index) ? glow.colors[index] : glow.colors[0]) },
                                set: { new in
                                    if player.wrappedValue.glow.colors.indices.contains(index) {
                                        player.wrappedValue.glow.colors[index] = RGBA(new)
                                    }
                                }
                            ), supportsOpacity: false) { EmptyView() }
                            .labelsHidden()
                        }
                        Button { player.wrappedValue.glow.colors.removeLast() } label: { Image(systemName: "minus") }
                            .disabled(glow.colors.count < 2)
                        Button { player.wrappedValue.glow.colors.append(glow.colors[0]) } label: { Image(systemName: "plus") }
                            .disabled(glow.colors.count > 4)
                    }
                } label: {
                    Text("player.glow.colors", bundle: .docky)
                }
            }
        } footer: {
            Text("player.glow.privacy", bundle: .docky)
        }
    }
}

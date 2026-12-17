import DockyCore
import SwiftUI

/// Zugriff auf die Player erlauben und prüfen, was Docky von ihnen sieht.
struct MusicTab: View {
    let model: AppModel

    private var music: MusicService { model.widgets.music }

    var body: some View {
        SettingsPage(tab: .music) {
            Section {
                ForEach(MusicSource.allCases, id: \.self) { source in
                    LabeledContent {
                        status(source)
                    } label: {
                        Text(verbatim: source.appName)
                    }
                }
            } header: {
                Text("music.section.players", bundle: .docky)
            } footer: {
                Footnote("music.otherSources")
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
                } header: {
                    Text("music.section.now", bundle: .docky)
                }
            }
            PlayerSection(model: model)
        }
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
            Picker(selection: player.style) {
                ForEach(PlayerStyle.allCases, id: \.self) {
                    Text(verbatim: AppearanceTab.name("player.style.\($0.rawValue)")).tag($0)
                }
            } label: {
                Text("widget.style", bundle: .docky)
            }
            LabeledContent {
                Button { model.showPlayer() } label: { Text("player.show", bundle: .docky) }
            } label: {
                Text("player.show.title", bundle: .docky)
            }
        } header: {
            Text("player.open", bundle: .docky)
        } footer: {
            Footnote("player.hint")
        }
        Section {
            Toggle(isOn: player.glow.isEnabled) { Text("player.glow", bundle: .docky) }
            if glow.isEnabled {
                GlowHint(meter: model.audioMeter)
                ValueSlider("player.glow.strength", value: player.glow.strength, in: GlowSettings.strengthRange, format: .percent)
                ValueSlider("player.glow.thickness", value: player.glow.thickness, in: GlowSettings.thicknessRange, format: .points)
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
        } header: {
            Text("player.glow.section", bundle: .docky)
        } footer: {
            Footnote("player.glow.privacy")
        }
    }
}

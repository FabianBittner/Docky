import AppKit
import DockyCore
import SwiftUI

/// Zustand der Seite „Dock“; kein `@State`, siehe CLAUDE.md.
@MainActor @Observable
final class DockTabState {
    /// Die bearbeitete Leiste; fehlt sie, gilt die erste.
    var selected: DockBar.ID?
    /// Zählt Änderungen an den Bildschirmen, damit die Auswahl ihnen folgt.
    var screenRevision = 0
}

struct DockTab: View {
    @Bindable var model: AppModel

    var body: some View {
        let state = model.dockTabState
        let bars = model.document.bars
        let bar = bars.first { $0.id == state.selected } ?? model.document.primaryBar
        let settings = bar.settings
        Form {
            Section {
                if bars.count > 1 {
                    Picker(selection: Binding(get: { bar.id }, set: { state.selected = $0 })) {
                        ForEach(Array(bars.enumerated()), id: \.element.id) { index, bar in
                            BarName(bar: bar, index: index).tag(bar.id)
                        }
                    } label: {
                        Text("dock.bar", bundle: .docky)
                    }
                }

                Picker(selection: binding(bar.id, \.mode)) {
                    Text("dock.mode.edge", bundle: .docky).tag(DockMode.edge)
                    Text("dock.mode.floating", bundle: .docky).tag(DockMode.floating)
                } label: {
                    Text("dock.mode", bundle: .docky)
                }

                positionPicker(bar.id, settings: settings)

                if settings.mode == .edge {
                    Picker(selection: binding(bar.id, \.alignment)) {
                        ForEach(BarAlignment.allCases, id: \.self) { alignment in
                            title(for: alignment).tag(alignment)
                        }
                    } label: {
                        Text("dock.alignment", bundle: .docky)
                    }
                    .pickerStyle(.segmented)
                }

                screenSettings(bar, revision: state.screenRevision)

                if settings.mode == .edge {
                    LabeledContent {
                        HStack {
                            Slider(value: rounded(bar.id, \.bottomMargin), in: DockBarSettings.bottomMarginRange) {
                                Text("dock.bottomMargin", bundle: .docky)
                            }
                            .labelsHidden()
                            Text(verbatim: "\(Int(settings.bottomMargin))")
                                .monospacedDigit()
                                .frame(width: 48, alignment: .trailing)
                        }
                    } label: {
                        Text("dock.bottomMargin", bundle: .docky)
                    }
                }
            } header: {
                Text("dock.section.position", bundle: .docky)
            }

            Section {
                LabeledContent {
                    HStack {
                        // Ohne `step`, sonst zeichnet macOS für jeden Wert eine Markierung.
                        Slider(value: rounded(bar.id, \.iconSize), in: DockBarSettings.iconSizeRange) {
                            Text("dock.iconSize", bundle: .docky)
                        }
                        .labelsHidden()
                        Text(verbatim: "\(Int(settings.iconSize))")
                            .monospacedDigit()
                            .frame(width: 48, alignment: .trailing)
                    }
                } label: {
                    Text("dock.iconSize", bundle: .docky)
                }

                Toggle(isOn: binding(bar.id, \.autoFit)) {
                    Text("dock.autoFit", bundle: .docky)
                }

                LabeledContent {
                    HStack {
                        Slider(value: maxLengthPercent(bar.id), in: percentRange) {
                            Text("dock.maxLength", bundle: .docky)
                        }
                        .labelsHidden()
                        Text(verbatim: "\(Int(maxLengthPercent(bar.id).wrappedValue)) %")
                            .monospacedDigit()
                            .frame(width: 48, alignment: .trailing)
                    }
                } label: {
                    Text("dock.maxLength", bundle: .docky)
                }
            } header: {
                Text("dock.section.size", bundle: .docky)
            }

            Section {
                Picker(selection: $model.document.settings.runningApps) {
                    ForEach(RunningAppsDisplay.allCases, id: \.self) { display in
                        title(for: display).tag(display)
                    }
                } label: {
                    Text("apps.running", bundle: .docky)
                }
                .pickerStyle(.inline)

                Toggle(isOn: $model.document.primaryBar.settings.showLabels) {
                    Text("apps.showLabels", bundle: .docky)
                }

                Button {
                    AppActions.chooseApps(for: model)
                } label: {
                    Text("menu.addApp", bundle: .docky)
                }
            } header: {
                Text("dock.section.apps", bundle: .docky)
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didChangeScreenParametersNotification
        )) { _ in
            state.screenRevision += 1
        }
    }

    /// `revision` sorgt nur dafür, dass die Liste bei neuen Bildschirmen neu entsteht.
    @ViewBuilder private func screenSettings(_ bar: DockBar, revision: Int) -> some View {
        let screens = connectedScreens()
        let chosen = bar.settings.screen
        let isMissing = chosen.map { id in !screens.contains { $0.id == id } } ?? false
        Picker(selection: binding(bar.id, \.screen)) {
            Text("dock.screen.automatic", bundle: .docky).tag(String?.none)
            ForEach(screens, id: \.id) { screen in
                Text(verbatim: screen.name).tag(String?.some(screen.id))
            }
            if isMissing {
                Text("dock.screen.missing", bundle: .docky).tag(chosen)
            }
        } label: {
            Text("dock.screen", bundle: .docky)
        }
        .id(revision)
        if isMissing {
            Text("dock.screen.missing.hint", bundle: .docky).font(.caption).foregroundStyle(.secondary)
        }
        if chosen != nil {
            Picker(selection: binding(bar.id, \.missingScreen)) {
                Text("dock.missingScreen.fallback", bundle: .docky).tag(MissingScreenPolicy.fallback)
                Text("dock.missingScreen.hide", bundle: .docky).tag(MissingScreenPolicy.hide)
            } label: {
                Text("dock.missingScreen", bundle: .docky)
            }
            if bar.settings.missingScreen == .hide, model.document.settings.appleDock == .suppressed {
                Text("dock.missingScreen.keepOne", bundle: .docky).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// Gleichnamige Bildschirme bekommen eine Nummer, gespiegelte erscheinen einmal.
    private func connectedScreens() -> [(id: String, name: String)] {
        var seen: Set<String> = []
        var counts: [String: Int] = [:]
        return NSScreen.screens.compactMap { screen in
            let id = screen.identifier
            guard seen.insert(id).inserted else { return nil }
            let name = screen.localizedName
            counts[name, default: 0] += 1
            return (id, counts[name] == 1 ? name : "\(name) (\(counts[name]!))")
        }
    }

    private func binding<Value>(
        _ bar: DockBar.ID, _ keyPath: WritableKeyPath<DockBarSettings, Value>
    ) -> Binding<Value> {
        Binding(
            get: { (model.document.bar(id: bar) ?? model.document.primaryBar).settings[keyPath: keyPath] },
            set: { value in model.document.updateBar(id: bar) { $0.settings[keyPath: keyPath] = value } }
        )
    }

    /// Nur ganze Punktwerte.
    private func rounded(
        _ bar: DockBar.ID, _ keyPath: WritableKeyPath<DockBarSettings, Double>
    ) -> Binding<Double> {
        let value = binding(bar, keyPath)
        return Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0.rounded() })
    }

    private var percentRange: ClosedRange<Double> {
        DockBarSettings.maxLengthRange.lowerBound * 100...DockBarSettings.maxLengthRange.upperBound * 100
    }

    private func maxLengthPercent(_ bar: DockBar.ID) -> Binding<Double> {
        let value = binding(bar, \.maxLength)
        return Binding(
            get: { (value.wrappedValue * 100).rounded() },
            set: { value.wrappedValue = $0.rounded() / 100 }
        )
    }

    private func title(for position: DockPosition) -> Text {
        switch position {
        case .bottom: Text("dock.position.bottom", bundle: .docky)
        case .left: Text("dock.position.left", bundle: .docky)
        case .right: Text("dock.position.right", bundle: .docky)
        case .top: Text("dock.position.top", bundle: .docky)
        }
    }

    private func title(for display: RunningAppsDisplay) -> Text {
        switch display {
        case .inDock: Text("apps.running.inDock", bundle: .docky)
        case .folder: Text("apps.running.folder", bundle: .docky)
        case .off: Text("apps.running.off", bundle: .docky)
        }
    }

    /// Am Rand: Unten, Links, Rechts (und Oben). Schwebend nur die Ausrichtung; der gespeicherte Wert
    /// bleibt beim Moduswechsel erhalten.
    @ViewBuilder private func positionPicker(_ id: DockBar.ID, settings: DockBarSettings) -> some View {
        if settings.mode == .floating {
            let position = binding(id, \.position)
            Picker(selection: Binding(
                get: { position.wrappedValue.isHorizontal },
                set: { horizontal in
                    guard position.wrappedValue.isHorizontal != horizontal else { return }
                    position.wrappedValue = horizontal ? .bottom : .left
                }
            )) {
                Text("dock.orientation.horizontal", bundle: .docky).tag(true)
                Text("dock.orientation.vertical", bundle: .docky).tag(false)
            } label: {
                Text("dock.orientation", bundle: .docky)
            }
            .pickerStyle(.segmented)
        } else {
            Picker(selection: binding(id, \.position)) {
                ForEach(DockPosition.allCases, id: \.self) { position in
                    title(for: position).tag(position)
                }
            } label: {
                Text("dock.edge", bundle: .docky)
            }
            .pickerStyle(.segmented)
        }
        if !settings.position.isHorizontal {
            Text("dock.position.hint", bundle: .docky).font(.caption).foregroundStyle(.secondary)
        } else if settings.position == .top, settings.mode == .edge {
            Text("dock.position.top.hint", bundle: .docky).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func title(for alignment: BarAlignment) -> Text {
        switch alignment {
        case .start: Text("dock.alignment.start", bundle: .docky)
        case .center: Text("dock.alignment.center", bundle: .docky)
        case .end: Text("dock.alignment.end", bundle: .docky)
        }
    }
}

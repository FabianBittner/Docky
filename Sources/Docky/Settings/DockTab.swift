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
    /// Die Leiste, deren Löschen noch bestätigt werden muss.
    var pendingDelete: DockBar.ID?
}

struct DockTab: View {
    @Bindable var model: AppModel

    var body: some View {
        let state = model.dockTabState
        let bars = model.document.bars
        let bar = bars.first { $0.id == state.selected } ?? model.document.primaryBar
        SettingsPage(tab: .dock) {
            barsSection(bars, selected: bar.id)
            styleSection(bar)
            placeSection(bar)
            sizeSection(bar)
            appsSection(bar)
        }
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didChangeScreenParametersNotification
        )) { _ in
            state.screenRevision += 1
        }
    }

    // MARK: - Art

    /// Kacheln oder flacher Streifen.
    private func styleSection(_ bar: DockBar) -> some View {
        let atEdge = bar.settings.mode.staysAtEdge
        return Section {
            ChoiceCards(
                selection: Binding(
                    get: { bar.settings.style },
                    set: { style in
                        model.document.updateBar(id: bar.id) {
                            guard $0.settings.style != style else { return }
                            $0.settings.style = style
                            // Der Streifen ist dafür gemacht, immer dazuliegen; abschalten geht danach.
                            if style == .slim, $0.settings.mode == .edge { $0.settings.alwaysVisible = true }
                        }
                    }
                ),
                options: [
                    .init(value: .tiles, title: "dock.style.tiles", detail: "dock.style.tiles.hint",
                          picture: AnyView(StyleSketch(style: .tiles))),
                    .init(value: .slim, title: "dock.style.slim", detail: "dock.style.slim.hint",
                          picture: AnyView(StyleSketch(style: .slim))),
                ],
                isEnabled: { $0 == .tiles || atEdge }
            )
            if !atEdge {
                RowHint("dock.style.needsEdge")
            } else if bar.settings.isSlim {
                ValueSlider(
                    "dock.slimThickness", value: rounded(bar.id, \.slimThickness), in: SlimBar.thicknessRange,
                    format: .points
                )
            }
        } header: {
            Text("dock.section.style", bundle: .docky)
        }
    }

    // MARK: - Platz

    private func placeSection(_ bar: DockBar) -> some View {
        let settings = bar.settings
        return Section {
            ChoiceCards(
                selection: binding(bar.id, \.mode),
                options: [
                    .init(value: .edge, title: "dock.mode.edge", detail: "dock.mode.edge.hint",
                          picture: AnyView(ModeSketch(mode: .edge))),
                    .init(value: .floating, title: "dock.mode.floating", detail: "dock.mode.floating.hint",
                          picture: AnyView(ModeSketch(mode: .floating))),
                    .init(value: .appleDock, title: "dock.mode.appleDock", detail: "dock.mode.appleDock.short",
                          picture: AnyView(ModeSketch(mode: .appleDock))),
                ]
            )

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

                Toggle(isOn: binding(bar.id, \.alwaysVisible)) {
                    Text("dock.alwaysVisible", bundle: .docky)
                    Text("dock.alwaysVisible.hint", bundle: .docky)
                }
            }

            screenSettings(bar, revision: model.dockTabState.screenRevision)

            if settings.mode.staysAtEdge {
                Toggle(isOn: reservesSpaceBinding(bar.id)) {
                    Text("dock.reservesSpace", bundle: .docky)
                    Text("dock.reservesSpace.hint", bundle: .docky)
                }
                if settings.reservesSpace, !SpaceReserver.isTrusted {
                    WarningRow(Text("dock.reservesSpace.permission", bundle: .docky))
                }
            }

            // Die flache Leiste liegt direkt am Rand.
            if settings.mode.staysAtEdge, !settings.isSlim {
                ValueSlider(
                    "dock.bottomMargin", value: rounded(bar.id, \.bottomMargin), in: DockBarSettings.bottomMarginRange,
                    format: .points
                )
            }
        } header: {
            Text("dock.section.position", bundle: .docky)
        }
    }

    // MARK: - Größe

    private func sizeSection(_ bar: DockBar) -> some View {
        let settings = bar.settings
        return Section {
            ValueSlider(
                settings.isSlim ? "dock.cardSize" : "dock.iconSize", value: rounded(bar.id, \.iconSize),
                in: DockBarSettings.iconSizeRange, format: .points
            )
            ValueSlider(
                "dock.maxLength", value: binding(bar.id, \.maxLength), in: DockBarSettings.maxLengthRange,
                format: .percent
            )
            Toggle(isOn: binding(bar.id, \.autoFit)) {
                Text("dock.autoFit", bundle: .docky)
            }
        } header: {
            Text("dock.section.size", bundle: .docky)
        } footer: {
            Footnote(settings.isSlim ? "dock.cardSize.hint" : "dock.maxLength.hint")
        }
    }

    // MARK: - Apps

    private func appsSection(_ bar: DockBar) -> some View {
        Section {
            Picker(selection: binding(bar.id, \.runningApps)) {
                ForEach(RunningAppsDisplay.allCases, id: \.self) { display in
                    title(for: display).tag(display)
                }
            } label: {
                Text("apps.running", bundle: .docky)
            }

            if !bar.settings.isSlim {
                Toggle(isOn: binding(bar.id, \.showLabels)) {
                    Text("apps.showLabels", bundle: .docky)
                }
            }

            LabeledContent {
                Button {
                    AppActions.chooseApps(for: model, bar: bar.id)
                } label: {
                    Text("menu.addApp", bundle: .docky)
                }
            } label: {
                Text("apps.add", bundle: .docky)
                Text("apps.add.hint", bundle: .docky)
            }
        } header: {
            Text("dock.section.apps", bundle: .docky)
        }
    }

    // MARK: - Leisten

    @ViewBuilder private func barsSection(_ bars: [DockBar], selected: DockBar.ID) -> some View {
        let state = model.dockTabState
        Section {
            ForEach(Array(bars.enumerated()), id: \.element.id) { index, bar in
                HStack {
                    Button {
                        state.selected = bar.id
                    } label: {
                        Image(systemName: bar.id == selected ? "largecircle.fill.circle" : "circle")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: BarName.string(bar, index: index)))
                    TextField(text: Binding(
                        get: { model.document.bar(id: bar.id)?.name ?? "" },
                        set: { name in model.document.updateBar(id: bar.id) { $0.name = name } }
                    ), prompt: Text("bar.defaultName \(index + 1)", bundle: .docky)) {
                        Text("bars.name", bundle: .docky)
                    }
                    .labelsHidden()
                    Toggle(isOn: binding(bar.id, \.enabled)) {
                        Text("menu.dockEnabled", bundle: .docky)
                    }
                    .labelsHidden()
                    Button {
                        let name = String(
                            localized: "bar.copyName \(BarName.string(bar, index: index))", bundle: .docky
                        )
                        if let id = model.document.duplicateBar(bar.id, name: name) { state.selected = id }
                    } label: {
                        Image(systemName: "plus.square.on.square")
                    }
                    .help(Text("bars.duplicate", bundle: .docky))
                    Button(role: .destructive) {
                        state.pendingDelete = bar.id
                    } label: {
                        Image(systemName: "trash")
                    }
                    .help(Text("bars.delete", bundle: .docky))
                    .disabled(bars.count <= 1)
                }
            }
            Button {
                let id = model.document.addBar(after: selected)
                state.selected = id
            } label: {
                Label {
                    Text("bars.add", bundle: .docky)
                } icon: {
                    Image(systemName: "plus")
                }
            }
            if let layout = model.barLayout, !layout.screens.isEmpty {
                BarOverviewView(layout: layout, selected: selected) { state.selected = $0 }
            }
        } header: {
            Text("bars.section", bundle: .docky)
        } footer: {
            Footnote("bars.section.hint")
        }
        .confirmationDialog(
            deleteTitle(bars),
            isPresented: Binding(
                get: { state.pendingDelete != nil },
                set: { if !$0 { state.pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(role: .destructive) {
                if let id = state.pendingDelete, model.document.removeBar(id) {
                    if state.selected == id { state.selected = nil }
                }
                state.pendingDelete = nil
            } label: {
                Text("bars.delete", bundle: .docky)
            }
            Button(role: .cancel) {
                state.pendingDelete = nil
            } label: {
                Text("bars.delete.cancel", bundle: .docky)
            }
        }
    }

    private func deleteTitle(_ bars: [DockBar]) -> Text {
        guard let id = model.dockTabState.pendingDelete, let index = bars.firstIndex(where: { $0.id == id })
        else { return Text(verbatim: "") }
        return Text("bars.delete.confirm \(BarName.string(bars[index], index: index))", bundle: .docky)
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
            RowHint("dock.screen.missing.hint")
        }
        if chosen != nil {
            Picker(selection: binding(bar.id, \.missingScreen)) {
                Text("dock.missingScreen.fallback", bundle: .docky).tag(MissingScreenPolicy.fallback)
                Text("dock.missingScreen.hide", bundle: .docky).tag(MissingScreenPolicy.hide)
            } label: {
                Text("dock.missingScreen", bundle: .docky)
            }
            if bar.settings.missingScreen == .hide, model.document.settings.appleDock == .suppressed {
                RowHint("dock.missingScreen.keepOne")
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

    /// Beim Einschalten fragt macOS nach der Bedienungshilfen-Berechtigung.
    private func reservesSpaceBinding(_ bar: DockBar.ID) -> Binding<Bool> {
        let value = binding(bar, \.reservesSpace)
        return Binding(
            get: { value.wrappedValue },
            set: { isOn in
                if isOn, !SpaceReserver.isTrusted { SpaceReserver.requestAccess() }
                value.wrappedValue = isOn
            }
        )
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
    /// bleibt beim Moduswechsel erhalten. Am Apple-Dock gibt dieses die Seite vor.
    @ViewBuilder private func positionPicker(_ id: DockBar.ID, settings: DockBarSettings) -> some View {
        if settings.mode == .appleDock {
            RowHint("dock.mode.appleDock.hint")
            if model.document.settings.appleDock == .suppressed {
                WarningRow("dock.mode.appleDock.suppressed")
            }
        } else {
            edgePicker(id, settings: settings)
        }
    }

    @ViewBuilder private func edgePicker(_ id: DockBar.ID, settings: DockBarSettings) -> some View {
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
            RowHint("dock.position.hint")
        } else if settings.position == .top, settings.mode == .edge {
            RowHint("dock.position.top.hint")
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

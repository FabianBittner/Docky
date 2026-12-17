import AppKit
import DockyCore
import SwiftUI
import UniformTypeIdentifiers

/// Stil und Einstellungen eines Widgets im Dock.
struct WidgetEditorView: View {
    let model: AppModel
    let search: PlaceSearch
    let read: () -> DockWidget?
    let write: (DockWidget) -> Void

    init(model: AppModel, search: PlaceSearch, read: @escaping () -> DockWidget?, write: @escaping (DockWidget) -> Void) {
        self.model = model
        self.search = search
        self.read = read
        self.write = write
    }

    /// Bearbeitet ein Widget in einer Leiste.
    init(model: AppModel, bar: DockBar.ID, itemID: DockItem.ID, search: PlaceSearch) {
        self.init(model: model, search: search, read: {
            guard case let .widget(widget) = model.document.item(itemID, in: bar)?.kind
            else { return nil }
            return widget
        }, write: { new in
            model.document.updateItem(itemID, in: bar) { $0.kind = .widget(new) }
        })
    }

    var body: some View {
        Group {
            if let widget = current {
                Form {
                    Section {
                        WidgetView(
                            widget: widget, size: 72, context: nil, files: model.gifs,
                            previewDesign: model.document.settings.widgetDesign
                        )
                            .frame(maxWidth: .infinity)
                    }
                    switch widget {
                    case let .clock(options):
                        ClockEditor(options: binding(options) { .clock($0) })
                    case let .weather(options):
                        WeatherEditor(
                            options: binding(options) { .weather($0) },
                            service: model.widgets.weather,
                            search: search
                        )
                    case let .system(options):
                        SystemEditor(options: binding(options) { .system($0) })
                    case let .music(options):
                        MusicEditor(options: binding(options) { .music($0) })
                    case let .calendar(options):
                        CalendarEditor(options: binding(options) { .calendar($0) }, service: model.widgets.calendar)
                    case let .pomodoro(options):
                        PomodoroEditor(options: binding(options) { .pomodoro($0) }, model: model)
                    case let .gif(options):
                        GIFEditor(options: binding(options) { .gif($0) }, model: model, search: model.gifSearch)
                    case .wallpaper:
                        WallpaperEditor(model: model)
                    case let .toolbar(options):
                        ToolBarEditor(options: binding(options) { .toolbar($0) })
                    case let .dispatch(options):
                        DispatchEditor(
                            options: binding(options) { .dispatch($0) }, model: model,
                            picker: model.dispatchRepoPicker
                        )
                    case let .transit(options):
                        TransitEditor(
                            options: binding(options) { .transit($0) },
                            service: model.widgets.transit,
                            search: model.stopSearch
                        )
                    case let .dayCount(options):
                        DayCountEditor(options: binding(options) { .dayCount($0) })
                    case let .note(options):
                        NoteEditor(
                            options: binding(options) { .note($0) }, design: model.document.settings.widgetDesign
                        )
                    case let .sky(options):
                        SkyEditor(
                            options: binding(options) { .sky($0) }, service: model.widgets.weather, search: search
                        )
                    case let .shortcut(options):
                        ShortcutEditor(
                            options: binding(options) { .shortcut($0) }, service: model.widgets.shortcuts,
                            design: model.document.settings.widgetDesign
                        )
                    case let .battery(options):
                        BatteryEditor(options: binding(options) { .battery($0) }, model: model)
                    case let .ticker(options):
                        TickerEditor(
                            options: binding(options) { .ticker($0) }, model: model, state: model.tickerEditor
                        )
                    }
                }
                .formStyle(.grouped)
            } else {
                Text("widget.removed", bundle: .docky)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 420, height: 440)
    }

    private var current: DockWidget? { read() }

    private func binding<Options: Sendable>(
        _ options: Options, wrap: @escaping (Options) -> DockWidget
    ) -> Binding<Options> {
        // Frisch lesen: Sonst überschriebe die zweite Änderung aus derselben Aktion die erste, und
        // eine nach einer Wartezeit alles, was inzwischen eingestellt wurde.
        Binding(get: { read()?.options(as: Options.self) ?? options }, set: { write(wrap($0)) })
    }
}

private struct ClockEditor: View {
    let options: Binding<ClockOptions>

    var body: some View {
        Picker(selection: options.style) {
            ForEach(ClockStyle.allCases, id: \.self) { style in
                Text(verbatim: WidgetTemplate.title(style)).tag(style)
            }
        } label: {
            Text("widget.style", bundle: .docky)
        }
        Picker(selection: options.uses24Hour) {
            Text("clock.hours.system", bundle: .docky).tag(Bool?.none)
            Text("clock.hours.24", bundle: .docky).tag(Bool?.some(true))
            Text("clock.hours.12", bundle: .docky).tag(Bool?.some(false))
        } label: {
            Text("clock.hours", bundle: .docky)
        }
        Toggle(isOn: options.showsDate) {
            Text("clock.showDate", bundle: .docky)
        }
        .disabled(!options.wrappedValue.style.supportsDate)
        Picker(selection: options.timeZone) {
            Text("clock.timeZone.system", bundle: .docky).tag(String?.none)
            ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { identifier in
                Text(verbatim: identifier.replacingOccurrences(of: "_", with: " "))
                    .tag(String?.some(identifier))
            }
        } label: {
            Text("clock.timeZone", bundle: .docky)
        }
    }
}

private struct SystemEditor: View {
    let options: Binding<SystemOptions>

    var body: some View {
        Picker(selection: options.metric) {
            ForEach(SystemMetric.allCases, id: \.self) { metric in
                Text(verbatim: SystemWidgetView.title(metric)).tag(metric)
            }
        } label: {
            Text("system.metric", bundle: .docky)
        }
        Picker(selection: options.style) {
            ForEach(SystemStyle.allCases, id: \.self) { style in
                Text(verbatim: WidgetTemplate.title(style)).tag(style)
            }
        } label: {
            Text("widget.style", bundle: .docky)
        }
        if options.wrappedValue.metric == .temperature {
            Text("system.thermal.hint", bundle: .docky).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct MusicEditor: View {
    let options: Binding<MusicOptions>

    var body: some View {
        Picker(selection: options.style) {
            ForEach(MusicStyle.allCases, id: \.self) { style in
                Text(verbatim: WidgetTemplate.title(style)).tag(style)
            }
        } label: {
            Text("widget.style", bundle: .docky)
        }
        Text("music.editor.hint", bundle: .docky).font(.caption).foregroundStyle(.secondary)
    }
}

private struct CalendarEditor: View {
    let options: Binding<CalendarOptions>
    let service: CalendarService

    var body: some View {
        Picker(selection: options.style) {
            ForEach(CalendarStyle.allCases, id: \.self) { style in
                Text(verbatim: WidgetTemplate.title(style)).tag(style)
            }
        } label: {
            Text("widget.style", bundle: .docky)
        }
        if options.wrappedValue.style == .dots {
            Picker(selection: options.dots) {
                Text("calendar.dots.month", bundle: .docky).tag(DotsRange.month)
                Text("calendar.dots.year", bundle: .docky).tag(DotsRange.year)
            } label: {
                Text("calendar.dots", bundle: .docky)
            }
        }
        if options.wrappedValue.style.needsEvents {
            Section {
                if service.access == .granted {
                    ForEach(service.calendars) { calendar in
                        Toggle(isOn: shown(calendar.id)) {
                            Label {
                                Text(verbatim: calendar.title)
                                Text(verbatim: calendar.account)
                            } icon: {
                                Circle().fill(Color(calendar.color)).frame(width: 10, height: 10)
                            }
                        }
                    }
                } else {
                    Text("calendar.permission", bundle: .docky).foregroundStyle(.secondary)
                    Button { service.requestAccess() } label: {
                        Text(service.access == .denied ? "calendar.openSettings" : "calendar.grant", bundle: .docky)
                    }
                }
            } header: {
                Text("calendar.calendars", bundle: .docky)
            }
            .onAppear { service.refresh(force: true) }
        }
    }

    private func shown(_ id: String) -> Binding<Bool> {
        Binding(
            get: { !options.wrappedValue.hiddenCalendars.contains(id) },
            set: { visible in
                if visible {
                    options.wrappedValue.hiddenCalendars.remove(id)
                } else {
                    options.wrappedValue.hiddenCalendars.insert(id)
                }
            }
        )
    }
}

private struct PomodoroEditor: View {
    let options: Binding<PomodoroOptions>
    @Bindable var model: AppModel

    var body: some View {
        Picker(selection: options.style) {
            ForEach(PomodoroStyle.allCases, id: \.self) { style in
                Text(verbatim: WidgetTemplate.title(style)).tag(style)
            }
        } label: {
            Text("widget.style", bundle: .docky)
        }
        Section {
            minutes("pomodoro.focus", $model.document.settings.pomodoro.focusMinutes)
            minutes("pomodoro.shortBreak", $model.document.settings.pomodoro.shortBreakMinutes)
            minutes("pomodoro.longBreak", $model.document.settings.pomodoro.longBreakMinutes)
            Stepper(value: $model.document.settings.pomodoro.rounds, in: PomodoroSettings.roundsRange) {
                Text("pomodoro.rounds \(model.document.settings.pomodoro.rounds)", bundle: .docky)
            }
            Toggle(isOn: $model.document.settings.pomodoro.autoStart) {
                Text("pomodoro.autoStart", bundle: .docky)
            }
            Toggle(isOn: $model.document.settings.pomodoro.playsSound) {
                Text("pomodoro.sound", bundle: .docky)
            }
            if model.document.settings.pomodoro.playsSound {
                HStack {
                    Slider(value: $model.document.settings.pomodoro.volume, in: 0...1) {
                        Text("pomodoro.volume", bundle: .docky)
                    }
                    Button { model.widgets.pomodoro.playSound() } label: { Image(systemName: "speaker.wave.2") }
                }
            }
        } header: {
            Text("pomodoro.shared", bundle: .docky)
        } footer: {
            let minutes = Int(model.widgets.pomodoro.session.todayTotal(now: Date()) / 60)
            Text("pomodoro.today \(minutes)", bundle: .docky)
        }
    }

    private func minutes(_ key: String.LocalizationValue, _ value: Binding<Int>) -> some View {
        Stepper(value: value, in: PomodoroSettings.minutesRange) {
            LabeledContent {
                Text("pomodoro.minutes \(value.wrappedValue)", bundle: .docky)
            } label: {
                Text(String(localized: key, bundle: .docky))
            }
        }
    }
}

private struct GIFEditor: View {
    let options: Binding<GIFOptions>
    let model: AppModel
    @Bindable var search: GifSearch

    var body: some View {
        Picker(selection: options.format) {
            ForEach(GIFFormat.allCases, id: \.self) { format in
                Text(verbatim: WidgetTemplate.title(format)).tag(format)
            }
        } label: {
            Text("gif.format", bundle: .docky)
        }
        LabeledContent {
            Button { choose() } label: { Text("gif.choose", bundle: .docky) }
        } label: {
            Text(verbatim: "GIF")
            if let problem = model.gifProblem {
                Text(verbatim: problem).foregroundStyle(.red)
            }
        }
        if options.wrappedValue.file != nil {
            Slider(value: options.focusX, in: 0...1) { Text("gif.focusX", bundle: .docky) }
            Slider(value: options.focusY, in: 0...1) { Text("gif.focusY", bundle: .docky) }
        }
        Text("gif.limits", bundle: .docky).font(.caption).foregroundStyle(.secondary)
        webSearch
    }

    @ViewBuilder private var webSearch: some View {
        Section {
            HStack {
                TextField(String(localized: "gifsearch.query", bundle: .docky), text: $search.query)
                    .onSubmit { search.search() }
                    .labelsHidden()
                Button { search.search() } label: { Text("gifsearch.button", bundle: .docky) }
                    .disabled(search.isBusy)
            }
            if let message = search.message {
                Text(verbatim: search.text(message)).foregroundStyle(.secondary)
            }
            if search.hasKey != true {
                SecureField(String(localized: "gifsearch.key", bundle: .docky), text: $search.keyInput)
                    .onSubmit { search.saveKey() }
                Button { search.saveKey() } label: { Text("gifsearch.saveKey", bundle: .docky) }
                Text("gifsearch.keyHint", bundle: .docky).font(.caption).foregroundStyle(.secondary)
            } else if search.hasKey == true {
                Button { search.deleteKey() } label: { Text("gifsearch.deleteKey", bundle: .docky) }
            }
            if !search.results.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                    ForEach(search.results) { result in
                        Button { pick(result) } label: {
                            AsyncImage(url: GiphyAPI.isAllowed(result.preview) ? result.preview : nil) { image in
                                image.resizable().scaledToFill()
                            } placeholder: {
                                Color.secondary.opacity(0.15)
                            }
                            .frame(width: 84, height: 84)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay {
                                if search.downloading == result.id { ProgressView() }
                            }
                        }
                        .buttonStyle(.plain)
                        .help(result.title)
                    }
                }
                Text("gifsearch.attribution", bundle: .docky).font(.caption).foregroundStyle(.secondary)
            }
        } header: {
            Text("gifsearch.title", bundle: .docky)
        } footer: {
            Text("gifsearch.privacy", bundle: .docky)
        }
    }

    private func pick(_ result: GiphyResult) {
        Task {
            if let name = await search.choose(result, into: model.gifs) {
                options.wrappedValue.file = name
                model.gifProblem = nil
            }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.gif]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let violation = GIFLibrary.check(url) {
            model.gifProblem = Bundle.docky.localizedString(forKey: "gif.problem.\(violation)", value: nil, table: nil)
            return
        }
        do {
            options.wrappedValue.file = try model.gifs.add(copyOf: url)
            model.gifProblem = nil
        } catch {
            model.gifProblem = error.localizedDescription
        }
    }
}

private struct BatteryEditor: View {
    let options: Binding<BatteryOptions>
    @Bindable var model: AppModel

    var body: some View {
        let service = model.widgets.battery
        let notices = $model.document.settings.notch.notices
        Picker(selection: options.style) {
            ForEach(BatteryStyle.allCases, id: \.self) { style in
                Text(verbatim: WidgetTemplate.title(style)).tag(style)
            }
        } label: {
            Text("widget.style", bundle: .docky)
        }
        devices(service)
        Section {
            if options.wrappedValue.showsBluetooth {
                switch service.access {
                case .granted:
                    EmptyView()
                case .undetermined:
                    Button { service.requestBluetooth() } label: {
                        Text("battery.bluetooth.allow", bundle: .docky)
                    }
                case .denied:
                    Label {
                        Text("battery.bluetooth.denied", bundle: .docky)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle")
                    }
                case .unavailable:
                    Label {
                        Text("battery.bluetooth.unavailable", bundle: .docky)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle")
                    }
                }
                Button { options.wrappedValue.showsBluetooth = false } label: {
                    Text("battery.bluetooth.hide", bundle: .docky)
                }
            } else {
                Button {
                    options.wrappedValue.showsBluetooth = true
                    service.requestBluetooth()
                } label: {
                    Text("battery.bluetooth.show", bundle: .docky)
                }
            }
        } header: {
            Text(verbatim: "Bluetooth")
        } footer: {
            Text("battery.bluetooth.hint", bundle: .docky)
        }
        .onAppear { service.refreshAccess() }
        // Nach einem Wechsel in die Systemeinstellungen kann sich die Freigabe geändert haben.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            service.refreshAccess()
        }
        Section {
            threshold(notices.lowBattery) { Text("notice.low \($0)", bundle: .docky) }
            threshold(notices.criticalBattery) { Text("notice.critical \($0)", bundle: .docky) }
            threshold(notices.accessoryBattery) { Text("notice.accessory \($0)", bundle: .docky) }
        } header: {
            Text("battery.thresholds", bundle: .docky)
        } footer: {
            Text("battery.thresholds.hint", bundle: .docky)
        }
    }

    /// Welche Geräte das Widget zeigt.
    private func devices(_ service: BatteryService) -> some View {
        let selection = options.wrappedValue.selection
        let found = service.devices ?? []
        let connected = found.map(BatteryChoice.init)
        let keys = Set(connected.map(\.key))
        let missing = (selection ?? []).filter { !keys.contains($0.key) }
        let all = Binding(get: { selection == nil }, set: { showsAll in
            let shown = options.wrappedValue.visible(found).map(BatteryChoice.init)
            // Ohne bekanntes Gerät gibt es nichts auszuwählen.
            options.wrappedValue.selection = showsAll || shown.isEmpty ? nil : shown
        })
        return Section {
            Toggle(isOn: all) { Text("battery.devices.all", bundle: .docky) }
            if let selection {
                ForEach(connected + missing, id: \.key) { choice in
                    let isOn = selection.contains { $0.key == choice.key }
                    Toggle(isOn: Binding(get: { isOn }, set: { include in
                        var next = selection.filter { $0.key != choice.key }
                        if include { next.append(choice) }
                        options.wrappedValue.selection = next
                    })) {
                        Label {
                            Text(verbatim: choice.name)
                            if !keys.contains(choice.key) {
                                Text("battery.notConnected", bundle: .docky)
                            }
                        } icon: {
                            Image(systemName: BatteryText.symbol(choice.kind))
                        }
                    }
                    // Mindestens ein Gerät bleibt gewählt.
                    .disabled(isOn && selection.count == 1)
                }
            }
        } header: {
            Text("battery.devices", bundle: .docky)
        } footer: {
            Text("battery.devices.hint", bundle: .docky)
        }
        // Solange der Editor offen ist, aktuell bleiben, auch bei ausgeblendetem Widget.
        .task(id: options.wrappedValue) {
            while !Task.isCancelled {
                service.tick([.battery(options.wrappedValue)])
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private func threshold(_ value: Binding<Int>, label: (Int) -> Text) -> some View {
        Stepper(value: value, in: NoticeSettings.thresholdRange, step: 5) {
            label(value.wrappedValue)
        }
    }
}

/// Auch unter Einstellungen → Aussehen, damit man ohne das Widget herankommt.
struct WallpaperEditor: View {
    @Bindable var model: AppModel

    var body: some View {
        let settings = $model.document.settings.wallpaper
        let current = settings.wrappedValue
        let service = model.widgets.wallpaper
        Section {
            Toggle(isOn: settings.isActive) { Text("wallpaper.active", bundle: .docky) }
            Picker(selection: settings.kind) {
                Text("wallpaper.glow", bundle: .docky).tag(WallpaperKind.glow)
                Text("wallpaper.ring", bundle: .docky).tag(WallpaperKind.ring)
            } label: {
                Text("widget.style", bundle: .docky)
            }
            Picker(selection: settings.set) {
                Text("wallpaper.bright", bundle: .docky).tag(GlowSet.bright)
                Text("wallpaper.abstract", bundle: .docky).tag(GlowSet.abstract)
            } label: {
                Text("wallpaper.set", bundle: .docky)
            }
            Picker(selection: settings.design) {
                ForEach(GlowDesign.designs(current.set).indices, id: \.self) { index in
                    Text(verbatim: "\(index + 1)").tag(index)
                }
            } label: {
                Text("wallpaper.design", bundle: .docky)
            }
            .pickerStyle(.segmented)
            if current.kind == .ring {
                LabeledContent {
                    Button { chooseRing() } label: { Text("appearance.chooseImage", bundle: .docky) }
                } label: {
                    Text("appearance.image", bundle: .docky)
                    if current.ringImage == nil { Text("appearance.noImage", bundle: .docky) }
                }
                Slider(value: settings.ringSize, in: WallpaperSettings.ringRange) {
                    Text("wallpaper.ringSize", bundle: .docky)
                }
            }
            Slider(value: settings.brightness, in: WallpaperSettings.brightnessRange) {
                Text("wallpaper.brightness", bundle: .docky)
            }
            Toggle(isOn: settings.autoBrightness) { Text("wallpaper.autoBrightness", bundle: .docky) }
            Slider(value: settings.grain, in: 0...1) { Text("wallpaper.grain", bundle: .docky) }
        } header: {
            Text("widget.wallpaper", bundle: .docky)
        }
        Section {
            if service.failed {
                Text("wallpaper.failed", bundle: .docky).foregroundStyle(.red)
            }
            Button { model.document.settings.wallpaper.isActive = false } label: {
                Text("wallpaper.restore", bundle: .docky)
            }
            .disabled(!current.isActive && !service.canRestore)
        } footer: {
            Text("wallpaper.hint", bundle: .docky)
        }
    }

    private func chooseRing() {
        guard let url = ImageChooser.choose(),
              let name = try? model.widgets.wallpaper.ringImages.add(copyOf: url)
        else { return }
        model.document.settings.wallpaper.ringImage = name
    }
}

private struct ToolBarEditor: View {
    let options: Binding<ToolBarOptions>

    var body: some View {
        let current = options.wrappedValue
        // Gewählte in ihrer Reihenfolge, darunter der Rest.
        let all = current.actions + ToolAction.allCases.filter { !current.actions.contains($0) }
        Section {
            ForEach(all, id: \.self) { action in
                HStack {
                    Toggle(isOn: Binding(
                        get: { current.actions.contains(action) },
                        set: { options.wrappedValue.set(action, enabled: $0) }
                    )) {
                        Text(verbatim: ToolBarWidgetView.title(action))
                    }
                    Spacer()
                    Button { options.wrappedValue.move(action, by: -1) } label: { Image(systemName: "chevron.up") }
                        .disabled(current.actions.firstIndex(of: action).map { $0 == 0 } ?? true)
                    Button { options.wrappedValue.move(action, by: 1) } label: { Image(systemName: "chevron.down") }
                        .disabled(current.actions.firstIndex(of: action).map { $0 == current.actions.count - 1 } ?? true)
                }
                .buttonStyle(.borderless)
            }
        } footer: {
            Text("tool.hint", bundle: .docky)
        }
    }
}

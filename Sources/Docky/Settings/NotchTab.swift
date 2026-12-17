import AppKit
import DockyCore
import SwiftUI

struct NotchSettingsTab: View {
    @Bindable var model: AppModel

    var body: some View {
        let settings = $model.document.settings.notch
        let current = settings.wrappedValue
        SettingsPage(tab: .notch) {
            Section {
                Toggle(isOn: settings.isEnabled) { Text("notch.enabled", bundle: .docky) }
                Picker(selection: settings.opensOnHover) {
                    Text("notch.open.hover", bundle: .docky).tag(true)
                    Text("notch.open.click", bundle: .docky).tag(false)
                } label: {
                    Text("notch.open", bundle: .docky)
                }
                .pickerStyle(.segmented)
                Toggle(isOn: settings.hidesInFullScreen) { Text("notch.hideFullScreen", bundle: .docky) }
                Toggle(isOn: settings.hidesFromCapture) {
                    Text("notch.hideCapture", bundle: .docky)
                    Text("notch.hideCapture.hint", bundle: .docky)
                }
            } header: {
                Text("notch.section.behavior", bundle: .docky)
            }
            Section {
                ForEach(NSScreen.screens, id: \.identifier) { screen in
                    Toggle(isOn: Binding(
                        get: { !current.disabledScreens.contains(screen.identifier) },
                        set: { on in
                            if on {
                                settings.wrappedValue.disabledScreens.remove(screen.identifier)
                            } else {
                                settings.wrappedValue.disabledScreens.insert(screen.identifier)
                            }
                        }
                    )) {
                        Text(verbatim: screen.localizedName)
                    }
                }
                Toggle(isOn: settings.showsIsland) {
                    Text("notch.island", bundle: .docky)
                    Text("notch.island.hint", bundle: .docky)
                }
            } header: {
                Text("notch.screens", bundle: .docky)
            }
            Section {
                Picker(selection: settings.idle) {
                    ForEach(NotchIdle.allCases, id: \.self) {
                        Text(verbatim: AppearanceTab.name("notch.idle.\($0.rawValue)")).tag($0)
                    }
                } label: {
                    Text("notch.idle", bundle: .docky)
                }
                if current.idle == .weather {
                    WeatherPlacePicker(
                        place: settings.weatherPlace, service: model.widgets.weather, search: model.notchPlaceSearch
                    )
                }
            } header: {
                Text("notch.section.idle", bundle: .docky)
            }
            Section {
                Picker(selection: settings.background) {
                    ForEach(NotchBackground.allCases, id: \.self) {
                        Text(verbatim: AppearanceTab.name("notch.background.\($0.rawValue)")).tag($0)
                    }
                } label: {
                    Text("launcher.background", bundle: .docky)
                }
                if current.background == .image {
                    LabeledContent {
                        Button {
                            if let url = ImageChooser.choose(), let name = try? model.backgrounds.add(copyOf: url) {
                                settings.wrappedValue.image = name
                            }
                        } label: {
                            Text("appearance.chooseImage", bundle: .docky)
                        }
                    } label: {
                        Text("appearance.image", bundle: .docky)
                    }
                }
                ValueSlider("notch.width", value: settings.width, in: NotchSettings.widthRange, format: .points)
                ValueSlider("notch.height", value: settings.height, in: NotchSettings.heightRange, format: .points)
            } header: {
                Text("notch.section.look", bundle: .docky)
            }
            Section {
                ForEach(current.items) { item in
                    LabeledContent {
                        HStack {
                            Button { move(item.id, by: -1) } label: { Image(systemName: "chevron.up") }
                                .disabled(current.items.first?.id == item.id)
                            Button { move(item.id, by: 1) } label: { Image(systemName: "chevron.down") }
                                .disabled(current.items.last?.id == item.id)
                            Button {
                                model.document.settings.notch.items.removeAll { $0.id == item.id }
                            } label: { Image(systemName: "minus.circle") }
                        }
                        .buttonStyle(.borderless)
                    } label: {
                        Text(verbatim: name(item))
                    }
                }
                if current.items.isEmpty { RowHint("notch.home.empty") }
                HStack {
                    Menu {
                        ForEach(Self.kinds, id: \.self) { kind in
                            Menu {
                                ForEach(WidgetTemplate.templates(kind)) { template in
                                    Button {
                                        model.document.settings.notch.items.append(DockItem(kind: .widget(template.widget)))
                                    } label: { Text(verbatim: template.title) }
                                }
                            } label: { Text(verbatim: WidgetView.name(kind)) }
                        }
                    } label: {
                        Label { Text("launcherWidget.add", bundle: .docky) } icon: { Image(systemName: "plus") }
                    }
                    .fixedSize()
                    Button { addShortcuts() } label: {
                        Label { Text("notch.addShortcut", bundle: .docky) } icon: { Image(systemName: "folder.badge.plus") }
                    }
                    Spacer()
                }
            } header: {
                Text("notch.home", bundle: .docky)
            } footer: {
                Footnote("notch.home.hint")
            }
        }
    }

    /// Ohne Arten, die erst eingerichtet werden müssen: Hier gibt es kein Bearbeiten-Fenster.
    private static let kinds = WidgetKind.allCases.filter {
        ![.toolbar, .wallpaper, .transit, .dispatch, .ticker, .dayCount, .note, .sky, .shortcut].contains($0)
    }

    private func name(_ item: DockItem) -> String {
        switch item.kind {
        case let .widget(widget): WidgetView.name(widget.kind)
        case let .app(_, path): AppActions.name(path: path)
        case let .folder(path), let .file(path): FileManager.default.displayName(atPath: path)
        case .appFolder, .separator, .system: ""
        }
    }

    private func move(_ id: DockItem.ID, by offset: Int) {
        var items = model.document.settings.notch.items
        guard let index = items.firstIndex(where: { $0.id == id }), items.indices.contains(index + offset) else { return }
        items.swapAt(index, index + offset)
        model.document.settings.notch.items = items
    }

    private func addShortcuts() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(filePath: "/Applications")
        guard panel.runModal() == .OK else { return }
        NotchState(model: model).pin(panel.urls)
    }
}

/// Kurze Hinweise, die in der Notch erscheinen.
struct NoticesTab: View {
    @Bindable var model: AppModel

    var body: some View {
        let notices = $model.document.settings.notch.notices
        let current = notices.wrappedValue
        SettingsPage(tab: .notices) {
            Section {
                ForEach(NoticeKind.allCases, id: \.self) { kind in
                    Toggle(isOn: Binding(
                        get: { current.enabled.contains(kind) },
                        set: { on in
                            if on { notices.wrappedValue.enabled.insert(kind) } else { notices.wrappedValue.enabled.remove(kind) }
                            if on, kind == .events { model.widgets.calendar.requestAccess() }
                        }
                    )) {
                        Text(verbatim: AppearanceTab.name("notice.kind.\(kind.rawValue)"))
                        if kind == .bluetooth { Text("notice.kind.bluetooth.hint", bundle: .docky) }
                        if kind == .events, model.widgets.calendar.access != .granted {
                            Text("calendar.permission", bundle: .docky)
                        }
                    }
                }
            } header: {
                Text("notice.title", bundle: .docky)
            } footer: {
                if !model.document.settings.notch.isEnabled { Footnote("notice.needsNotch") }
            }
            Section {
                stepper(notices.duration, in: NoticeSettings.durationRange, label: "notice.duration.title") {
                    Text("notice.seconds \(Int(current.duration))", bundle: .docky)
                }
                if current.enabled.contains(.events) {
                    stepper(notices.eventLeadMinutes, in: NoticeSettings.leadRange, label: "notice.lead.title") {
                        Text("notice.minutes \(current.eventLeadMinutes)", bundle: .docky)
                    }
                }
            } header: {
                Text("notice.section.timing", bundle: .docky)
            }
            // Immer sichtbar: Das Akku-Widget nutzt die Schwellen auch ohne diese Hinweise.
            Section {
                stepper(notices.lowBattery, in: NoticeSettings.thresholdRange, step: 5, label: "notice.low.title") {
                    Text(verbatim: "\(current.lowBattery) %")
                }
                stepper(notices.criticalBattery, in: NoticeSettings.thresholdRange, step: 5, label: "notice.critical.title") {
                    Text(verbatim: "\(current.criticalBattery) %")
                }
                stepper(notices.accessoryBattery, in: NoticeSettings.thresholdRange, step: 5, label: "notice.accessory.title") {
                    Text(verbatim: "\(current.accessoryBattery) %")
                }
            } header: {
                Text("notice.section.battery", bundle: .docky)
            } footer: {
                Footnote("notice.battery.hint")
            }
        }
    }

    private func stepper<Value: Strideable>(
        _ value: Binding<Value>, in range: ClosedRange<Value>, step: Value.Stride = 1,
        label: LocalizedStringKey, text: () -> Text
    ) -> some View {
        LabeledContent {
            HStack(spacing: 8) {
                text().monospacedDigit().foregroundStyle(.secondary)
                Stepper(value: value, in: range, step: step) { Text(label, bundle: .docky) }
                    .labelsHidden()
            }
        } label: {
            Text(label, bundle: .docky)
        }
    }
}

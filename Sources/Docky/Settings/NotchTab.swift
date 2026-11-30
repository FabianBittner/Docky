import AppKit
import DockyCore
import SwiftUI

struct NotchSettingsTab: View {
    @Bindable var model: AppModel

    var body: some View {
        let settings = $model.document.settings.notch
        let current = settings.wrappedValue
        Form {
            Section {
                Toggle(isOn: settings.isEnabled) { Text("notch.enabled", bundle: .docky) }
                Picker(selection: settings.opensOnHover) {
                    Text("notch.open.hover", bundle: .docky).tag(true)
                    Text("notch.open.click", bundle: .docky).tag(false)
                } label: {
                    Text("notch.open", bundle: .docky)
                }
                Toggle(isOn: settings.showsIsland) {
                    Text("notch.island", bundle: .docky)
                    Text("notch.island.hint", bundle: .docky)
                }
                Toggle(isOn: settings.hidesInFullScreen) { Text("notch.hideFullScreen", bundle: .docky) }
                Toggle(isOn: settings.hidesFromCapture) {
                    Text("notch.hideCapture", bundle: .docky)
                    Text("notch.hideCapture.hint", bundle: .docky)
                }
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
            }
            if current.idle == .weather {
                WeatherPlacePicker(
                    place: settings.weatherPlace, service: model.widgets.weather, search: model.notchPlaceSearch
                )
            }
            NoticeSection(model: model)
            Section {
                Picker(selection: settings.background) {
                    ForEach(NotchBackground.allCases, id: \.self) {
                        Text(verbatim: AppearanceTab.name("notch.background.\($0.rawValue)")).tag($0)
                    }
                } label: {
                    Text("launcher.background", bundle: .docky)
                }
                if current.background == .image {
                    Button {
                        if let url = ImageChooser.choose(), let name = try? model.backgrounds.add(copyOf: url) {
                            settings.wrappedValue.image = name
                        }
                    } label: {
                        Text("appearance.chooseImage", bundle: .docky)
                    }
                }
                Slider(value: settings.width, in: NotchSettings.widthRange) { Text("notch.width", bundle: .docky) }
                Slider(value: settings.height, in: NotchSettings.heightRange) { Text("notch.height", bundle: .docky) }
            }
            Section {
                ForEach(current.items) { item in
                    LabeledContent {
                        HStack {
                            Button { move(item.id, by: -1) } label: { Image(systemName: "chevron.up") }
                            Button { move(item.id, by: 1) } label: { Image(systemName: "chevron.down") }
                            Button {
                                model.document.settings.notch.items.removeAll { $0.id == item.id }
                            } label: { Image(systemName: "minus.circle") }
                        }
                        .buttonStyle(.borderless)
                    } label: {
                        Text(verbatim: name(item))
                    }
                }
                HStack {
                    Menu {
                        ForEach(WidgetKind.allCases.filter { $0 != .toolbar && $0 != .wallpaper && $0 != .transit && $0 != .dispatch }, id: \.self) { kind in
                            Menu {
                                ForEach(WidgetTemplate.templates(kind)) { template in
                                    Button {
                                        model.document.settings.notch.items.append(DockItem(kind: .widget(template.widget)))
                                    } label: { Text(verbatim: template.title) }
                                }
                            } label: { Text(verbatim: WidgetView.name(kind)) }
                        }
                    } label: {
                        Text("launcherWidget.add", bundle: .docky)
                    }
                    Button { addShortcuts() } label: { Text("notch.addShortcut", bundle: .docky) }
                }
            } header: {
                Text("notch.home", bundle: .docky)
            } footer: {
                Text("notch.home.hint", bundle: .docky)
            }
        }
        .formStyle(.grouped)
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

private struct NoticeSection: View {
    @Bindable var model: AppModel

    var body: some View {
        let notices = $model.document.settings.notch.notices
        let current = notices.wrappedValue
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
            // Nicht umsetzbar, aber sichtbar mit Begründung.
            LabeledContent {
                Text("notice.unavailable", bundle: .docky)
            } label: {
                Text("notice.kind.focus", bundle: .docky)
                Text("notice.kind.focus.hint", bundle: .docky)
            }
            LabeledContent {
                Text("notice.unavailable", bundle: .docky)
            } label: {
                Text("notice.kind.messages", bundle: .docky)
                Text("notice.kind.messages.hint", bundle: .docky)
            }
            Stepper(value: notices.duration, in: NoticeSettings.durationRange) {
                Text("notice.duration \(Int(current.duration))", bundle: .docky)
            }
            if current.enabled.contains(.battery) {
                Stepper(value: notices.lowBattery, in: NoticeSettings.thresholdRange, step: 5) {
                    Text("notice.low \(current.lowBattery)", bundle: .docky)
                }
                Stepper(value: notices.criticalBattery, in: NoticeSettings.thresholdRange, step: 5) {
                    Text("notice.critical \(current.criticalBattery)", bundle: .docky)
                }
            }
            if current.enabled.contains(.bluetooth) {
                Stepper(value: notices.accessoryBattery, in: NoticeSettings.thresholdRange, step: 5) {
                    Text("notice.accessory \(current.accessoryBattery)", bundle: .docky)
                }
            }
            if current.enabled.contains(.events) {
                Stepper(value: notices.eventLeadMinutes, in: NoticeSettings.leadRange) {
                    Text("notice.lead \(current.eventLeadMinutes)", bundle: .docky)
                }
            }
        } header: {
            Text("notice.title", bundle: .docky)
        }
    }
}

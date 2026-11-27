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
                Picker(selection: settings.screen) {
                    Text("notch.screen.automatic", bundle: .docky).tag(String?.none)
                    ForEach(NSScreen.screens, id: \.identifier) { screen in
                        Text(verbatim: screen.localizedName).tag(String?.some(screen.identifier))
                    }
                } label: {
                    Text("notch.screen", bundle: .docky)
                }
                Toggle(isOn: settings.hidesInFullScreen) { Text("notch.hideFullScreen", bundle: .docky) }
                Toggle(isOn: settings.hidesFromCapture) {
                    Text("notch.hideCapture", bundle: .docky)
                    Text("notch.hideCapture.hint", bundle: .docky)
                }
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
                        ForEach(WidgetKind.allCases.filter { $0 != .toolbar && $0 != .wallpaper }, id: \.self) { kind in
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

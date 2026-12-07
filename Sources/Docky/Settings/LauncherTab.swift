import AppKit
import DockyCore
import SwiftUI
import UniformTypeIdentifiers

struct LauncherTab: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            let settings = $model.document.settings.launcher
            Section {
                Toggle(isOn: settings.isEnabled) { Text("launcher.enabled", bundle: .docky) }
                Toggle(isOn: settings.hotKeyEnabled) { Text("launcher.hotKeyEnabled", bundle: .docky) }
                if settings.wrappedValue.hotKeyEnabled {
                    LabeledContent {
                        HotKeyRecorder(model: model, hotKey: \.settings.launcher.hotKey, standard: LauncherSettings.defaultHotKey)
                    } label: {
                        Text("general.hotKey", bundle: .docky)
                    }
                    if model.launcherHotKeyUnavailable {
                        Label { Text("general.hotKey.unavailable", bundle: .docky) } icon: {
                            Image(systemName: "exclamationmark.triangle")
                        }
                    }
                    HotKeyConflictNotice(model: model, owner: .launcher)
                    Text("launcher.hotKey.hint", bundle: .docky).font(.caption).foregroundStyle(.secondary)
                }
                Picker(selection: settings.corner) {
                    ForEach(ScreenCorner.allCases, id: \.self) { corner in
                        Text(verbatim: AppearanceTab.name("corner.\(corner.rawValue)")).tag(corner)
                    }
                } label: {
                    Text("launcher.corner", bundle: .docky)
                }
            } footer: {
                Text("launcher.gesture.hint", bundle: .docky)
            }
            LauncherAppearanceSection(model: model)
            Section {
                Picker(selection: settings.folderColumns) {
                    ForEach(Array(LauncherSettings.folderColumnsRange), id: \.self) { Text(verbatim: "\($0)").tag($0) }
                } label: {
                    Text("launcher.folderColumns", bundle: .docky)
                }
                Picker(selection: settings.folderRows) {
                    ForEach(Array(LauncherSettings.folderRowsRange), id: \.self) { Text(verbatim: "\($0)").tag($0) }
                } label: {
                    Text("launcher.folderRows", bundle: .docky)
                }
            } header: {
                Text("launcher.folderGrid", bundle: .docky)
            }
            Section {
                ForEach(settings.wrappedValue.extraFolders, id: \.self) { path in
                    LabeledContent {
                        Button {
                            model.document.settings.launcher.extraFolders.removeAll { $0 == path }
                        } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                    } label: {
                        Text(verbatim: path).truncationMode(.middle)
                    }
                }
                Button { addFolder() } label: { Text("launcher.addAppFolder", bundle: .docky) }
            } header: {
                Text("launcher.appFolders", bundle: .docky)
            }
        }
        .formStyle(.grouped)
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            let path = url.path(percentEncoded: false)
            if !model.document.settings.launcher.extraFolders.contains(path) {
                model.document.settings.launcher.extraFolders.append(path)
            }
        }
    }
}

private struct LauncherAppearanceSection: View {
    @Bindable var model: AppModel

    var body: some View {
        let appearance = $model.document.settings.launcher.appearance
        let current = appearance.wrappedValue
        Section {
            Picker(selection: appearance.theme) {
                Text("theme.dark", bundle: .docky).tag(DockTheme.dark)
                Text("theme.light", bundle: .docky).tag(DockTheme.light)
                Text("theme.system", bundle: .docky).tag(DockTheme.system)
            } label: {
                Text("dock.theme", bundle: .docky)
            }
            Toggle(isOn: Binding(
                get: { current.titleColor != nil },
                set: { appearance.wrappedValue.titleColor = $0 ? RGBA(hex: 0xFFFFFF) : nil }
            )) {
                Text("launcher.ownTitleColor", bundle: .docky)
            }
            if current.titleColor != nil {
                color("launcher.titleColor", Binding(
                    get: { current.titleColor ?? RGBA(hex: 0xFFFFFF) },
                    set: { appearance.wrappedValue.titleColor = $0 }
                ))
            }
            Toggle(isOn: appearance.showsLabels) { Text("launcher.labels", bundle: .docky) }
            ValueSlider(title: "dock.iconSize", value: appearance.iconSize, range: LauncherAppearance.iconSizeRange)
        } header: {
            Text("tab.appearance", bundle: .docky)
        }
        Section {
            Picker(selection: appearance.background) {
                ForEach(LauncherBackgroundKind.allCases, id: \.self) { kind in
                    Text(verbatim: AppearanceTab.name("launcherBackground.\(kind.rawValue)")).tag(kind)
                }
            } label: {
                Text("appearance.kind", bundle: .docky)
            }
            switch current.background {
            case .desktop:
                Toggle(isOn: appearance.glass) { Text("launcher.glass", bundle: .docky) }
            case .image:
                file(current.image, types: [.png, .jpeg, .heic, .heif]) { appearance.wrappedValue.image = $0 }
            case .video:
                file(current.video, types: [.movie, .mpeg4Movie, .quickTimeMovie]) { appearance.wrappedValue.video = $0 }
            case .weather:
                WeatherPlacePicker(
                    place: appearance.weatherPlace, service: model.widgets.weather, search: model.launcherPlaceSearch
                )
            case .cover:
                Text("launcher.cover.hint", bundle: .docky).font(.caption).foregroundStyle(.secondary)
            case .sky:
                EmptyView()
            }
            if current.background != .desktop {
                Slider(value: appearance.blur, in: LauncherAppearance.blurRange) { Text("launcher.blur", bundle: .docky) }
            }
            color("launcher.tint", appearance.tint)
            Slider(value: appearance.tintOpacity, in: 0...1) { Text("appearance.opacity", bundle: .docky) }
            Toggle(isOn: appearance.snow) { Text("launcher.snow", bundle: .docky) }
            Toggle(isOn: appearance.reducesMotion) { Text("launcher.reduceMotion", bundle: .docky) }
        } header: {
            Text("launcher.background", bundle: .docky)
        }
    }

    private func color(_ key: String, _ value: Binding<RGBA>) -> some View {
        ColorPicker(selection: Binding(
            get: { Color(value.wrappedValue) }, set: { value.wrappedValue = RGBA($0) }
        ), supportsOpacity: false) {
            Text(verbatim: AppearanceTab.name(key))
        }
    }

    private func file(_ current: String?, types: [UTType], set: @escaping (String) -> Void) -> some View {
        LabeledContent {
            Button {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = types
                if panel.runModal() == .OK, let url = panel.url,
                   let name = try? model.launcherBackgrounds.add(copyOf: url) {
                    set(name)
                }
            } label: {
                Text("launcher.chooseFile", bundle: .docky)
            }
        } label: {
            Text("launcher.file", bundle: .docky)
            if current == nil { Text("launcher.noFile", bundle: .docky) }
        }
    }
}

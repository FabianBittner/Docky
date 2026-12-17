import AppKit
import DockyCore
import SwiftUI
import UniformTypeIdentifiers

struct LauncherTab: View {
    @Bindable var model: AppModel

    var body: some View {
        let settings = $model.document.settings.launcher
        SettingsPage(tab: .launcher) {
            Section {
                Toggle(isOn: settings.isEnabled) { Text("launcher.enabled", bundle: .docky) }
                LabeledContent {
                    HStack {
                        Text(verbatim: settings.wrappedValue.hotKeyEnabled
                            ? settings.wrappedValue.hotKey.displayName
                            : String(localized: "hotKeys.off", bundle: .docky))
                            .foregroundStyle(.secondary)
                        Button { model.settingsTab = .hotKeys } label: { Text("hotKeys.change", bundle: .docky) }
                    }
                } label: {
                    Text("tab.hotKeys", bundle: .docky)
                }
                Picker(selection: settings.corner) {
                    ForEach(ScreenCorner.allCases, id: \.self) { corner in
                        Text(verbatim: AppearanceTab.name("corner.\(corner.rawValue)")).tag(corner)
                    }
                } label: {
                    Text("launcher.corner", bundle: .docky)
                }
            } header: {
                Text("launcher.section.open", bundle: .docky)
            } footer: {
                Footnote("launcher.open.hint")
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
                Button { addFolder() } label: {
                    Label { Text("launcher.addAppFolder", bundle: .docky) } icon: { Image(systemName: "plus") }
                }
            } header: {
                Text("launcher.appFolders", bundle: .docky)
            } footer: {
                Footnote("launcher.appFolders.hint")
            }
        }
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
            ValueSlider("dock.iconSize", value: appearance.iconSize, in: LauncherAppearance.iconSizeRange, format: .points)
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
                RowHint("launcher.cover.hint")
            case .sky:
                EmptyView()
            }
            if current.background != .desktop {
                ValueSlider("launcher.blur", value: appearance.blur, in: LauncherAppearance.blurRange, format: .points)
            }
            color("launcher.tint", appearance.tint)
            ValueSlider("appearance.opacity", value: appearance.tintOpacity, in: 0...1, format: .percent)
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

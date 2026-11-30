import SwiftUI

enum SettingsTab: Hashable {
    case general, dock, appearance, apps, appleDock, music, clipboard, launcher, notch, gitHub, info
}

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        TabView(selection: $model.settingsTab) {
            GeneralTab(model: model)
                .tag(SettingsTab.general)
                .tabItem {
                    Label { Text("tab.general", bundle: .docky) } icon: { Image(systemName: "gearshape") }
                }
            DockTab(model: model)
                .tag(SettingsTab.dock)
                .tabItem {
                    Label { Text("tab.dock", bundle: .docky) } icon: { Image(systemName: "dock.rectangle") }
                }
            AppearanceTab(model: model)
                .tag(SettingsTab.appearance)
                .tabItem {
                    Label { Text("tab.appearance", bundle: .docky) } icon: { Image(systemName: "paintpalette") }
                }
            AppsTab(model: model)
                .tag(SettingsTab.apps)
                .tabItem {
                    Label { Text("tab.apps", bundle: .docky) } icon: { Image(systemName: "square.grid.2x2") }
                }
            AppleDockTab(model: model)
                .tag(SettingsTab.appleDock)
                .tabItem {
                    Label { Text("tab.appleDock", bundle: .docky) } icon: { Image(systemName: "dock.rectangle") }
                }
            MusicTab(model: model)
                .tag(SettingsTab.music)
                .tabItem {
                    Label { Text("tab.music", bundle: .docky) } icon: { Image(systemName: "music.note") }
                }
            ClipboardTab(model: model)
                .tag(SettingsTab.clipboard)
                .tabItem {
                    Label { Text("tab.clipboard", bundle: .docky) } icon: { Image(systemName: "doc.on.clipboard") }
                }
            LauncherTab(model: model)
                .tag(SettingsTab.launcher)
                .tabItem {
                    Label { Text("tab.launcher", bundle: .docky) } icon: { Image(systemName: "square.grid.3x3") }
                }
            NotchSettingsTab(model: model)
                .tag(SettingsTab.notch)
                .tabItem {
                    Label { Text("tab.notch", bundle: .docky) } icon: { Image(systemName: "rectangle.topthird.inset.filled") }
                }
            GitHubTab(model: model)
                .tag(SettingsTab.gitHub)
                .tabItem {
                    Label { Text(verbatim: "GitHub") } icon: { Image(systemName: "checklist") }
                }
            InfoTab(model: model)
                .tag(SettingsTab.info)
                .tabItem {
                    Label {
                        Text("tab.info", bundle: .docky)
                    } icon: {
                        Image(systemName: model.updates.isUpdateAvailable ? "arrow.down.circle.fill" : "info.circle")
                    }
                }
        }
        .frame(width: 840, height: 600)
    }
}

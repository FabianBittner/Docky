import SwiftUI

struct SettingsView: View {
    let model: AppModel

    var body: some View {
        TabView {
            GeneralTab(model: model)
                .tabItem {
                    Label { Text("tab.general", bundle: .docky) } icon: { Image(systemName: "gearshape") }
                }
            DockTab(model: model)
                .tabItem {
                    Label { Text("tab.dock", bundle: .docky) } icon: { Image(systemName: "dock.rectangle") }
                }
            AppearanceTab(model: model)
                .tabItem {
                    Label { Text("tab.appearance", bundle: .docky) } icon: { Image(systemName: "paintpalette") }
                }
            AppsTab(model: model)
                .tabItem {
                    Label { Text("tab.apps", bundle: .docky) } icon: { Image(systemName: "square.grid.2x2") }
                }
            AppleDockTab(model: model)
                .tabItem {
                    Label { Text("tab.appleDock", bundle: .docky) } icon: { Image(systemName: "dock.rectangle") }
                }
            MusicTab(model: model)
                .tabItem {
                    Label { Text("tab.music", bundle: .docky) } icon: { Image(systemName: "music.note") }
                }
            ClipboardTab(model: model)
                .tabItem {
                    Label { Text("tab.clipboard", bundle: .docky) } icon: { Image(systemName: "doc.on.clipboard") }
                }
            LauncherTab(model: model)
                .tabItem {
                    Label { Text("tab.launcher", bundle: .docky) } icon: { Image(systemName: "square.grid.3x3") }
                }
            NotchSettingsTab(model: model)
                .tabItem {
                    Label { Text("tab.notch", bundle: .docky) } icon: { Image(systemName: "rectangle.topthird.inset.filled") }
                }
            InfoTab(model: model)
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

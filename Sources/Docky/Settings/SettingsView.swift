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
            InfoTab(model: model)
                .tabItem {
                    Label { Text("tab.info", bundle: .docky) } icon: { Image(systemName: "info.circle") }
                }
        }
        .frame(width: 700, height: 580)
    }
}

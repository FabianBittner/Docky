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
            InfoTab(model: model)
                .tabItem {
                    Label { Text("tab.info", bundle: .docky) } icon: { Image(systemName: "info.circle") }
                }
        }
        .frame(width: 560, height: 520)
    }
}

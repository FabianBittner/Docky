import SwiftUI

struct SettingsView: View {
    static let windowID = "settings"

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
            InfoTab(model: model)
                .tabItem {
                    Label { Text("tab.info", bundle: .docky) } icon: { Image(systemName: "info.circle") }
                }
        }
        .frame(width: 460, height: 400)
    }
}

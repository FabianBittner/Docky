import SwiftUI

enum SettingsTab: Hashable, CaseIterable {
    case general, dock, appearance, hotKeys
    case launcher, notch, notices, clipboard, music, wallpaper
    case appleDock, gitHub, info

    /// Die Seitenleiste in Gruppen.
    static var groups: [(title: LocalizedStringKey, tabs: [SettingsTab])] {
        [
            ("settings.group.docky", [.general, .dock, .appearance, .hotKeys]),
            ("settings.group.features", [.launcher, .notch, .notices, .clipboard, .music, .wallpaper]),
            ("settings.group.system", [.appleDock, .gitHub, .info]),
        ]
    }

    var title: Text {
        switch self {
        case .general: Text("tab.general", bundle: .docky)
        case .dock: Text("tab.dock", bundle: .docky)
        case .appearance: Text("tab.appearance", bundle: .docky)
        case .hotKeys: Text("tab.hotKeys", bundle: .docky)
        case .launcher: Text("tab.launcher", bundle: .docky)
        case .notch: Text("tab.notch", bundle: .docky)
        case .notices: Text("tab.notices", bundle: .docky)
        case .clipboard: Text("tab.clipboard", bundle: .docky)
        case .music: Text("tab.music", bundle: .docky)
        case .wallpaper: Text("tab.wallpaper", bundle: .docky)
        case .appleDock: Text("tab.appleDock", bundle: .docky)
        case .gitHub: Text(verbatim: "GitHub")
        case .info: Text("tab.info", bundle: .docky)
        }
    }

    /// Ein Satz, wofür die Seite da ist.
    var summary: LocalizedStringKey {
        switch self {
        case .general: "summary.general"
        case .dock: "summary.dock"
        case .appearance: "summary.appearance"
        case .hotKeys: "summary.hotKeys"
        case .launcher: "summary.launcher"
        case .notch: "summary.notch"
        case .notices: "summary.notices"
        case .clipboard: "summary.clipboard"
        case .music: "summary.music"
        case .wallpaper: "summary.wallpaper"
        case .appleDock: "summary.appleDock"
        case .gitHub: "summary.gitHub"
        case .info: "summary.info"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .dock: "dock.rectangle"
        case .appearance: "paintpalette.fill"
        case .hotKeys: "command"
        case .launcher: "square.grid.3x3.fill"
        case .notch: "rectangle.topthird.inset.filled"
        case .notices: "bell.badge.fill"
        case .clipboard: "doc.on.clipboard.fill"
        case .music: "music.note"
        case .wallpaper: "photo.fill"
        case .appleDock: "macwindow.on.rectangle"
        case .gitHub: "checklist"
        case .info: "info.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .general: .gray
        case .dock: .blue
        case .appearance: .purple
        case .hotKeys: .indigo
        case .launcher: .orange
        case .notch: Color(white: 0.25)
        case .notices: .red
        case .clipboard: .green
        case .music: .pink
        case .wallpaper: .teal
        case .appleDock: .cyan
        case .gitHub: Color(white: 0.15)
        case .info: .secondary
        }
    }
}

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            List(selection: Binding<SettingsTab?>(
                get: { model.settingsTab },
                set: { if let tab = $0 { model.settingsTab = tab } }
            )) {
                ForEach(Array(SettingsTab.groups.enumerated()), id: \.offset) { _, group in
                    Section {
                        ForEach(group.tabs, id: \.self) { tab in
                            Label {
                                tab.title
                            } icon: {
                                IconTile(tab: tab, size: 22)
                            }
                            .badge(tab == .info && model.updates.isUpdateAvailable ? 1 : 0)
                            .tag(tab)
                        }
                    } header: {
                        Text(group.title, bundle: .docky)
                    }
                }
            }
            .listStyle(.sidebar)
            .frame(width: 210)
            Divider()
            SettingsPageView(model: model, tab: model.settingsTab)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(model.settingsTab)
        }
        .frame(width: 880, height: 660)
    }
}

/// Der Inhalt einer Seite.
struct SettingsPageView: View {
    let model: AppModel
    let tab: SettingsTab

    var body: some View {
        switch tab {
        case .general: GeneralTab(model: model)
        case .dock: DockTab(model: model)
        case .appearance: AppearanceTab(model: model)
        case .hotKeys: HotKeysTab(model: model)
        case .launcher: LauncherTab(model: model)
        case .notch: NotchSettingsTab(model: model)
        case .notices: NoticesTab(model: model)
        case .clipboard: ClipboardTab(model: model)
        case .music: MusicTab(model: model)
        case .wallpaper: WallpaperTab(model: model)
        case .appleDock: AppleDockTab(model: model)
        case .gitHub: GitHubTab(model: model)
        case .info: InfoTab(model: model)
        }
    }
}

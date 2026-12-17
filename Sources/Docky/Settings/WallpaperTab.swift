import SwiftUI

/// Das eigene Schreibtischbild aus Docky.
struct WallpaperTab: View {
    let model: AppModel

    var body: some View {
        SettingsPage(tab: .wallpaper) {
            WallpaperEditor(model: model)
        }
    }
}

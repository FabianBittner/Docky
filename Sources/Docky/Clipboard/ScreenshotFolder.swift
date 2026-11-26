import Foundation

enum ScreenshotFolder {
    /// Wohin macOS Bildschirmfotos legt, sonst der Schreibtisch.
    static var system: URL {
        let location = CFPreferencesCopyAppValue(
            "location" as CFString, "com.apple.screencapture" as CFString
        ) as? String
        if let location, !location.isEmpty {
            return URL(filePath: (location as NSString).expandingTildeInPath, directoryHint: .isDirectory)
        }
        return desktop
    }

    private static var desktop: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Desktop", directoryHint: .isDirectory)
    }

    static func url(_ chosen: String?) -> URL {
        chosen.map { URL(filePath: $0, directoryHint: .isDirectory) } ?? system
    }

    /// Auf dem Schreibtisch und im Persönlichen Ordner liegt auch anderes.
    static func isMixed(_ folder: URL) -> Bool {
        let path = folder.standardizedFileURL.pathComponents
        return path == desktop.standardizedFileURL.pathComponents
            || path == FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.pathComponents
    }
}

import Foundation

/// Eine gefundene App.
public struct InstalledApp: Equatable, Hashable, Identifiable, Sendable {
    public let path: String
    public let bundleID: String
    public let name: String
    /// `LSApplicationCategoryType` aus dem Info.plist, ggf. leer.
    public let categoryType: String

    public var id: String { path }

    public init(path: String, bundleID: String = "", name: String, categoryType: String = "") {
        self.path = path
        self.bundleID = bundleID
        self.name = name
        self.categoryType = categoryType
    }

    public var category: AppCategory { AppCategory(type: categoryType) }
}

public enum AppCategory: String, CaseIterable, Sendable {
    case productivity, development, graphics, media, social, games, utilities, education, finance, lifestyle, other

    public init(type: String) {
        let name = type.replacingOccurrences(of: "public.app-category.", with: "")
        self = if name.hasSuffix("games") {
            .games
        } else {
            switch name {
            case "productivity", "business", "reference": .productivity
            case "developer-tools": .development
            case "graphics-design", "photography": .graphics
            case "music", "video", "entertainment": .media
            case "social-networking", "news": .social
            case "utilities": .utilities
            case "education": .education
            case "finance": .finance
            case "lifestyle", "travel", "food-drink", "healthcare-fitness", "medical", "sports", "weather": .lifestyle
            default: .other
            }
        }
    }
}

/// Sucht App-Bundles in Ordnern, auch eine Ebene tiefer (z. B. „Dienstprogramme“).
public enum AppScanner {
    public static var standardDirectories: [URL] {
        [
            URL(filePath: "/Applications"), URL(filePath: "/System/Applications"),
            FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications"),
        ]
    }

    public static func scan(_ directories: [URL], depth: Int = 2) -> [InstalledApp] {
        var seen: Set<String> = []
        var result: [InstalledApp] = []
        func visit(_ directory: URL, _ level: Int) {
            let content = (try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
            )) ?? []
            for url in content {
                if url.pathExtension.lowercased() == "app" {
                    if let app = app(at: url), seen.insert(app.path).inserted { result.append(app) }
                } else if level < depth, (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                    visit(url, level + 1)
                }
            }
        }
        directories.forEach { visit($0, 1) }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public static func app(at url: URL) -> InstalledApp? {
        let path = url.standardizedFileURL.path(percentEncoded: false)
        let trimmed = path.hasSuffix("/") ? String(path.dropLast()) : path
        let plist = url.appending(path: "Contents/Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        // Hintergrundhelfer haben im Launcher nichts zu suchen.
        if info["LSBackgroundOnly"] as? Bool == true || info["LSBackgroundOnly"] as? String == "1" { return nil }
        let fileName = url.deletingPathExtension().lastPathComponent
        let localized = FileManager.default.displayName(atPath: trimmed)
        let name = localized.hasSuffix(".app") ? String(localized.dropLast(4)) : localized
        return InstalledApp(
            path: trimmed, bundleID: info["CFBundleIdentifier"] as? String ?? "",
            name: name.isEmpty ? fileName : name,
            categoryType: info["LSApplicationCategoryType"] as? String ?? ""
        )
    }
}

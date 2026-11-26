// swift-tools-version: 6.0
import Foundation
import PackageDescription

// Ohne Xcode (nur Command Line Tools) findet SwiftPM das Makro-Plugin von Swift Testing
// nicht selbst. Dann wird der Suchpfad für das Test-Target ergänzt.
let developerDir = Context.environment["DEVELOPER_DIR"]
    ?? (try? FileManager.default.destinationOfSymbolicLink(atPath: "/var/db/xcode_select_link"))
    ?? "/Library/Developer/CommandLineTools"
let testingPlugins = developerDir + "/usr/lib/swift/host/plugins/testing"
let testSettings: [SwiftSetting] =
    developerDir.contains("CommandLineTools") && FileManager.default.fileExists(atPath: testingPlugins)
    ? [.unsafeFlags(["-plugin-path", testingPlugins])]
    : []

let package = Package(
    name: "Docky",
    defaultLocalization: "de",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "DockyCore"),
        .executableTarget(
            name: "Docky",
            dependencies: ["DockyCore"],
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "DockyCoreTests",
            dependencies: ["DockyCore"],
            swiftSettings: testSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)

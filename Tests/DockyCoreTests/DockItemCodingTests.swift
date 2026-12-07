import Foundation
import Testing
@testable import DockyCore

private let allKinds: [DockItemKind] = [
    .app(bundleID: "com.example.app", path: "/Applications/Example.app"),
    .folder(path: "/Users/test/Documents"),
    .appFolder(name: "Werkzeuge", apps: [
        DockItem(
            id: UUID(), kind: .app(bundleID: "com.example.tool", path: "/Applications/Tool.app")
        ),
    ]),
    .separator,
] + SystemItemKind.allCases.map { .system($0) }
    + [
        .widget(.clock(ClockOptions())),
        .widget(.ticker(TickerOptions(assets: [TickerAsset(kind: .crypto, symbol: "BTC")!], currency: .usd))),
        .widget(.dispatch(DispatchOptions(style: .small, repos: [DispatchRepo("octo/app")!]))),
        .widget(.battery(BatteryOptions(style: .wide, showsBluetooth: true))),
    ]

@Suite struct DockItemCodingTests {
    @Test(arguments: allKinds)
    func roundTrip(kind: DockItemKind) throws {
        let item = DockItem(kind: kind)
        let data = try JSONEncoder().encode(item)
        #expect(try JSONDecoder().decode(DockItem.self, from: data) == item)
    }

    @Test func usesTypeDiscriminator() throws {
        let data = try JSONEncoder().encode(DockItem(kind: .widget(.clock(ClockOptions()))))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["type"] as? String == "widget")
        #expect(json["widget"] as? String == "clock")
    }

    @Test func iconSizeIsClamped() throws {
        #expect(DockBarSettings(iconSize: 1).iconSize == 24)
        #expect(DockBarSettings(iconSize: 500).iconSize == 128)

        var settings = DockBarSettings()
        settings.iconSize = 1000
        #expect(settings.iconSize == 128)

        let data = Data(#"{"iconSize": 3}"#.utf8)
        #expect(try JSONDecoder().decode(DockBarSettings.self, from: data).iconSize == 24)
    }
}

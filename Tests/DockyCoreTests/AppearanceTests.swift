import Foundation
import Testing
@testable import DockyCore

struct AppearanceTests {
    @Test func defaultIsStandardAndSurvivesRoundTrip() throws {
        #expect(DockySettings().appearance.dock.kind == .standard)
        var settings = DockySettings(theme: .light)
        settings.appearance.dock = SurfaceBackground(kind: .image, opacity: 0.5, image: "a.png")
        settings.appearance.widgets = SurfaceBackground(kind: .color, color: RGBA(hex: 0xFF8800))
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(DockySettings.self, from: data) == settings)
    }

    @Test func brokenValuesFallBack() throws {
        let json = #"{"appearance": {"dock": {"kind": "holz", "opacity": 7}}}"#
        let settings = try JSONDecoder().decode(DockySettings.self, from: Data(json.utf8))
        #expect(settings.appearance.dock.kind == .standard)
        #expect(settings.appearance.dock.opacity == 1)
    }

    @Test func textColorFollowsBackground() {
        #expect(SurfaceBackground().prefersDarkText == false)
        #expect(SurfaceBackground(kind: .color, color: RGBA(hex: 0xF0F0F0)).prefersDarkText == true)
        #expect(SurfaceBackground(kind: .color, color: RGBA(hex: 0x101030)).prefersDarkText == false)
        #expect(SurfaceBackground(kind: .systemGlass).prefersDarkText == nil)
    }

    @Test(arguments: [0xFF0000, 0x00FF00, 0x2B3A67, 0x808080, 0xFFFFFF, 0x000000, 0xC94FB0])
    func hslRoundTrip(hex: Int) {
        let color = RGBA(hex: hex)
        let hsl = color.hsl
        let back = RGBA(hue: hsl.hue, saturation: hsl.saturation, lightness: hsl.lightness)
        #expect(abs(back.red - color.red) < 0.001)
        #expect(abs(back.green - color.green) < 0.001)
        #expect(abs(back.blue - color.blue) < 0.001)
    }

    @Test func paletteUsesDominantAndVividColor() throws {
        let pixels = Array(repeating: RGBA(hex: 0x30507A), count: 90)
            + Array(repeating: RGBA(hex: 0xE02010), count: 10)
        let key = try #require(PaletteGenerator.keyColors(pixels))
        #expect(key.dominant.blue > key.dominant.red)
        #expect(key.vivid.red > key.vivid.blue)
        let dark = try #require(PaletteGenerator.palette(.dark, from: pixels))
        let balanced = try #require(PaletteGenerator.palette(.balanced, from: pixels))
        let soft = try #require(PaletteGenerator.palette(.soft, from: pixels))
        #expect(dark.dock.luminance < balanced.dock.luminance)
        #expect(balanced.dock.luminance < soft.dock.luminance)
        #expect(soft.dock.isLight)
        #expect(!dark.widget.isLight)
    }

    @Test func greyPictureStaysGreyAndEmptyGivesNothing() throws {
        let grey = try #require(PaletteGenerator.palette(.balanced, from: [RGBA(hex: 0x777777)]))
        #expect(grey.dock.hsl.saturation < 0.01)
        #expect(PaletteGenerator.palette(.dark, from: []) == nil)
        #expect(PaletteGenerator.palette(.dark, from: [RGBA(1, 0, 0, alpha: 0)]) == nil)
    }

    @Test func presetReplacesOnlyWidgetsAndKeepsPlace() throws {
        let place = WeatherPlace(name: "Berlin", latitude: 52.5, longitude: 13.4)
        let app = DockItem(kind: .app(bundleID: "a", path: "/A.app"))
        let separator = DockItem(kind: .separator)
        let trash = DockItem(kind: .system(.trash))
        var document = DockyDocument(items: [
            app, DockItem(kind: .widget(.weather(WeatherOptions(place: place)))), separator,
            DockItem(kind: .widget(.clock(ClockOptions()))), trash,
        ])
        let preset = try #require(Preset.builtIn.first { $0.id == "daylight" })
        document.apply(preset)

        #expect(document.items.map(\.id).filter { [app.id, separator.id, trash.id].contains($0) }
            == [app.id, separator.id, trash.id])
        #expect(document.items.count == 3 + preset.widgets.count)
        guard case let .widget(.weather(options)) = document.items[1].kind else {
            Issue.record("Wetter fehlt an der Stelle des ersten Widgets")
            return
        }
        #expect(options.place == place)
        #expect(document.settings.theme == .light)
        #expect(document.settings.appearance == preset.appearance)
    }

    @Test func presetWithoutWidgetsBeforeAppends() {
        var document = DockyDocument(items: [DockItem(kind: .separator)])
        document.apply(Preset.builtIn[1])
        #expect(document.items.first?.kind == .separator)
        #expect(document.items.count == 2)
    }
}

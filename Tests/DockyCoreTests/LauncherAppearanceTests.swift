import Foundation
import Testing
@testable import DockyCore

struct LauncherAppearanceTests {
    @Test func settingsRoundTripAndClamp() throws {
        var settings = LauncherSettings()
        settings.appearance = LauncherAppearance(theme: .light, titleColor: RGBA(hex: 0xFF0000), iconSize: 500, background: .sky, snow: true)
        #expect(settings.appearance.iconSize == 112)
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(LauncherSettings.self, from: data) == settings)
    }

    @Test func skyChangesOverTheDay() {
        #expect(Sky.colors(hour: 1).top.luminance < Sky.colors(hour: 13).top.luminance)
        #expect(Sky.colors(hour: 24) == Sky.colors(hour: 0))
        let between = Sky.colors(hour: 8.5).top.luminance
        #expect(between > Sky.colors(hour: 5).top.luminance)
        #expect(Sky.precipitation(.thunderstorm) == .rain)
        #expect(Sky.precipitation(.snow) == .snow)
        #expect(Sky.weather(.rain, isDay: true).top.luminance < Sky.weather(.clear, isDay: true).bottom.luminance)
    }

    @Test func dynamicImageFrames() {
        #expect(DynamicImage.frame(count: 1, hour: 20, isDark: true) == 0)
        #expect(DynamicImage.frame(count: 2, hour: 3, isDark: false) == 0)
        #expect(DynamicImage.frame(count: 16, hour: 12, isDark: false) == 8)
        #expect(DynamicImage.frame(count: 16, hour: 24, isDark: false) == 15)
    }

    @Test func particlesStayInside() {
        for index in 0..<200 {
            let p = Particle.position(index, time: 123.4, speed: 0.1, sway: 0.05)
            #expect((0...1).contains(p.x) && (0...1).contains(p.y) && p.size > 0 && p.size <= 1)
        }
    }
}

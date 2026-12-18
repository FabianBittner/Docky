import CoreGraphics
import Foundation
import Testing
@testable import DockyCore

@Suite struct WidgetOptionsAccessTests {
    @Test func optionsAreReadByType() {
        let options = TransitOptions(lines: ["U5"], directions: ["Hönow"])
        #expect(DockWidget.transit(options).options(as: TransitOptions.self) == options)
        #expect(DockWidget.clock(ClockOptions(style: .flip)).options(as: ClockOptions.self)?.style == .flip)
        #expect(DockWidget.transit(options).options(as: ClockOptions.self) == nil)
        #expect(DockWidget.toolbar(ToolBarOptions()).options(as: ClockOptions.self) == nil)
    }
}

struct WidgetDesignTests {
    @Test func classicIsTheDefaultAndTheChoiceIsKept() throws {
        #expect(DockySettings().widgetDesign == .classic)
        // Eine Datei von vor der Wahl.
        #expect(try JSONDecoder().decode(DockySettings.self, from: Data("{}".utf8)).widgetDesign == .classic)
        var settings = DockySettings()
        settings.widgetDesign = .instrument
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(DockySettings.self, from: data).widgetDesign == .instrument)
    }

    @Test func presetsKeepTheChosenDesign() {
        var document = DockyDocument()
        document.settings.widgetDesign = .instrument
        document.apply(Preset.builtIn[0])
        #expect(document.settings.widgetDesign == .instrument)
    }

    /// Es gibt nur zwei Breiten, in jeder Art und jedem Stil.
    @Test func everyWidgetIsSquareOrWide() {
        let widgets: [DockWidget] = ClockStyle.allCases.map { .clock(ClockOptions(style: $0)) }
            + WeatherStyle.allCases.map { .weather(WeatherOptions(style: $0)) }
            + SystemStyle.allCases.map { .system(SystemOptions(style: $0)) }
            + MusicStyle.allCases.map { .music(MusicOptions(style: $0)) }
            + CalendarStyle.allCases.map { .calendar(CalendarOptions(style: $0)) }
            + PomodoroStyle.allCases.map { .pomodoro(PomodoroOptions(style: $0)) }
            + GIFFormat.allCases.map { .gif(GIFOptions(format: $0)) }
            + TransitStyle.allCases.map { .transit(TransitOptions(style: $0)) }
            + [.toolbar(ToolBarOptions())]
        for widget in widgets {
            #expect([WidgetWidth.square, WidgetWidth.wide].contains(widget.widthFactor), "\(widget)")
        }
    }
}

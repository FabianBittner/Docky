import CoreGraphics
import Foundation
import Testing
@testable import DockyCore

struct InstrumentTests {
    @Test func segmentsFollowTheLevel() {
        #expect(Segments.lit(level: 0, count: 10) == 0)
        #expect(Segments.lit(level: 1, count: 10) == 10)
        #expect(Segments.lit(level: 0.64, count: 10) == 6)
        #expect(Segments.lit(level: 0.66, count: 10) == 7)
    }

    @Test func segmentsAreClamped() {
        #expect(Segments.lit(level: -3, count: 10) == 0)
        #expect(Segments.lit(level: 7, count: 10) == 10)
        #expect(Segments.lit(level: .infinity, count: 10) == 10)
        #expect(Segments.lit(level: .nan, count: 10) == 0)
        #expect(Segments.lit(level: 0.5, count: 0) == 0)
        #expect(Segments.lit(level: 0.5, count: -2) == 0)
    }

    @Test func cellLayoutFromAspect() {
        let month = CellLayout(count: 30, aspect: 3)
        #expect(month.columns == CalendarLogic.dotColumns(count: 30, aspect: 3))
        #expect(month.columns * month.rows >= 30)
        #expect(month.columns * (month.rows - 1) < 30)
    }

    @Test func cellLayoutEdgeCases() {
        #expect(CellLayout(count: 0, aspect: 2).rows == 0)
        #expect(CellLayout(count: -5, aspect: 2).count == 0)
        #expect(CellLayout(count: 3, aspect: 0).columns == 1)
        #expect(CellLayout(count: 3, columns: 0).columns == 1)
        #expect(CellLayout(count: 0, columns: 7).frame(0, in: CGSize(width: 10, height: 10), square: true) == .zero)
    }

    @Test func cellFrames() {
        let layout = CellLayout(count: 14, columns: 7)
        #expect(layout.rows == 2)
        let area = CGSize(width: 140, height: 20)
        #expect(layout.frame(8, in: area, square: false) == CGRect(x: 20, y: 10, width: 20, height: 10))
        // Quadratisch: zehn breit, die sieben Spalten stehen in der Mitte.
        #expect(layout.frame(0, in: area, square: true) == CGRect(x: 35, y: 0, width: 10, height: 10))
    }

    @Test func tickerBandAveragesLongHistories() {
        #expect(TickerBand.bars(values: [0, 1, 0.5, 0.5], count: 2, ceiling: 1) == [0.5, 0.5])
        #expect(TickerBand.bars(values: [10, 30, 20, 40, 50], count: 2, ceiling: 40) == [0.5, 11.0 / 12])
        let long = (0..<60).map { Double($0) }
        #expect(TickerBand.bars(values: long, count: 24, ceiling: 59).count == 24)
    }

    @Test func tickerBandFillsFromTheRight() {
        #expect(TickerBand.bars(values: [0.5], count: 3, ceiling: 1) == [0, 0, 0.5])
        #expect(TickerBand.bars(values: [], count: 2, ceiling: 1) == [0, 0])
    }

    @Test func tickerBandEdgeCases() {
        #expect(TickerBand.bars(values: [1], count: 0, ceiling: 1).isEmpty)
        #expect(TickerBand.bars(values: [1, 2], count: 2, ceiling: 0) == [0, 0])
        #expect(TickerBand.bars(values: [-1, 5, .nan], count: 3, ceiling: 1) == [0, 1, 0])
        #expect(TickerBand.bars(values: [.infinity, 1], count: 1, ceiling: 1) == [0.5])
    }

    @Test func spansShareOneScale() {
        let spans = TickerBand.spans([(low: 0, high: 5), (low: 5, high: 10)])
        #expect(spans == [0...0.5, 0.5...1])
        #expect(TickerBand.spans([(low: 3, high: 3)]) == [0.5...0.5])
        #expect(TickerBand.spans([]).isEmpty)
        #expect(TickerBand.spans([(low: .nan, high: .nan)]) == [0...0])
    }

    @Test func signalThresholds() {
        #expect(!Signal.load(0.849))
        #expect(Signal.load(0.85))
        #expect(!Signal.load(.nan))
        #expect(!Signal.thermal(1))
        #expect(Signal.thermal(2))
        #expect(Signal.thermal(3))
    }

    @Test func signalOnlyWhileFocusRuns() {
        #expect(Signal.pomodoro(phase: .focus, isRunning: true))
        #expect(!Signal.pomodoro(phase: .focus, isRunning: false))
        #expect(!Signal.pomodoro(phase: .shortBreak, isRunning: true))
        #expect(!Signal.pomodoro(phase: .longBreak, isRunning: true))
    }

    @Test func signalForTodayStaleWeatherAndSwitches() {
        #expect(Signal.calendar(day: 5, today: 5))
        #expect(!Signal.calendar(day: 4, today: 5))
        #expect(!Signal.calendar(day: nil, today: 5))
        let now = Date()
        func report(age: TimeInterval) -> WeatherReport {
            WeatherReport(
                fetched: now.addingTimeInterval(-age), temperature: 1, feelsLike: 1, humidity: 1,
                windSpeed: 1, code: 0, isDay: true, days: []
            )
        }
        #expect(!Signal.weather(report(age: WeatherReport.staleAfter - 1), now: now))
        #expect(Signal.weather(report(age: WeatherReport.staleAfter), now: now))
        #expect(Signal.toggle(isOn: true))
        #expect(!Signal.toggle(isOn: false))
    }
}

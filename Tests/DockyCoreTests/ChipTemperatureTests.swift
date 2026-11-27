import Testing
@testable import DockyCore

struct ChipTemperatureTests {
    @Test func takesTheHottestSensorOnTheChip() {
        let sensors = [("PMU tdie1", 46.4), ("PMU2 tdie2", 51.5), ("PMU tdev2", 70.0), ("gas gauge battery", 80.0)]
        #expect(ChipTemperature.hottest(sensors) == 51.5)
    }

    @Test func ignoresImplausibleValues() {
        let sensors = [("PMU tdie1", -9201.1), ("PMU tdie2", 0), ("PMU tdie3", 400), ("PMU tdie4", .nan)]
        #expect(ChipTemperature.hottest(sensors) == nil)
        #expect(ChipTemperature.hottest([]) == nil)
    }

    @Test func levelIsClamped() {
        #expect(ChipTemperature.level(45) == 0.45)
        #expect(ChipTemperature.level(120) == 1)
    }
}

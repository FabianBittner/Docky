import Foundation
import Testing
@testable import DockyCore

struct SystemWidgetTests {
    @Test func cpuUsageHandlesOverflow() {
        let before = CPUTicks(busy: .max - 10, idle: 100)
        #expect(CPUTicks(busy: 19, idle: 170).usage(since: before) == 0.3)
        #expect(before.usage(since: before) == nil)
    }

    @Test func networkRateIgnoresResetsAndNewInterfaces() {
        let before: [String: InterfaceBytes] = [
            "en0": .init(received: .max - 99, sent: 500), "en1": .init(received: 1_000_000, sent: 0),
        ]
        let after: [String: InterfaceBytes] = [
            "en0": .init(received: 900, sent: 700), "en1": .init(received: 10, sent: 0),
            "en5": .init(received: 9999, sent: 9999),
        ]
        #expect(NetworkRate.between(before, after, seconds: 2) == NetworkRate(down: 500, up: 100))
        #expect(NetworkRate.between(before, after, seconds: 0) == NetworkRate())
    }

    @Test func historyKeepsTheLatestValues() {
        var history = SampleHistory()
        for i in 0..<(SampleHistory.capacity + 5) { history.append(Double(i)) }
        #expect(history.values.count == SampleHistory.capacity)
        #expect(history.values.first == 5)
    }

    @Test(arguments: [(0.0, "0 B"), (999, "999 B"), (1000, "1.0 KB"), (999_600, "1.0 MB"), (31_920_000_000, "31.9 GB"), (494_000_000_000, "494 GB")])
    func bytes(value: Double, text: String) {
        #expect(ByteText.string(value, locale: Locale(identifier: "en_US")) == text)
    }

    @Test func processesAreParsedAndRanked() {
        let output = """
          12.5  2048 Google Chrome Helper
           0,3 999999 WindowServer
         250.0    10 swift-frontend
        kaputt
        """
        let processes = ProcessUsage.parse(output)
        #expect(processes.count == 3)
        #expect(processes[0] == ProcessUsage(name: "Google Chrome Helper", cpu: 12.5, memoryBytes: 2048 * 1024))
        #expect(ProcessUsage.top(processes, by: .cpu, count: 2).map(\.name) == ["swift-frontend", "Google Chrome Helper"])
        #expect(ProcessUsage.top(processes, by: .ram, count: 1).map(\.name) == ["WindowServer"])
    }

    @Test func widgetRoundTrip() throws {
        let item = DockItem(kind: .widget(.system(SystemOptions(metric: .network, style: .graph))))
        #expect(try JSONDecoder().decode(DockItem.self, from: JSONEncoder().encode(item)) == item)
    }
}

struct ActivityTabTests {
    @Test func everyMetricHasItsView() {
        #expect(SystemMetric.allCases.map(\.activityTab) == [0, 1, 4, 3, 0])
    }
}

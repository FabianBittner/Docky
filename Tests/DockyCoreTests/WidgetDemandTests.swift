import Foundation
import Testing
@testable import DockyCore

@Suite struct WidgetDemandTests {
    private let clock = DockWidget.clock(ClockOptions())
    private let cpu = DockWidget.system(SystemOptions())

    @Test func leavingConsumerKeepsOthersDemand() {
        var demand = WidgetDemand()
        let first = WidgetDemand.Consumer.bar(UUID()), second = WidgetDemand.Consumer.bar(UUID())
        demand.set([clock, cpu], for: first)
        demand.set([cpu], for: second)
        demand.set([clock], for: .launcher)
        demand.remove(first)
        #expect(demand.widgets.contains(cpu))
        #expect(demand.widgets.contains(clock))
        demand.remove(.launcher)
        #expect(demand.widgets == [cpu])
        demand.remove(second)
        #expect(demand.isEmpty)
        #expect(demand.widgets.isEmpty)
    }

    @Test func barWidgetsIgnoreLauncherAndNotch() {
        var demand = WidgetDemand()
        let bar = WidgetDemand.Consumer.bar(UUID())
        demand.set([clock], for: .launcher)
        demand.set([clock], for: .notch("A"))
        demand.set([cpu], for: bar)
        #expect(demand.barWidgets == [cpu])
        demand.remove(bar)
        #expect(demand.barWidgets.isEmpty)
    }

    @Test func emptyReportUnregisters() {
        var demand = WidgetDemand()
        demand.set([clock], for: .notch("A"))
        demand.set([cpu], for: .notch("B"))
        demand.set([], for: .notch("A"))
        #expect(demand.widgets == [cpu])
        demand.remove(.notch("unbekannt"))
        demand.set([], for: .notch("B"))
        #expect(demand.isEmpty)
    }
}

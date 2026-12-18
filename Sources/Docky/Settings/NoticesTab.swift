import AppKit
import DockyCore
import SwiftUI

/// Kurze Hinweise, die oben auf dem Bildschirm erscheinen.
struct NoticesTab: View {
    @Bindable var model: AppModel

    var body: some View {
        let notices = $model.document.settings.notices
        let current = notices.wrappedValue
        SettingsPage(tab: .notices) {
            Section {
                ForEach(NoticeKind.allCases, id: \.self) { kind in
                    Toggle(isOn: Binding(
                        get: { current.enabled.contains(kind) },
                        set: { on in
                            if on { notices.wrappedValue.enabled.insert(kind) } else { notices.wrappedValue.enabled.remove(kind) }
                            if on, kind == .events { model.widgets.calendar.requestAccess() }
                        }
                    )) {
                        Text(verbatim: AppearanceTab.name("notice.kind.\(kind.rawValue)"))
                        if kind == .bluetooth { Text("notice.kind.bluetooth.hint", bundle: .docky) }
                        if kind == .events, model.widgets.calendar.access != .granted {
                            Text("calendar.permission", bundle: .docky)
                        }
                    }
                }
            } header: {
                Text("notice.title", bundle: .docky)
            }
            Section {
                ForEach(NoticeKind.allCases, id: \.self) { kind in
                    LabeledContent {
                        Button { model.notices.preview(Self.sample(kind), kind: kind) } label: {
                            Text("notice.demo.show", bundle: .docky)
                        }
                    } label: {
                        Text(verbatim: AppearanceTab.name("notice.kind.\(kind.rawValue)"))
                    }
                }
            } header: {
                Text("notice.demo", bundle: .docky)
            } footer: {
                Footnote("notice.demo.hint")
            }
            Section {
                stepper(notices.duration, in: NoticeSettings.durationRange, label: "notice.duration.title") {
                    Text("notice.seconds \(Int(current.duration))", bundle: .docky)
                }
                if current.enabled.contains(.events) {
                    stepper(notices.eventLeadMinutes, in: NoticeSettings.leadRange, label: "notice.lead.title") {
                        Text("notice.minutes \(current.eventLeadMinutes)", bundle: .docky)
                    }
                }
            } header: {
                Text("notice.section.timing", bundle: .docky)
            }
            // Immer sichtbar: Das Akku-Widget nutzt die Schwellen auch ohne diese Hinweise.
            Section {
                stepper(notices.lowBattery, in: NoticeSettings.thresholdRange, step: 5, label: "notice.low.title") {
                    Text(verbatim: "\(current.lowBattery) %")
                }
                stepper(notices.criticalBattery, in: NoticeSettings.thresholdRange, step: 5, label: "notice.critical.title") {
                    Text(verbatim: "\(current.criticalBattery) %")
                }
                stepper(notices.accessoryBattery, in: NoticeSettings.thresholdRange, step: 5, label: "notice.accessory.title") {
                    Text(verbatim: "\(current.accessoryBattery) %")
                }
            } header: {
                Text("notice.section.battery", bundle: .docky)
            } footer: {
                Footnote("notice.battery.hint")
            }
        }
    }

    private func stepper<Value: Strideable>(
        _ value: Binding<Value>, in range: ClosedRange<Value>, step: Value.Stride = 1,
        label: LocalizedStringKey, text: () -> Text
    ) -> some View {
        LabeledContent {
            HStack(spacing: 8) {
                text().monospacedDigit().foregroundStyle(.secondary)
                Stepper(value: value, in: range, step: step) { Text(label, bundle: .docky) }
                    .labelsHidden()
            }
        } label: {
            Text(label, bundle: .docky)
        }
    }

    /// Was die Vorschau je Art zeigt; unabhängig davon, ob die Art eingeschaltet ist.
    private static func sample(_ kind: NoticeKind) -> Notice.Message {
        switch kind {
        case .battery: .charging(percent: 64)
        case .network: .online(.wifi)
        case .bluetooth: .deviceConnected("AirPods")
        case .events: .event(title: String(localized: "notice.demo.event", bundle: .docky), minutes: 10)
        case .downloads: .download(name: "Docky.dmg", path: "")
        }
    }
}

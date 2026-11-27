import DockyCore
import SwiftUI

/// Stil und Einstellungen eines Widgets im Dock.
struct WidgetEditorView: View {
    let model: AppModel
    let itemID: DockItem.ID
    let search: PlaceSearch

    var body: some View {
        Group {
            if let widget = current {
                Form {
                    Section {
                        WidgetView(widget: widget, size: 72, state: nil)
                            .frame(maxWidth: .infinity)
                    }
                    switch widget {
                    case let .clock(options):
                        ClockEditor(options: binding(options) { .clock($0) })
                    case let .weather(options):
                        WeatherEditor(
                            options: binding(options) { .weather($0) },
                            service: model.widgets.weather,
                            search: search
                        )
                    case let .system(options):
                        SystemEditor(options: binding(options) { .system($0) })
                    case let .music(options):
                        MusicEditor(options: binding(options) { .music($0) })
                    case let .calendar(options):
                        CalendarEditor(options: binding(options) { .calendar($0) }, service: model.widgets.calendar)
                    }
                }
                .formStyle(.grouped)
            } else {
                Text("widget.removed", bundle: .docky)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 420, height: 440)
    }

    private var current: DockWidget? {
        guard case let .widget(widget) = model.document.items.first(where: { $0.id == itemID })?.kind
        else { return nil }
        return widget
    }

    private func binding<Options: Sendable>(
        _ options: Options, wrap: @escaping (Options) -> DockWidget
    ) -> Binding<Options> {
        Binding(
            get: { options },
            set: { new in
                guard let index = model.document.items.firstIndex(where: { $0.id == itemID }) else { return }
                model.document.items[index].kind = .widget(wrap(new))
            }
        )
    }
}

private struct ClockEditor: View {
    let options: Binding<ClockOptions>

    var body: some View {
        Picker(selection: options.style) {
            ForEach(ClockStyle.allCases, id: \.self) { style in
                Text(verbatim: WidgetTemplate.title(style)).tag(style)
            }
        } label: {
            Text("widget.style", bundle: .docky)
        }
        Picker(selection: options.uses24Hour) {
            Text("clock.hours.system", bundle: .docky).tag(Bool?.none)
            Text("clock.hours.24", bundle: .docky).tag(Bool?.some(true))
            Text("clock.hours.12", bundle: .docky).tag(Bool?.some(false))
        } label: {
            Text("clock.hours", bundle: .docky)
        }
        Toggle(isOn: options.showsDate) {
            Text("clock.showDate", bundle: .docky)
        }
        .disabled(!options.wrappedValue.style.supportsDate)
        Picker(selection: options.timeZone) {
            Text("clock.timeZone.system", bundle: .docky).tag(String?.none)
            ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { identifier in
                Text(verbatim: identifier.replacingOccurrences(of: "_", with: " "))
                    .tag(String?.some(identifier))
            }
        } label: {
            Text("clock.timeZone", bundle: .docky)
        }
    }
}

private struct SystemEditor: View {
    let options: Binding<SystemOptions>

    var body: some View {
        Picker(selection: options.metric) {
            ForEach(SystemMetric.allCases, id: \.self) { metric in
                Text(verbatim: SystemWidgetView.title(metric)).tag(metric)
            }
        } label: {
            Text("system.metric", bundle: .docky)
        }
        Picker(selection: options.style) {
            ForEach(SystemStyle.allCases, id: \.self) { style in
                Text(verbatim: WidgetTemplate.title(style)).tag(style)
            }
        } label: {
            Text("widget.style", bundle: .docky)
        }
        if options.wrappedValue.metric == .temperature {
            Text("system.thermal.hint", bundle: .docky).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct MusicEditor: View {
    let options: Binding<MusicOptions>

    var body: some View {
        Picker(selection: options.style) {
            ForEach(MusicStyle.allCases, id: \.self) { style in
                Text(verbatim: WidgetTemplate.title(style)).tag(style)
            }
        } label: {
            Text("widget.style", bundle: .docky)
        }
        Text("music.editor.hint", bundle: .docky).font(.caption).foregroundStyle(.secondary)
    }
}

private struct CalendarEditor: View {
    let options: Binding<CalendarOptions>
    let service: CalendarService

    var body: some View {
        Picker(selection: options.style) {
            ForEach(CalendarStyle.allCases, id: \.self) { style in
                Text(verbatim: WidgetTemplate.title(style)).tag(style)
            }
        } label: {
            Text("widget.style", bundle: .docky)
        }
        if options.wrappedValue.style == .dots {
            Picker(selection: options.dots) {
                Text("calendar.dots.month", bundle: .docky).tag(DotsRange.month)
                Text("calendar.dots.year", bundle: .docky).tag(DotsRange.year)
            } label: {
                Text("calendar.dots", bundle: .docky)
            }
        }
        if options.wrappedValue.style.needsEvents {
            Section {
                if service.access == .granted {
                    ForEach(service.calendars) { calendar in
                        Toggle(isOn: shown(calendar.id)) {
                            Label {
                                Text(verbatim: calendar.title)
                                Text(verbatim: calendar.account)
                            } icon: {
                                Circle().fill(Color(calendar.color)).frame(width: 10, height: 10)
                            }
                        }
                    }
                } else {
                    Text("calendar.permission", bundle: .docky).foregroundStyle(.secondary)
                    Button { service.requestAccess() } label: {
                        Text(service.access == .denied ? "calendar.openSettings" : "calendar.grant", bundle: .docky)
                    }
                }
            } header: {
                Text("calendar.calendars", bundle: .docky)
            }
            .onAppear { service.refresh(force: true) }
        }
    }

    private func shown(_ id: String) -> Binding<Bool> {
        Binding(
            get: { !options.wrappedValue.hiddenCalendars.contains(id) },
            set: { visible in
                if visible {
                    options.wrappedValue.hiddenCalendars.remove(id)
                } else {
                    options.wrappedValue.hiddenCalendars.insert(id)
                }
            }
        )
    }
}

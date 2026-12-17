import DockyCore
import Observation
import SwiftUI

/// Die Haltestellensuche im Bearbeiten-Fenster.
@MainActor @Observable
final class StopSearch {
    var query = ""
    private(set) var results: [TransitStop] = []
    private(set) var message: String.LocalizationValue?
    @ObservationIgnored private var task: Task<Void, Never>?

    /// Nach so vielen Zeichen wird beim Tippen von selbst gesucht.
    static let typingMinimum = 3

    func run(with service: TransitService) {
        start(with: service, delay: nil)
    }

    /// Sucht nach einer Tipppause; jede weitere Eingabe verwirft die vorige Suche.
    func queryChanged(with service: TransitService) {
        guard query.trimmingCharacters(in: .whitespaces).count >= Self.typingMinimum else {
            task?.cancel()
            // Die verworfene Suche meldet sich nicht mehr.
            message = nil
            return
        }
        start(with: service, delay: .milliseconds(400))
    }

    private func start(with service: TransitService, delay: Duration?) {
        let query = query.trimmingCharacters(in: .whitespaces)
        task?.cancel()
        guard query.count >= 2 else {
            message = nil
            return
        }
        message = "transit.searching"
        results = []
        task = Task { [weak self] in
            do {
                if let delay {
                    try await Task.sleep(for: delay)
                }
                let stops = try await service.search(query)
                guard !Task.isCancelled else { return }
                self?.results = stops
                self?.message = stops.isEmpty ? "transit.noResults" : nil
            } catch {
                guard !Task.isCancelled else { return }
                self?.message = "transit.searchFailed"
            }
        }
    }
}

struct TransitEditor: View {
    let options: Binding<TransitOptions>
    let service: TransitService
    @Bindable var search: StopSearch

    var body: some View {
        Picker(selection: options.style) {
            ForEach(TransitStyle.allCases, id: \.self) { style in
                Text(verbatim: WidgetTemplate.title(style)).tag(style)
            }
        } label: {
            Text("widget.style", bundle: .docky)
        }
        stopSection
        Stepper(value: options.walkMinutes, in: TransitOptions.walkRange) {
            LabeledContent {
                Text("transit.minutes \(options.wrappedValue.walkMinutes)", bundle: .docky)
            } label: {
                Text("transit.walk", bundle: .docky)
            }
        }
        if let stop = options.wrappedValue.stop {
            let board = service.board(for: stop)
            routeSection(board?.availableRoutes ?? [])
            if !options.wrappedValue.lines.isEmpty || !options.wrappedValue.directions.isEmpty {
                legacySection(board)
            }
            if board == nil {
                Group {
                    if service.failed.contains(stop.cacheKey) {
                        Text("transit.unavailable", bundle: .docky)
                    } else {
                        Text("transit.filter.waiting", bundle: .docky)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var stopSection: some View {
        Section {
            LabeledContent {
                Text(verbatim: options.wrappedValue.stop.map {
                    [$0.name, $0.place].filter { !$0.isEmpty }.joined(separator: ", ")
                } ?? "–")
            } label: {
                Text("transit.stop", bundle: .docky)
            }
            HStack {
                TextField(String(localized: "transit.search", bundle: .docky), text: $search.query)
                    .onSubmit { search.run(with: service) }
                    .onChange(of: search.query) { search.queryChanged(with: service) }
                    .labelsHidden()
                Button {
                    search.run(with: service)
                } label: {
                    Text("transit.searchButton", bundle: .docky)
                }
            }
            if let message = search.message {
                Text(String(localized: message, bundle: .docky)).foregroundStyle(.secondary)
            }
            ForEach(search.results, id: \.id) { found in
                Button {
                    options.wrappedValue.choose(found)
                    service.refresh([found])
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(verbatim: found.name)
                            Text(verbatim: found.place).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if options.wrappedValue.stop?.id == found.id { Image(systemName: "checkmark") }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } footer: {
            Text("transit.privacy", bundle: .docky)
        }
    }

    /// Linien mit Ziel zum Ankreuzen; ohne Kreuz erscheinen alle Abfahrten.
    private func routeSection(_ available: [TransitRoute]) -> some View {
        let chosen = options.wrappedValue.routes
        let choices = TransitBoard.sorted(Set(available + chosen))
        return Section {
            ForEach(choices, id: \.self) { route in
                Toggle(isOn: Binding(
                    get: { options.wrappedValue.routes.contains(route) },
                    set: { _ in options.wrappedValue.toggle(route) }
                )) {
                    HStack {
                        Text(verbatim: route.line).bold()
                        Text(verbatim: "→ \(route.direction)")
                    }
                }
            }
            if !chosen.isEmpty {
                Button {
                    options.wrappedValue.routes = []
                } label: {
                    Text("transit.routes.all", bundle: .docky)
                }
            }
        } header: {
            Text("transit.routes", bundle: .docky)
        } footer: {
            Text(chosen.isEmpty ? "transit.routes.hintAll" : "transit.routes.hint", bundle: .docky)
        }
    }

    /// Filter aus früheren Versionen; sie wirken weiter und lassen sich hier aufheben.
    private func legacySection(_ board: TransitBoard?) -> some View {
        Section {
            filterRows(options.lines, available: board?.availableLines ?? [])
            filterRows(options.directions, available: board?.availableDirections ?? [])
            Button {
                options.wrappedValue.lines = []
                options.wrappedValue.directions = []
            } label: {
                Text("transit.legacy.reset", bundle: .docky)
            }
        } header: {
            Text("transit.legacy", bundle: .docky)
        }
    }

    @ViewBuilder private func filterRows(
        _ selection: Binding<[String]>, available: [String]
    ) -> some View {
        let choices = TransitFilter.choices(selection: selection.wrappedValue, available: available)
        ForEach(choices, id: \.self) { value in
            Toggle(isOn: Binding(
                get: { TransitFilter.isOn(value, selection: selection.wrappedValue) },
                set: {
                    selection.wrappedValue = TransitFilter.toggled(
                        value, isOn: $0, selection: selection.wrappedValue, available: available
                    )
                }
            )) {
                Text(verbatim: value)
            }
        }
    }
}

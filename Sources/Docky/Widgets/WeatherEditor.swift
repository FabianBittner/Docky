import DockyCore
import Observation
import SwiftUI

/// Die Ortssuche im Bearbeiten-Fenster.
@MainActor @Observable
final class PlaceSearch {
    var query = ""
    private(set) var results: [WeatherPlace] = []
    private(set) var message: String.LocalizationValue?
    @ObservationIgnored private var task: Task<Void, Never>?

    func run(with service: WeatherService) {
        let query = query.trimmingCharacters(in: .whitespaces)
        task?.cancel()
        guard query.count >= 2 else {
            // Die verworfene Suche meldet sich nicht mehr.
            message = nil
            return
        }
        message = "weather.searching"
        results = []
        task = Task { [weak self] in
            do {
                let places = try await service.search(query)
                guard !Task.isCancelled else { return }
                self?.results = places
                self?.message = places.isEmpty ? "weather.noResults" : nil
            } catch {
                guard !Task.isCancelled else { return }
                self?.message = "weather.searchFailed"
            }
        }
    }
}

struct WeatherEditor: View {
    let options: Binding<WeatherOptions>
    let service: WeatherService
    @Bindable var search: PlaceSearch

    var body: some View {
        Picker(selection: options.style) {
            ForEach(WeatherStyle.allCases, id: \.self) { style in
                Text(verbatim: WidgetTemplate.title(style)).tag(style)
            }
        } label: {
            Text("widget.style", bundle: .docky)
        }
        Picker(selection: options.usesFahrenheit) {
            Text("clock.hours.system", bundle: .docky).tag(Bool?.none)
            Text(verbatim: "°C").tag(Bool?.some(false))
            Text(verbatim: "°F").tag(Bool?.some(true))
        } label: {
            Text("weather.unit", bundle: .docky)
        }
        WeatherPlacePicker(place: options.place, service: service, search: search)
    }
}

/// Ortssuche samt gewähltem Ort.
struct WeatherPlacePicker: View {
    let place: Binding<WeatherPlace?>
    let service: WeatherService
    @Bindable var search: PlaceSearch
    /// Ohne Wetter wird nur nach dem Ort gesucht.
    var loadsWeather = true
    var privacy: LocalizedStringKey = "weather.privacy"

    var body: some View {
        Section {
            LabeledContent {
                Text(verbatim: place.wrappedValue.map { [$0.name, $0.region].filter { !$0.isEmpty }.joined(separator: ", ") } ?? "–")
            } label: {
                Text("weather.place", bundle: .docky)
            }
            HStack {
                TextField(String(localized: "weather.search", bundle: .docky), text: $search.query)
                    .onSubmit { search.run(with: service) }
                    .labelsHidden()
                Button {
                    search.run(with: service)
                } label: {
                    Text("weather.searchButton", bundle: .docky)
                }
            }
            if let message = search.message {
                Text(String(localized: message, bundle: .docky)).foregroundStyle(.secondary)
            }
            ForEach(search.results, id: \.self) { found in
                Button {
                    self.place.wrappedValue = found
                    if loadsWeather { service.refresh([found]) }
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(verbatim: found.name)
                            Text(verbatim: found.region).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if place.wrappedValue == found { Image(systemName: "checkmark") }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } footer: {
            Text(privacy, bundle: .docky)
        }
    }
}

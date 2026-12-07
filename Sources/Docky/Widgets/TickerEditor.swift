import DockyCore
import Observation
import SwiftUI

/// Eingaben, Prüfstatus und Meldungen des Kurs-Widgets im Bearbeiten-Fenster; kein `@State`,
/// siehe CLAUDE.md.
@MainActor @Observable
final class TickerEditorState {
    var kind = TickerAssetKind.crypto
    var symbol = ""
    private(set) var message: String.LocalizationValue?
    private(set) var isChecking = false

    var keyInput = ""
    var secretInput = ""
    private(set) var keyMessage: String.LocalizationValue?

    /// Prüft das Symbol einmal beim Anbieter und fügt es dann hinzu.
    func add(to options: Binding<TickerOptions>, service: TickerService) {
        guard !isChecking else { return }
        guard let asset = TickerAsset(kind: kind, symbol: symbol) else {
            message = "ticker.add.invalid"
            return
        }
        if options.wrappedValue.assets.contains(where: { $0.id == asset.id }) {
            message = "ticker.add.duplicate"
            return
        }
        if options.wrappedValue.isFull {
            message = "ticker.add.full"
            return
        }
        isChecking = true
        message = "ticker.add.checking"
        let currency = options.wrappedValue.currency
        Task {
            let result = await service.check(asset, currency: currency)
            isChecking = false
            switch result {
            case .found:
                options.wrappedValue.add(asset)
                symbol = ""
                message = nil
            case .notFound: message = "ticker.notFound"
            case .unavailable: message = "ticker.unavailable"
            }
        }
    }

    /// Prüft die Eingaben und legt sie im Schlüsselbund ab. Danach sind die Felder leer.
    func saveKey(with service: TickerService) {
        guard let credentials = KrakenCredentials(key: keyInput, secret: secretInput) else {
            keyMessage = "ticker.key.invalidInput"
            return
        }
        keyInput = ""
        secretInput = ""
        keyMessage = nil
        Task {
            if !(await service.save(credentials: credentials)) { keyMessage = "ticker.key.saveFailed" }
        }
    }

    func deleteKey(with service: TickerService) {
        keyInput = ""
        secretInput = ""
        keyMessage = nil
        Task {
            await service.deleteCredentials()
            if service.storeFailed { keyMessage = "ticker.key.deleteFailed" }
        }
    }
}

struct TickerEditor: View {
    let options: Binding<TickerOptions>
    let model: AppModel
    @Bindable var state: TickerEditorState

    var body: some View {
        let current = options.wrappedValue
        let service = model.widgets.ticker
        Picker(selection: options.style) {
            ForEach(TickerStyle.allCases, id: \.self) { style in
                Text(verbatim: WidgetTemplate.title(style)).tag(style)
            }
        } label: {
            Text("widget.style", bundle: .docky)
        }
        Picker(selection: options.currency) {
            ForEach(TickerCurrency.allCases, id: \.self) { currency in
                Text(verbatim: currency.code).tag(currency)
            }
        } label: {
            Text("ticker.currency", bundle: .docky)
        }
        Section {
            ForEach(current.assets) { asset in
                LabeledContent {
                    HStack(spacing: 6) {
                        Button { options.wrappedValue.move(asset, by: -1) } label: { Image(systemName: "chevron.up") }
                            .accessibilityLabel(Text("ticker.up", bundle: .docky))
                            .disabled(asset == current.assets.first)
                        Button { options.wrappedValue.move(asset, by: 1) } label: { Image(systemName: "chevron.down") }
                            .accessibilityLabel(Text("ticker.down", bundle: .docky))
                            .disabled(asset == current.assets.last)
                        Button { options.wrappedValue.remove(asset) } label: { Image(systemName: "minus.circle") }
                            .accessibilityLabel(Text("ticker.remove", bundle: .docky))
                    }
                    .buttonStyle(.borderless)
                } label: {
                    Text(verbatim: asset.name)
                    Text(asset.kind == .crypto ? "ticker.kind.crypto" : "ticker.kind.stock", bundle: .docky)
                }
            }
            HStack {
                Picker(selection: $state.kind) {
                    Text("ticker.kind.crypto", bundle: .docky).tag(TickerAssetKind.crypto)
                    Text("ticker.kind.stock", bundle: .docky).tag(TickerAssetKind.stock)
                } label: {
                    Text("ticker.kind", bundle: .docky)
                }
                .labelsHidden()
                .fixedSize()
                TextField(String(localized: "ticker.symbol", bundle: .docky), text: $state.symbol)
                    .onSubmit { state.add(to: options, service: service) }
                    .labelsHidden()
                Button { state.add(to: options, service: service) } label: { Text("panel.add", bundle: .docky) }
                    .disabled(state.isChecking || state.symbol.isEmpty)
            }
            if let message = state.message {
                Text(String(localized: message, bundle: .docky)).foregroundStyle(.secondary)
            }
        } header: {
            Text("ticker.list", bundle: .docky)
        } footer: {
            Text("ticker.list.hint \(TickerOptions.maxAssets)", bundle: .docky)
        }
        portfolio(current, service: service)
    }

    @ViewBuilder private func portfolio(_ current: TickerOptions, service: TickerService) -> some View {
        Section {
            Toggle(isOn: options.showsPortfolio) { Text("ticker.showsPortfolio", bundle: .docky) }
            Toggle(isOn: options.hidesAmounts) { Text("ticker.hidesAmounts", bundle: .docky) }
            if current.showsPortfolio {
                LabeledContent {
                    Text(verbatim: status(service))
                } label: {
                    Text("ticker.key.status", bundle: .docky)
                }
                if service.tokenState == .locked || service.tokenState == .unread {
                    Button { service.readCredentials(allowsInteraction: true) } label: {
                        Text(service.tokenState == .locked ? "ticker.key.allow" : "ticker.key.read", bundle: .docky)
                    }
                }
                // Der Schlüssel erscheint nie wieder; die Felder dienen nur der Eingabe.
                TextField(String(localized: "ticker.key.field", bundle: .docky), text: $state.keyInput)
                    .autocorrectionDisabled()
                SecureField(String(localized: "ticker.secret.field", bundle: .docky), text: $state.secretInput)
                    .onSubmit { state.saveKey(with: service) }
                HStack {
                    Button { state.saveKey(with: service) } label: {
                        Text(service.tokenState == .available ? "ticker.key.replace" : "ticker.key.save", bundle: .docky)
                    }
                    .disabled(state.keyInput.isEmpty || state.secretInput.isEmpty)
                    Spacer()
                    Button(role: .destructive) { state.deleteKey(with: service) } label: {
                        Text("ticker.key.delete", bundle: .docky)
                    }
                    .disabled(service.tokenState == .missing)
                }
                if let message = state.keyMessage {
                    Text(String(localized: message, bundle: .docky)).foregroundStyle(.red)
                }
                if let problem = service.portfolioProblem {
                    Text(verbatim: TickerWidgetView.message(problem)).foregroundStyle(.red)
                }
            }
        } header: {
            Text("ticker.portfolio", bundle: .docky)
        } footer: {
            if current.showsPortfolio {
                Text("ticker.key.hint", bundle: .docky)
            } else {
                Text("ticker.portfolio.hint", bundle: .docky)
            }
        }
    }

    private func status(_ service: TickerService) -> String {
        let key: String.LocalizationValue = switch service.tokenState {
        case .unread: "ticker.status.unread"
        case .missing: "ticker.status.missing"
        case .locked: "ticker.status.locked"
        case .available: "ticker.status.saved"
        }
        return String(localized: key, bundle: .docky)
    }
}

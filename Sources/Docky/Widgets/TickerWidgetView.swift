import DockyCore
import SwiftUI

extension TickerQuote {
    /// Beispielwerte für Vorschau und Galerie; nichts davon stammt aus dem Netz.
    static func sample(_ symbol: String, currency: TickerCurrency, now: Date) -> TickerQuote {
        // Ein glatter Verlauf, der am Ende beim Kurs ankommt.
        func history(_ base: Double, _ phase: Double) -> [TickerPoint] {
            (0..<24).map { index in
                let t = Double(index)
                let close = base * (1 + 0.012 * sin(t / 3.2 + phase) + 0.0006 * t)
                return TickerPoint(low: close * 0.992, high: close * 1.008, close: close)
            }
        }
        let table: [String: (Double, Double)] = [
            "XBT": (95_213, 93_480), "ETH": (3_184.5, 3_221.1), "AAPL": (231.4, 228.9),
            "SAP.DE": (248.7, 251.2),
        ]
        let (price, previous) = table[symbol] ?? (100, 99)
        let rate = currency == .usd ? 1.08 : 1
        let points = history(price, Double(symbol.count))
        return TickerQuote(
            price: price * rate, currency: currency.code, previous: previous * rate,
            history: points.map { TickerPoint(low: $0.low * rate, high: $0.high * rate, close: $0.close * rate) },
            marketTime: now, fetched: now, source: symbol == "XBT" || symbol == "ETH" ? .kraken : .yahoo
        )
    }

    static let sampleAssets: [TickerAsset] = [
        TickerAsset(kind: .crypto, symbol: "BTC"), TickerAsset(kind: .crypto, symbol: "ETH"),
        TickerAsset(kind: .stock, symbol: "AAPL"), TickerAsset(kind: .stock, symbol: "SAP.DE"),
    ].compactMap { $0 }
}

/// Was eine Zeile zeigt.
private struct TickerRow: Identifiable {
    enum Content {
        case quote(TickerQuote, isOutdated: Bool)
        /// Ein Wert ohne Verlauf, etwa das Depot.
        case value(String, note: String?)
        case message(String, isSignal: Bool)
    }

    let id: String
    let name: String
    let content: Content
    /// Währung, wenn sie nicht der gewählten entspricht.
    var currencyNote: String?
}

struct TickerWidgetView: View {
    let options: TickerOptions
    let size: CGFloat
    /// `nil` in der Vorschau.
    let service: TickerService?
    let isActive: Bool
    let design: WidgetDesign

    var body: some View {
        // „Stand“ läuft zwischen den Abrufen weiter, aber nur bei sichtbarem Widget.
        if isActive, service != nil {
            TimelineView(.periodic(from: .now, by: 30)) { _ in state(now: Date()) }
        } else {
            state(now: Date())
        }
    }

    @ViewBuilder private func state(now: Date) -> some View {
        if options.assets.isEmpty && !options.showsPortfolio && service != nil {
            notice("chart.line.uptrend.xyaxis", String(localized: "ticker.choose", bundle: .docky))
        } else {
            content(rows(now: now), now: now)
        }
    }

    // MARK: - Zeilen

    private func rows(now: Date) -> [TickerRow] {
        var rows: [TickerRow] = []
        if options.showsPortfolio { rows.append(portfolioRow(now: now)) }
        let assets = service == nil && options.assets.isEmpty ? TickerQuote.sampleAssets : options.assets
        rows += assets.map { row($0, now: now) }
        return Array(rows.prefix(options.style.rows))
    }

    private func row(_ asset: TickerAsset, now: Date) -> TickerRow {
        let currency = options.currency
        guard let service else {
            return TickerRow(
                id: asset.id, name: asset.name,
                content: .quote(.sample(asset.symbol, currency: currency, now: now), isOutdated: false)
            )
        }
        if let quote = service.quote(for: asset, currency: currency) {
            let outdated = Signal.ticker(quote, failed: service.isFailed(asset, currency: currency), now: now)
            var row = TickerRow(id: asset.id, name: asset.name, content: .quote(quote, isOutdated: outdated))
            // Fehlt der Devisenkurs, bleibt die Originalwährung stehen und wird benannt.
            if quote.currency.uppercased() != currency.code { row.currencyNote = quote.currency }
            return row
        }
        let message: TickerRow.Content
        if service.isNotFound(asset, currency: currency) {
            message = .message(String(localized: "ticker.notFound", bundle: .docky), isSignal: false)
        } else if service.isFailed(asset, currency: currency) {
            message = .message(String(localized: "ticker.unavailable", bundle: .docky), isSignal: true)
        } else {
            message = .message(String(localized: "ticker.loading", bundle: .docky), isSignal: false)
        }
        return TickerRow(id: asset.id, name: asset.name, content: message)
    }

    private func portfolioRow(now: Date) -> TickerRow {
        let name = String(localized: "ticker.portfolio", bundle: .docky)
        let hidden = options.hidesAmounts
        guard let service else {
            let sample = TickerFormat.price(12_345.67, currency: options.currency.code, hidden: hidden)
            return TickerRow(id: "portfolio", name: name, content: .value(sample, note: nil))
        }
        if let valuation = service.valuation(currency: options.currency) {
            let total = TickerFormat.price(valuation.total, currency: options.currency.code, hidden: hidden)
            let note = valuation.isIncomplete ? String(localized: "ticker.incomplete", bundle: .docky) : nil
            return TickerRow(id: "portfolio", name: name, content: .value(total, note: note))
        }
        let (text, isSignal): (String, Bool) = switch (service.tokenState, service.portfolioProblem) {
        case (.missing, _): (String(localized: "ticker.portfolio.noKey", bundle: .docky), false)
        case (.locked, _): (String(localized: "ticker.portfolio.locked", bundle: .docky), false)
        case let (_, problem?): (Self.message(problem), true)
        default: (String(localized: "ticker.loading", bundle: .docky), false)
        }
        return TickerRow(id: "portfolio", name: name, content: .message(text, isSignal: isSignal))
    }

    static func message(_ problem: KrakenError) -> String {
        switch problem {
        case .invalidKey: String(localized: "ticker.key.invalid", bundle: .docky)
        case .permissionDenied: String(localized: "ticker.key.permission", bundle: .docky)
        case .invalidNonce: String(localized: "ticker.key.nonce", bundle: .docky)
        case .rateLimited: String(localized: "ticker.key.rateLimited", bundle: .docky)
        case .unavailable: String(localized: "ticker.unavailable", bundle: .docky)
        }
    }

    // MARK: - Aufbau

    private func notice(_ symbol: String, _ message: String) -> some View {
        VStack(spacing: size * 0.06) {
            Image(systemName: symbol).font(.system(size: size * 0.28))
            label(message)
        }
        .padding(.horizontal, size * 0.08)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func content(_ rows: [TickerRow], now: Date) -> some View {
        Group {
            switch options.style {
            case .small:
                if let first = rows.first { single(first) }
            case .wide:
                VStack(spacing: size * 0.02) {
                    ForEach(rows) { line($0) }
                }
            }
        }
        .padding(.horizontal, size * 0.14)
        .padding(.vertical, options.style == .small ? size * 0.1 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken(rows)))
    }

    /// Klein: Name, groß der Kurs, darunter die Änderung und der Verlauf.
    @ViewBuilder private func single(_ row: TickerRow) -> some View {
        VStack(alignment: .leading, spacing: size * 0.02) {
            label(title(row))
            switch row.content {
            case let .quote(quote, outdated):
                digits(
                    TickerFormat.price(quote.price, currency: quote.currency), role: .value,
                    color: outdated ? .signal : .ink
                )
                if outdated {
                    HStack(spacing: size * 0.04) {
                        Image(systemName: "clock.badge.exclamationmark")
                            .font(.system(size: size * 0.12))
                            .foregroundStyle(style(.signal))
                        label(Self.stand(quote), color: .signal)
                    }
                } else {
                    change(quote)
                }
                Spacer(minLength: 0)
                band(quote, count: 20, outdated: outdated).frame(height: size * 0.2)
            case let .value(text, note):
                digits(text, role: .value)
                if let note { label(note, color: .secondaryInk) }
                Spacer(minLength: 0)
            case let .message(text, isSignal):
                Spacer(minLength: 0)
                label(text, color: isSignal ? .signal : .secondaryInk)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Breit: eine Zeile der Liste.
    private func line(_ row: TickerRow) -> some View {
        HStack(spacing: size * 0.06) {
            label(title(row), color: .ink)
                .frame(width: size * 0.5, alignment: .leading)
            switch row.content {
            case let .quote(quote, outdated):
                band(quote, count: 24, outdated: outdated)
                    .frame(width: size * 0.55, height: size * 0.19)
                Spacer(minLength: 0)
                digits(
                    TickerFormat.price(quote.price, currency: quote.currency), role: .caption,
                    color: outdated ? .signal : .ink
                )
                .frame(minWidth: size * 0.85, alignment: .trailing)
                if outdated {
                    label(Self.stand(quote), color: .signal)
                        .frame(width: size * 0.72, alignment: .trailing)
                } else {
                    change(quote).frame(width: size * 0.72, alignment: .trailing)
                }
            case let .value(text, note):
                Spacer(minLength: 0)
                if let note { label(note, color: .secondaryInk) }
                digits(text, role: .caption)
            case let .message(text, isSignal):
                Spacer(minLength: 0)
                label(text, color: isSignal ? .signal : .secondaryInk)
            }
        }
        .frame(height: size * 0.27)
    }

    private func title(_ row: TickerRow) -> String {
        guard let note = row.currencyNote, options.style == .small else { return row.name }
        return "\(row.name) · \(note)"
    }

    // MARK: - Bausteine

    @ViewBuilder private func change(_ quote: TickerQuote) -> some View {
        if let fraction = quote.changeFraction {
            let text = TickerFormat.percent(fraction)
            let arrow = TickerFormat.arrow(fraction)
            HStack(spacing: size * 0.02) {
                Text(verbatim: arrow)
                    .font(.system(size: size * 0.11))
                    .foregroundStyle(changeStyle(fraction))
                if design == .classic {
                    Text(verbatim: text)
                        .font(.system(size: size * 0.15, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(changeStyle(fraction))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                } else {
                    InstrumentDigits(text, tile: size, role: .label, weight: .bold)
                }
            }
        } else {
            label("–")
        }
    }

    /// Klassisch grün und rot, in „Instrument“ nur Tinte.
    private func changeStyle(_ fraction: Double) -> AnyShapeStyle {
        guard design == .classic else { return AnyShapeStyle(.instrument(.ink)) }
        if (fraction * 10_000).rounded() == 0 { return AnyShapeStyle(.primary.opacity(0.65)) }
        return AnyShapeStyle(fraction > 0 ? Color.green : Color.red)
    }

    @ViewBuilder private func band(_ quote: TickerQuote, count: Int, outdated: Bool) -> some View {
        let points = TickerPoint.condensed(quote.history, count: count)
        if points.isEmpty {
            Color.clear
        } else if design == .classic {
            Sparkline(
                values: points.map(\.close),
                color: (quote.changeFraction ?? 0) >= 0 ? .green : .red
            )
            .opacity(outdated ? 0.5 : 1)
        } else {
            TickerBand(
                spans: DockyCore.TickerBand.spans(points.map { (low: $0.low, high: $0.high) }),
                color: outdated ? .signal : .ink, maxBarWidth: size * 0.08
            )
        }
    }

    /// Beschriftung im gewählten Design.
    @ViewBuilder private func label(_ text: String, color: ColorRole = .secondaryInk) -> some View {
        switch design {
        case .classic:
            Text(verbatim: text)
                .font(.system(size: size * 0.15, weight: .semibold, design: .rounded))
                .foregroundStyle(style(color))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        case .instrument:
            InstrumentLabel(text, tile: size, color: color)
        }
    }

    @ViewBuilder private func digits(_ text: String, role: TypeRole, color: ColorRole = .ink) -> some View {
        switch design {
        case .classic:
            Text(verbatim: text)
                .font(.system(size: role.size(tile: size) * (role == .value ? 0.78 : 1), weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(style(color))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        case .instrument:
            InstrumentDigits(text, tile: size, role: role, weight: .bold, color: color)
        }
    }

    /// Klassisch ist die Warnfarbe Orange, sonst gelten die Rollen der Designsprache.
    private func style(_ role: ColorRole) -> AnyShapeStyle {
        guard design == .classic else { return AnyShapeStyle(.instrument(role)) }
        return switch role {
        case .signal: AnyShapeStyle(.orange)
        case .secondaryInk: AnyShapeStyle(.primary.opacity(0.65))
        default: AnyShapeStyle(.primary)
        }
    }

    static func stand(_ quote: TickerQuote) -> String {
        let time = quote.fetched.formatted(date: .omitted, time: .shortened)
        return String(localized: "ticker.updated \(time)", bundle: .docky)
    }

    private func spoken(_ rows: [TickerRow]) -> String {
        rows.map { row in
            switch row.content {
            case let .quote(quote, outdated):
                var parts = [row.name, TickerFormat.price(quote.price, currency: quote.currency)]
                if let fraction = quote.changeFraction { parts.append(TickerFormat.percent(fraction)) }
                if outdated { parts.append(Self.stand(quote)) }
                return parts.joined(separator: ", ")
            case let .value(text, note):
                // Beträge des Depots sind schon maskiert, wenn sie verborgen sind.
                return [row.name, text, note].compactMap { $0 }.joined(separator: ", ")
            case let .message(text, _):
                return "\(row.name), \(text)"
            }
        }
        .joined(separator: ". ")
    }
}

/// Der Verlauf als Linie im klassischen Design.
private struct Sparkline: View {
    let values: [Double]
    let color: Color

    var body: some View {
        Canvas { context, size in
            guard values.count > 1, let low = values.min(), let high = values.max() else { return }
            let range = high > low ? high - low : 1
            var path = Path()
            for (index, value) in values.enumerated() {
                let point = CGPoint(
                    x: size.width * CGFloat(index) / CGFloat(values.count - 1),
                    y: size.height * (1 - CGFloat((value - low) / range) * 0.9 - 0.05)
                )
                index == 0 ? path.move(to: point) : path.addLine(to: point)
            }
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        }
    }
}

/// Die ganze Liste beim Darüberfahren.
struct TickerDetails: View {
    let options: TickerOptions
    let service: TickerService
    let design: WidgetDesign

    var body: some View {
        let now = Date()
        let currency = options.currency
        VStack(alignment: .leading, spacing: 10) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                ForEach(options.assets) { asset in
                    row(asset, now: now)
                }
            }
            if let valuation = options.showsPortfolio ? service.valuation(currency: currency) : nil {
                Divider()
                portfolio(valuation)
            }
            VStack(alignment: .leading, spacing: 2) {
                if options.assets.contains(where: { $0.kind == .crypto }) {
                    Text("ticker.basis.crypto", bundle: .docky)
                }
                if options.assets.contains(where: { $0.kind == .stock }) {
                    Text("ticker.basis.stock", bundle: .docky)
                }
                Text("ticker.source", bundle: .docky)
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .monospacedDigit()
        .padding(16)
        .fixedSize()
    }

    private func row(_ asset: TickerAsset, now: Date) -> some View {
        let currency = options.currency
        let quote = service.quote(for: asset, currency: currency)
        return GridRow {
            Text(verbatim: asset.name).bold()
            if let quote {
                let outdated = Signal.ticker(quote, failed: service.isFailed(asset, currency: currency), now: now)
                Text(verbatim: TickerFormat.price(quote.price, currency: quote.currency))
                    .foregroundStyle(outdated ? Color.orange : Color.primary)
                    .gridColumnAlignment(.trailing)
                Text(verbatim: quote.changeFraction.map {
                    TickerFormat.arrow($0) + " " + TickerFormat.percent($0)
                } ?? "–")
                .gridColumnAlignment(.trailing)
                Text(verbatim: quote.marketTime.map {
                    $0.formatted(date: .omitted, time: .shortened)
                } ?? "")
                .foregroundStyle(.secondary)
                Text(verbatim: outdated ? TickerWidgetView.stand(quote) : "")
                    .foregroundStyle(Color.orange)
            } else if service.isNotFound(asset, currency: currency) {
                Text("ticker.notFound", bundle: .docky).foregroundStyle(.secondary).gridCellColumns(4)
            } else {
                Text(service.isFailed(asset, currency: currency) ? "ticker.unavailable" : "ticker.loading", bundle: .docky)
                    .foregroundStyle(.secondary).gridCellColumns(4)
            }
        }
    }

    /// Bei verborgenen Beträgen nur Name und Anteil.
    private func portfolio(_ valuation: KrakenValuation) -> some View {
        let hidden = options.hidesAmounts
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("ticker.portfolio", bundle: .docky).font(.headline)
                Spacer(minLength: 16)
                Text(verbatim: TickerFormat.price(valuation.total, currency: valuation.currency.code, hidden: hidden))
                    .bold()
            }
            if valuation.isIncomplete {
                Text("ticker.incomplete.hint", bundle: .docky).font(.caption).foregroundStyle(.secondary)
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 2) {
                ForEach(valuation.positions, id: \.asset) { position in
                    GridRow {
                        Text(verbatim: position.name)
                        if hidden {
                            Text(verbatim: position.share.map { TickerFormat.percent($0, signed: false) } ?? "–")
                                .gridColumnAlignment(.trailing)
                        } else {
                            Text(verbatim: position.amount.formatted(.number.precision(.significantDigits(1...8))))
                                .gridColumnAlignment(.trailing)
                            Text(verbatim: position.value.map {
                                TickerFormat.price($0, currency: valuation.currency.code)
                            } ?? "–")
                            .gridColumnAlignment(.trailing)
                        }
                    }
                }
            }
        }
    }
}

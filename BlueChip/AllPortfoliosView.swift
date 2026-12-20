import SwiftUI
import SwiftData
import Charts
import Combine

// =========================================================================
// MARK: - ALL PORTFOLIOS (vue consolidée, lecture seule)
// =========================================================================
// Lit les positions de chaque portefeuille (sa propre base SwiftData), récupère les cours Yahoo
// en direct et convertit tout dans la devise du portefeuille ouvert. Rien n'est enregistré.

/// Cours Yahoo récupérés en parallèle, hors du fil principal
nonisolated enum AllPortfoliosQuotes {
    struct Quote: Sendable {
        let price: Double
        let currency: String
        let previousClose: Double?
    }

    static func fetch(_ ticker: String) async -> Quote? {
        let clean = ticker.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty,
              let encoded = clean.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(encoded)?interval=1d&range=1d") else { return nil }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        guard let response = try? await URLSession.shared.data(for: request),
              let json = try? JSONSerialization.jsonObject(with: response.0) as? [String: Any],
              let result = ((json["chart"] as? [String: Any])?["result"] as? [[String: Any]])?.first,
              let meta = result["meta"] as? [String: Any],
              let price = (meta["regularMarketPrice"] as? NSNumber)?.doubleValue else { return nil }
        let prev = (meta["previousClose"] as? NSNumber)?.doubleValue ?? (meta["chartPreviousClose"] as? NSNumber)?.doubleValue
        return Quote(price: price, currency: meta["currency"] as? String ?? "EUR", previousClose: prev)
    }

    static func fetchAll(_ tickers: [String]) async -> [String: Quote] {
        await withTaskGroup(of: (String, Quote?).self) { group in
            for t in tickers { group.addTask { (t, await fetch(t)) } }
            var out: [String: Quote] = [:]
            for await (t, q) in group { if let q { out[t] = q } }
            return out
        }
    }
}

struct PortfolioAggregate: Identifiable {
    let id: String
    let name: String
    let isActive: Bool
    var positionsValue: Double = 0
    var invested: Double = 0
    var cash: Double = 0
    var dayChange: Double = 0
    var dividendsNet: Double = 0
    var positionsCount: Int = 0
    var value: Double { positionsValue + cash }
    var pl: Double { positionsValue - invested }
    var plPercent: Double { invested > 0 ? pl / invested : 0 }
}

struct CombinedHolding: Identifiable {
    var id: String { ticker }
    let ticker: String
    var name: String
    var value: Double
    var portfolios: [String]
}

@MainActor
final class AllPortfoliosLoader: ObservableObject {
    @Published var rows: [PortfolioAggregate] = []
    @Published var holdings: [CombinedHolding] = []
    @Published var isLoading = false
    @Published var missingTickers: [String] = []
    @Published var updatedAt: Date? = nil

    private struct Line {
        let ticker: String
        let name: String
        let quantity: Double
        let averageCost: Double
        let storedPrice: Double
        let dividendPerShare: Double
    }

    private struct Snapshot {
        let info: PortfolioInfo
        let lines: [Line]
        let cash: Double
        let currency: String
        let taxRate: Double
    }

    func load(store: PortfolioStore, viewModel vm: PortfolioViewModel?, displayCurrency: String) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        // 1. Positions de chaque portefeuille (le portefeuille ouvert vient du ViewModel)
        var snapshots: [Snapshot] = []
        for p in store.portfolios {
            var positions: [Position] = []
            var cash = 0.0, currency = displayCurrency, tax = 15.0
            if p.id == store.activeID, let vm {
                positions = vm.positions
                cash = vm.availableCash; currency = vm.preferredCurrency; tax = vm.dividendTaxRate
            } else if let c = store.container(for: p.id) {
                let ctx = c.mainContext
                positions = (try? ctx.fetch(FetchDescriptor<Position>())) ?? []
                if let s = try? ctx.fetch(FetchDescriptor<AppSettings>()).first {
                    cash = s.availableCash
                    currency = s.preferredCurrency ?? displayCurrency
                    tax = s.dividendTaxRate ?? 15.0
                }
            }
            let lines = positions.map {
                Line(ticker: $0.ticker.trimmingCharacters(in: .whitespaces).uppercased(),
                     name: $0.companyName, quantity: $0.quantity, averageCost: $0.averageCost,
                     storedPrice: $0.currentPrice, dividendPerShare: $0.annualDividendNet)
            }
            snapshots.append(Snapshot(info: p, lines: lines, cash: cash, currency: currency, taxRate: tax))
        }

        // 2. Cours en direct (un seul appel par ticker, même s'il est dans plusieurs portefeuilles)
        let tickers = Array(Set(snapshots.flatMap { $0.lines.map(\.ticker) })).filter { !$0.isEmpty }
        let quotes = await AllPortfoliosQuotes.fetchAll(tickers)

        // 3. Taux de change vers la devise d'affichage (gère GBp, ZAc...)
        var currencies = Set(quotes.values.map(\.currency))
        snapshots.forEach { currencies.insert($0.currency) }
        let target = CurrencyConverter.normalize(displayCurrency)
        var pairs: [String: String] = [:]   // devise -> symbole Yahoo
        var rates: [String: Double] = [:]
        for code in currencies {
            let n = CurrencyConverter.normalize(code)
            if n.major == target.major { rates[code] = target.divisor / n.divisor } else { pairs[code] = "\(n.major)\(target.major)=X" }
        }
        let fxQuotes = await AllPortfoliosQuotes.fetchAll(Array(Set(pairs.values)))
        for (code, symbol) in pairs {
            let n = CurrencyConverter.normalize(code)
            if let r = fxQuotes[symbol]?.price, r > 0 { rates[code] = r * target.divisor / n.divisor }
        }

        // 4. Agrégats
        var newRows: [PortfolioAggregate] = []
        var merged: [String: CombinedHolding] = [:]
        var missing = Set<String>()
        for snap in snapshots {
            var row = PortfolioAggregate(id: snap.info.id, name: snap.info.name, isActive: snap.info.id == store.activeID)
            row.cash = snap.cash * (rates[snap.currency] ?? 1)
            row.positionsCount = snap.lines.count
            let keep = max(0, 1 - snap.taxRate / 100)
            for line in snap.lines {
                let quote = quotes[line.ticker]
                if quote == nil { missing.insert(line.ticker) }
                let price = quote?.price ?? line.storedPrice
                let fx = rates[quote?.currency ?? snap.currency] ?? 1
                let value = line.quantity * price * fx
                row.positionsValue += value
                row.invested += line.quantity * line.averageCost * fx
                if let prev = quote?.previousClose, prev > 0 { row.dayChange += line.quantity * (price - prev) * fx }
                row.dividendsNet += line.quantity * line.dividendPerShare * fx * keep

                var h = merged[line.ticker] ?? CombinedHolding(ticker: line.ticker, name: line.name, value: 0, portfolios: [])
                h.value += value
                if h.name.isEmpty { h.name = line.name }
                if !h.portfolios.contains(snap.info.name) { h.portfolios.append(snap.info.name) }
                merged[line.ticker] = h
            }
            newRows.append(row)
        }

        rows = newRows
        holdings = merged.values.sorted { $0.value > $1.value }
        missingTickers = missing.sorted()
        updatedAt = Date()
    }
}

struct AllPortfoliosView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = PortfolioStore.shared
    @StateObject private var loader = AllPortfoliosLoader()
    @AppStorage("privacyMode") private var privacyMode = false

    private var vm: PortfolioViewModel? { store.viewModel }
    private var currency: String { vm?.preferredCurrency ?? "EUR" }

    private static let palette: [Color] = [.blue, .green, .orange, .purple, .teal, .pink, .indigo, .yellow, .mint, .red]
    private func color(for id: String) -> Color {
        let i = store.portfolios.firstIndex { $0.id == id } ?? 0
        return Self.palette[i % Self.palette.count]
    }

    private var total: Double { loader.rows.reduce(0) { $0 + $1.value } }
    private var invested: Double { loader.rows.reduce(0) { $0 + $1.invested } }
    private var positionsValue: Double { loader.rows.reduce(0) { $0 + $1.positionsValue } }
    private var pl: Double { positionsValue - invested }
    private var dayChange: Double { loader.rows.reduce(0) { $0 + $1.dayChange } }
    private var cash: Double { loader.rows.reduce(0) { $0 + $1.cash } }
    private var dividends: Double { loader.rows.reduce(0) { $0 + $1.dividendsNet } }

    private func money(_ v: Double, signed: Bool = false) -> String { hzMoney(v, currency, signed: signed, decimals: 2) }
    private func plColor(_ v: Double) -> Color { v >= 0 ? .green : .red }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if loader.rows.isEmpty {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Loading live prices for every portfolio...").font(.callout).foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        summaryCards
                        byPortfolio
                        combinedHoldings
                        if !loader.missingTickers.isEmpty {
                            Text("No live price for \(loader.missingTickers.joined(separator: ", ")): last saved price used.")
                                .font(.caption).foregroundColor(.secondary)
                        }
                    }
                    .padding(24)
                }
            }
        }
        .frame(width: 1040, height: 800)
        .background(Color(NSColor.windowBackgroundColor))
        .task { await reload() }
    }

    private func reload() async {
        await loader.load(store: store, viewModel: vm, displayCurrency: currency)
    }

    // MARK: En-tête

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "square.grid.2x2.fill")
                .font(.title3).foregroundColor(.accentColor)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.12)))
            VStack(alignment: .leading, spacing: 3) {
                Text("All Portfolios").font(.title).fontWeight(.bold)
                HStack(spacing: 6) {
                    Text("\(store.portfolios.count) portfolios · values in \(currency) · live prices")
                    if let at = loader.updatedAt {
                        Text("· updated \(at.formatted(date: .omitted, time: .shortened))")
                    }
                }
                .font(.callout).foregroundColor(.secondary)
                .blur(radius: privacyMode ? 5 : 0)
            }
            Spacer()
            Button { Task { await reload() } } label: {
                if loader.isLoading { ProgressView().controlSize(.small) } else { Label("Refresh", systemImage: "arrow.clockwise") }
            }
            .buttonStyle(.bordered)
            .disabled(loader.isLoading)
            Button(action: { dismiss() }) {
                Image(systemName: "xmark.circle.fill").font(.title2).foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 24).padding(.vertical, 18)
    }

    // MARK: Cartes de synthèse

    private var summaryCards: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: 4), spacing: 16) {
            DashboardCard(title: "Total Value", value: money(total), privacyMode: $privacyMode,
                          explanation: "Value of every position in every portfolio at live prices, plus cash, converted to \(currency).",
                          details: loader.rows.map { HeaderCardDetail(label: $0.name, value: money($0.value)) })
            DashboardCard(title: "Today", value: money(dayChange, signed: true), privacyMode: $privacyMode,
                          explanation: "Change since the previous market close, all portfolios together.",
                          details: loader.rows.map { HeaderCardDetail(label: $0.name, value: money($0.dayChange, signed: true)) })
            DashboardCard(title: "Unrealized P/L", value: money(pl, signed: true), privacyMode: $privacyMode,
                          explanation: "Current value of the positions minus what you paid for them (average price × quantity).",
                          details: loader.rows.map { HeaderCardDetail(label: $0.name, value: money($0.pl, signed: true)) },
                          footer: AnyView(Text(hzPct(invested > 0 ? pl / invested : 0, signed: true))
                                            .font(.caption).fontWeight(.semibold).foregroundColor(plColor(pl))
                                            .blur(radius: privacyMode ? 6 : 0)))
            DashboardCard(title: "Est. Net Dividends / Year", value: money(dividends), privacyMode: $privacyMode,
                          explanation: "Annual dividend per share × quantity, after each portfolio's dividend tax rate.",
                          details: loader.rows.map { HeaderCardDetail(label: $0.name, value: money($0.dividendsNet)) })
            DashboardCard(title: "Invested", value: money(invested), privacyMode: $privacyMode,
                          explanation: "What you paid for the positions you hold today (average price × quantity), all portfolios together.",
                          details: loader.rows.map { HeaderCardDetail(label: $0.name, value: money($0.invested)) })
            DashboardCard(title: "Cash", value: money(cash), privacyMode: $privacyMode,
                          explanation: "Cash available in each portfolio, converted to \(currency).",
                          details: loader.rows.map { HeaderCardDetail(label: $0.name, value: money($0.cash)) })
            DashboardCard(title: "Holdings", value: "\(loader.holdings.count)", privacyMode: $privacyMode,
                          explanation: "Different tickers across all portfolios. A ticker held in two portfolios counts once.",
                          details: loader.rows.map { HeaderCardDetail(label: $0.name, value: "\($0.positionsCount) positions") }
                            + [HeaderCardDetail(label: "Held in several portfolios",
                                                value: "\(loader.holdings.filter { $0.portfolios.count > 1 }.count)")])
            DashboardCard(title: "Yield on Value", value: hzPct(total > 0 ? dividends / total : 0), privacyMode: $privacyMode,
                          explanation: "Estimated net dividends per year divided by the total value.",
                          details: loader.rows.map { HeaderCardDetail(label: $0.name, value: hzPct($0.value > 0 ? $0.dividendsNet / $0.value : 0)) })
        }
    }

    // MARK: Par portefeuille

    private var byPortfolio: some View {
        AllPortfoliosSection(title: "By Portfolio", icon: "briefcase.fill") {
            HStack(alignment: .top, spacing: 28) {
                ZStack {
                    Chart(loader.rows) { row in
                        SectorMark(angle: .value("Value", max(row.value, 0)), innerRadius: .ratio(0.66), angularInset: 1.5)
                            .foregroundStyle(color(for: row.id))
                            .cornerRadius(4)
                    }
                    .chartLegend(.hidden)
                    VStack(spacing: 2) {
                        Text("Total").font(.caption).foregroundColor(.secondary)
                        Text(money(total)).font(.headline).blur(radius: privacyMode ? 6 : 0)
                    }
                }
                .frame(width: 220, height: 220)

                VStack(spacing: 0) {
                    HStack {
                        Text("Portfolio").frame(maxWidth: .infinity, alignment: .leading)
                        Text("Value").frame(width: 120, alignment: .trailing)
                        Text("Weight").frame(width: 64, alignment: .trailing)
                        Text("P/L").frame(width: 170, alignment: .trailing)
                        Text("Today").frame(width: 96, alignment: .trailing)
                        Text("").frame(width: 64)
                    }
                    .font(.caption).fontWeight(.semibold).foregroundColor(.secondary)
                    .padding(.horizontal, 10).padding(.bottom, 8)
                    Divider()
                    ForEach(loader.rows) { row in
                        portfolioRow(row)
                        Divider()
                    }
                }
            }
        }
    }

    private func portfolioRow(_ row: PortfolioAggregate) -> some View {
        HStack {
            HStack(spacing: 8) {
                Circle().fill(color(for: row.id)).frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.name).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.8)
                    Text("\(row.positionsCount) positions").font(.caption).foregroundColor(.secondary)
                        .blur(radius: privacyMode ? 5 : 0)
                }
                if row.isActive {
                    Text("Open").font(.caption2).fontWeight(.semibold)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.accentColor.opacity(0.12))).foregroundColor(.accentColor)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)
            Group {
                Text(money(row.value)).frame(width: 120, alignment: .trailing)
                Text(hzPct(total > 0 ? row.value / total : 0)).foregroundColor(.secondary).frame(width: 64, alignment: .trailing)
                Text("\(money(row.pl, signed: true)) (\(hzPct(row.plPercent, signed: true)))")
                    .foregroundColor(plColor(row.pl)).frame(width: 170, alignment: .trailing)
                Text(money(row.dayChange, signed: true)).foregroundColor(plColor(row.dayChange)).frame(width: 96, alignment: .trailing)
            }
            .font(.callout.monospacedDigit())
            .lineLimit(1).minimumScaleFactor(0.8)
            .blur(radius: privacyMode ? 6 : 0)
            Group {
                if row.isActive {
                    Color.clear
                } else {
                    Button("Open") {
                        dismiss()
                        store.switchTo(row.id)
                    }
                    .controlSize(.small)
                }
            }
            .frame(width: 64, height: 22)
        }
        .padding(.horizontal, 10).padding(.vertical, 10)
    }

    // MARK: Positions consolidées

    private var combinedHoldings: some View {
        AllPortfoliosSection(title: "Combined Holdings", icon: "square.stack.3d.up.fill",
                             subtitle: "Every ticker across all portfolios, largest first. Tickers held in several portfolios are flagged.") {
            VStack(spacing: 0) {
                ForEach(loader.holdings.prefix(20)) { h in
                    holdingRow(h)
                    Divider()
                }
                if loader.holdings.count > 20 {
                    Text("+ \(loader.holdings.count - 20) more").font(.caption).foregroundColor(.secondary)
                        .blur(radius: privacyMode ? 5 : 0)
                        .padding(.top, 8)
                }
            }
        }
    }

    private func holdingRow(_ h: CombinedHolding) -> some View {
        let weight = total > 0 ? h.value / total : 0
        let maxValue = loader.holdings.first?.value ?? 1
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(h.ticker).fontWeight(.bold)
                if !h.name.isEmpty { Text(h.name).font(.caption).foregroundColor(.secondary).lineLimit(1) }
            }
            .frame(width: 200, alignment: .leading)
            HStack(spacing: 4) {
                ForEach(h.portfolios, id: \.self) { name in
                    Text(name).font(.caption2).fontWeight(.medium).lineLimit(1)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                }
                if h.portfolios.count > 1 {
                    Image(systemName: "arrow.triangle.merge").font(.caption).foregroundColor(.orange)
                        .help("Held in several portfolios")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.06))
                    Capsule().fill(Color.accentColor.opacity(0.7))
                        .frame(width: geo.size.width * CGFloat(maxValue > 0 ? h.value / maxValue : 0))
                }
            }
            .frame(width: 140, height: 6)
            Group {
                Text(hzPct(weight)).foregroundColor(.secondary).frame(width: 64, alignment: .trailing)
                Text(money(h.value)).frame(width: 120, alignment: .trailing)
            }
            .font(.callout.monospacedDigit())
            .blur(radius: privacyMode ? 6 : 0)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
    }
}

private struct AllPortfoliosSection<Content: View>: View {
    let title: String
    let icon: String
    var subtitle: String? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundColor(.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title3).fontWeight(.semibold)
                    if let subtitle { Text(subtitle).font(.caption).foregroundColor(.secondary) }
                }
            }
            content()
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(NSColor.controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.06), lineWidth: 1))
    }
}

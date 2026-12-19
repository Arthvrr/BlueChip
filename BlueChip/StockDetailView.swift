import SwiftUI
import SwiftData
import Charts

// =========================================================================
// STOCK DETAIL : fiche complète d'une action (position, ancienne position, watchlist)
// =========================================================================

struct StockDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var viewModel: PortfolioViewModel
    let ticker: String
    var onOpenTab: ((AppTab) -> Void)? = nil

    @Query private var journals: [InvestmentJournal]
    @AppStorage("privacyMode") private var privacyMode = false
    @AppStorage("valuation_marginOfSafety") private var valuationMoS: Double = 10.0
    @AppStorage("watchlist_marginOfSafety") private var watchlistMoS: Double = 10.0
    @AppStorage("stockDetail_range") private var rangeRaw: String = StockChartRange.y1.rawValue

    @State private var chart: StockChartResponse? = nil
    @State private var summary: StockChartResponse? = nil
    @State private var isLoading = false
    @State private var loadFailed = false
    @State private var fxRate: Double? = nil
    @State private var layers = StockChartLayers()
    @State private var compareRaw: String = ""          // propre à chaque ouverture de fiche
    @State private var hiddenCompare: Set<String> = []  // séries masquées via la légende
    @State private var comparisons: [StockComparisonSeries] = []
    @State private var showCompareField = false
    @State private var compareInput = ""

    @State private var customStart: Date = Calendar.current.date(byAdding: .year, value: -1, to: Date()) ?? Date()
    @State private var customEnd: Date = Date()
    @State private var appliedCustom: ClosedRange<Date>? = nil

    private let service = StockDetailService()

    private var range: StockChartRange { StockChartRange(rawValue: rangeRaw) ?? .y1 }

    // MARK: Données locales

    private func same(_ t: String) -> Bool { t.trimmingCharacters(in: .whitespaces).uppercased() == ticker }

    private var position: Position? { viewModel.positions.first { same($0.ticker) } }
    private var watchItem: WatchlistItem? { viewModel.watchlistItems.first { same($0.ticker) } }
    private var journal: InvestmentJournal? { journals.first { same($0.ticker) } }
    private var tickerTransactions: [Transaction] {
        viewModel.transactions.filter { same($0.ticker) }.sorted { $0.date < $1.date }
    }
    private var tickerEvents: [CalendarEvent] {
        viewModel.calendarEvents.filter { same($0.ticker) }.sorted { $0.date < $1.date }
    }
    private var hasTrades: Bool { tickerTransactions.contains { $0.type == .buy || $0.type == .sell } }
    private var isPastPosition: Bool { position == nil && hasTrades }

    private var info: StockMarketInfo? { summary?.info ?? chart?.info }
    private var currency: String {
        if let c = info?.currency, !c.isEmpty { return c }
        return position?.currency ?? watchItem?.currency ?? ""
    }
    private var livePrice: Double {
        if let p = info?.price, p > 0 { return p }
        return position?.currentPrice ?? watchItem?.currentPrice ?? 0
    }
    private var rate: Double { position?.conversionRate ?? fxRate ?? 1.0 }
    private var displayName: String {
        if let n = position?.companyName, !n.isEmpty { return n }
        return info?.name ?? ""
    }

    private var reloadKey: String {
        var key = "\(ticker)-\(rangeRaw)"
        if range == .custom, let c = appliedCustom { key += "-\(c.lowerBound.timeIntervalSince1970)-\(c.upperBound.timeIntervalSince1970)" }
        return key
    }

    // MARK: Marqueurs du graphe

    private var visiblePoints: [StockPricePoint] { chart?.points ?? [] }

    private func inChart(_ d: Date) -> Bool {
        guard let first = visiblePoints.first?.date, let last = visiblePoints.last?.date else { return false }
        let slack: TimeInterval = range.isIntraday ? 0 : 86_400
        return d >= first.addingTimeInterval(-slack) && d <= last.addingTimeInterval(86_400)
    }

    private var tradeMarkers: [StockTradeMarker] {
        tickerTransactions.filter { ($0.type == .buy || $0.type == .sell) && inChart($0.date) }.compactMap { tx in
            guard let p = stockNearestPoint(visiblePoints, to: tx.date) else { return nil }
            return StockTradeMarker(id: tx.id, date: p.date, type: tx.type, quantity: tx.quantity, amount: tx.amountEUR, price: p.close)
        }
    }

    private var dividendMarkers: [StockDividendMarker] {
        (chart?.dividends ?? []).filter { inChart($0.date) }.compactMap { d in
            guard let p = stockNearestPoint(visiblePoints, to: d.date) else { return nil }
            return StockDividendMarker(date: p.date, amount: d.amount, price: p.close)
        }
    }

    private var eventMarkers: [StockEventMarker] {
        tickerEvents.filter { inChart($0.date) }.map { StockEventMarker(id: $0.id, date: $0.date, title: $0.type.rawValue, color: $0.type.color) }
    }

    private var periodChange: Double? {
        guard let last = visiblePoints.last?.close else { return nil }
        let base: Double?
        if range == .d1 { base = chart?.info.previousClose ?? visiblePoints.first?.close }
        else { base = visiblePoints.first?.close }
        guard let b = base, b > 0 else { return nil }
        return last / b - 1
    }

    // MARK: Body

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    chartCard
                    StockMarketSection(summary: summary, info: info, currency: currency, livePrice: livePrice)
                    if let pos = position {
                        StockPositionSection(viewModel: viewModel, position: pos, transactions: tickerTransactions,
                                             marginOfSafety: valuationMoS, privacyMode: privacyMode)
                        StockValuationSection(position: pos, livePrice: livePrice, marginOfSafety: valuationMoS, privacyMode: privacyMode)
                        if !viewModel.fundamentalCriteria.isEmpty {
                            StockQualitySection(title: "Quality (Fundamentals)", values: pos.fundamentalValues ?? [:],
                                                criteria: viewModel.fundamentalCriteria, privacyMode: privacyMode)
                        }
                    }
                    if hasTrades && (isPastPosition || tickerTransactions.contains { $0.type == .sell }) {
                        StockPastSection(transactions: tickerTransactions, livePriceConverted: livePrice * rate,
                                         currencyCode: viewModel.preferredCurrency, isClosed: isPastPosition, privacyMode: privacyMode)
                    }
                    if let item = watchItem {
                        StockWatchlistSection(viewModel: viewModel, item: item, livePrice: livePrice,
                                              marginOfSafety: watchlistMoS, currency: currency)
                        if position == nil, !viewModel.fundamentalCriteria.isEmpty {
                            StockQualitySection(title: "Quality Lab", values: item.fundamentalValues ?? [:],
                                                criteria: viewModel.fundamentalCriteria, privacyMode: false)
                        }
                    }
                    if let j = journal { StockThesisSection(journal: j, privacyMode: privacyMode) }
                    StockEarningsSection(events: tickerEvents)
                    StockEventsSection(events: tickerEvents)
                    StockTransactionsSection(transactions: tickerTransactions, currencyCode: viewModel.preferredCurrency, privacyMode: privacyMode)
                }
                .padding(20)
            }
        }
        .frame(minWidth: 820, idealWidth: 960, minHeight: 560, idealHeight: 820)
        .task(id: reloadKey) { await loadChart() }
        .task(id: ticker) { await loadSummary() }
        .task(id: reloadKey + "|" + compareRaw) { await loadComparisons() }
    }

    // MARK: Header

    private var badges: [(String, Color)] {
        var b: [(String, Color)] = []
        if position != nil { b.append(("Position", .indigo)) }
        if isPastPosition { b.append(("Past Position", .gray)) }
        if watchItem != nil { b.append(("Watchlist", .cyan)) }
        if b.isEmpty { b.append(("Not tracked", .secondary)) }
        return b
    }

    private var dayChange: (value: Double, pct: Double)? {
        guard let pts = summary?.points, pts.count >= 2 else { return nil }
        let prev = pts[pts.count - 2].close, last = livePrice > 0 ? livePrice : pts[pts.count - 1].close
        guard prev > 0 else { return nil }
        return (last - prev, last / prev - 1)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            ThesisCompanyLogo(ticker: ticker, logoData: position?.logoData)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(ticker).font(.title2.bold())
                    ForEach(badges.indices, id: \.self) { idx in
                        let badge = badges[idx]
                        Text(badge.0).font(.caption2.bold())
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(badge.1.opacity(0.15), in: Capsule())
                            .foregroundColor(badge.1)
                    }
                }
                Text([displayName, info?.exchange ?? "", currency].filter { !$0.isEmpty }.joined(separator: " • "))
                    .font(.subheadline).foregroundColor(.secondary).lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(livePrice > 0 ? stockPriceText(livePrice, currency) : "—")
                    .font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit())
                if let d = dayChange {
                    Text("\(d.value >= 0 ? "+" : "")\(d.value.formatted(.number.precision(.fractionLength(2)))) (\(hzPct(d.pct, signed: true))) today")
                        .font(.caption.bold().monospacedDigit())
                        .foregroundColor(d.value >= 0 ? .green : .red)
                }
            }
            if let open = onOpenTab {
                Menu {
                    if position != nil {
                        Button("Composition") { dismiss(); open(.composition) }
                        Button("Fundamentals") { dismiss(); open(.fundamentals) }
                        Button("Valuation") { dismiss(); open(.valuation) }
                    }
                    if watchItem != nil { Button("Watchlist") { dismiss(); open(.watchlist) } }
                    if journal != nil { Button("Thesis") { dismiss(); open(.thesis) } }
                    if !tickerTransactions.isEmpty { Button("Transactions") { dismiss(); open(.transactions) } }
                    if !tickerEvents.isEmpty { Button("Calendar") { dismiss(); open(.calendar) } }
                } label: {
                    Label("Open in", systemImage: "arrow.up.forward.app")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            if let url = URL(string: "https://finance.yahoo.com/quote/\(ticker)") {
                Link(destination: url) { Image(systemName: "safari") }
                    .help("Open on Yahoo Finance")
            }
            Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title2).foregroundColor(.secondary) }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
    }

    // MARK: Chart card

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                rangeBar
                compareMenu
                Spacer(minLength: 8)
                if let c = periodChange {
                    Text(hzPct(c, signed: true))
                        .font(.headline.monospacedDigit())
                        .foregroundColor(c >= 0 ? .green : .red)
                        .lineLimit(1)
                        .fixedSize()
                        .layoutPriority(2)
                        .help("Price change over the selected period")
                }
            }

            if range == .custom { customRangeBar }

            ZStack {
                if !visiblePoints.isEmpty {
                    StockPriceChart(points: visiblePoints, range: range, currency: currency,
                                    preferredCurrency: viewModel.preferredCurrency,
                                    trades: tradeMarkers, dividends: dividendMarkers, events: eventMarkers,
                                    avgCost: position?.averageCost, layers: layers, privacyMode: privacyMode,
                                    comparisons: comparisons.filter { !hiddenCompare.contains($0.id) },
                                    shares: position?.quantity, fxRate: rate)
                } else if !isLoading {
                    VStack(spacing: 6) {
                        Image(systemName: loadFailed ? "exclamationmark.triangle" : "chart.xyaxis.line").font(.title)
                        Text(loadFailed ? "No data from Yahoo Finance for \(ticker)" : "No price data for this period")
                    }
                    .foregroundColor(.secondary)
                }
                if isLoading { ProgressView().controlSize(.small) }
            }
            .frame(height: 320)

            layerToggles
            if !comparisons.isEmpty { comparisonLegend }
        }
        .padding(16)
        .background(Color(NSColor.controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.gray.opacity(0.15), lineWidth: 1))
    }

    private var rangeBar: some View {
        HStack(spacing: 2) {
            ForEach(StockChartRange.allCases) { r in
                let selected = r == range
                Button { rangeRaw = r.rawValue } label: {
                    Text(r.rawValue)
                        .font(.callout.weight(selected ? .semibold : .regular))
                        .foregroundColor(selected ? .white : .primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(selected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        .frame(maxWidth: 600)
        .layoutPriority(1)
    }

    private var customRangeBar: some View {
        HStack(spacing: 10) {
            DatePicker("From", selection: $customStart, in: ...Date(), displayedComponents: .date)
            DatePicker("To", selection: $customEnd, in: ...Date(), displayedComponents: .date)
            Button("Apply") { appliedCustom = min(customStart, customEnd)...max(customStart, customEnd) }
                .buttonStyle(.borderedProminent)
            if let first = tickerTransactions.first(where: { $0.type == .buy }) {
                Button("Since first buy") {
                    customStart = first.date
                    customEnd = Date()
                    appliedCustom = first.date...Date()
                }
            }
            Spacer()
        }
        .datePickerStyle(.field)
        .font(.callout)
    }

    // MARK: Comparaison indices

    private var compareSymbols: [String] { compareRaw.split(separator: ",").map(String.init) }

    /// Indices cochés + tickers libres, dans l'ordre d'ajout
    private var selectedBenchmarks: [StockBenchmark] {
        var customIndex = 0
        return compareSymbols.compactMap { sym in
            if let known = StockBenchmark.all.first(where: { $0.symbol == sym }) { return known }
            guard sym != ticker else { return nil }
            defer { customIndex += 1 }
            return StockBenchmark.custom(sym, index: customIndex)
        }
    }

    private var customBenchmarks: [StockBenchmark] {
        selectedBenchmarks.filter { b in !StockBenchmark.all.contains(where: { $0.symbol == b.symbol }) }
    }

    private func addCompareTicker() {
        let sym = compareInput.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        compareInput = ""
        showCompareField = false
        guard !sym.isEmpty, sym != ticker, !compareSymbols.contains(sym) else { return }
        compareRaw = (compareSymbols + [sym]).joined(separator: ",")
    }

    private func compareBinding(_ b: StockBenchmark) -> Binding<Bool> {
        Binding(
            get: { compareSymbols.contains(b.symbol) },
            set: { on in
                var set = compareSymbols.filter { $0 != b.symbol }
                if on { set.append(b.symbol) }
                compareRaw = set.joined(separator: ",")
                if !on { hiddenCompare.remove(b.symbol) }
            })
    }

    private var compareMenu: some View {
        Menu {
            Section("Indices") {
                ForEach(StockBenchmark.all) { b in
                    Toggle(b.name, isOn: compareBinding(b))
                }
            }
            Section("Tickers") {
                ForEach(customBenchmarks) { b in
                    Toggle(b.name, isOn: compareBinding(b))
                }
                Button("Add a ticker…") { showCompareField = true }
            }
            if !compareSymbols.isEmpty {
                Divider()
                Button("Clear comparison") { compareRaw = "" }
            }
        } label: {
            Label(compareSymbols.isEmpty ? "Compare" : "Compare (\(compareSymbols.count))", systemImage: "chart.line.uptrend.xyaxis")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Compare with market indices or any ticker (rebased to the stock price at the start of the period)")
        .popover(isPresented: $showCompareField, arrowEdge: .bottom) {
            HStack(spacing: 8) {
                TextField("Ticker (e.g. MSFT, MC.PA)", text: $compareInput)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
                    .onSubmit { addCompareTicker() }
                Button("Compare") { addCompareTicker() }
                    .buttonStyle(.borderedProminent)
                    .disabled(compareInput.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(12)
        }
    }

    private var comparisonLegend: some View {
        let scaledSeries = stockScaleComparisons(comparisons, on: visiblePoints)
        let stockChange = periodChange ?? 0
        return HStack(spacing: 14) {
            Text("Over the period:").font(.caption).foregroundColor(.secondary)
            HStack(spacing: 4) {
                Circle().fill(stockChange >= 0 ? Color.green : Color.red).frame(width: 8, height: 8)
                Text(ticker).font(.caption.bold())
                Text(hzPct(stockChange, signed: true)).font(.caption.monospacedDigit()).foregroundColor(stockChange >= 0 ? .green : .red)
            }
            ForEach(scaledSeries) { serie in
                if let first = serie.points.first, let last = serie.points.last, first.index > 0 {
                    let c = last.index / first.index - 1
                    let hidden = hiddenCompare.contains(serie.id)
                    Button {
                        if hidden { hiddenCompare.remove(serie.id) } else { hiddenCompare.insert(serie.id) }
                    } label: {
                        HStack(spacing: 4) {
                            Circle().fill(hidden ? Color.gray.opacity(0.4) : serie.benchmark.color).frame(width: 8, height: 8)
                            Text(serie.benchmark.name).font(.caption)
                            Text(hzPct(c, signed: true)).font(.caption.monospacedDigit()).foregroundColor(c >= 0 ? .green : .red)
                            Text("(\(ticker) \(hzPct(stockChange - c, signed: true)))")
                                .font(.caption2.monospacedDigit())
                                .foregroundColor(stockChange - c >= 0 ? .green : .red)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Color.gray.opacity(hidden ? 0.05 : 0.12), in: Capsule())
                        .opacity(hidden ? 0.5 : 1)
                    }
                    .buttonStyle(.plain)
                    .help(hidden ? "Show on the chart" : "Hide from the chart")
                }
            }
            Spacer()
        }
    }

    private func loadComparisons() async {
        let selected = selectedBenchmarks
        guard !selected.isEmpty else { comparisons = []; return }
        let c = appliedCustom ?? (min(customStart, customEnd)...max(customStart, customEnd))
        let q = range.query(customStart: c.lowerBound, customEnd: c.upperBound)
        var result: [StockComparisonSeries] = []
        for b in selected {
            if let r = await service.fetchChart(ticker: b.symbol, params: q.params, interval: q.interval), !r.points.isEmpty {
                result.append(StockComparisonSeries(benchmark: b, points: r.points))
            }
            if Task.isCancelled { return }
        }
        comparisons = result
    }

    private var layerToggles: some View {
        HStack(spacing: 8) {
            if hasTrades { layerChip("Buys / Sells", color: .green, isOn: $layers.trades) }
            if position != nil { layerChip("Avg cost", color: .orange, isOn: $layers.avgCost) }
            layerChip("Dividends", color: .yellow, isOn: $layers.dividends)
            if !tickerEvents.isEmpty { layerChip("Events", color: .blue, isOn: $layers.events) }
            Spacer()
            Text("Click and drag on the chart to measure a move • Source: Yahoo Finance")
                .font(.caption2).foregroundColor(.secondary)
        }
    }

    private func layerChip(_ title: String, color: Color, isOn: Binding<Bool>) -> some View {
        Button { isOn.wrappedValue.toggle() } label: {
            HStack(spacing: 5) {
                Circle().fill(isOn.wrappedValue ? color : Color.gray.opacity(0.4)).frame(width: 8, height: 8)
                Text(title).font(.caption)
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Color.gray.opacity(isOn.wrappedValue ? 0.12 : 0.05), in: Capsule())
        }
        .buttonStyle(.plain)
        .foregroundColor(isOn.wrappedValue ? .primary : .secondary)
    }

    // MARK: Chargement

    private func loadChart() async {
        if range == .custom && appliedCustom == nil {
            appliedCustom = min(customStart, customEnd)...max(customStart, customEnd)
            return // le changement de reloadKey relance la tâche
        }
        isLoading = true
        let c = appliedCustom ?? (customStart...customEnd)
        let q = range.query(customStart: c.lowerBound, customEnd: c.upperBound)
        let result = await service.fetchChart(ticker: ticker, params: q.params, interval: q.interval)
        guard !Task.isCancelled else { return }
        chart = result
        loadFailed = result == nil
        isLoading = false
    }

    private func loadSummary() async {
        summary = await service.fetchChart(ticker: ticker, params: "range=5y", interval: "1d")
        if position == nil, let code = summary?.info.currency, !code.isEmpty {
            fxRate = await YahooFinanceService().fetchExchangeRate(from: code, to: viewModel.preferredCurrency)
        }
    }
}

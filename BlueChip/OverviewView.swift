import SwiftUI
import Combine
import SwiftData
import Charts

// =========================================================================
// OVERVIEW : page d'accueil — comment va le portefeuille, ce qui bouge, quoi faire
// =========================================================================

enum OverviewChartMode: String, CaseIterable, Identifiable {
    case value = "Value", performance = "Performance"
    var id: String { rawValue }
}

struct OverviewView: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    var onOpenTab: (AppTab) -> Void

    @Query private var journals: [InvestmentJournal]
    @ObservedObject private var historyStore = PortfolioHistoryStore.shared

    @State private var ytdIndex: Double? = nil

    private var code: String { viewModel.preferredCurrency }
    private func money(_ v: Double, signed: Bool = false) -> String { hzMoney(v, code, signed: signed) }

    // MARK: Chiffres clés

    private var totalInvested: Double { viewModel.manuallyInvested > 0 ? viewModel.manuallyInvested : viewModel.positionsInvestedSum }
    private var globalPL: Double { viewModel.currentTotalCapital - totalInvested }
    private var taxMultiplier: Double { max(0, 1 - viewModel.dividendTaxRate / 100) }
    private var expectedDividends: Double { viewModel.positions.reduce(0) { $0 + $1.totalDividendEUR } * taxMultiplier }

    /// Performance "time-weighted" depuis le 1er janvier (neutralise les dépôts)
    private var ytdPerformance: Double? {
        guard let perf = historyStore.history?.performance, let last = perf.last else { return nil }
        let cal = Calendar.current
        guard let jan1 = cal.date(from: cal.dateComponents([.year], from: Date())) else { return nil }
        guard let base = perf.last(where: { $0.date < jan1 }) ?? perf.first, base.close > 0 else { return nil }
        return last.close / base.close - 1
    }

    /// Performance totale et annualisée depuis la 1re transaction (time-weighted)
    private var sinceStart: (total: Double, annualized: Double, years: Double, start: Date)? {
        guard let perf = historyStore.history?.performance, let f = perf.first, let l = perf.last, f.close > 0 else { return nil }
        let total = l.close / f.close - 1
        let years = max(l.date.timeIntervalSince(f.date) / (365.25 * 86_400), 0)
        let annualized = years >= 1 ? pow(1 + total, 1 / years) - 1 : total
        return (total, annualized, years, f.date)
    }

    /// Recul depuis le plus haut historique (sur l'indice de performance, donc sans effet des dépôts)
    private var drawdown: (current: Double, peakDate: Date, max: Double)? {
        guard let perf = historyStore.history?.performance, let last = perf.last else { return nil }
        var peak = perf.first!, maxDD = 0.0
        for p in perf {
            if p.close > peak.close { peak = p }
            if peak.close > 0 { maxDD = min(maxDD, p.close / peak.close - 1) }
        }
        guard peak.close > 0 else { return nil }
        return (last.close / peak.close - 1, peak.date, maxDD)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                headerCards
                OverviewQuickActions(onOpenTab: onOpenTab)
                OverviewPageShortcuts(onOpenTab: onOpenTab)
                OverviewChartCard(viewModel: viewModel, store: historyStore, privacyMode: privacyMode)
                OverviewDailyMoversCard(viewModel: viewModel, privacyMode: privacyMode)
                HStack(alignment: .top, spacing: 18) {
                    OverviewTodoCard(privacyMode: privacyMode)
                    OverviewUpcomingCard(viewModel: viewModel, privacyMode: privacyMode)
                }
                .fixedSize(horizontal: false, vertical: true)
                OverviewGoalsCard(viewModel: viewModel, privacyMode: privacyMode, onOpenTab: onOpenTab)
                OverviewPeriodAnalysisCard(viewModel: viewModel, history: historyStore.history, privacyMode: privacyMode)
                OverviewMonthlyReturnsCard(history: historyStore.history, privacyMode: privacyMode)
                OverviewHealthCard(viewModel: viewModel, journals: journals, privacyMode: privacyMode, onOpenTab: onOpenTab)
                OverviewCopilotChat(viewModel: viewModel, journals: journals)
            }
            .padding()
        }
        .rememberScroll(tab: .overview)
        .task(id: viewModel.preferredCurrency) {
            await historyStore.load(viewModel: viewModel)
            // S&P 500 depuis le 1er janvier, converti dans la devise du portefeuille (effet de change inclus)
            let service = StockDetailService()
            if let r = await service.fetchChart(ticker: "^GSPC", params: "range=ytd", interval: "1d"), r.points.count > 1 {
                let converted = await service.convertSeries(r.points, from: r.info.currency.isEmpty ? "USD" : r.info.currency,
                                                            to: viewModel.preferredCurrency, params: "range=ytd", interval: "1d")
                if let f = converted.first?.close, let l = converted.last?.close, f > 0 { ytdIndex = l / f - 1 }
            }
        }
    }

    // MARK: Header

    private var headerCards: some View {
        let daily = viewModel.dailyChange
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: 4), spacing: 16) {
            DashboardCard(title: "Total Portfolio", value: money(viewModel.currentTotalCapital), privacyMode: $privacyMode,
                          explanation: "Market value of all your positions plus your available cash, in \(code).",
                          details: [HeaderCardDetail(label: "Stock Value", value: money(viewModel.totalValue)),
                                    HeaderCardDetail(label: "+ Cash", value: money(viewModel.availableCash)),
                                    HeaderCardDetail(label: "= Total", value: money(viewModel.currentTotalCapital), isTotal: true)])
            DashboardCard(title: "Today", value: daily.map { money($0.value, signed: true) } ?? "—", privacyMode: $privacyMode,
                          explanation: "Change of your total capital since the last value recorded at the end of the previous day.",
                          details: daily.map { [HeaderCardDetail(label: "Change today", value: money($0.value, signed: true)),
                                                HeaderCardDetail(label: "In %", value: hzPct($0.percent, signed: true), isTotal: true)] } ?? [],
                          footer: daily.map { AnyView(DailyChangeBadge(value: $0.value, percent: $0.percent, currency: code, showValue: false, privacyMode: privacyMode)) })
            DashboardCard(title: "Unrealized P/L", value: money(globalPL, signed: true), privacyMode: $privacyMode,
                          explanation: "Total capital minus your initial investment (or the amount paid for your positions if no initial investment is set).",
                          details: [HeaderCardDetail(label: "Total (Current + Cash)", value: money(viewModel.currentTotalCapital)),
                                    HeaderCardDetail(label: "− Invested", value: money(totalInvested)),
                                    HeaderCardDetail(label: "= P/L", value: money(globalPL, signed: true), isTotal: true),
                                    HeaderCardDetail(label: "Return", value: hzPct(totalInvested > 0 ? globalPL / totalInvested : 0, signed: true), isTotal: true)])
            DashboardCard(title: "YTD Performance", value: ytdPerformance.map { hzPct($0, signed: true) } ?? "—", privacyMode: $privacyMode,
                          explanation: "Time-weighted performance since January 1st, rebuilt from your transactions and Yahoo prices. Deposits and withdrawals are neutralised, so it can be compared with an index.",
                          details: [HeaderCardDetail(label: "Portfolio", value: ytdPerformance.map { hzPct($0, signed: true) } ?? "—"),
                                    HeaderCardDetail(label: "S&P 500", value: ytdIndex.map { hzPct($0, signed: true) } ?? "—"),
                                    HeaderCardDetail(label: "Difference", value: (ytdPerformance != nil && ytdIndex != nil) ? hzPct(ytdPerformance! - ytdIndex!, signed: true) : "—", isTotal: true)],
                          footer: ytdIndex.map { idx in AnyView(Text("S&P 500 " + hzPct(idx, signed: true)).font(.caption).foregroundColor(.secondary).blur(radius: privacyMode ? 5 : 0)) })
            DashboardCard(title: "Dividends (next 12 months)", value: money(expectedDividends), privacyMode: $privacyMode,
                          explanation: "Net dividends expected over a year from your current positions, after your \(viewModel.dividendTaxRate.formatted())% dividend tax.",
                          details: [HeaderCardDetail(label: "Gross", value: money(viewModel.positions.reduce(0) { $0 + $1.totalDividendEUR })),
                                    HeaderCardDetail(label: "Net per month", value: money(expectedDividends / 12), isTotal: true)])
            DashboardCard(title: sinceStart.map { $0.years >= 1 ? "Annualized Return" : "Return Since Start" } ?? "Annualized Return",
                          value: sinceStart.map { hzPct($0.annualized, signed: true) } ?? "—", privacyMode: $privacyMode,
                          explanation: "Your average yearly time-weighted return since your first transaction. Deposits and withdrawals are neutralised. Shown as a total return while you have less than a year of history.",
                          details: (sinceStart.map { s in [HeaderCardDetail(label: "Since", value: s.start.formatted(date: .abbreviated, time: .omitted)),
                                                           HeaderCardDetail(label: "Total return", value: hzPct(s.total, signed: true)),
                                                           HeaderCardDetail(label: "Per year", value: hzPct(s.annualized, signed: true), isTotal: true)] } ?? [])
                                   + [HeaderCardDetail(label: "XIRR (money-weighted, per year)",
                                                       value: viewModel.portfolioXIRR.map { hzPct($0, signed: true) } ?? "—")])
            DashboardCard(title: "From All-Time High", value: drawdown.map { hzPct($0.current, signed: true) } ?? "—", privacyMode: $privacyMode,
                          explanation: "How far your portfolio performance is below its best level ever. 0% means you are at an all-time high. Deposits don't count.",
                          details: drawdown.map { d in [HeaderCardDetail(label: "All-time high", value: d.peakDate.formatted(date: .abbreviated, time: .omitted)),
                                                        HeaderCardDetail(label: "Deepest drop ever", value: hzPct(d.max, signed: true)),
                                                        HeaderCardDetail(label: "Now", value: hzPct(d.current, signed: true), isTotal: true)] } ?? [],
                          footer: drawdown.map { d in AnyView(Text(abs(d.current) < 0.0005 ? "At an all-time high" : "Best on \(d.peakDate.formatted(date: .abbreviated, time: .omitted))")
                                                    .font(.caption).foregroundColor(.secondary).blur(radius: privacyMode ? 5 : 0)) })
            DashboardCard(title: "Cash Available", value: money(viewModel.availableCash), privacyMode: $privacyMode,
                          explanation: "Cash not invested yet, and its share of your total portfolio.",
                          details: [HeaderCardDetail(label: "Cash", value: money(viewModel.availableCash)),
                                    HeaderCardDetail(label: "Share of portfolio", value: hzPct(viewModel.currentTotalCapital > 0 ? viewModel.availableCash / viewModel.currentTotalCapital : 0), isTotal: true)],
                          footer: AnyView(Text(hzPct(viewModel.currentTotalCapital > 0 ? viewModel.availableCash / viewModel.currentTotalCapital : 0, decimals: 2) + " of the portfolio")
                                            .font(.caption).foregroundColor(.secondary).blur(radius: privacyMode ? 5 : 0)))
        }
    }
}

// MARK: - Raccourcis

struct OverviewQuickActions: View {
    var onOpenTab: (AppTab) -> Void

    private func post(_ name: String) { NotificationCenter.default.post(name: NSNotification.Name(name), object: nil) }

    var body: some View {
        HStack(spacing: 10) {
            quick("Add Position", "plus.square.on.square", .blue) { post("OpenAddPosition") }
            quick("Add Transaction", "arrow.left.arrow.right", .orange) { post("OpenAddTransaction") }
            quick("Add Event", "calendar.badge.plus", .red) { post("OpenAddEvent") }
            quick("Add Thesis Note", "book.closed", .purple) { post("OpenAddThesisLog") }
            quick("Add To Do", "checklist", .yellow) { post("OpenAddTodo") }
            quick("Search a Ticker", "magnifyingglass", .teal) { post("GlobalSearch") }
            quick("Refresh Prices", "arrow.clockwise", .green) { post("RefreshPrices") }
        }
    }

    private func quick(_ title: String, _ icon: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundColor(color)
                Text(title).font(.callout.weight(.medium)).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 9).fill(color.opacity(0.1)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Raccourcis vers les pages

struct OverviewPageShortcuts: View {
    var onOpenTab: (AppTab) -> Void

    private let pages: [(AppTab, String, Color)] = [
        (.composition, "chart.pie", .blue), (.fundamentals, "checklist.checked", .indigo),
        (.growth, "chart.line.uptrend.xyaxis", .green), (.dividends, "banknote", .mint),
        (.valuation, "scalemass", .orange), (.projection, "wand.and.stars", .purple),
        (.simulation, "slider.horizontal.3", .indigo), (.watchlist, "eye", .teal),
        (.exposure, "globe.europe.africa", .blue), (.transactions, "arrow.left.arrow.right", .orange),
        (.benchmark, "flag.checkered", .red), (.calendar, "calendar", .pink),
        (.wealth, "building.columns", .brown), (.thesis, "book.closed", .purple)
    ]

    @State private var hovered: AppTab? = nil

    var body: some View {
        HStack(spacing: 8) {
            ForEach(pages, id: \.0) { page in
                Button { onOpenTab(page.0) } label: {
                    VStack(spacing: 5) {
                        Image(systemName: page.1).font(.system(size: 16, weight: .medium)).foregroundColor(page.2)
                        Text(page.0.rawValue).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Color.gray.opacity(hovered == page.0 ? 0.14 : 0.07)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovered = $0 ? page.0 : (hovered == page.0 ? nil : hovered) }
                .help("Open \(page.0.rawValue)")
            }
        }
    }
}

// MARK: - Courbe du portefeuille

struct OverviewChartCard: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @ObservedObject var store: PortfolioHistoryStore
    let privacyMode: Bool
    var isExpanded: Bool = false

    @State private var showZoom = false
    @AppStorage("overview_range") private var rangeRaw: String = StockChartRange.y1.rawValue
    @AppStorage("overview_mode") private var modeRaw: String = OverviewChartMode.value.rawValue
    /// Réglages partagés avec la vue zoomée (dates Custom, indices comparés, séries masquées)
    @ObservedObject private var settings = OverviewChartSettings.shared
    @State private var comparisons: [StockComparisonSeries] = []

    static let ranges: [StockChartRange] = [.d1, .w1, .m1, .m3, .ytd, .y1, .y3, .y5, .all, .custom]

    private var range: StockChartRange { StockChartRange(rawValue: rangeRaw).flatMap { Self.ranges.contains($0) ? $0 : nil } ?? .y1 }
    private var mode: OverviewChartMode { OverviewChartMode(rawValue: modeRaw) ?? .value }

    private var rangeStart: Date? {
        let cal = Calendar.current, now = Date()
        switch range {
        case .m1: return cal.date(byAdding: .month, value: -1, to: now)
        case .m3: return cal.date(byAdding: .month, value: -3, to: now)
        case .ytd: return cal.date(from: cal.dateComponents([.year], from: now))
        case .y1: return cal.date(byAdding: .year, value: -1, to: now)
        case .y3: return cal.date(byAdding: .year, value: -3, to: now)
        case .y5: return cal.date(byAdding: .year, value: -5, to: now)
        case .custom: return min(settings.customStart, settings.customEnd)
        default: return nil
        }
    }

    private func filtered(_ series: [StockPricePoint]) -> [StockPricePoint] {
        var s = series
        if let start = rangeStart { s = s.filter { $0.date >= start } }
        if range == .custom { let end = max(settings.customStart, settings.customEnd).addingTimeInterval(86_400); s = s.filter { $0.date <= end } }
        return s
    }

    /// 1D / 1W : courbe intraday ; sinon historique quotidien
    private var source: PortfolioHistory? { range.isIntraday ? store.intraday[range.rawValue] : store.history }
    private var loading: Bool { range.isIntraday ? store.intradayLoading : store.isLoading }

    private var valuePoints: [StockPricePoint] { filtered(source?.values ?? []) }
    private var perfPoints: [StockPricePoint] {
        let p = filtered(source?.performance ?? [])
        guard let base = p.first?.close, base > 0 else { return p }
        return p.map { StockPricePoint(date: $0.date, close: $0.close / base * 100) }
    }
    /// Allégé à ~500 points max : des milliers de points (AreaMark + LineMark) rendaient chaque
    /// redessin de la page lourd et pouvaient bloquer la fenêtre pendant un swipe de Spaces.
    private var chartPoints: [StockPricePoint] { overviewDownsample(mode == .value ? valuePoints : perfPoints) }

    private var twr: Double? {
        guard let f = perfPoints.first?.close, let l = perfPoints.last?.close, f > 0 else { return nil }
        return l / f - 1
    }
    private var valueChange: Double? {
        guard let f = valuePoints.first?.close, let l = valuePoints.last?.close else { return nil }
        return l - f
    }
    private var depositsChange: Double? {
        let d = filtered(source?.deposits ?? [])
        guard let f = d.first?.close, let l = d.last?.close else { return nil }
        return l - f
    }

    private var selectedBenchmarks: [StockBenchmark] {
        StockBenchmark.all.filter { settings.compareSymbols.contains($0.symbol) }
    }

    // La devise du portefeuille fait partie de la clé : changer de Base Currency recharge les indices convertis
    private var compareKey: String { "\(rangeRaw)|\(settings.compareSymbols.joined(separator: ","))|\(chartPoints.first?.date.timeIntervalSince1970 ?? 0)|\(viewModel.preferredCurrency)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text("Portfolio").font(.headline)
                Picker("", selection: $modeRaw) {
                    ForEach(OverviewChartMode.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                .help("Value: what your portfolio is worth (deposits included). Performance: time-weighted return, base 100, comparable with indices.")
                Spacer()
                statsBlock
                if !isExpanded {
                    Button { showZoom = true } label: { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }
                        .buttonStyle(.plain).help("Zoom")
                }
            }
            HStack(spacing: 12) {
                rangeBar
                compareMenu
                Spacer(minLength: 0)
            }
            if range == .custom {
                HStack(spacing: 10) {
                    DatePicker("From", selection: $settings.customStart, in: ...Date(), displayedComponents: .date)
                    DatePicker("To", selection: $settings.customEnd, in: ...Date(), displayedComponents: .date)
                    Spacer()
                }
                .datePickerStyle(.field).font(.callout)
            }
            ZStack {
                if chartPoints.count > 1 {
                    StockPriceChart(points: chartPoints, range: range, currency: mode == .value ? viewModel.preferredCurrency : "",
                                    preferredCurrency: viewModel.preferredCurrency, trades: [], dividends: [], events: [],
                                    avgCost: nil, layers: StockChartLayers(trades: false, avgCost: false, dividends: false, events: false),
                                    privacyMode: privacyMode,
                                    comparisons: comparisons.filter { !settings.hiddenCompare.contains($0.id) },
                                    showMain: !settings.hidePortfolio || comparisons.allSatisfy { settings.hiddenCompare.contains($0.id) })
                        .blur(radius: privacyMode ? 10 : 0)
                } else if !loading {
                    VStack(spacing: 6) {
                        Image(systemName: "chart.xyaxis.line").font(.title)
                        Text(viewModel.transactions.isEmpty ? "Add your transactions to build the portfolio history" : "Not enough history for this period")
                    }
                    .foregroundColor(.secondary)
                }
                if loading {
                    VStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text(range.isIntraday ? "Loading today's prices…" : "Rebuilding your portfolio history…").font(.caption).foregroundColor(.secondary)
                    }
                }
            }
            .frame(minHeight: isExpanded ? 450 : 300, maxHeight: isExpanded ? .infinity : 300)
            legend
            HStack {
                Text(range.isIntraday ? "Intraday prices from Yahoo with your current holdings • Click and drag to measure a move"
                                      : "Rebuilt from your transactions • Click and drag to measure a move")
                    .font(.caption2).foregroundColor(.secondary)
                if !comparisons.isEmpty {
                    Text("• Indices converted to \(viewModel.preferredCurrency) (currency effect included)")
                        .font(.caption2).foregroundColor(.secondary)
                }
                Spacer()
                BlueChipWatermark()
            }
        }
        .padding(16)
        .background(Color(NSColor.controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.gray.opacity(0.15), lineWidth: 1))
        .task(id: compareKey) { await loadComparisons() }
        .task(id: rangeRaw) {
            if range.isIntraday { await store.loadIntraday(range: range, viewModel: viewModel) }
        }
        .sheet(isPresented: $showZoom) {
            OverviewChartZoomView(viewModel: viewModel, store: store, privacyMode: privacyMode)
        }
    }

    private var statsBlock: some View {
        HStack(spacing: 14) {
            if let v = valueChange {
                VStack(alignment: .trailing, spacing: 1) {
                    Text("Value change").font(.caption2).foregroundColor(.secondary)
                    Text(hzMoney(v, viewModel.preferredCurrency, signed: true)).font(.callout.bold().monospacedDigit())
                        .foregroundColor(v >= 0 ? .green : .red)
                }
            }
            if let d = depositsChange, abs(d) > 0.5 {
                VStack(alignment: .trailing, spacing: 1) {
                    Text("Net deposits").font(.caption2).foregroundColor(.secondary)
                    Text(hzMoney(d, viewModel.preferredCurrency, signed: true)).font(.callout.bold().monospacedDigit())
                }
            }
            if let t = twr {
                VStack(alignment: .trailing, spacing: 1) {
                    Text("Performance").font(.caption2).foregroundColor(.secondary)
                    Text(hzPct(t, signed: true)).font(.callout.bold().monospacedDigit())
                        .foregroundColor(t >= 0 ? .green : .red)
                }
                .help("Time-weighted return over the period: deposits and withdrawals do not count as gains.")
            }
        }
        .blur(radius: privacyMode ? 6 : 0)
    }

    private var rangeBar: some View {
        HStack(spacing: 2) {
            ForEach(Self.ranges) { r in
                let selected = r == range
                Button { rangeRaw = r.rawValue } label: {
                    Text(r.rawValue)
                        .font(.callout.weight(selected ? .semibold : .regular))
                        .foregroundColor(selected ? .white : .primary)
                        .frame(maxWidth: .infinity).padding(.vertical, 5)
                        .background(selected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        .frame(maxWidth: 520)
    }

    private var compareMenu: some View {
        Menu {
            ForEach(StockBenchmark.all) { b in
                Toggle(b.name, isOn: Binding(
                    get: { settings.compareSymbols.contains(b.symbol) },
                    set: { on in
                        settings.compareSymbols.removeAll { $0 == b.symbol }
                        if on { settings.compareSymbols.append(b.symbol) } else { settings.hiddenCompare.remove(b.symbol) }
                        if on && mode == .value { modeRaw = OverviewChartMode.performance.rawValue }
                    }))
            }
            if !settings.compareSymbols.isEmpty {
                Divider()
                Button("Clear comparison") { settings.compareSymbols = []; settings.hiddenCompare = []; settings.hidePortfolio = false }
            }
        } label: {
            Label(settings.compareSymbols.isEmpty ? "Compare" : "Compare (\(settings.compareSymbols.count))", systemImage: "chart.line.uptrend.xyaxis")
        }
        .menuStyle(.borderlessButton).fixedSize()
        .help("Compare with market indices. The chart switches to Performance so deposits don't distort the comparison.")
    }

    @ViewBuilder
    private var legend: some View {
        let scaled = stockScaleComparisons(comparisons, on: chartPoints)
        HStack(spacing: 10) {
            if !store.missingTickers.isEmpty {
                Label("No Yahoo prices for \(store.missingTickers.joined(separator: ", "))", systemImage: "exclamationmark.triangle")
                    .font(.caption2).foregroundColor(.orange).lineLimit(1)
            }
            if !scaled.isEmpty {
                // Portefeuille : cliquable comme les autres séries (au moins une série reste visible)
                let hiddenP = settings.hidePortfolio
                Button { settings.hidePortfolio.toggle() } label: {
                    HStack(spacing: 4) {
                        Circle().fill(hiddenP ? Color.gray.opacity(0.4) : Color.green).frame(width: 8, height: 8)
                        Text("Your portfolio").font(.caption)
                        if let t = twr {
                            Text(hzPct(t, signed: true)).font(.caption.monospacedDigit()).foregroundColor(t >= 0 ? .green : .red)
                                .blur(radius: privacyMode ? 4 : 0)
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.gray.opacity(hiddenP ? 0.05 : 0.12), in: Capsule())
                    .opacity(hiddenP ? 0.5 : 1)
                }
                .buttonStyle(.plain)
            }
            ForEach(scaled) { serie in
                if let f = serie.points.first, let l = serie.points.last, f.index > 0 {
                    let c = l.index / f.index - 1
                    let hidden = settings.hiddenCompare.contains(serie.id)
                    Button {
                        if hidden { settings.hiddenCompare.remove(serie.id) } else { settings.hiddenCompare.insert(serie.id) }
                    } label: {
                        HStack(spacing: 4) {
                            Circle().fill(hidden ? Color.gray.opacity(0.4) : serie.benchmark.color).frame(width: 8, height: 8)
                            Text(serie.benchmark.name).font(.caption)
                            Text(hzPct(c, signed: true)).font(.caption.monospacedDigit()).foregroundColor(c >= 0 ? .green : .red)
                                .blur(radius: privacyMode ? 4 : 0)
                            if let t = twr {
                                Text("(you \(hzPct(t - c, signed: true)))").font(.caption2.monospacedDigit())
                                    .foregroundColor(t - c >= 0 ? .green : .red)
                                    .blur(radius: privacyMode ? 4 : 0)
                            }
                        }
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Color.gray.opacity(hidden ? 0.05 : 0.12), in: Capsule())
                        .opacity(hidden ? 0.5 : 1)
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer()
        }
    }

    private func loadComparisons() async {
        guard !selectedBenchmarks.isEmpty, let first = chartPoints.first?.date else { comparisons = []; return }
        let start = first.addingTimeInterval(-5 * 86_400)
        let span = Date().timeIntervalSince(start)
        var params = "period1=\(Int(start.timeIntervalSince1970))&period2=\(Int(Date().timeIntervalSince1970))"
        var interval = span > 4 * 365 * 86_400 ? "1wk" : "1d"
        if range.isIntraday {
            let q = range.query(customStart: Date(), customEnd: Date())
            params = q.params; interval = q.interval
        }
        let service = StockDetailService()
        var result: [StockComparisonSeries] = []
        for b in selectedBenchmarks {
            if let r = await service.fetchChart(ticker: b.symbol, params: params, interval: interval), !r.points.isEmpty {
                // Indice converti dans la devise du portefeuille : comparaison juste (effet de change compris)
                let converted = await service.convertSeries(r.points, from: r.info.currency, to: viewModel.preferredCurrency, params: params, interval: interval)
                result.append(StockComparisonSeries(benchmark: b, points: overviewDownsample(converted)))
            }
            if Task.isCancelled { return }
        }
        comparisons = result
    }
}

// MARK: - Allègement des courbes

/// Garde au plus `limit` points répartis régulièrement (premier et dernier toujours conservés).
func overviewDownsample(_ points: [StockPricePoint], limit: Int = 500) -> [StockPricePoint] {
    guard points.count > limit, limit > 2 else { return points }
    let step = Double(points.count - 1) / Double(limit - 1)
    return (0..<limit).map { points[min(points.count - 1, Int((Double($0) * step).rounded()))] }
}

// MARK: - Réglages partagés (carte + zoom)

final class OverviewChartSettings: ObservableObject {
    static let shared = OverviewChartSettings()
    @Published var compareSymbols: [String] = []
    @Published var hiddenCompare: Set<String> = []
    @Published var hidePortfolio = false
    @Published var customStart = Calendar.current.date(byAdding: .year, value: -1, to: Date()) ?? Date()
    @Published var customEnd = Date()
}

// MARK: - Zoom de la courbe

struct OverviewChartZoomView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var viewModel: PortfolioViewModel
    @ObservedObject var store: PortfolioHistoryStore
    let privacyMode: Bool

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Text("Portfolio History").font(.title).fontWeight(.bold)
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title).foregroundColor(.secondary) }
                    .buttonStyle(.plain)
            }
            OverviewChartCard(viewModel: viewModel, store: store, privacyMode: privacyMode, isExpanded: true)
        }
        .padding(30)
        .frame(minWidth: 1000, minHeight: 720)
    }
}

//
//  BlueChipWidgets.swift
//  BlueChipWidgets
//
//  4 widgets : Today's Moves, Performance YTD, Dividends This Month, Next Events.
//  Les autres (Total Portfolio, Composition, Watchlist, Monthly Dividends, Goals) : BlueChipWidgetsMore.swift
//  Boutons du Centre de contrôle : BlueChipControls.swift
//  Données : instantané écrit par l'app (App Group) + cours Yahoo rafraîchis par le widget.
//

import WidgetKit
import SwiftUI
import Charts

// MARK: - Données

extension WidgetSnapshot {
    static var containerURL: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) }

    static func load() -> WidgetSnapshot? {
        var snap: WidgetSnapshot? = nil
        if let url = containerURL?.appendingPathComponent("widget_snapshot.json"),
           let data = try? Data(contentsOf: url) {
            snap = try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
        }
        if snap == nil, let data = UserDefaults(suiteName: appGroup)?.data(forKey: key) {
            snap = try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
        }
        // Mode privé partagé (bouton du Centre de contrôle) : prioritaire sur l'instantané
        if let shared = UserDefaults(suiteName: appGroup)?.object(forKey: BlueChipShared.privacyKey) as? Bool {
            snap?.privacyMode = shared
        }
        return snap
    }

    /// Explication affichée quand le widget n'a pas encore de données
    static var setupHint: String {
        guard containerURL != nil else { return "App Group unavailable: check Signing & Capabilities of the widget." }
        return "Open BlueChip (scheme BlueChip) once to set up this widget."
    }

    var stocksValue: Double { positions.reduce(0) { $0 + $1.quantity * $1.price * $1.rate } }

    /// Variation du jour d'une position : (% du cours, impact en devise préférée)
    func move(_ p: Position) -> (pct: Double, impact: Double)? {
        guard let pc = p.previousClose, pc > 0, p.price > 0 else { return nil }
        return ((p.price - pc) / pc, p.quantity * (p.price - pc) * p.rate)
    }

    var dayImpact: Double { positions.reduce(0) { $0 + (move($1)?.impact ?? 0) } }
    var dayImpactPercent: Double {
        let before = stocksValue + cash - dayImpact
        return before > 0 ? dayImpact / before : 0
    }

    static var preview: WidgetSnapshot {
        let now = Date()
        func d(_ days: Double) -> Date { now.addingTimeInterval(days * 86_400) }
        return WidgetSnapshot(
            updatedAt: now, currency: "EUR", privacyMode: false, totalValue: 29_020, cash: 169,
            dayChange: 162, dayChangePercent: 0.0056,
            positions: [
                .init(ticker: "ASML", name: "ASML", quantity: 5, currency: "USD", price: 1434.43, previousClose: 1396.2, rate: 0.92),
                .init(ticker: "MSFT", name: "Microsoft", quantity: 8, currency: "USD", price: 452.15, previousClose: 439.2, rate: 0.92),
                .init(ticker: "NVDA", name: "NVIDIA", quantity: 12, currency: "USD", price: 141.22, previousClose: 137.77, rate: 0.92),
                .init(ticker: "TSM", name: "TSMC", quantity: 6, currency: "USD", price: 355.06, previousClose: 357.07, rate: 0.92)
            ],
            ytdPerformance: 0.1739, ytdBenchmark: 0.0666,
            ytdCurve: (0..<30).map { .init(date: d(Double($0 * 11) - 340), value: 100 + Double($0) * 0.6 + sin(Double($0)) * 3) },
            benchmarkCurve: (0..<30).map { .init(date: d(Double($0 * 11) - 340), value: 100 + Double($0) * 0.22 + cos(Double($0)) * 2) },
            dividendsMonth: 20.73,
            dividendPayers: [.init(ticker: "NVDA", amount: 0.4, date: d(6)), .init(ticker: "MA", amount: 4.2, date: nil), .init(ticker: "V", amount: 5.1, date: nil)],
            events: [.init(ticker: "NVDA", type: "Dividend Payment", date: d(6), hasTime: false),
                     .init(ticker: "TSM", type: "Dividend Payment", date: d(19), hasTime: false),
                     .init(ticker: "TSM", type: "Quarterly Earnings", date: d(26), hasTime: false)])
    }
}

// MARK: - Cours en direct (Yahoo)

enum WidgetQuotes {
    struct Quote: Sendable { let price: Double; let previousClose: Double? }

    static func fetch(_ ticker: String) async -> Quote? {
        guard let enc = ticker.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(enc)?range=1d&interval=1d") else { return nil }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 10
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let chart = json["chart"] as? [String: Any],
              let result = (chart["result"] as? [[String: Any]])?.first,
              let meta = result["meta"] as? [String: Any],
              let price = (meta["regularMarketPrice"] as? NSNumber)?.doubleValue else { return nil }
        let prev = (meta["previousClose"] as? NSNumber)?.doubleValue ?? (meta["chartPreviousClose"] as? NSNumber)?.doubleValue
        return Quote(price: price, previousClose: prev)
    }

    /// Met à jour les cours de l'instantané ; la performance YTD suit la variation de valeur depuis l'instantané.
    static func refresh(_ s: WidgetSnapshot) async -> (WidgetSnapshot, Bool) {
        var quotes: [String: Quote] = [:]
        let tickers = Set(s.positions.map(\.ticker) + (s.watchlist ?? []).map(\.ticker))
        await withTaskGroup(of: (String, Quote?).self) { group in
            for t in tickers {
                group.addTask { (t, await fetch(t)) }
            }
            for await (t, q) in group { if let q { quotes[t] = q } }
        }
        guard !quotes.isEmpty else { return (s, false) }
        var out = s
        let before = s.stocksValue + s.cash
        out.positions = s.positions.map { p in
            var p = p
            if let q = quotes[p.ticker] {
                p.price = q.price
                if let pc = q.previousClose { p.previousClose = pc }
            }
            return p
        }
        out.watchlist = s.watchlist?.map { w in
            var w = w
            if let q = quotes[w.ticker] {
                w.price = q.price
                if let pc = q.previousClose { w.previousClose = pc }
            }
            return w
        }
        let after = out.stocksValue + out.cash
        out.totalValue = after
        if let pl = s.unrealizedPL { out.unrealizedPL = pl + (after - before) }
        if let ytd = s.ytdPerformance, before > 0 { out.ytdPerformance = (1 + ytd) * after / before - 1 }
        return (out, true)
    }
}

// MARK: - Timeline

struct BlueChipEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct BlueChipProvider: TimelineProvider {
    var fetchLive: Bool = true

    func placeholder(in context: Context) -> BlueChipEntry {
        BlueChipEntry(date: Date(), snapshot: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (BlueChipEntry) -> Void) {
        if context.isPreview { completion(placeholder(in: context)); return }
        completion(BlueChipEntry(date: Date(), snapshot: WidgetSnapshot.load() ?? .preview))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BlueChipEntry>) -> Void) {
        let live = fetchLive
        Task {
            var snap = WidgetSnapshot.load()
            if live, let s = snap, !s.positions.isEmpty || !(s.watchlist ?? []).isEmpty {
                snap = await WidgetQuotes.refresh(s).0
            }
            let entry = BlueChipEntry(date: Date(), snapshot: snap)
            completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(15 * 60))))
        }
    }
}

// MARK: - Mise en forme

enum WF {
    static func money(_ v: Double, _ code: String, signed: Bool = false, privacy: Bool) -> String {
        if privacy { return "•••••" }
        let style = FloatingPointFormatStyle<Double>.Currency(code: code).precision(.fractionLength(abs(v) >= 10_000 ? 0 : 2))
        return signed ? v.formatted(style.sign(strategy: .always())) : v.formatted(style)
    }

    static func pct(_ v: Double, signed: Bool = true, decimals: Int = 2, privacy: Bool) -> String {
        if privacy { return "•••%" }
        let style = FloatingPointFormatStyle<Double>.Percent().precision(.fractionLength(decimals))
        return signed ? v.formatted(style.sign(strategy: .always())) : v.formatted(style)
    }

    static func tint(_ v: Double) -> Color { v >= 0 ? .green : .red }

    static func countdown(_ date: Date) -> String {
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: date)).day ?? 0
        switch days {
        case ..<0: return "Done"
        case 0: return "Today"
        case 1: return "Tomorrow"
        default: return "in \(days)d"
        }
    }

    static func eventColor(_ type: String) -> Color {
        switch type {
        case "Quarterly Earnings": return .blue
        case "Annual Results": return .cyan
        case "Dividend Payment": return .green
        case "Ex-Dividend Date": return .mint
        case "Stock Split": return .purple
        case "Reverse Split": return .red
        case "Free Shares": return .yellow
        case "IPO": return .orange
        case "Spin-off": return .teal
        case "Macro": return .indigo
        case "Anniversary": return .pink
        default: return type.lowercased().contains("earning") ? .blue : (type.lowercased().contains("dividend") ? .green : .gray)
        }
    }
}

struct WidgetHeader: View {
    let title: String
    let icon: String
    let color: Color
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.caption.bold()).foregroundStyle(color)
            Text(title).font(.caption.bold()).foregroundStyle(color).lineLimit(1)
            Spacer(minLength: 0)
        }
    }
}

struct WidgetEmptyView: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "chart.pie.fill").font(.title2).foregroundStyle(.blue)
            Text(WidgetSnapshot.setupHint).font(.caption).multilineTextAlignment(.center).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct WidgetUpdatedFooter: View {
    let date: Date
    var body: some View {
        Text("Updated \(date.formatted(date: .omitted, time: .shortened))").font(.system(size: 9)).foregroundStyle(.tertiary)
    }
}

// MARK: - 1. Today's Moves

struct TodaysMovesView: View {
    let entry: BlueChipEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let s = entry.snapshot {
            let priv = s.privacyMode
            let rows = s.positions.map { (p: $0, m: s.move($0)) }
                .sorted { ($0.m?.impact ?? -.infinity) > ($1.m?.impact ?? -.infinity) }
            VStack(alignment: .leading, spacing: 6) {
                if family == .systemSmall {
                    WidgetHeader(title: "Today's Moves", icon: "arrow.up.arrow.down", color: .blue)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(WF.money(s.dayImpact, s.currency, signed: true, privacy: priv))
                            .font(.callout.bold().monospacedDigit()).foregroundStyle(WF.tint(s.dayImpact)).lineLimit(1).minimumScaleFactor(0.7)
                        Text(WF.pct(s.dayImpactPercent, privacy: priv))
                            .font(.caption2.bold().monospacedDigit()).foregroundStyle(WF.tint(s.dayImpact)).lineLimit(1)
                    }
                } else {
                    HStack(alignment: .firstTextBaseline) {
                        WidgetHeader(title: "Today's Moves", icon: "arrow.up.arrow.down", color: .blue)
                        Text(WF.money(s.dayImpact, s.currency, signed: true, privacy: priv))
                            .font(.callout.bold().monospacedDigit()).foregroundStyle(WF.tint(s.dayImpact)).lineLimit(1)
                        Text(WF.pct(s.dayImpactPercent, privacy: priv))
                            .font(.caption.bold().monospacedDigit()).foregroundStyle(WF.tint(s.dayImpact)).lineLimit(1)
                    }
                }
                if family == .systemSmall {
                    VStack(spacing: 4) {
                        ForEach(Array(rows.prefix(5).enumerated()), id: \.offset) { _, r in row(r.p, r.m, priv: priv, code: s.currency, showPrice: false) }
                    }
                    Spacer(minLength: 0)
                } else if family == .systemLarge {
                    VStack(spacing: 5) {
                        ForEach(Array(rows.prefix(11).enumerated()), id: \.offset) { _, r in row(r.p, r.m, priv: priv, code: s.currency, showPrice: true) }
                    }
                    Spacer(minLength: 0)
                    WidgetUpdatedFooter(date: entry.date)
                } else {
                    let shown = Array(rows.prefix(8))
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible())], alignment: .leading, spacing: 5) {
                        ForEach(Array(shown.enumerated()), id: \.offset) { _, r in row(r.p, r.m, priv: priv, code: s.currency, showPrice: false) }
                    }
                    Spacer(minLength: 0)
                }
            }
            .privacySensitive()
        } else {
            WidgetEmptyView()
        }
    }

    private func row(_ p: WidgetSnapshot.Position, _ m: (pct: Double, impact: Double)?, priv: Bool, code: String, showPrice: Bool) -> some View {
        HStack(spacing: 6) {
            Text(p.ticker).font(.caption.bold()).lineLimit(1)
            if showPrice {
                Text(priv ? "•••" : p.price.formatted(.number.precision(.fractionLength(2))))
                    .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
            Spacer(minLength: 2)
            if let m {
                Text(WF.pct(m.pct, privacy: priv))
                    .font(.caption2.bold().monospacedDigit()).foregroundStyle(WF.tint(m.pct))
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    .background(Capsule().fill(WF.tint(m.pct).opacity(0.14)))
                if showPrice {
                    Text(WF.money(m.impact, code, signed: true, privacy: priv))
                        .font(.caption2.monospacedDigit()).foregroundStyle(WF.tint(m.impact))
                        .frame(width: 78, alignment: .trailing)
                }
            } else {
                Text("—").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

struct TodaysMovesWidget: Widget {
    let kind = "BlueChipTodaysMoves"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BlueChipProvider()) { entry in
            TodaysMovesView(entry: entry).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Today's Moves")
        .description("The change of the day of each of your positions and its impact on your portfolio.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - 2. Performance YTD

struct PerformanceYTDView: View {
    let entry: BlueChipEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let s = entry.snapshot, family == .systemLarge {
            let priv = s.privacyMode
            VStack(alignment: .leading, spacing: 8) {
                WidgetHeader(title: "Performance YTD", icon: "chart.line.uptrend.xyaxis", color: .green)
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text(s.ytdPerformance.map { WF.pct($0, decimals: 1, privacy: priv) } ?? "—")
                        .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(WF.tint(s.ytdPerformance ?? 0))
                    VStack(alignment: .leading, spacing: 2) {
                        if let b = s.ytdBenchmark {
                            Text("S&P 500 \(WF.pct(b, decimals: 1, privacy: priv))").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            if let ytd = s.ytdPerformance {
                                Text("\(WF.pct(ytd - b, decimals: 1, privacy: priv)) vs index")
                                    .font(.caption.bold().monospacedDigit()).foregroundStyle(WF.tint(ytd - b))
                            }
                        }
                    }
                }
                chart(s).blur(radius: priv ? 6 : 0)
                HStack {
                    Text("Time-weighted return since January 1st, deposits excluded").font(.system(size: 9)).foregroundStyle(.tertiary)
                    Spacer()
                    WidgetUpdatedFooter(date: entry.date)
                }
            }
            .privacySensitive()
        } else if let s = entry.snapshot {
            let priv = s.privacyMode
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    WidgetHeader(title: "Performance YTD", icon: "chart.line.uptrend.xyaxis", color: .green)
                    Spacer(minLength: 0)
                    if let ytd = s.ytdPerformance {
                        Text(WF.pct(ytd, decimals: 1, privacy: priv))
                            .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(WF.tint(ytd)).lineLimit(1).minimumScaleFactor(0.6)
                    } else {
                        Text("—").font(.title.bold())
                    }
                    if let b = s.ytdBenchmark {
                        Text("S&P 500 \(WF.pct(b, decimals: 1, privacy: priv))").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        if let ytd = s.ytdPerformance {
                            let diff = ytd - b
                            Text("\(WF.pct(diff, decimals: 1, privacy: priv)) vs index")
                                .font(.caption.bold().monospacedDigit()).foregroundStyle(WF.tint(diff))
                        }
                    }
                    Spacer(minLength: 0)
                    Text("Deposits excluded").font(.system(size: 9)).foregroundStyle(.tertiary)
                }
                if family != .systemSmall {
                    chart(s).blur(radius: priv ? 6 : 0)
                }
            }
            .privacySensitive()
        } else {
            WidgetEmptyView()
        }
    }

    @ViewBuilder
    private func chart(_ s: WidgetSnapshot) -> some View {
        if s.ytdCurve.count > 1 {
            VStack(alignment: .trailing, spacing: 4) {
                Chart {
                    RuleMark(y: .value("Start", 100)).foregroundStyle(Color.gray.opacity(0.35)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    ForEach(s.benchmarkCurve, id: \.date) { p in
                        LineMark(x: .value("Date", p.date), y: .value("Value", p.value), series: .value("Series", "S&P 500"))
                            .foregroundStyle(Color.blue.opacity(0.8)).lineStyle(StrokeStyle(lineWidth: 1.2))
                    }
                    ForEach(s.ytdCurve, id: \.date) { p in
                        LineMark(x: .value("Date", p.date), y: .value("Value", p.value), series: .value("Series", "You"))
                            .foregroundStyle(.green).lineStyle(StrokeStyle(lineWidth: 2))
                    }
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: .automatic(includesZero: false))
                HStack(spacing: 8) {
                    Label("You", systemImage: "circle.fill").foregroundStyle(.green)
                    Label("S&P 500", systemImage: "circle.fill").foregroundStyle(.blue)
                }
                .font(.system(size: 9)).labelStyle(.titleAndIcon)
            }
        } else {
            Text("Open the Overview page in BlueChip to build your history.")
                .font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity)
        }
    }
}

struct PerformanceYTDWidget: Widget {
    let kind = "BlueChipPerformanceYTD"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BlueChipProvider()) { entry in
            PerformanceYTDView(entry: entry).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Performance YTD")
        .description("Your time-weighted return since January 1st, compared with the S&P 500.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - 3. Dividends This Month

struct DividendsMonthView: View {
    let entry: BlueChipEntry
    @Environment(\.widgetFamily) private var family

    private var monthName: String { Date().formatted(.dateTime.month(.wide)) }

    var body: some View {
        if let s = entry.snapshot {
            let priv = s.privacyMode
            let today = Calendar.current.startOfDay(for: Date())
            if family == .systemLarge {
                VStack(alignment: .leading, spacing: 6) {
                    WidgetHeader(title: "Dividends This Month", icon: "banknote", color: .green)
                    HStack(alignment: .firstTextBaseline) {
                        Text(WF.money(s.dividendsMonth, s.currency, privacy: priv))
                            .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(.green)
                        Spacer()
                        Text("\(monthName.capitalized) • net").font(.caption).foregroundStyle(.secondary)
                    }
                    Divider()
                    if s.dividendPayers.isEmpty {
                        Spacer(minLength: 0)
                        Text("No payment expected this month.").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    }
                    ForEach(Array(s.dividendPayers.prefix(11).enumerated()), id: \.offset) { _, p in
                        HStack(spacing: 6) {
                            let paid = (p.date ?? .distantFuture) < today
                            Image(systemName: paid ? "checkmark.circle.fill" : "circle").font(.caption).foregroundStyle(paid ? .green : .secondary)
                            Text(p.ticker).font(.callout.bold())
                            if let d = p.date {
                                Text(priv ? "•••" : d.formatted(.dateTime.day().month(.abbreviated))).font(.caption).foregroundStyle(.secondary)
                                if !paid { Text(priv ? "•••" : WF.countdown(d)).font(.caption2.bold()).padding(.horizontal, 5).background(Capsule().fill(Color.green.opacity(0.14))) }
                            }
                            Spacer(minLength: 2)
                            Text(WF.money(p.amount, s.currency, privacy: priv)).font(.callout.monospacedDigit())
                        }
                    }
                    Spacer(minLength: 0)
                }
                .privacySensitive()
            } else {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    WidgetHeader(title: "Dividends", icon: "banknote", color: .green)
                    Text(monthName.capitalized).font(.caption2).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Text(WF.money(s.dividendsMonth, s.currency, privacy: priv))
                        .font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.green).lineLimit(1).minimumScaleFactor(0.6)
                    Text(s.dividendPayers.isEmpty ? "No payment expected" : "\(priv ? "•" : String(s.dividendPayers.count)) payments • net")
                        .font(.caption2).foregroundStyle(.secondary)
                    if let next = s.dividendPayers.first(where: { ($0.date ?? .distantPast) >= today }), let date = next.date {
                        Text("Next: \(next.ticker) \(priv ? "•••" : WF.countdown(date).lowercased())")
                            .font(.caption2.bold()).lineLimit(1)
                    }
                }
                if family != .systemSmall {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(s.dividendPayers.prefix(5).enumerated()), id: \.offset) { _, p in
                            HStack(spacing: 6) {
                                let paid = (p.date ?? .distantFuture) < today
                                Image(systemName: paid ? "checkmark.circle.fill" : "circle")
                                    .font(.caption2).foregroundStyle(paid ? .green : .secondary)
                                Text(p.ticker).font(.caption.bold())
                                if let d = p.date {
                                    Text(priv ? "•••" : d.formatted(.dateTime.day().month(.abbreviated))).font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 2)
                                Text(WF.money(p.amount, s.currency, privacy: priv)).font(.caption.monospacedDigit())
                            }
                        }
                        if s.dividendPayers.count > 5 {
                            Text("+\(s.dividendPayers.count - 5) more").font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .privacySensitive()
            }
        } else {
            WidgetEmptyView()
        }
    }
}

struct DividendsMonthWidget: Widget {
    let kind = "BlueChipDividendsMonth"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BlueChipProvider(fetchLive: false)) { entry in
            DividendsMonthView(entry: entry).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Dividends This Month")
        .description("Net dividends your positions should pay this month.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - 4. Next Events

struct NextEventsView: View {
    let entry: BlueChipEntry
    @Environment(\.widgetFamily) private var family

    private var limit: Int {
        switch family {
        case .systemSmall: return 3
        case .systemLarge: return 10
        default: return 4
        }
    }

    var body: some View {
        if let s = entry.snapshot {
            let priv = s.privacyMode
            let today = Calendar.current.startOfDay(for: Date())
            let events = s.events.filter { $0.date >= today }.prefix(limit)
            VStack(alignment: .leading, spacing: 6) {
                WidgetHeader(title: "Next Events", icon: "calendar", color: .red)
                if events.isEmpty {
                    Spacer(minLength: 0)
                    Text("No events in the next 60 days.").font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                } else {
                    ForEach(Array(events.enumerated()), id: \.offset) { _, e in
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 2).fill(WF.eventColor(e.type)).frame(width: 3, height: family == .systemSmall ? 26 : 22)
                            if family == .systemSmall {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(e.ticker).font(.caption.bold()).lineLimit(1)
                                    Text(e.type).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer(minLength: 2)
                                Text(priv ? "•••" : WF.countdown(e.date)).font(.caption2.bold()).lineLimit(1)
                            } else {
                                Text(e.ticker).font(.caption.bold()).lineLimit(1)
                                Text(e.type).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                Spacer(minLength: 2)
                                Text(priv ? "•••" : WF.countdown(e.date)).font(.caption2.bold())
                                    .padding(.horizontal, 5).padding(.vertical, 1)
                                    .background(Capsule().fill(WF.eventColor(e.type).opacity(0.15)))
                                Text(priv ? "•••" : e.date.formatted(.dateTime.day().month(.abbreviated)))
                                    .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                                    .frame(width: 44, alignment: .trailing)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .privacySensitive()
        } else {
            WidgetEmptyView()
        }
    }
}

struct NextEventsWidget: Widget {
    let kind = "BlueChipNextEvents"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BlueChipProvider(fetchLive: false)) { entry in
            NextEventsView(entry: entry).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Next Events")
        .description("Upcoming earnings, dividends and other events from your BlueChip calendar.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

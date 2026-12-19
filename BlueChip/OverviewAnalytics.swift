import SwiftUI

// =========================================================================
// OVERVIEW : analyses sur l'historique reconstruit
// (rendements mensuels, contributeurs, risque, effet de change)
// =========================================================================

enum OverviewPeriod: String, CaseIterable, Identifiable {
    case m1 = "1M", m3 = "3M", ytd = "YTD", y1 = "1Y", y3 = "3Y", all = "ALL"
    var id: String { rawValue }

    var start: Date? {
        let cal = Calendar.current, now = Date()
        switch self {
        case .m1: return cal.date(byAdding: .month, value: -1, to: now)
        case .m3: return cal.date(byAdding: .month, value: -3, to: now)
        case .ytd: return cal.date(from: cal.dateComponents([.year], from: now))
        case .y1: return cal.date(byAdding: .year, value: -1, to: now)
        case .y3: return cal.date(byAdding: .year, value: -3, to: now)
        case .all: return nil
        }
    }

    var label: String {
        switch self {
        case .m1: return "the last month"
        case .m3: return "the last 3 months"
        case .ytd: return "this year"
        case .y1: return "the last 12 months"
        case .y3: return "the last 3 years"
        case .all: return "since your first transaction"
        }
    }
}

/// Variation d'une série cumulée sur la période (base = dernier point avant le début, sinon 0)
func overviewCumulativeChange(_ series: [StockPricePoint], from start: Date?) -> Double {
    guard let last = series.last?.close else { return 0 }
    guard let start else { return last }
    let base = series.last(where: { $0.date < start })?.close ?? 0
    return last - base
}

/// Points de la période, précédés du dernier point avant le début (base des calculs)
func overviewPeriodSlice(_ series: [StockPricePoint], from start: Date?) -> [StockPricePoint] {
    guard let start else { return series }
    let inside = series.filter { $0.date >= start }
    if let base = series.last(where: { $0.date < start }) { return [base] + inside }
    return inside
}

private func overviewColor(_ v: Double, scale: Double = 0.08) -> Color {
    let intensity = min(abs(v) / scale, 1)
    return (v >= 0 ? Color.green : Color.red).opacity(0.12 + 0.6 * intensity)
}

// MARK: - Heatmap des rendements mensuels

struct OverviewMonthlyReturnsCard: View {
    let history: PortfolioHistory?
    let privacyMode: Bool

    private struct YearRow: Identifiable {
        let year: Int
        var months: [Int: Double] = [:]
        var total: Double? = nil
        var id: Int { year }
    }

    /// Rendement "time-weighted" de chaque mois et de chaque année
    private var rows: [YearRow] {
        guard let perf = history?.performance, let first = perf.first else { return [] }
        let cal = Calendar.current
        var lastOfMonth: [(year: Int, month: Int, value: Double)] = []
        for p in perf {
            let c = cal.dateComponents([.year, .month], from: p.date)
            guard let y = c.year, let m = c.month else { continue }
            if let last = lastOfMonth.last, last.year == y, last.month == m {
                lastOfMonth[lastOfMonth.count - 1].value = p.close
            } else {
                lastOfMonth.append((y, m, p.close))
            }
        }
        var result: [Int: YearRow] = [:]
        var previous = first.close
        var yearStart: [Int: Double] = [:]
        var yearEnd: [Int: Double] = [:]
        for entry in lastOfMonth {
            if yearStart[entry.year] == nil { yearStart[entry.year] = previous }
            if previous > 0 { result[entry.year, default: YearRow(year: entry.year)].months[entry.month] = entry.value / previous - 1 }
            yearEnd[entry.year] = entry.value
            previous = entry.value
        }
        for (y, start) in yearStart where start > 0 {
            if let end = yearEnd[y] { result[y]?.total = end / start - 1 }
        }
        return result.values.sorted { $0.year > $1.year }
    }

    private var monthAverages: [Int: Double] {
        var sums: [Int: (Double, Int)] = [:]
        for r in rows { for (m, v) in r.months { let s = sums[m] ?? (0, 0); sums[m] = (s.0 + v, s.1 + 1) } }
        return sums.mapValues { $0.0 / Double($0.1) }
    }

    private let monthNames = Calendar.current.shortMonthSymbols

    var body: some View {
        OverviewCard(title: "Monthly Returns", icon: "square.grid.3x3.fill", color: .green) {
            Text("Performance mode • deposits don't count").font(.caption).foregroundColor(.secondary)
        } content: {
            let data = rows
            if data.isEmpty {
                Text("Add your transactions to see your monthly returns.").font(.callout).foregroundColor(.secondary)
            } else {
                Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                    GridRow {
                        Text("")
                        ForEach(0..<12, id: \.self) { i in
                            Text(monthNames[i]).font(.caption.bold()).foregroundColor(.secondary).frame(maxWidth: .infinity)
                        }
                        Text("Year").font(.caption.bold()).frame(maxWidth: .infinity)
                    }
                    ForEach(data) { row in
                        GridRow {
                            Text(String(row.year)).font(.callout.bold().monospacedDigit()).frame(width: 46, alignment: .leading)
                            ForEach(1...12, id: \.self) { m in cell(row.months[m]) }
                            cell(row.total, bold: true)
                        }
                    }
                    if data.count > 1 {
                        GridRow {
                            Text("Avg").font(.callout.bold()).foregroundColor(.secondary).frame(width: 46, alignment: .leading)
                            ForEach(1...12, id: \.self) { m in cell(monthAverages[m], faded: true) }
                            Text("")
                        }
                    }
                }
                HStack {
                    Text("Each cell = your time-weighted return for that month. The Avg row shows your average return for each calendar month.")
                        .font(.caption2).foregroundColor(.secondary)
                    Spacer()
                    BlueChipWatermark()
                }
            }
        }
    }

    @ViewBuilder
    private func cell(_ v: Double?, bold: Bool = false, faded: Bool = false) -> some View {
        if let v {
            Text(hzPct(v, signed: true, decimals: 1))
                .font(.system(size: 11, weight: bold ? .bold : .semibold).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.7)
                .blur(radius: privacyMode ? 4 : 0)
                .frame(maxWidth: .infinity, minHeight: 28)
                .background(RoundedRectangle(cornerRadius: 5).fill(overviewColor(v, scale: bold ? 0.25 : 0.08).opacity(faded ? 0.6 : 1)))
        } else {
            RoundedRectangle(cornerRadius: 5).fill(Color.gray.opacity(0.05)).frame(maxWidth: .infinity, minHeight: 28)
        }
    }
}

// MARK: - Analyse sur une période (contributeurs, risque, effet de change)

struct OverviewPeriodAnalysisCard: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let history: PortfolioHistory?
    let privacyMode: Bool

    @AppStorage("overview_analysis_period") private var periodRaw: String = OverviewPeriod.ytd.rawValue
    private var period: OverviewPeriod { OverviewPeriod(rawValue: periodRaw) ?? .ytd }

    var body: some View {
        OverviewCard(title: "Period Analysis", icon: "magnifyingglass.circle", color: .indigo) {
            Picker("", selection: $periodRaw) {
                ForEach(OverviewPeriod.allCases) { Text($0.rawValue).tag($0.rawValue) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
        } content: {
            if let history, history.performance.count > 2 {
                HStack(alignment: .top, spacing: 14) {
                    OverviewContributorsBlock(viewModel: viewModel, history: history, period: period, privacyMode: privacyMode)
                    OverviewRiskBlock(history: history, period: period, privacyMode: privacyMode)
                    OverviewCurrencyBlock(viewModel: viewModel, history: history, period: period, privacyMode: privacyMode)
                }
                .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Add your transactions to analyse your portfolio over time.").font(.callout).foregroundColor(.secondary)
            }
        }
    }
}

private struct OverviewBlock<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.headline)
                Text(subtitle).font(.caption).foregroundColor(.secondary)
            }
            Divider()
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.gray.opacity(0.06)))
    }
}

// MARK: Contributeurs

struct OverviewContributorsBlock: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let history: PortfolioHistory
    let period: OverviewPeriod
    let privacyMode: Bool

    @State private var showAll = false

    private var items: [(ticker: String, value: Double)] {
        history.tickerContribution
            .map { (ticker: $0.key, value: overviewCumulativeChange($0.value, from: period.start)) }
            .filter { abs($0.value) >= 0.5 }
            .sorted { $0.value > $1.value }
    }

    var body: some View {
        let all = items
        let total = all.reduce(0) { $0 + $1.value }
        let maxAbs = all.map { abs($0.value) }.max() ?? 1
        let shown = showAll || all.count <= 10 ? all : Array(all.prefix(5)) + Array(all.suffix(5))
        OverviewBlock(title: "Contributors", subtitle: "Who made or lost you money over \(period.label)") {
            if all.isEmpty {
                Text("No gains or losses over this period.").font(.callout).foregroundColor(.secondary)
            } else {
                VStack(spacing: 7) {
                    ForEach(shown.indices, id: \.self) { i in
                        let item = shown[i]
                        let held = viewModel.positions.contains { $0.ticker.uppercased() == item.ticker }
                        HStack(spacing: 8) {
                            Text(item.ticker).font(.callout.bold()).frame(width: 62, alignment: .leading)
                                .foregroundColor(held ? .primary : .secondary)
                                .stockDetailLink(item.ticker)
                            GeometryReader { geo in
                                Capsule().fill((item.value >= 0 ? Color.green : Color.red).opacity(0.75))
                                    .frame(width: max(3, geo.size.width * abs(item.value) / maxAbs))
                            }
                            .frame(height: 8)
                            Text(hzMoney(item.value, viewModel.preferredCurrency, signed: true))
                                .font(.caption.monospacedDigit().weight(.semibold))
                                .foregroundColor(item.value >= 0 ? .green : .red)
                                .frame(width: 92, alignment: .trailing)
                                .blur(radius: privacyMode ? 4 : 0)
                        }
                    }
                }
                if all.count > 10 {
                    Button(showAll ? "Show top and bottom 5" : "Show all \(all.count)") { withAnimation { showAll.toggle() } }
                        .buttonStyle(.link).font(.caption)
                }
                Divider()
                HStack {
                    Text("Total").font(.callout.bold())
                    Spacer()
                    Text(hzMoney(total, viewModel.preferredCurrency, signed: true)).font(.callout.bold().monospacedDigit())
                        .foregroundColor(total >= 0 ? .green : .red).blur(radius: privacyMode ? 4 : 0)
                }
                Text("Price gains, realized or not, in \(viewModel.preferredCurrency). Grey tickers are positions you sold.")
                    .font(.caption2).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: Risque

struct OverviewRiskBlock: View {
    let history: PortfolioHistory
    let period: OverviewPeriod
    let privacyMode: Bool

    private let riskFree = 0.02

    private struct Metrics {
        var volatility: Double
        var maxDrawdown: Double
        var sharpe: Double?
        var beta: Double?
        var correlation: Double?
        var best: (date: Date, value: Double)
        var worst: (date: Date, value: Double)
        var upDays: Double
    }

    private var metrics: Metrics? {
        let slice = overviewPeriodSlice(history.performance, from: period.start)
        guard slice.count > 5 else { return nil }
        var returns: [(date: Date, r: Double)] = []
        for i in 1..<slice.count where slice[i - 1].close > 0 {
            returns.append((slice[i].date, slice[i].close / slice[i - 1].close - 1))
        }
        guard returns.count > 3 else { return nil }
        let rs = returns.map(\.r)
        let mean = rs.reduce(0, +) / Double(rs.count)
        let variance = rs.reduce(0) { $0 + pow($1 - mean, 2) } / Double(rs.count - 1)
        let vol = sqrt(variance) * sqrt(252)

        var peak = slice[0].close, maxDD = 0.0
        for p in slice { peak = max(peak, p.close); if peak > 0 { maxDD = min(maxDD, p.close / peak - 1) } }

        let sharpe = vol > 0 ? (mean * 252 - riskFree) / vol : nil

        // Bêta / corrélation avec le S&P 500 (mêmes jours)
        let cal = Calendar.current
        var bench: [Date: Double] = [:]
        for p in history.benchmark { bench[cal.startOfDay(for: p.date)] = p.close }
        var pairs: [(Double, Double)] = []
        for i in 1..<slice.count {
            let d0 = cal.startOfDay(for: slice[i - 1].date), d1 = cal.startOfDay(for: slice[i].date)
            guard let b0 = bench[d0], let b1 = bench[d1], b0 > 0, slice[i - 1].close > 0 else { continue }
            pairs.append((slice[i].close / slice[i - 1].close - 1, b1 / b0 - 1))
        }
        var beta: Double? = nil, corr: Double? = nil
        if pairs.count > 10 {
            let mp = pairs.map(\.0).reduce(0, +) / Double(pairs.count)
            let mm = pairs.map(\.1).reduce(0, +) / Double(pairs.count)
            let cov = pairs.reduce(0) { $0 + ($1.0 - mp) * ($1.1 - mm) }
            let varM = pairs.reduce(0) { $0 + pow($1.1 - mm, 2) }
            let varP = pairs.reduce(0) { $0 + pow($1.0 - mp, 2) }
            if varM > 0 { beta = cov / varM }
            if varM > 0, varP > 0 { corr = cov / sqrt(varM * varP) }
        }
        let best = returns.max { $0.r < $1.r }!
        let worst = returns.min { $0.r < $1.r }!
        let up = Double(rs.filter { $0 > 0 }.count) / Double(rs.count)
        return Metrics(volatility: vol, maxDrawdown: maxDD, sharpe: sharpe, beta: beta, correlation: corr,
                       best: (best.date, best.r), worst: (worst.date, worst.r), upDays: up)
    }

    var body: some View {
        OverviewBlock(title: "Risk", subtitle: "How bumpy the ride was over \(period.label)") {
            if let m = metrics {
                VStack(spacing: 9) {
                    row("Volatility", hzPct(m.volatility, decimals: 1),
                        tag: m.volatility < 0.15 ? ("Low", Color.green) : (m.volatility < 0.25 ? ("Medium", Color.orange) : ("High", Color.red)),
                        help: "How much your portfolio swings in a typical year. The S&P 500 is usually around 15–20%.")
                    row("Deepest drop", hzPct(m.maxDrawdown, signed: true, decimals: 1),
                        tag: m.maxDrawdown > -0.10 ? ("Mild", Color.green) : (m.maxDrawdown > -0.20 ? ("Moderate", Color.orange) : ("Severe", Color.red)),
                        help: "The largest fall from a high point to a low point during the period.")
                    row("Sharpe ratio", m.sharpe.map { $0.formatted(.number.precision(.fractionLength(2))) } ?? "—",
                        tag: m.sharpe.map { $0 >= 1 ? ("Good", Color.green) : ($0 >= 0.5 ? ("OK", Color.orange) : ("Weak", Color.red)) },
                        help: "Return earned for each unit of risk taken (above a 2% risk-free rate). Above 1 is good.")
                    row("Beta vs S&P 500", m.beta.map { $0.formatted(.number.precision(.fractionLength(2))) } ?? "—",
                        tag: m.beta.map { $0 > 1.2 ? ("Bolder", Color.orange) : ($0 < 0.8 ? ("Calmer", Color.green) : ("Like market", Color.blue)) },
                        help: "1.2 means your portfolio tends to move 12% when the S&P 500 moves 10%.")
                    row("Correlation", m.correlation.map { $0.formatted(.number.precision(.fractionLength(2))) } ?? "—", tag: nil,
                        help: "How closely you follow the S&P 500, from −1 (opposite) to 1 (identical).")
                    row("Best day", "\(hzPct(m.best.value, signed: true)) • \(m.best.date.formatted(.dateTime.day().month(.abbreviated).year(.twoDigits)))", tag: nil,
                        help: "Your biggest one-day gain over the period.")
                    row("Worst day", "\(hzPct(m.worst.value, signed: true)) • \(m.worst.date.formatted(.dateTime.day().month(.abbreviated).year(.twoDigits)))", tag: nil,
                        help: "Your biggest one-day loss over the period.")
                    row("Days up", hzPct(m.upDays, decimals: 0), tag: nil, help: "Share of trading days your portfolio ended higher.")
                }
                Text("Based on your daily performance (deposits excluded). Hover a line for an explanation.")
                    .font(.caption2).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Not enough history for this period.").font(.callout).foregroundColor(.secondary)
            }
        }
    }

    private func row(_ label: String, _ value: String, tag: (String, Color)?, help: String) -> some View {
        HStack(spacing: 6) {
            Text(label).font(.callout).foregroundColor(.secondary)
            Spacer()
            if let tag {
                Text(tag.0).font(.caption2.bold()).foregroundColor(tag.1)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule().fill(tag.1.opacity(0.12)))
            }
            Text(value).font(.callout.weight(.semibold).monospacedDigit()).lineLimit(1)
                .blur(radius: privacyMode ? 4 : 0)
        }
        .help(help)
    }
}

// MARK: Effet de change

struct OverviewCurrencyBlock: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let history: PortfolioHistory
    let period: OverviewPeriod
    let privacyMode: Bool

    private var code: String { viewModel.preferredCurrency }
    private var prefMajor: String { CurrencyConverter.normalize(code).major }

    private var fxEffect: Double { overviewCumulativeChange(history.fxEffect, from: period.start) }
    private var totalGain: Double {
        history.tickerContribution.values.reduce(0) { $0 + overviewCumulativeChange($1, from: period.start) }
    }

    /// Part des titres cotés dans une autre devise que la devise préférée
    private var exposure: [(currency: String, share: Double)] {
        let total = viewModel.totalValue
        guard total > 0 else { return [] }
        var dict: [String: Double] = [:]
        for p in viewModel.positions {
            let major = CurrencyConverter.normalize(p.currency.isEmpty ? code : p.currency).major
            if major != prefMajor { dict[major, default: 0] += p.currentValueEUR }
        }
        return dict.map { (currency: $0.key, share: $0.value / total) }.sorted { $0.share > $1.share }
    }

    private func rateChange(_ series: [StockPricePoint]) -> Double? {
        let slice = overviewPeriodSlice(series, from: period.start)
        guard let f = slice.first?.close, let l = slice.last?.close, f > 0 else { return nil }
        return l / f - 1
    }

    var body: some View {
        let fx = fxEffect, gain = totalGain
        OverviewBlock(title: "Currency Effect", subtitle: "What exchange rates added or removed over \(period.label)") {
            VStack(spacing: 9) {
                line("Your gains", hzMoney(gain, code, signed: true), color: gain >= 0 ? .green : .red)
                line("of which currency effect", hzMoney(fx, code, signed: true), color: fx >= 0 ? .green : .red)
                line("Gains from the stocks themselves", hzMoney(gain - fx, code, signed: true), color: gain - fx >= 0 ? .green : .red, bold: true)
            }
            if abs(gain) > 1 {
                Text(fx >= 0
                     ? "Exchange rates helped you: \(hzMoney(abs(fx), code)) of your result comes from currencies."
                     : "Exchange rates cost you \(hzMoney(abs(fx), code)): your stocks did better than your \(code) result shows.")
                    .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                    .blur(radius: privacyMode ? 4 : 0)
            }
            Divider()
            let rateKeys = history.fxRates.keys.sorted()
            ForEach(rateKeys, id: \.self) { key in
                if let series = history.fxRates[key], let ch = rateChange(series) {
                    line("\(key) → \(prefMajor)", hzPct(ch, signed: true), color: ch >= 0 ? .green : .red)
                }
            }
            let exp = exposure
            ForEach(exp.indices, id: \.self) { i in
                line("Portfolio in \(exp[i].currency)", hzPct(exp[i].share, decimals: 1), color: .primary)
            }
            Text("When the \(exposure.first?.currency ?? "dollar") falls against the \(prefMajor), your foreign stocks are worth less in \(prefMajor) even if their price doesn't move.")
                .font(.caption2).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func line(_ label: String, _ value: String, color: Color, bold: Bool = false) -> some View {
        HStack {
            Text(label).font(bold ? .callout.bold() : .callout).foregroundColor(bold ? .primary : .secondary)
            Spacer()
            Text(value).font(.callout.weight(bold ? .bold : .semibold).monospacedDigit()).foregroundColor(color)
                .lineLimit(1).blur(radius: privacyMode ? 4 : 0)
        }
    }
}

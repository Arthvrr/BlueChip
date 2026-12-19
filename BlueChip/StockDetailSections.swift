import SwiftUI

// =========================================================================
// STOCK DETAIL : sections (marché, position, ancienne position, watchlist, thèse, events, transactions)
// =========================================================================

// MARK: - Briques

struct StockDetailSectionCard<Content: View>: View {
    let title: String
    let icon: String
    var color: Color = .blue
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon)
                .font(.headline)
                .foregroundStyle(color)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(NSColor.controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.gray.opacity(0.15), lineWidth: 1))
    }
}

struct StockStatTile: View {
    let label: String
    let value: String
    var color: Color = .primary
    var help: String? = nil
    var hidden: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundColor(.secondary).lineLimit(1)
            Text(value)
                .font(.system(.body, design: .rounded).weight(.semibold).monospacedDigit())
                .foregroundColor(color)
                .lineLimit(1).minimumScaleFactor(0.7)
                .blur(radius: hidden ? 6 : 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.gray.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
        .help(help ?? "")
    }
}

private let stockTileColumns = [GridItem(.adaptive(minimum: 150), spacing: 10)]

private func signColor(_ v: Double) -> Color { v > 0 ? .green : (v < 0 ? .red : .primary) }

/// Score qualité (0…1) à partir des critères Fundamentals
func stockQualityScore(values: [String: Double]?, criteria: [FundamentalCriterion]) -> Double? {
    let maxScore = criteria.reduce(0) { $0 + $1.weight * 2.0 }
    guard let values, !values.isEmpty, maxScore > 0 else { return nil }
    let score = criteria.reduce(0.0) { sum, crit in
        guard let v = values[crit.id.uuidString] else { return sum }
        return sum + ScoreEngine.getScoreStatus(value: v, criterion: crit).points
    }
    return score / maxScore
}

private func qualityColor(_ q: Double) -> Color { q >= 0.75 ? .green : (q >= 0.5 ? .orange : .red) }

// MARK: - Marché

struct StockMarketSection: View {
    let summary: StockChartResponse?
    let info: StockMarketInfo?
    let currency: String
    let livePrice: Double

    private func perf(daysBack: Int? = nil, ytd: Bool = false) -> Double? {
        guard let pts = summary?.points, let last = pts.last, livePrice > 0 else { return nil }
        let cal = Calendar.current
        let target: Date
        if ytd {
            guard let start = cal.date(from: cal.dateComponents([.year], from: Date())) else { return nil }
            // dernière clôture de l'année précédente
            guard let base = pts.last(where: { $0.date < start }) else { return nil }
            return livePrice / base.close - 1
        }
        guard let d = daysBack, let t = cal.date(byAdding: .day, value: -d, to: last.date) else { return nil }
        target = t
        guard let firstDate = pts.first?.date, target >= firstDate.addingTimeInterval(-7 * 86_400) else { return nil }
        guard let base = stockNearestPoint(pts, to: target), base.close > 0 else { return nil }
        return livePrice / base.close - 1
    }

    private func pctText(_ v: Double?) -> String { v.map { hzPct($0, signed: true) } ?? "—" }

    var body: some View {
        StockDetailSectionCard(title: "Market", icon: "chart.line.uptrend.xyaxis", color: .blue) {
            if let i = info, let lo = i.week52Low, let hi = i.week52High, hi > lo {
                FiftyTwoWeekBar(low: lo, high: hi, price: livePrice, currency: currency)
            }
            LazyVGrid(columns: stockTileColumns, spacing: 10) {
                let items: [(String, Double?)] = [
                    ("1 Month", perf(daysBack: 30)), ("3 Months", perf(daysBack: 91)), ("YTD", perf(ytd: true)),
                    ("1 Year", perf(daysBack: 365)), ("3 Years", perf(daysBack: 365 * 3)), ("5 Years", perf(daysBack: 365 * 5 - 7))
                ]
                ForEach(items.indices, id: \.self) { idx in
                    let item = items[idx]
                    StockStatTile(label: item.0, value: pctText(item.1), color: signColor(item.1 ?? 0))
                }
                if let i = info {
                    if let h = i.dayHigh, let l = i.dayLow {
                        StockStatTile(label: "Day range", value: "\(stockPriceText(l, currency)) – \(stockPriceText(h, currency))")
                    }
                    if let v = i.volume, v > 0 {
                        StockStatTile(label: "Volume", value: v.formatted(.number.notation(.compactName)))
                    }
                    if !i.exchange.isEmpty { StockStatTile(label: "Exchange", value: i.exchange) }
                    if !i.instrumentType.isEmpty { StockStatTile(label: "Type", value: i.instrumentType.capitalized) }
                }
            }
        }
    }
}

struct FiftyTwoWeekBar: View {
    let low: Double
    let high: Double
    let price: Double
    let currency: String

    private var fraction: Double { min(max((price - low) / (high - low), 0), 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("52-week range").font(.caption).foregroundColor(.secondary)
                Spacer()
                Text(hzPct(price / high - 1, signed: true) + " from high")
                    .font(.caption.monospacedDigit()).foregroundColor(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(LinearGradient(colors: [.red.opacity(0.5), .orange.opacity(0.5), .green.opacity(0.5)], startPoint: .leading, endPoint: .trailing))
                        .frame(height: 6)
                    Circle().fill(Color.primary).frame(width: 12, height: 12)
                        .offset(x: max(0, geo.size.width * fraction - 6))
                }
            }
            .frame(height: 12)
            HStack {
                Text(stockPriceText(low, currency)).font(.caption2.monospacedDigit())
                Spacer()
                Text(stockPriceText(high, currency)).font(.caption2.monospacedDigit())
            }
            .foregroundColor(.secondary)
        }
    }
}

// MARK: - Position actuelle

struct StockPositionSection: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let position: Position
    let transactions: [Transaction]
    let marginOfSafety: Double
    let privacyMode: Bool

    private var code: String { viewModel.preferredCurrency }
    private var weight: Double { viewModel.totalValue > 0 ? position.currentValueEUR / viewModel.totalValue : 0 }
    private var quality: Double? { stockQualityScore(values: position.fundamentalValues, criteria: viewModel.fundamentalCriteria) }
    private var yieldOnCost: Double { position.investedAmountEUR > 0 ? position.totalDividendEUR / position.investedAmountEUR : 0 }

    var body: some View {
        StockDetailSectionCard(title: "My Position", icon: "briefcase.fill", color: .indigo) {
            LazyVGrid(columns: stockTileColumns, spacing: 10) {
                StockStatTile(label: "Shares", value: position.quantity.formatted(.number.precision(.fractionLength(0...4))), hidden: privacyMode)
                StockStatTile(label: "Avg cost", value: stockPriceText(position.averageCost, position.currency), hidden: privacyMode)
                StockStatTile(label: "Market value", value: hzMoney(position.currentValueEUR, code), hidden: privacyMode)
                StockStatTile(label: "Amount paid", value: hzMoney(position.investedAmountEUR, code), hidden: privacyMode)
                StockStatTile(label: "Unrealized P/L", value: hzMoney(position.roiValue, code, signed: true), color: signColor(position.roiValue), hidden: privacyMode)
                StockStatTile(label: "Unrealized P/L %", value: hzPct(position.roiPercent, signed: true), color: signColor(position.roiPercent), hidden: privacyMode)
                StockStatTile(label: "Portfolio weight", value: hzPct(weight), hidden: privacyMode)
                StockStatTile(label: "Held since", value: position.purchaseDate.formatted(date: .abbreviated, time: .omitted),
                              help: "\(position.daysHeld) days", hidden: privacyMode)
                StockStatTile(label: "Expected dividends / yr", value: hzMoney(position.totalDividendEUR, code), color: .green, hidden: privacyMode)
                StockStatTile(label: "Yield on cost", value: hzPct(yieldOnCost), hidden: privacyMode)
                if let q = quality {
                    StockStatTile(label: "Quality score", value: hzPct(q, decimals: 0), color: qualityColor(q), help: "Fundamentals score", hidden: privacyMode)
                }
            }
            profileRow
            if let segments = position.revenueExposures, !segments.isEmpty { exposureBar(segments) }
        }
    }

    @ViewBuilder
    private var profileRow: some View {
        let tags = [position.sector, position.country, position.marketCap].filter { !$0.isEmpty }
        if !tags.isEmpty || !position.dividendMonths.isEmpty {
            HStack(spacing: 6) {
                ForEach(tags, id: \.self) { tag in
                    Text(tag).font(.caption).padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.indigo.opacity(0.12), in: Capsule())
                }
                if !position.dividendMonths.isEmpty {
                    let months = position.dividendMonths.sorted().map { Calendar.current.shortMonthSymbols[max(0, min(11, $0 - 1))] }
                    Text("Pays in " + months.joined(separator: ", "))
                        .font(.caption).padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.green.opacity(0.12), in: Capsule())
                }
            }
        }
    }

    private func exposureBar(_ segments: [RevenueSegment]) -> some View {
        let sorted = segments.sorted { $0.percentage > $1.percentage }
        let palette: [Color] = [.blue, .purple, .teal, .orange, .pink, .green, .yellow, .gray]
        return VStack(alignment: .leading, spacing: 6) {
            Text("Revenue exposure").font(.caption).foregroundColor(.secondary)
            GeometryReader { geo in
                HStack(spacing: 1) {
                    ForEach(Array(sorted.enumerated()), id: \.element.id) { idx, seg in
                        Rectangle().fill(palette[idx % palette.count])
                            .frame(width: max(2, geo.size.width * seg.percentage / max(1, sorted.reduce(0) { $0 + $1.percentage })))
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 8)
            HStack(spacing: 10) {
                ForEach(Array(sorted.prefix(6).enumerated()), id: \.element.id) { idx, seg in
                    HStack(spacing: 4) {
                        Circle().fill(palette[idx % palette.count]).frame(width: 7, height: 7)
                        Text("\(seg.regionName) \(seg.percentage.formatted(.number.precision(.fractionLength(0))))%").font(.caption2)
                    }
                }
            }
        }
    }
}

// MARK: - Ventes / ancienne position

struct StockPastSection: View {
    let transactions: [Transaction]
    let livePriceConverted: Double
    let currencyCode: String
    let isClosed: Bool
    let privacyMode: Bool

    private var buys: [Transaction] { transactions.filter { $0.type == .buy } }
    private var sells: [Transaction] { transactions.filter { $0.type == .sell } }
    private var boughtQty: Double { buys.reduce(0) { $0 + $1.quantity } }
    private var boughtAmount: Double { buys.reduce(0) { $0 + $1.amountEUR } }
    private var soldQty: Double { sells.reduce(0) { $0 + $1.quantity } }
    private var soldAmount: Double { sells.reduce(0) { $0 + $1.amountEUR } }
    private var dividends: Double { transactions.filter { $0.type == .dividend }.reduce(0) { $0 + $1.amountEUR } }
    private var avgEntry: Double { boughtQty > 0 ? boughtAmount / boughtQty : 0 }
    private var avgExit: Double { soldQty > 0 ? soldAmount / soldQty : 0 }
    private var realized: Double { soldAmount - avgEntry * soldQty }
    private var realizedPct: Double { avgEntry * soldQty > 0 ? realized / (avgEntry * soldQty) : 0 }
    private var valueIfKept: Double { soldQty * livePriceConverted }
    private var keptDelta: Double { valueIfKept - soldAmount }
    private var sinceExit: Double { avgExit > 0 && livePriceConverted > 0 ? livePriceConverted / avgExit - 1 : 0 }

    private var holdingText: String {
        guard let first = buys.first?.date, let last = sells.last?.date else { return "—" }
        let days = Calendar.current.dateComponents([.day], from: first, to: last).day ?? 0
        return days >= 365 ? String(format: "%.1f years", Double(days) / 365.25) : "\(days) days"
    }

    var body: some View {
        StockDetailSectionCard(title: isClosed ? "Past Position" : "Sales History", icon: "clock.arrow.circlepath", color: .gray) {
            LazyVGrid(columns: stockTileColumns, spacing: 10) {
                StockStatTile(label: "Shares bought", value: boughtQty.formatted(.number.precision(.fractionLength(0...4))), hidden: privacyMode)
                StockStatTile(label: "Total bought", value: hzMoney(boughtAmount, currencyCode), hidden: privacyMode)
                StockStatTile(label: "Shares sold", value: soldQty.formatted(.number.precision(.fractionLength(0...4))), hidden: privacyMode)
                StockStatTile(label: "Total sold", value: hzMoney(soldAmount, currencyCode), hidden: privacyMode)
                StockStatTile(label: "Avg entry price", value: hzMoney(avgEntry, currencyCode), help: "Total bought / shares bought, in \(currencyCode)", hidden: privacyMode)
                StockStatTile(label: "Avg exit price", value: hzMoney(avgExit, currencyCode), help: "Total sold / shares sold, in \(currencyCode)", hidden: privacyMode)
                StockStatTile(label: "Realized P/L", value: hzMoney(realized, currencyCode, signed: true), color: signColor(realized),
                              help: "Total sold − (avg entry price × shares sold)", hidden: privacyMode)
                StockStatTile(label: "Realized P/L %", value: hzPct(realizedPct, signed: true), color: signColor(realizedPct), hidden: privacyMode)
                if dividends > 0 {
                    StockStatTile(label: "Dividends received", value: hzMoney(dividends, currencyCode), color: .green, hidden: privacyMode)
                    StockStatTile(label: "Total return", value: hzMoney(realized + dividends, currencyCode, signed: true),
                                  color: signColor(realized + dividends), help: "Realized P/L + dividends", hidden: privacyMode)
                }
                if isClosed { StockStatTile(label: "Holding period", value: holdingText, hidden: privacyMode) }
                if let last = sells.last { StockStatTile(label: "Last sale", value: last.date.formatted(date: .abbreviated, time: .omitted), hidden: privacyMode) }
            }
            if soldQty > 0 && livePriceConverted > 0 { ifKeptBanner }
        }
    }

    private var ifKeptBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: keptDelta > 0 ? "arrow.uturn.backward.circle.fill" : "checkmark.seal.fill")
                .font(.title2)
                .foregroundColor(keptDelta > 0 ? .orange : .green)
            VStack(alignment: .leading, spacing: 2) {
                Text("If you had kept the \(soldQty.formatted(.number.precision(.fractionLength(0...4)))) shares sold")
                    .font(.subheadline.bold())
                Text("They would be worth \(hzMoney(valueIfKept, currencyCode)) today, \(hzMoney(keptDelta, currencyCode, signed: true)) vs what you sold them for (\(hzPct(sinceExit, signed: true)) since your average exit).")
                    .font(.caption).foregroundColor(.secondary)
            }
            .blur(radius: privacyMode ? 6 : 0)
            Spacer()
        }
        .padding(12)
        .background((keptDelta > 0 ? Color.orange : Color.green).opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - Watchlist

struct StockWatchlistSection: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let item: WatchlistItem
    let livePrice: Double
    let marginOfSafety: Double
    let currency: String

    private var price: Double { livePrice > 0 ? livePrice : item.currentPrice }
    private var fair: Double { item.fairPrice(marginOfSafety: marginOfSafety) }
    private var quality: Double? { stockQualityScore(values: item.fundamentalValues, criteria: viewModel.fundamentalCriteria) }

    private func upside(_ target: Double) -> Double? { target > 0 && price > 0 ? target / price - 1 : nil }
    private func num(_ v: Double) -> String { v > 0 ? v.formatted(.number.precision(.fractionLength(1))) : "—" }

    var body: some View {
        StockDetailSectionCard(title: "Watchlist", icon: "eye.fill", color: .cyan) {
            LazyVGrid(columns: stockTileColumns, spacing: 10) {
                StockStatTile(label: "Target price", value: item.targetPrice > 0 ? stockPriceText(item.targetPrice, currency) : "—")
                if let u = upside(item.targetPrice) { StockStatTile(label: "Target upside", value: hzPct(u, signed: true), color: signColor(u)) }
                StockStatTile(label: "Fair price", value: fair > 0 ? stockPriceText(fair, currency) : "—",
                              help: "Average of GuruFocus and TipRanks, minus your margin of safety")
                if let u = upside(fair) { StockStatTile(label: "Fair price upside", value: hzPct(u, signed: true), color: signColor(u)) }
                StockStatTile(label: "P/E (current)", value: num(item.currentPE))
                StockStatTile(label: "P/E (forward)", value: num(item.forwardPE))
                StockStatTile(label: "P/E (10Y avg)", value: num(item.historicalPE10Y))
                StockStatTile(label: "PEG", value: item.peg > 0 ? item.peg.formatted(.number.precision(.fractionLength(2))) : "—")
            }
            if !item.note.isEmpty {
                Text(item.note).font(.callout).foregroundColor(.secondary)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.gray.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
            }
        }
    }
}

// MARK: - Events

struct StockEventsSection: View {
    let events: [CalendarEvent]

    private var upcoming: [CalendarEvent] { events.filter { $0.date >= Calendar.current.startOfDay(for: Date()) } }
    private var recent: [CalendarEvent] { Array(events.filter { $0.date < Calendar.current.startOfDay(for: Date()) }.suffix(5).reversed()) }

    var body: some View {
        if !events.isEmpty {
            StockDetailSectionCard(title: "Events", icon: "calendar", color: .orange) {
                if !upcoming.isEmpty {
                    Text("Upcoming").font(.caption.bold()).foregroundColor(.secondary)
                    ForEach(upcoming.prefix(6)) { row($0) }
                }
                if !recent.isEmpty {
                    Text("Recent").font(.caption.bold()).foregroundColor(.secondary)
                    ForEach(recent) { row($0) }
                }
            }
        }
    }

    private func row(_ e: CalendarEvent) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(e.type.color).frame(width: 4, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(e.type.rawValue).font(.callout.bold())
                if !e.note.isEmpty { Text(e.note).font(.caption).foregroundColor(.secondary).lineLimit(1) }
            }
            Spacer()
            Text(e.date.formatted(date: .abbreviated, time: e.hasTime ? .shortened : .omitted))
                .font(.caption.monospacedDigit()).foregroundColor(.secondary)
            if e.date >= Date(), let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: e.date).day {
                Text(days == 0 ? "Today" : "in \(days)d").font(.caption2.bold())
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(e.type.color.opacity(0.15), in: Capsule())
            }
        }
    }
}

// MARK: - Transactions

struct StockTransactionsSection: View {
    let transactions: [Transaction]
    let currencyCode: String
    let privacyMode: Bool

    private func color(_ t: TransactionType) -> Color {
        switch t {
        case .buy: return .green
        case .sell: return .red
        case .dividend: return .yellow
        default: return .gray
        }
    }

    var body: some View {
        if !transactions.isEmpty {
            StockDetailSectionCard(title: "Transactions (\(transactions.count))", icon: "arrow.left.arrow.right", color: .orange) {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                    GridRow {
                        Text("Date"); Text("Type"); Text("Shares").gridColumnAlignment(.trailing)
                        Text("Amount").gridColumnAlignment(.trailing); Text("Per share").gridColumnAlignment(.trailing); Text("Note")
                    }
                    .font(.caption.bold()).foregroundColor(.secondary)
                    Divider()
                    ForEach(transactions.reversed()) { tx in
                        GridRow {
                            Text(tx.date.formatted(date: .abbreviated, time: .omitted)).monospacedDigit()
                            HStack(spacing: 5) {
                                Image(systemName: tx.type.icon).foregroundColor(color(tx.type))
                                Text(tx.type.rawValue)
                            }
                            Text(tx.quantity > 0 ? tx.quantity.formatted(.number.precision(.fractionLength(0...4))) : "—")
                                .monospacedDigit().blur(radius: privacyMode ? 5 : 0)
                            Text(hzMoney(tx.amountEUR, currencyCode)).monospacedDigit().blur(radius: privacyMode ? 5 : 0)
                            Text(tx.quantity > 0 ? hzMoney(tx.amountEUR / tx.quantity, currencyCode) : "—").monospacedDigit()
                                .foregroundColor(.secondary).blur(radius: privacyMode ? 5 : 0)
                            Text(tx.note).foregroundColor(.secondary).lineLimit(1)
                        }
                        .font(.callout)
                    }
                }
            }
        }
    }
}

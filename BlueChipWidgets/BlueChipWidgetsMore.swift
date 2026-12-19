//
//  BlueChipWidgetsMore.swift
//  BlueChipWidgets
//
//  5 widgets (petite, moyenne et grande taille) :
//  Total Portfolio, Composition, Watchlist, Monthly Dividends, Goals.
//  Même instantané que les autres widgets (App Group) ; mode privé = tous les chiffres masqués.
//

import WidgetKit
import SwiftUI
import Charts

// MARK: - Outils communs

extension WF {
    static let palette: [Color] = [.blue, .green, .orange, .purple, .pink, .teal, .yellow, .red, .mint, .indigo, .cyan, .brown]

    /// Montant compact (12,3 k€) pour les petites cases
    static func compact(_ v: Double, _ code: String, privacy: Bool) -> String {
        if privacy { return "•••" }
        return v.formatted(.currency(code: code).notation(.compactName).precision(.fractionLength(abs(v) >= 1000 ? 1 : 0)))
    }

    /// Valeur d'un objectif selon son type ("currency", "percent" ×100, "count")
    static func goalValue(_ v: Double, kind: String, code: String, privacy: Bool) -> String {
        if privacy { return "•••" }
        switch kind {
        case "percent": return (v / 100).formatted(.percent.precision(.fractionLength(1)))
        case "count": return Int(v.rounded()).formatted()
        default: return v.formatted(.currency(code: code).precision(.fractionLength(abs(v) >= 10_000 ? 0 : 2)))
        }
    }
}

extension WidgetSnapshot {
    struct Slice: Identifiable {
        let name: String
        let value: Double
        let weight: Double
        var id: String { name }
    }

    /// Répartition par position (cash compris), triée par poids
    var positionSlices: [Slice] {
        var items = positions.map { (name: $0.ticker, value: $0.quantity * $0.price * $0.rate) }
        if cash > 0 { items.append((name: "Cash", value: cash)) }
        let total = items.reduce(0) { $0 + $1.value }
        guard total > 0 else { return [] }
        return items.sorted { $0.value > $1.value }.map { Slice(name: $0.name, value: $0.value, weight: $0.value / total) }
    }

    /// Répartition par secteur (cash compris)
    var sectorSlices: [Slice] {
        var dict: [String: Double] = [:]
        for p in positions { dict[(p.sector?.isEmpty == false ? p.sector! : "Other"), default: 0] += p.quantity * p.price * p.rate }
        if cash > 0 { dict["Cash", default: 0] += cash }
        let total = dict.values.reduce(0, +)
        guard total > 0 else { return [] }
        return dict.sorted { $0.value > $1.value }.map { Slice(name: $0.key, value: $0.value, weight: $0.value / total) }
    }

    /// Regroupe au-delà de `limit` tranches dans "Others"
    static func grouped(_ slices: [Slice], limit: Int) -> [Slice] {
        guard slices.count > limit else { return slices }
        let head = Array(slices.prefix(limit - 1))
        let rest = slices.dropFirst(limit - 1)
        return head + [Slice(name: "Others", value: rest.reduce(0) { $0 + $1.value }, weight: rest.reduce(0) { $0 + $1.weight })]
    }
}

private struct WidgetBar: View {
    let ratio: Double
    let color: Color
    var height: CGFloat = 6
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.gray.opacity(0.18))
                Capsule().fill(color.gradient).frame(width: geo.size.width * min(max(ratio, 0), 1))
            }
        }
        .frame(height: height)
    }
}

private struct ValueSparkline: View {
    let points: [WidgetSnapshot.Point]
    var body: some View {
        let up = (points.last?.value ?? 0) >= (points.first?.value ?? 0)
        let color: Color = up ? .green : .red
        Chart(points, id: \.date) { p in
            AreaMark(x: .value("Date", p.date), y: .value("Value", p.value))
                .foregroundStyle(LinearGradient(colors: [color.opacity(0.28), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                .interpolationMethod(.monotone)
            LineMark(x: .value("Date", p.date), y: .value("Value", p.value))
                .foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 1.8))
                .interpolationMethod(.monotone)
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: .automatic(includesZero: false))
    }
}

// MARK: - 5. Total Portfolio

struct TotalPortfolioView: View {
    let entry: BlueChipEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let s = entry.snapshot {
            let priv = s.privacyMode
            let curve = s.valueCurve ?? []
            switch family {
            case .systemSmall:
                VStack(alignment: .leading, spacing: 3) {
                    WidgetHeader(title: "Portfolio", icon: "briefcase.fill", color: .blue)
                    Text(WF.money(s.totalValue, s.currency, privacy: priv))
                        .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                        .lineLimit(1).minimumScaleFactor(0.5)
                    dayLine(s, priv: priv, font: .caption2)
                    if curve.count > 1 { ValueSparkline(points: curve).blur(radius: priv ? 6 : 0) } else { Spacer(minLength: 0) }
                }
                .privacySensitive()
            case .systemLarge:
                VStack(alignment: .leading, spacing: 8) {
                    WidgetHeader(title: "Total Portfolio", icon: "briefcase.fill", color: .blue)
                    Text(WF.money(s.totalValue, s.currency, privacy: priv))
                        .font(.system(size: 32, weight: .bold, design: .rounded).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
                    dayLine(s, priv: priv, font: .callout)
                    if curve.count > 1 {
                        ValueSparkline(points: curve).blur(radius: priv ? 6 : 0)
                        Text("Last 3 months").font(.system(size: 9)).foregroundStyle(.tertiary)
                    } else {
                        Spacer(minLength: 0)
                    }
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                        GridRow {
                            stat("Stocks", WF.money(s.stocksValue, s.currency, privacy: priv))
                            stat("Cash", WF.money(s.cash, s.currency, privacy: priv))
                        }
                        GridRow {
                            plStat(s, priv: priv)
                            stat("Cost Basis", s.costBasis.map { WF.money($0, s.currency, privacy: priv) } ?? "—")
                        }
                        GridRow {
                            stat("YTD (time-weighted)", s.ytdPerformance.map { WF.pct($0, decimals: 1, privacy: priv) } ?? "—",
                                 color: s.ytdPerformance.map { WF.tint($0) })
                            stat("Positions", priv ? "•••" : "\(s.positions.count)")
                        }
                    }
                    WidgetUpdatedFooter(date: entry.date)
                }
                .privacySensitive()
            default:
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        WidgetHeader(title: "Total Portfolio", icon: "briefcase.fill", color: .blue)
                        Spacer(minLength: 0)
                        Text(WF.money(s.totalValue, s.currency, privacy: priv))
                            .font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.5)
                        dayLine(s, priv: priv, font: .caption)
                        if let pl = s.unrealizedPL {
                            Text("Unrealized \(WF.money(pl, s.currency, signed: true, privacy: priv))")
                                .font(.caption2.monospacedDigit()).foregroundStyle(WF.tint(pl)).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Text("Cash \(WF.money(s.cash, s.currency, privacy: priv))").font(.system(size: 9)).foregroundStyle(.tertiary)
                    }
                    if curve.count > 1 {
                        VStack(alignment: .trailing, spacing: 2) {
                            ValueSparkline(points: curve).blur(radius: priv ? 6 : 0)
                            Text("3 months").font(.system(size: 9)).foregroundStyle(.tertiary)
                        }
                    }
                }
                .privacySensitive()
            }
        } else {
            WidgetEmptyView()
        }
    }

    private func dayLine(_ s: WidgetSnapshot, priv: Bool, font: Font) -> some View {
        HStack(spacing: 4) {
            Text(WF.money(s.dayImpact, s.currency, signed: true, privacy: priv))
            Text(WF.pct(s.dayImpactPercent, privacy: priv))
            Text("today").foregroundStyle(.secondary)
        }
        .font(font.bold().monospacedDigit())
        .foregroundStyle(WF.tint(s.dayImpact))
        .lineLimit(1).minimumScaleFactor(0.7)
    }

    private func stat(_ label: String, _ value: String, color: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.callout.bold().monospacedDigit()).foregroundStyle(color ?? .primary).lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private func plStat(_ s: WidgetSnapshot, priv: Bool) -> some View {
        let pl = s.unrealizedPL
        var value = pl.map { WF.money($0, s.currency, signed: true, privacy: priv) } ?? "—"
        if let pl, let cb = s.costBasis, cb > 0, !priv { value += " (\(WF.pct(pl / cb, decimals: 1, privacy: false)))" }
        return stat("Unrealized P/L", value, color: pl.map { WF.tint($0) })
    }
}

struct TotalPortfolioWidget: Widget {
    let kind = "BlueChipTotalPortfolio"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BlueChipProvider()) { entry in
            TotalPortfolioView(entry: entry).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Total Portfolio")
        .description("The value of your portfolio, today's change and its curve over 3 months.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - 6. Composition

struct CompositionWidgetView: View {
    let entry: BlueChipEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let s = entry.snapshot, !s.positionSlices.isEmpty {
            let priv = s.privacyMode
            switch family {
            case .systemSmall:
                let slices = WidgetSnapshot.grouped(s.positionSlices, limit: 6)
                VStack(alignment: .leading, spacing: 4) {
                    WidgetHeader(title: "Composition", icon: "chart.pie.fill", color: .blue)
                    donut(slices, center: s.positionSlices.first, priv: priv)
                }
                .privacySensitive()
            case .systemLarge:
                let byPos = WidgetSnapshot.grouped(s.positionSlices, limit: 9)
                let bySector = WidgetSnapshot.grouped(s.sectorSlices, limit: 6)
                VStack(alignment: .leading, spacing: 10) {
                    WidgetHeader(title: "Composition", icon: "chart.pie.fill", color: .blue)
                    HStack(alignment: .top, spacing: 14) {
                        donut(byPos, center: s.positionSlices.first, priv: priv).frame(width: 130, height: 130)
                        legend(byPos, priv: priv, code: s.currency, showValue: true)
                    }
                    Divider()
                    Text("By sector").font(.caption.bold()).foregroundStyle(.secondary)
                    ForEach(Array(bySector.enumerated()), id: \.offset) { i, sl in
                        HStack(spacing: 8) {
                            Text(sl.name).font(.caption).lineLimit(1).frame(width: 110, alignment: .leading)
                            WidgetBar(ratio: sl.weight, color: WF.palette[i % WF.palette.count]).blur(radius: priv ? 3 : 0)
                            Text(WF.pct(sl.weight, signed: false, decimals: 1, privacy: priv))
                                .font(.caption.monospacedDigit()).frame(width: 48, alignment: .trailing)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .privacySensitive()
            default:
                let slices = WidgetSnapshot.grouped(s.positionSlices, limit: 7)
                HStack(spacing: 14) {
                    donut(slices, center: s.positionSlices.first, priv: priv)
                    VStack(alignment: .leading, spacing: 4) {
                        WidgetHeader(title: "Composition", icon: "chart.pie.fill", color: .blue)
                        legend(slices, priv: priv, code: s.currency, showValue: false)
                    }
                }
                .privacySensitive()
            }
        } else {
            WidgetEmptyView()
        }
    }

    private func donut(_ slices: [WidgetSnapshot.Slice], center: WidgetSnapshot.Slice?, priv: Bool) -> some View {
        Chart(Array(slices.enumerated()), id: \.offset) { i, sl in
            SectorMark(angle: .value("Weight", sl.weight), innerRadius: .ratio(0.62), angularInset: 1.2)
                .foregroundStyle(WF.palette[i % WF.palette.count])
                .cornerRadius(2)
        }
        .chartLegend(.hidden)
        .blur(radius: priv ? 5 : 0)
        .overlay {
            if let c = center {
                VStack(spacing: 0) {
                    Text(c.name).font(.caption2.bold()).lineLimit(1)
                    Text(WF.pct(c.weight, signed: false, decimals: 1, privacy: priv)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                }
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 14)
            }
        }
    }

    private func legend(_ slices: [WidgetSnapshot.Slice], priv: Bool, code: String, showValue: Bool) -> some View {
        VStack(alignment: .leading, spacing: showValue ? 5 : 3) {
            ForEach(Array(slices.enumerated()), id: \.offset) { i, sl in
                HStack(spacing: 5) {
                    Circle().fill(WF.palette[i % WF.palette.count]).frame(width: 7, height: 7)
                    Text(sl.name).font(.caption.bold()).lineLimit(1)
                    Spacer(minLength: 2)
                    if showValue {
                        Text(WF.money(sl.value, code, privacy: priv)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Text(WF.pct(sl.weight, signed: false, decimals: 1, privacy: priv))
                        .font(.caption.monospacedDigit()).frame(width: 46, alignment: .trailing)
                }
            }
        }
    }
}

struct CompositionWidget: Widget {
    let kind = "BlueChipComposition"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BlueChipProvider()) { entry in
            CompositionWidgetView(entry: entry).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Composition")
        .description("How your portfolio is split between positions, cash and sectors.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - 7. Watchlist

struct WatchlistWidgetView: View {
    let entry: BlueChipEntry
    @Environment(\.widgetFamily) private var family

    private var limit: Int {
        switch family {
        case .systemSmall: return 5
        case .systemLarge: return 12
        default: return 5
        }
    }

    var body: some View {
        if let s = entry.snapshot {
            let priv = s.privacyMode
            let items = Array((s.watchlist ?? []).prefix(limit))
            VStack(alignment: .leading, spacing: family == .systemLarge ? 6 : 4) {
                WidgetHeader(title: "Watchlist", icon: "eye", color: .orange)
                if items.isEmpty {
                    Spacer(minLength: 0)
                    Text("Add stocks to your BlueChip watchlist.").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    Spacer(minLength: 0)
                } else {
                    if family != .systemSmall {
                        HStack(spacing: 6) {
                            Text("Stock").frame(maxWidth: .infinity, alignment: .leading)
                            Text("Price").frame(width: 70, alignment: .trailing)
                            Text("Today").frame(width: 58, alignment: .trailing)
                            Text("To target").frame(width: 64, alignment: .trailing)
                        }
                        .font(.system(size: 9, weight: .semibold)).foregroundStyle(.tertiary)
                    }
                    ForEach(Array(items.enumerated()), id: \.offset) { _, w in row(w, priv: priv) }
                    Spacer(minLength: 0)
                    if family == .systemLarge { WidgetUpdatedFooter(date: entry.date) }
                }
            }
            .privacySensitive()
        } else {
            WidgetEmptyView()
        }
    }

    private func dayPct(_ w: WidgetSnapshot.WatchItem) -> Double? {
        guard let pc = w.previousClose, pc > 0, w.price > 0 else { return nil }
        return (w.price - pc) / pc
    }

    @ViewBuilder
    private func row(_ w: WidgetSnapshot.WatchItem, priv: Bool) -> some View {
        let day = dayPct(w)
        let upside: Double? = (w.targetPrice > 0 && w.price > 0) ? w.targetPrice / w.price - 1 : nil
        if family == .systemSmall {
            HStack(spacing: 4) {
                Text(w.ticker).font(.caption.bold()).lineLimit(1)
                Spacer(minLength: 2)
                chip(day, priv: priv)
            }
        } else {
            HStack(spacing: 6) {
                Text(w.ticker).font(.caption.bold()).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Text(priv ? "•••" : w.price.formatted(.currency(code: w.currency).precision(.fractionLength(2))))
                    .font(.caption2.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    .frame(width: 70, alignment: .trailing)
                chip(day, priv: priv).frame(width: 58, alignment: .trailing)
                Group {
                    if let u = upside {
                        Text(WF.pct(u, decimals: 1, privacy: priv)).foregroundStyle(WF.tint(u))
                    } else {
                        Text("—").foregroundStyle(.secondary)
                    }
                }
                .font(.caption2.monospacedDigit()).frame(width: 64, alignment: .trailing)
            }
        }
    }

    @ViewBuilder
    private func chip(_ v: Double?, priv: Bool) -> some View {
        if let v {
            Text(WF.pct(v, privacy: priv))
                .font(.caption2.bold().monospacedDigit()).foregroundStyle(WF.tint(v))
                .padding(.horizontal, 4).padding(.vertical, 1)
                .background(Capsule().fill(WF.tint(v).opacity(0.14)))
        } else {
            Text("—").font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct WatchlistWidget: Widget {
    let kind = "BlueChipWatchlist"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BlueChipProvider()) { entry in
            WatchlistWidgetView(entry: entry).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Watchlist")
        .description("The stocks you watch: price, change of the day and distance to your target price.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - 8. Monthly Dividends (montants nets saisis mois par mois)

struct MonthlyDividendsView: View {
    let entry: BlueChipEntry
    @Environment(\.widgetFamily) private var family

    private static let monthLetters = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]
    private static let monthShort = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    var body: some View {
        if let s = entry.snapshot {
            let priv = s.privacyMode
            let cal = Calendar.current
            let year = cal.component(.year, from: Date())
            let monthIndex = cal.component(.month, from: Date()) - 1
            let current = s.dividendYears?.first { $0.year == year }?.months ?? Array(repeating: 0, count: 12)
            let previous = s.dividendYears?.first { $0.year == year - 1 }?.months
            let total = current.reduce(0, +)
            // Comparaison à date égale (mêmes mois écoulés l'an dernier)
            let prevSameTime = previous.map { Array($0.prefix(monthIndex + 1)).reduce(0, +) }
            let growth: Double? = prevSameTime.flatMap { $0 > 0 ? total / $0 - 1 : nil }

            switch family {
            case .systemSmall:
                VStack(alignment: .leading, spacing: 3) {
                    WidgetHeader(title: "Dividends \(String(year))", icon: "chart.bar.fill", color: .green)
                    Text(WF.money(total, s.currency, privacy: priv))
                        .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(.green)
                        .lineLimit(1).minimumScaleFactor(0.5)
                    growthLine(growth, priv: priv)
                    bars(current, previous: nil, monthIndex: monthIndex, priv: priv, labels: false)
                }
                .privacySensitive()
            case .systemLarge:
                VStack(alignment: .leading, spacing: 8) {
                    WidgetHeader(title: "Net Dividends by Month", icon: "chart.bar.fill", color: .green)
                    HStack(alignment: .firstTextBaseline) {
                        Text(WF.money(total, s.currency, privacy: priv))
                            .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(.green)
                        Text("in \(String(year))").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        growthLine(growth, priv: priv)
                    }
                    bars(current, previous: previous, monthIndex: monthIndex, priv: priv, labels: true)
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 3) {
                        ForEach(0..<6, id: \.self) { r in
                            GridRow {
                                monthCell(r, current, previous, monthIndex: monthIndex, code: s.currency, priv: priv)
                                monthCell(r + 6, current, previous, monthIndex: monthIndex, code: s.currency, priv: priv)
                            }
                        }
                    }
                    if previous != nil {
                        HStack(spacing: 8) {
                            Label(String(year), systemImage: "square.fill").foregroundStyle(.green)
                            Label(String(year - 1), systemImage: "square.fill").foregroundStyle(Color.gray.opacity(0.5))
                        }
                        .font(.system(size: 9)).labelStyle(.titleAndIcon)
                    }
                }
                .privacySensitive()
            default:
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        WidgetHeader(title: "Dividends \(String(year))", icon: "chart.bar.fill", color: .green)
                        Spacer(minLength: 0)
                        Text(WF.money(total, s.currency, privacy: priv))
                            .font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(.green)
                            .lineLimit(1).minimumScaleFactor(0.5)
                        Text("Total received • net").font(.caption2).foregroundStyle(.secondary)
                        growthLine(growth, priv: priv)
                        Spacer(minLength: 0)
                        Text("\(Self.monthShort[monthIndex]): \(WF.money(current[monthIndex], s.currency, privacy: priv))")
                            .font(.caption2.bold().monospacedDigit())
                    }
                    bars(current, previous: previous, monthIndex: monthIndex, priv: priv, labels: true)
                }
                .privacySensitive()
            }
        } else {
            WidgetEmptyView()
        }
    }

    @ViewBuilder
    private func growthLine(_ g: Double?, priv: Bool) -> some View {
        if let g {
            Text("\(WF.pct(g, decimals: 1, privacy: priv)) vs last year")
                .font(.caption2.bold().monospacedDigit()).foregroundStyle(WF.tint(g)).lineLimit(1)
        }
    }

    private func bars(_ months: [Double], previous: [Double]?, monthIndex: Int, priv: Bool, labels: Bool) -> some View {
        Chart {
            if let previous {
                ForEach(0..<12, id: \.self) { m in
                    BarMark(x: .value("Month", Self.monthShort[m]), y: .value("Amount", previous[safe: m] ?? 0), width: .ratio(0.75))
                        .foregroundStyle(Color.gray.opacity(0.28))
                        .position(by: .value("Year", "Previous"))
                }
            }
            ForEach(0..<12, id: \.self) { m in
                BarMark(x: .value("Month", Self.monthShort[m]), y: .value("Amount", months[safe: m] ?? 0), width: .ratio(0.75))
                    .foregroundStyle(m == monthIndex ? Color.green : Color.green.opacity(m < monthIndex ? 0.75 : 0.3))
                    .cornerRadius(2)
                    .position(by: .value("Year", "Current"))
            }
        }
        .chartLegend(.hidden)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: Self.monthShort) { v in
                AxisValueLabel {
                    if let name = v.as(String.self), let i = Self.monthShort.firstIndex(of: name) {
                        Text(Self.monthLetters[i]).font(.system(size: 8))
                    }
                }
            }
        }
        .chartXAxis(labels ? .visible : .hidden)
        .blur(radius: priv ? 5 : 0)
    }

    private func monthCell(_ m: Int, _ current: [Double], _ previous: [Double]?, monthIndex: Int, code: String, priv: Bool) -> some View {
        HStack(spacing: 6) {
            Text(Self.monthShort[m]).font(.caption.bold()).foregroundStyle(m == monthIndex ? .green : .primary).frame(width: 30, alignment: .leading)
            Text(WF.money(current[safe: m] ?? 0, code, privacy: priv)).font(.caption.monospacedDigit())
                .foregroundStyle(m > monthIndex ? .secondary : .primary)
            Spacer(minLength: 2)
            if let p = previous?[safe: m], p > 0 {
                Text(WF.money(p, code, privacy: priv)).font(.caption2.monospacedDigit()).foregroundStyle(.tertiary)
            }
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

struct MonthlyDividendsWidget: Widget {
    let kind = "BlueChipMonthlyDividends"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BlueChipProvider(fetchLive: false)) { entry in
            MonthlyDividendsView(entry: entry).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Net Dividends by Month")
        .description("The net dividends you recorded each month this year, with the total and last year's comparison.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - 9. Goals

struct GoalsWidgetView: View {
    let entry: BlueChipEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let s = entry.snapshot, let goals = s.goals, !goals.isEmpty {
            let priv = s.privacyMode
            let reached = goals.filter(isReached).count
            VStack(alignment: .leading, spacing: family == .systemLarge ? 9 : 5) {
                HStack {
                    WidgetHeader(title: "Goals", icon: "target", color: .orange)
                    Text(priv ? "•/•" : "\(reached)/\(goals.count)").font(.caption2.bold()).foregroundStyle(.secondary)
                }
                switch family {
                case .systemSmall:
                    ForEach(Array(goals.enumerated()), id: \.offset) { _, g in compactRow(g, priv: priv) }
                    Spacer(minLength: 0)
                case .systemLarge:
                    ForEach(Array(goals.enumerated()), id: \.offset) { _, g in fullRow(g, code: s.currency, priv: priv) }
                    Spacer(minLength: 0)
                default:
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible())], alignment: .leading, spacing: 7) {
                        ForEach(Array(goals.enumerated()), id: \.offset) { _, g in mediumCell(g, code: s.currency, priv: priv) }
                    }
                    Spacer(minLength: 0)
                }
            }
            .privacySensitive()
        } else if entry.snapshot != nil {
            VStack(spacing: 6) {
                WidgetHeader(title: "Goals", icon: "target", color: .orange)
                Spacer(minLength: 0)
                Text("Open BlueChip once to share your goals with this widget.").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Spacer(minLength: 0)
            }
        } else {
            WidgetEmptyView()
        }
    }

    private func ratio(_ g: WidgetSnapshot.Goal) -> Double { g.target > 0 ? g.current / g.target : 0 }
    private func isReached(_ g: WidgetSnapshot.Goal) -> Bool { g.isLimit ? g.current <= g.target : g.current >= g.target }
    private func color(_ g: WidgetSnapshot.Goal) -> Color {
        if g.isLimit { return isReached(g) ? .green : .red }
        if isReached(g) { return .green }
        switch g.page {
        case "Composition": return .blue
        case "Growth": return .green
        case "Dividends": return .mint
        case "Transactions": return .orange
        case "Benchmark": return .purple
        default: return .teal
        }
    }

    private func pctText(_ g: WidgetSnapshot.Goal, priv: Bool) -> String {
        WF.pct(ratio(g), signed: false, decimals: 0, privacy: priv)
    }

    private func compactRow(_ g: WidgetSnapshot.Goal, priv: Bool) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(g.page).font(.system(size: 10, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 2)
                Text(pctText(g, priv: priv)).font(.system(size: 10, weight: .bold).monospacedDigit()).foregroundStyle(color(g))
            }
            WidgetBar(ratio: ratio(g), color: color(g), height: 4).blur(radius: priv ? 3 : 0)
        }
    }

    private func mediumCell(_ g: WidgetSnapshot.Goal, code: String, priv: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(g.page).font(.caption2.bold()).lineLimit(1)
                Spacer(minLength: 2)
                Text(pctText(g, priv: priv)).font(.caption2.bold().monospacedDigit()).foregroundStyle(color(g))
            }
            WidgetBar(ratio: ratio(g), color: color(g), height: 5).blur(radius: priv ? 3 : 0)
            Text("\(WF.goalValue(g.current, kind: g.kind, code: code, privacy: priv)) / \(WF.goalValue(g.target, kind: g.kind, code: code, privacy: priv))")
                .font(.system(size: 9).monospacedDigit()).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private func fullRow(_ g: WidgetSnapshot.Goal, code: String, priv: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Text(g.page).font(.caption.bold()).foregroundStyle(color(g))
                Text(g.title).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                if g.isLimit {
                    Text("Ceiling").font(.system(size: 8, weight: .semibold)).padding(.horizontal, 4)
                        .background(Capsule().fill(Color.gray.opacity(0.15)))
                }
                Spacer(minLength: 2)
                Text(WF.pct(ratio(g), signed: false, decimals: 1, privacy: priv))
                    .font(.caption.bold().monospacedDigit()).foregroundStyle(color(g))
            }
            WidgetBar(ratio: ratio(g), color: color(g), height: 6).blur(radius: priv ? 3 : 0)
            HStack {
                Text("Current \(WF.goalValue(g.current, kind: g.kind, code: code, privacy: priv))")
                Spacer()
                Text("Target \(WF.goalValue(g.target, kind: g.kind, code: code, privacy: priv))")
            }
            .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
}

struct GoalsWidget: Widget {
    let kind = "BlueChipGoals"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BlueChipProvider(fetchLive: false)) { entry in
            GoalsWidgetView(entry: entry).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Goals")
        .description("The progress of your goals from Composition, Growth, Dividends, Transactions, Benchmark and Wealth.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

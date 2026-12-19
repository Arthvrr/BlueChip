import SwiftUI
import Charts

// =========================================================================
// STOCK DETAIL : graphe de cours (Yahoo) + achats/ventes, PRU, dividendes, events
// =========================================================================

struct StockTradeMarker: Identifiable {
    let id: UUID
    let date: Date
    let type: TransactionType
    let quantity: Double
    let amount: Double
    let price: Double // position Y sur la courbe (cours du jour)
}

struct StockDividendMarker: Identifiable {
    let id = UUID()
    let date: Date
    let amount: Double      // dividende par action (devise du titre)
    let price: Double
}

struct StockEventMarker: Identifiable {
    let id: UUID
    let date: Date
    let title: String
    let color: Color
}

struct StockChartLayers {
    var trades = true
    var avgCost = true
    var dividends = true
    var events = true
}

/// Recherche du point le plus proche d'une date (points triés)
func stockNearestPoint(_ points: [StockPricePoint], to date: Date) -> StockPricePoint? {
    guard !points.isEmpty else { return nil }
    var lo = 0, hi = points.count - 1
    while lo < hi {
        let mid = (lo + hi) / 2
        if points[mid].date < date { lo = mid + 1 } else { hi = mid }
    }
    if lo > 0, abs(points[lo - 1].date.timeIntervalSince(date)) < abs(points[lo].date.timeIntervalSince(date)) {
        return points[lo - 1]
    }
    return points[lo]
}

/// Affiche un cours dans la devise du titre (gère GBp, ZAc…)
func stockPriceText(_ v: Double, _ code: String, decimals: Int = 2) -> String {
    guard !code.isEmpty else { return v.formatted(.number.precision(.fractionLength(decimals))) }
    if CurrencyConverter.normalize(code).divisor != 1 {
        return v.formatted(.number.precision(.fractionLength(decimals))) + " " + code
    }
    return hzMoney(v, code, decimals: decimals)
}

// MARK: - Comparaison avec des indices

struct StockBenchmark: Identifiable, Hashable {
    let symbol: String
    let name: String
    var customColor: Color? = nil
    var id: String { symbol }

    /// Ticker libre ajouté par l'utilisateur (ex : MSFT)
    static func custom(_ symbol: String, index: Int) -> StockBenchmark {
        let palette: [Color] = [.orange, .cyan, .mint, .yellow, .pink, .indigo]
        return StockBenchmark(symbol: symbol, name: symbol, customColor: palette[index % palette.count])
    }

    static let all: [StockBenchmark] = [
        StockBenchmark(symbol: "^GSPC", name: "S&P 500"),
        StockBenchmark(symbol: "^NDX", name: "Nasdaq 100"),
        StockBenchmark(symbol: "URTH", name: "MSCI World"),
        StockBenchmark(symbol: "^STOXX50E", name: "Euro Stoxx 50"),
        StockBenchmark(symbol: "^FCHI", name: "CAC 40"),
        StockBenchmark(symbol: "^GDAXI", name: "DAX"),
        StockBenchmark(symbol: "^DJI", name: "Dow Jones")
    ]

    var color: Color {
        if let customColor { return customColor }
        switch symbol {
        case "^GSPC": return .blue
        case "^NDX": return .purple
        case "URTH": return .teal
        case "^STOXX50E": return .indigo
        case "^FCHI": return .pink
        case "^GDAXI": return .brown
        default: return .gray
        }
    }
}

struct StockComparisonSeries: Identifiable {
    let benchmark: StockBenchmark
    let points: [StockPricePoint]
    var id: String { benchmark.symbol }
}

struct StockScaledPoint: Identifiable {
    let date: Date
    let value: Double   // ramené à l'échelle du cours de l'action (même point de départ)
    let index: Double   // valeur brute de l'indice
    var id: Date { date }
}

struct StockScaledSeries: Identifiable {
    let benchmark: StockBenchmark
    let points: [StockScaledPoint]
    var id: String { benchmark.symbol }

    /// Variation de l'indice entre deux dates (points les plus proches)
    func change(from a: Date, to b: Date) -> Double? {
        guard let pa = nearest(a), let pb = nearest(b), pa.index > 0 else { return nil }
        return pb.index / pa.index - 1
    }

    func nearest(_ date: Date) -> StockScaledPoint? {
        points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }
}

/// Les indices sont rebasés sur le premier cours affiché : les courbes partent du même point.
func stockScaleComparisons(_ comparisons: [StockComparisonSeries], on points: [StockPricePoint]) -> [StockScaledSeries] {
    guard let first = points.first, let last = points.last, first.close > 0 else { return [] }
    return comparisons.compactMap { serie in
        let inRange = serie.points.filter { $0.date >= first.date.addingTimeInterval(-4 * 86_400) && $0.date <= last.date.addingTimeInterval(86_400) }
        guard let base = stockNearestPoint(inRange, to: first.date), base.close > 0 else { return nil }
        let scaled = inRange.filter { $0.date >= base.date }.map {
            StockScaledPoint(date: max($0.date, first.date), value: $0.close / base.close * first.close, index: $0.close)
        }
        return scaled.isEmpty ? nil : StockScaledSeries(benchmark: serie.benchmark, points: scaled)
    }
}

func stockSignedPrice(_ v: Double, _ code: String) -> String {
    (v >= 0 ? "+" : "−") + stockPriceText(abs(v), code)
}

// MARK: - Graphe

struct StockPriceChart: View {
    let points: [StockPricePoint]
    let range: StockChartRange
    let currency: String
    let preferredCurrency: String
    let trades: [StockTradeMarker]
    let dividends: [StockDividendMarker]
    let events: [StockEventMarker]
    let avgCost: Double?
    let layers: StockChartLayers
    let privacyMode: Bool
    var comparisons: [StockComparisonSeries] = []
    var shares: Double? = nil
    var fxRate: Double = 1.0
    /// false : la série principale est masquée (légende), l'échelle suit alors les comparaisons
    var showMain: Bool = true

    @State private var hoverDate: Date? = nil
    @State private var selection: (start: Date, end: Date)? = nil

    private var scaled: [StockScaledSeries] { stockScaleComparisons(comparisons, on: points) }

    /// Points de début et de fin de la sélection (clic maintenu + glisser)
    private var selectedPoints: (a: StockPricePoint, b: StockPricePoint)? {
        guard let sel = selection,
              let a = stockNearestPoint(points, to: min(sel.start, sel.end)),
              let b = stockNearestPoint(points, to: max(sel.start, sel.end)),
              a.date != b.date else { return nil }
        return (a, b)
    }

    private var isUp: Bool { (points.last?.close ?? 0) >= (points.first?.close ?? 0) }
    private var lineColor: Color { isUp ? .green : .red }

    private var yDomain: ClosedRange<Double> {
        var values = (showMain || scaled.isEmpty) ? points.map { $0.close } : []
        if layers.avgCost, let a = avgCost, a > 0 { values.append(a) }
        for serie in scaled { values.append(contentsOf: serie.points.map { $0.value }) }
        let lo = values.min() ?? 0, hi = values.max() ?? 1
        let pad = max((hi - lo) * 0.08, hi * 0.005)
        return (lo - pad)...(hi + pad)
    }

    private var hoverPoint: StockPricePoint? {
        guard selection == nil, let d = hoverDate else { return nil }
        return stockNearestPoint(points, to: d)
    }

    private var span: TimeInterval {
        (points.last?.date ?? Date()).timeIntervalSince(points.first?.date ?? Date())
    }

    /// Vrai si l'axe X affiche des heures (1D, 1W, custom court)
    private var showsTime: Bool { range.isIntraday || (range == .custom && span < 10 * 86_400) }

    private var hoverTrades: [StockTradeMarker] {
        guard let p = hoverPoint else { return [] }
        return trades.filter { stockNearestPoint(points, to: $0.date)?.date == p.date }
    }

    private var hoverDividends: [StockDividendMarker] {
        guard let p = hoverPoint else { return [] }
        return dividends.filter { stockNearestPoint(points, to: $0.date)?.date == p.date }
    }

    private var hoverEvents: [StockEventMarker] {
        guard let p = hoverPoint else { return [] }
        return events.filter { stockNearestPoint(points, to: $0.date)?.date == p.date }
    }

    private var xFormat: Date.FormatStyle {
        switch range {
        case .d1: return .dateTime.hour().minute()
        case .w1: return .dateTime.weekday(.abbreviated).day()
        case .m1, .m3: return .dateTime.day().month(.abbreviated)
        case .ytd, .y1: return .dateTime.month(.abbreviated)
        case .y3, .y5: return .dateTime.month(.abbreviated).year(.twoDigits)
        case .all: return .dateTime.year()
        case .custom:
            if span < 3 * 86_400 { return .dateTime.hour().minute() }
            if span < 120 * 86_400 { return .dateTime.day().month(.abbreviated) }
            if span < 2 * 365 * 86_400 { return .dateTime.month(.abbreviated).year(.twoDigits) }
            return .dateTime.year()
        }
    }

    private var hoverDateText: String {
        guard let p = hoverPoint else { return "" }
        return showsTime ? p.date.formatted(date: .abbreviated, time: .shortened) : p.date.formatted(date: .abbreviated, time: .omitted)
    }

    var body: some View {
        Chart {
            if let sel = selectedPoints { selectionBackground(sel.a, sel.b) }
            comparisonMarks
            priceMarks
            if layers.avgCost, let a = avgCost, a > 0 { avgCostMark(a) }
            if layers.events { eventMarks }
            if layers.dividends { dividendMarks }
            if layers.trades { tradeMarks }
            if let p = hoverPoint { hoverMarks(p) }
            if let sel = selectedPoints { selectionMarks(sel.a, sel.b) }
        }
        .chartYScale(domain: yDomain)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 6)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3]))
                AxisValueLabel(format: xFormat)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 5)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3]))
                AxisValueLabel {
                    if let v = value.as(Double.self) { Text(stockPriceText(v, currency, decimals: v < 10 ? 2 : 0)) }
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(Color.clear).contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            guard let frame = proxy.plotFrame else { return }
                            let x = location.x - geo[frame].origin.x
                            hoverDate = proxy.value(atX: x, as: Date.self)
                        case .ended:
                            hoverDate = nil
                        }
                    }
                    // Clic maintenu + glisser : variation entre deux points
                    .gesture(
                        DragGesture(minimumDistance: 3)
                            .onChanged { drag in
                                guard let frame = proxy.plotFrame else { return }
                                let originX = geo[frame].origin.x
                                if let a = proxy.value(atX: drag.startLocation.x - originX, as: Date.self),
                                   let b = proxy.value(atX: drag.location.x - originX, as: Date.self) {
                                    selection = (a, b)
                                }
                            }
                            .onEnded { _ in selection = nil }
                    )
            }
        }
        .overlay(alignment: .topLeading) {
            if let sel = selectedPoints { selectionCard(sel.a, sel.b) } else { hoverCard }
        }
        .animation(.easeInOut(duration: 0.25), value: points)
    }

    // MARK: Marks

    @ChartContentBuilder
    private var priceMarks: some ChartContent {
        ForEach(points) { p in
            AreaMark(x: .value("Date", p.date), yStart: .value("Min", yDomain.lowerBound), yEnd: .value("Price", p.close))
                .foregroundStyle(LinearGradient(colors: [lineColor.opacity(0.25), lineColor.opacity(0.0)], startPoint: .top, endPoint: .bottom))
                .interpolationMethod(.linear)
                .opacity(showMain ? 1 : 0)
            LineMark(x: .value("Date", p.date), y: .value("Price", p.close), series: .value("Series", "Price"))
                .foregroundStyle(lineColor)
                .lineStyle(StrokeStyle(lineWidth: 1.8))
                .interpolationMethod(.linear)
                .opacity(showMain ? 1 : 0)
        }
    }

    @ChartContentBuilder
    private var comparisonMarks: some ChartContent {
        ForEach(scaled) { serie in
            ForEach(serie.points) { p in
                LineMark(x: .value("Date", p.date), y: .value("Price", p.value), series: .value("Series", serie.benchmark.name))
                    .foregroundStyle(serie.benchmark.color.opacity(0.85))
                    .lineStyle(StrokeStyle(lineWidth: 1.3))
                    .interpolationMethod(.linear)
            }
        }
    }

    private func selectionColor(_ a: StockPricePoint, _ b: StockPricePoint) -> Color { b.close >= a.close ? .green : .red }

    private func selectionBackground(_ a: StockPricePoint, _ b: StockPricePoint) -> some ChartContent {
        RectangleMark(xStart: .value("From", a.date), xEnd: .value("To", b.date))
            .foregroundStyle(selectionColor(a, b).opacity(0.10))
    }

    @ChartContentBuilder
    private func selectionMarks(_ a: StockPricePoint, _ b: StockPricePoint) -> some ChartContent {
        RuleMark(x: .value("From", a.date))
            .foregroundStyle(Color.secondary.opacity(0.6))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
        RuleMark(x: .value("To", b.date))
            .foregroundStyle(Color.secondary.opacity(0.6))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
        PointMark(x: .value("From", a.date), y: .value("Price", a.close))
            .symbolSize(80).foregroundStyle(Color.blue)
        PointMark(x: .value("To", b.date), y: .value("Price", b.close))
            .symbolSize(80).foregroundStyle(Color.blue)
    }

    private func avgCostMark(_ a: Double) -> some ChartContent {
        RuleMark(y: .value("Avg cost", a))
            .foregroundStyle(Color.orange.opacity(0.8))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
            .annotation(position: .top, alignment: .leading) {
                Text("Avg cost " + stockPriceText(a, currency))
                    .font(.caption2.bold()).foregroundColor(.orange)
                    .blur(radius: privacyMode ? 5 : 0)
            }
    }

    @ChartContentBuilder
    private var eventMarks: some ChartContent {
        ForEach(events) { e in
            RuleMark(x: .value("Event", e.date))
                .foregroundStyle(e.color.opacity(0.45))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
        }
    }

    @ChartContentBuilder
    private var dividendMarks: some ChartContent {
        ForEach(dividends) { d in
            PointMark(x: .value("Dividend", d.date), y: .value("Price", d.price))
                .symbol(.diamond)
                .symbolSize(45)
                .foregroundStyle(Color.yellow)
        }
    }

    @ChartContentBuilder
    private var tradeMarks: some ChartContent {
        ForEach(trades) { t in
            PointMark(x: .value("Trade", t.date), y: .value("Price", t.price))
                .symbolSize(110)
                .foregroundStyle(t.type == .buy ? Color.green : Color.red)
                .annotation(position: t.type == .buy ? .bottom : .top, spacing: 2) {
                    Image(systemName: t.type == .buy ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                        .font(.system(size: 8))
                        .foregroundColor(t.type == .buy ? .green : .red)
                }
        }
    }

    @ChartContentBuilder
    private func hoverMarks(_ p: StockPricePoint) -> some ChartContent {
        RuleMark(x: .value("Hover", p.date))
            .foregroundStyle(Color.secondary.opacity(0.5))
            .lineStyle(StrokeStyle(lineWidth: 1))
        PointMark(x: .value("Hover", p.date), y: .value("Price", p.close))
            .symbolSize(60)
            .foregroundStyle(lineColor)
    }

    // MARK: Selection card

    private func dateText(_ d: Date) -> String {
        showsTime ? d.formatted(date: .abbreviated, time: .shortened) : d.formatted(date: .abbreviated, time: .omitted)
    }

    private func selectionCard(_ a: StockPricePoint, _ b: StockPricePoint) -> some View {
        let delta = b.close - a.close
        let pct = a.close > 0 ? delta / a.close : 0
        let color: Color = delta >= 0 ? .green : .red
        let days = Calendar.current.dateComponents([.day], from: a.date, to: b.date).day ?? 0
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(dateText(a.date)) → \(dateText(b.date))").font(.caption).foregroundColor(.secondary)
            HStack(spacing: 6) {
                Text(stockSignedPrice(delta, currency)).font(.headline.monospacedDigit())
                Text(hzPct(pct, signed: true)).font(.headline.monospacedDigit())
            }
            .foregroundColor(color)
            Text("\(stockPriceText(a.close, currency)) → \(stockPriceText(b.close, currency))\(days > 0 ? " • \(days) days" : "")")
                .font(.caption2.monospacedDigit()).foregroundColor(.secondary)
            if let q = shares, q > 0 {
                let mine = delta * q * fxRate
                Text("Your \(q.formatted(.number.precision(.fractionLength(0...4)))) shares: \(hzMoney(mine, preferredCurrency, signed: true))")
                    .font(.caption.bold().monospacedDigit())
                    .foregroundColor(mine >= 0 ? .green : .red)
                    .blur(radius: privacyMode ? 5 : 0)
            }
            ForEach(scaled) { serie in
                if let c = serie.change(from: a.date, to: b.date) {
                    HStack(spacing: 4) {
                        Circle().fill(serie.benchmark.color).frame(width: 7, height: 7)
                        Text(serie.benchmark.name).font(.caption)
                        Text(hzPct(c, signed: true)).font(.caption.monospacedDigit()).foregroundColor(c >= 0 ? .green : .red)
                        Text("(\(hzPct(pct - c, signed: true)) vs index)").font(.caption2.monospacedDigit()).foregroundColor(.secondary)
                    }
                }
            }
        }
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(color.opacity(0.35), lineWidth: 1))
        .padding(6)
        .allowsHitTesting(false)
    }

    // MARK: Hover card

    @ViewBuilder
    private var hoverCard: some View {
        if let p = hoverPoint {
            VStack(alignment: .leading, spacing: 4) {
                Text(hoverDateText).font(.caption).foregroundColor(.secondary)
                Text(stockPriceText(p.close, currency)).font(.headline.monospacedDigit())
                if let first = points.first, first.close > 0 {
                    let change = p.close / first.close - 1
                    Text(hzPct(change, signed: true) + " since start")
                        .font(.caption2.monospacedDigit())
                        .foregroundColor(change >= 0 ? .green : .red)
                }
                ForEach(scaled) { serie in
                    if let first = serie.points.first, let near = serie.nearest(p.date), first.index > 0 {
                        let c = near.index / first.index - 1
                        HStack(spacing: 4) {
                            Circle().fill(serie.benchmark.color).frame(width: 7, height: 7)
                            Text(serie.benchmark.name).font(.caption)
                            Text(hzPct(c, signed: true)).font(.caption.monospacedDigit()).foregroundColor(c >= 0 ? .green : .red)
                        }
                    }
                }
                ForEach(hoverTrades) { t in
                    HStack(spacing: 4) {
                        Circle().fill(t.type == .buy ? Color.green : Color.red).frame(width: 7, height: 7)
                        Text(t.type == .buy ? "Bought" : "Sold").font(.caption.bold())
                        Text("\(t.quantity.formatted(.number.precision(.fractionLength(0...4)))) sh • \(hzMoney(t.amount, preferredCurrency))")
                            .font(.caption.monospacedDigit())
                            .blur(radius: privacyMode ? 5 : 0)
                    }
                }
                ForEach(hoverDividends) { d in
                    HStack(spacing: 4) {
                        Image(systemName: "diamond.fill").font(.system(size: 7)).foregroundColor(.yellow)
                        Text("Dividend " + stockPriceText(d.amount, currency, decimals: 3)).font(.caption)
                    }
                }
                ForEach(hoverEvents) { e in
                    HStack(spacing: 4) {
                        Circle().fill(e.color).frame(width: 7, height: 7)
                        Text(e.title).font(.caption).lineLimit(1)
                    }
                }
            }
            .padding(8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.2), lineWidth: 1))
            .padding(6)
            .allowsHitTesting(false)
        }
    }
}

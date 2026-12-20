import SwiftUI
import Charts

// =========================================================================
// MARK: - COMPOSITION : CLASSES D'ACTIFS ET CONCENTRATION
// =========================================================================
// La classe d'actif de chaque ligne vient de Yahoo (champ instrumentType de l'API chart),
// mémorisée par ticker dans UserDefaults. Aucun champ n'est ajouté au schéma SwiftData.

/// Classe d'actif (au pluriel, pour les graphiques) à partir du type Yahoo
func assetClassName(forYahooType type: String?) -> String? {
    switch type?.uppercased() {
    case "EQUITY": return "Stocks"
    case "ETF": return "ETFs"
    case "MUTUALFUND": return "Funds"
    case "CRYPTOCURRENCY": return "Crypto"
    case "FUTURE": return "Commodities"
    case "INDEX": return "Indices"
    case "CURRENCY": return "Currencies"
    case "MONEYMARKET": return "Money Market"
    case nil, "": return nil
    default: return "Other"
    }
}

struct AssetClassPerformance: Identifiable {
    var id: String { name }
    let name: String
    var value: Double
    var invested: Double
    var count: Int
    var pl: Double { value - invested }
    var plPercent: Double { invested > 0 ? pl / invested : 0 }
}

struct ConcentrationPoint: Identifiable {
    var id: Int { rank }
    let rank: Int
    let ticker: String
    let value: Double
    let weight: Double       // fraction 0...1
    let cumulative: Double   // fraction 0...1
}

struct WeightBucket: Identifiable {
    var id: String { label }
    let label: String
    var count: Int
    var share: Double        // fraction de la valeur des positions
    var tickers: [String] = []
}

extension PortfolioViewModel {
    private static let assetTypeCacheKey = "asset_type_cache_v1"

    /// Types Yahoo mémorisés par ticker (rempli à chaque rafraîchissement des cours)
    var assetTypeCache: [String: String] {
        UserDefaults.standard.dictionary(forKey: Self.assetTypeCacheKey) as? [String: String] ?? [:]
    }

    func rememberAssetTypes(_ types: [String: String]) {
        guard !types.isEmpty else { return }
        var cache = assetTypeCache
        var changed = false
        for (k, v) in types where cache[k] != v { cache[k] = v; changed = true }
        if changed { UserDefaults.standard.set(cache, forKey: Self.assetTypeCacheKey) }
    }

    /// Classe d'une position : type Yahoo si connu, sinon type saisi en secteur / taille (ETF, Crypto...), sinon action
    func assetClass(for pos: Position) -> String {
        if let name = assetClassName(forYahooType: assetTypeCache[pos.ticker]) { return name }
        let hints: [String: String] = ["ETF": "ETFs", "FUND": "Funds", "CRYPTO": "Crypto", "FUTURE": "Commodities",
                                       "INDEX": "Indices", "CURRENCY": "Currencies", "MONEY MARKET": "Money Market"]
        for field in [pos.sector, pos.marketCap] {
            if let match = hints[field.trimmingCharacters(in: .whitespaces).uppercased()] { return match }
        }
        return "Stocks"
    }

    var allocationByAssetClass: [ChartDataItem] {
        var dict: [String: Double] = [:]
        for pos in positions { dict[assetClass(for: pos), default: 0] += pos.currentValueEUR }
        if availableCash > 0 { dict["Cash", default: 0] += availableCash }
        return dict.map { ChartDataItem(name: $0.key, value: $0.value) }.sorted { $0.value > $1.value }
    }

    var assetClassPerformance: [AssetClassPerformance] {
        var dict: [String: AssetClassPerformance] = [:]
        for pos in positions {
            let name = assetClass(for: pos)
            var item = dict[name] ?? AssetClassPerformance(name: name, value: 0, invested: 0, count: 0)
            item.value += pos.currentValueEUR
            item.invested += pos.investedAmountEUR
            item.count += 1
            dict[name] = item
        }
        return dict.values.sorted { $0.plPercent > $1.plPercent }
    }

    /// Poids cumulé des positions, de la plus grosse à la plus petite (hors cash)
    var concentrationCurve: [ConcentrationPoint] {
        let sorted = positions.filter { $0.currentValueEUR > 0 }.sorted { $0.currentValueEUR > $1.currentValueEUR }
        let total = sorted.reduce(0) { $0 + $1.currentValueEUR }
        guard total > 0 else { return [] }
        var cum = 0.0
        return sorted.enumerated().map { i, pos in
            cum += pos.currentValueEUR
            return ConcentrationPoint(rank: i + 1, ticker: pos.ticker, value: pos.currentValueEUR,
                                      weight: pos.currentValueEUR / total, cumulative: cum / total)
        }
    }

    /// Nombre « effectif » de positions (1 / somme des poids²) : 10 positions égales = 10
    var effectivePositionCount: Double {
        let values = positions.map(\.currentValueEUR).filter { $0 > 0 }
        let total = values.reduce(0, +)
        guard total > 0 else { return 0 }
        let hhi = values.reduce(0) { $0 + pow($1 / total, 2) }
        return hhi > 0 ? 1 / hhi : 0
    }

    var weightBuckets: [WeightBucket] {
        let ranges: [(String, Double, Double)] = [("< 2%", 0, 0.02), ("2–5%", 0.02, 0.05), ("5–10%", 0.05, 0.10),
                                                  ("10–20%", 0.10, 0.20), ("> 20%", 0.20, 1.01)]
        let held = positions.filter { $0.currentValueEUR > 0 }.sorted { $0.currentValueEUR > $1.currentValueEUR }
        let total = held.reduce(0) { $0 + $1.currentValueEUR }
        return ranges.map { label, lo, hi in
            let inBucket = total > 0 ? held.filter { $0.currentValueEUR / total >= lo && $0.currentValueEUR / total < hi } : []
            let value = inBucket.reduce(0) { $0 + $1.currentValueEUR }
            return WeightBucket(label: label, count: inBucket.count, share: total > 0 ? value / total : 0,
                                tickers: inBucket.map(\.ticker))
        }
    }
}

// MARK: - Habillage commun des cartes de graphique

private struct CompositionChartCard<Content: View>: View {
    let title: String
    let caption: String
    let zoomType: ChartZoomType
    var isExpanded: Bool
    @Binding var expandedChart: ChartZoomType?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                if !isExpanded { Text(title).font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded {
                    Button(action: { expandedChart = zoomType }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }
                        .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 4)
            content()
            HStack { Text(caption).font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }
        .padding()
        .frame(minHeight: 360, maxHeight: isExpanded ? .infinity : 360)
        .background(Color(NSColor.controlBackgroundColor)).cornerRadius(12)
        .shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

// MARK: - Infobulle de survol (même style que les autres graphiques)

private struct ChartHoverTooltip: View {
    let title: String
    let lines: [(String, Color)]
    var privacyMode: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption.bold())
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line.0).font(.caption2).foregroundColor(line.1)
                    .blur(radius: privacyMode ? 6 : 0)
            }
        }
        .padding(8)
        .background(Color(NSColor.windowBackgroundColor).opacity(0.95))
        .cornerRadius(6)
        .shadow(radius: 4)
    }
}

/// Zone transparente au-dessus du graphique qui suit le pointeur et renvoie la position dans la zone de tracé
private struct ChartHoverOverlay: View {
    let proxy: ChartProxy
    let onHover: (CGPoint?) -> Void

    var body: some View {
        GeometryReader { geo in
            Rectangle().fill(Color.clear).contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        guard let plot = proxy.plotFrame else { onHover(nil); return }
                        let origin = geo[plot].origin
                        onHover(CGPoint(x: location.x - origin.x, y: location.y - origin.y))
                    case .ended:
                        onHover(nil)
                    }
                }
        }
    }
}

private let tooltipOverflow = AnnotationOverflowResolution(x: .fit(to: .chart), y: .fit(to: .chart))

// MARK: - Performance par classe d'actifs

struct AssetClassPerformanceChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    var isExpanded: Bool = false
    @Binding var expandedChart: ChartZoomType?
    @Binding var privacyMode: Bool
    @State private var hovered: String? = nil

    var body: some View {
        let data = viewModel.assetClassPerformance
        let currency = viewModel.preferredCurrency
        let totalValue = data.reduce(0) { $0 + $1.value }
        CompositionChartCard(title: "Performance by Asset Class",
                             caption: "Unrealized P/L of each asset class (current value vs what you paid). Hover a bar for details.",
                             zoomType: .assetClassPerformance, isExpanded: isExpanded, expandedChart: $expandedChart) {
            if data.isEmpty {
                Spacer(); Text("No data").foregroundColor(.secondary).frame(maxWidth: .infinity); Spacer()
            } else {
                Chart(data) { item in
                    BarMark(x: .value("P/L %", item.plPercent * 100), y: .value("Class", item.name))
                        .foregroundStyle(item.pl >= 0 ? Color.green.gradient : Color.red.gradient)
                        .cornerRadius(5)
                        .opacity(hovered == nil || hovered == item.name ? 1 : 0.35)
                        .annotation(position: .overlay, alignment: .center, overflowResolution: tooltipOverflow) {
                            if hovered == item.name {
                                ChartHoverTooltip(title: "\(item.name) · \(item.count) position\(item.count > 1 ? "s" : "")", lines: [
                                    ("P/L: \(hzPct(item.plPercent, signed: true)) · \(hzMoney(item.pl, currency, signed: true))", item.pl >= 0 ? .green : .red),
                                    ("Value: \(hzMoney(item.value, currency))", .primary),
                                    ("Invested: \(hzMoney(item.invested, currency))", .secondary),
                                    ("Weight: \(hzPct(totalValue > 0 ? item.value / totalValue : 0))", .secondary)
                                ], privacyMode: privacyMode)
                            }
                        }
                }
                .chartXAxis(privacyMode ? .hidden : .automatic)
                .chartXAxis {
                    AxisMarks { value in
                        AxisGridLine()
                        AxisValueLabel { if let v = value.as(Double.self) { Text("\(Int(v))%") } }
                    }
                }
                .chartYAxis { AxisMarks { _ in AxisValueLabel().font(.callout.weight(.medium)) } }
                .chartOverlay { proxy in
                    ChartHoverOverlay(proxy: proxy) { point in
                        hovered = point.flatMap { proxy.value(atY: $0.y, as: String.self) }
                    }
                }
            }
        }
    }
}

// MARK: - Courbe de concentration

struct ConcentrationCurveChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    var isExpanded: Bool = false
    @Binding var expandedChart: ChartZoomType?
    @Binding var privacyMode: Bool
    @State private var hoveredRank: Int? = nil

    private func share(top n: Int, _ curve: [ConcentrationPoint]) -> Double? {
        guard !curve.isEmpty else { return nil }
        return curve[min(n, curve.count) - 1].cumulative
    }

    var body: some View {
        let curve = viewModel.concentrationCurve
        let currency = viewModel.preferredCurrency
        CompositionChartCard(title: "Concentration",
                             caption: "Cumulative weight of your positions, largest first (cash excluded). Hover the curve for details.",
                             zoomType: .concentration, isExpanded: isExpanded, expandedChart: $expandedChart) {
            if curve.isEmpty {
                Spacer(); Text("No data").foregroundColor(.secondary).frame(maxWidth: .infinity); Spacer()
            } else {
                HStack(spacing: 8) {
                    ForEach([1, 3, 5, 10], id: \.self) { n in
                        if let s = share(top: n, curve) {
                            VStack(spacing: 1) {
                                Text("Top \(n)").font(.caption2).foregroundColor(.secondary)
                                Text(hzPct(s, decimals: 1)).font(.callout).fontWeight(.bold).blur(radius: privacyMode ? 6 : 0)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
                        }
                    }
                    VStack(spacing: 1) {
                        Text("Effective").font(.caption2).foregroundColor(.secondary)
                        Text(viewModel.effectivePositionCount.formatted(.number.precision(.fractionLength(1))))
                            .font(.callout).fontWeight(.bold).blur(radius: privacyMode ? 6 : 0)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
                    .help("Effective number of positions: how many equal-sized positions would give the same concentration.")
                }
                .padding(.bottom, 6)

                Chart {
                    ForEach(curve) { p in
                        AreaMark(x: .value("Positions", p.rank), y: .value("Weight", p.cumulative * 100))
                            .foregroundStyle(LinearGradient(colors: [.blue.opacity(0.3), .blue.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Positions", p.rank), y: .value("Weight", p.cumulative * 100))
                            .foregroundStyle(.blue)
                            .interpolationMethod(.monotone)
                        PointMark(x: .value("Positions", p.rank), y: .value("Weight", p.cumulative * 100))
                            .foregroundStyle(.blue)
                            .symbolSize(hoveredRank == p.rank ? 90 : 28)
                    }
                    RuleMark(y: .value("Half", 50))
                        .foregroundStyle(.orange.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    if let r = hoveredRank, r >= 1, r <= curve.count {
                        let p = curve[r - 1]
                        RuleMark(x: .value("Positions", p.rank))
                            .foregroundStyle(Color.secondary.opacity(0.4))
                            .lineStyle(StrokeStyle(lineWidth: 1))
                            .annotation(position: .top, alignment: .center, overflowResolution: tooltipOverflow) {
                                ChartHoverTooltip(title: "#\(p.rank) · \(p.ticker)", lines: [
                                    ("Weight: \(hzPct(p.weight))", .primary),
                                    ("Value: \(hzMoney(p.value, currency))", .secondary),
                                    ("Top \(p.rank) together: \(hzPct(p.cumulative))", .blue)
                                ], privacyMode: privacyMode)
                            }
                    }
                }
                .chartYScale(domain: 0...100)
                .chartYAxis(privacyMode ? .hidden : .automatic)
                .chartYAxis { AxisMarks(values: [0, 25, 50, 75, 100]) { v in AxisGridLine(); AxisValueLabel { if let d = v.as(Double.self) { Text("\(Int(d))%") } } } }
                .chartXAxis {
                    AxisMarks(values: curve.map(\.rank)) { v in
                        AxisValueLabel {
                            if let r = v.as(Int.self), r - 1 < curve.count, curve.count <= 15 || r % 2 == 1 {
                                Text(curve[r - 1].ticker).font(.caption2)
                            }
                        }
                    }
                }
                .chartOverlay { proxy in
                    ChartHoverOverlay(proxy: proxy) { point in
                        guard let point, let x = proxy.value(atX: point.x, as: Double.self) else { hoveredRank = nil; return }
                        hoveredRank = min(max(Int(x.rounded()), 1), curve.count)
                    }
                }
            }
        }
    }
}

// MARK: - Répartition des tailles de positions

struct WeightDistributionChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    var isExpanded: Bool = false
    @Binding var expandedChart: ChartZoomType?
    @Binding var privacyMode: Bool
    @State private var hovered: String? = nil

    var body: some View {
        let buckets = viewModel.weightBuckets
        CompositionChartCard(title: "Position Size Distribution",
                             caption: "How many positions fall into each weight range. Hover a bar for details.",
                             zoomType: .weightDistribution, isExpanded: isExpanded, expandedChart: $expandedChart) {
            if buckets.allSatisfy({ $0.count == 0 }) {
                Spacer(); Text("No data").foregroundColor(.secondary).frame(maxWidth: .infinity); Spacer()
            } else {
                Chart(buckets) { b in
                    BarMark(x: .value("Weight range", b.label), y: .value("Positions", b.count))
                        .foregroundStyle(Color.indigo.gradient)
                        .cornerRadius(6)
                        .opacity(hovered == nil || hovered == b.label ? 1 : 0.35)
                        .annotation(position: .top, spacing: 4, overflowResolution: tooltipOverflow) {
                            if hovered == b.label {
                                ChartHoverTooltip(title: "Positions weighing \(b.label)", lines: [
                                    ("\(b.count) position\(b.count > 1 ? "s" : "")", .primary),
                                    ("\(hzPct(b.share)) of the positions' value", .secondary),
                                    (b.tickers.isEmpty ? "—" : b.tickers.joined(separator: ", "), .secondary)
                                ], privacyMode: privacyMode)
                            }
                        }
                }
                .chartYAxis(privacyMode ? .hidden : .automatic)
                .chartOverlay { proxy in
                    ChartHoverOverlay(proxy: proxy) { point in
                        hovered = point.flatMap { proxy.value(atX: $0.x, as: String.self) }
                    }
                }
            }
        }
    }
}

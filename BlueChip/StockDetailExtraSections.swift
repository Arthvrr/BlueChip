import SwiftUI
import Charts

// =========================================================================
// STOCK DETAIL : sections Quality (Fundamentals), Valuation et Thesis détaillée
// =========================================================================

// MARK: - Quality (score Fundamentals / Quality Lab)

struct StockQualitySection: View {
    let title: String
    let values: [String: Double]
    let criteria: [FundamentalCriterion]
    let privacyMode: Bool

    private var grouped: [(section: String, criteria: [FundamentalCriterion])] {
        let dict = Dictionary(grouping: criteria, by: { $0.section })
        return dict.map { (section: $0.key, criteria: $0.value.sorted { $0.order == $1.order ? $0.name < $1.name : $0.order < $1.order }) }
            .sorted { ($0.criteria.map(\.order).min() ?? .max, $0.section) < ($1.criteria.map(\.order).min() ?? .max, $1.section) }
    }

    private func score(_ crits: [FundamentalCriterion]) -> (points: Double, max: Double) {
        let maxScore = crits.reduce(0) { $0 + $1.weight * 2.0 }
        let pts = crits.reduce(0.0) { sum, c in
            guard let v = values[c.id.uuidString] else { return sum }
            return sum + ScoreEngine.getScoreStatus(value: v, criterion: c).points
        }
        return (pts, maxScore)
    }

    private var total: (points: Double, max: Double) { score(criteria) }
    private var ratio: Double { total.max > 0 ? total.points / total.max : 0 }

    private func statusCounts() -> (premium: Int, standard: Int, failed: Int, missing: Int) {
        var p = 0, s = 0, f = 0, m = 0
        for c in criteria {
            guard let v = values[c.id.uuidString] else { m += 1; continue }
            switch ScoreEngine.getScoreStatus(value: v, criterion: c).status {
            case .premium: p += 1
            case .standard: s += 1
            case .failed: f += 1
            case .none: m += 1
            }
        }
        return (p, s, f, m)
    }

    var body: some View {
        StockDetailSectionCard(title: title, icon: "checkmark.seal.fill", color: .teal) {
            HStack(spacing: 16) {
                ZStack {
                    Circle().stroke(Color.gray.opacity(0.15), lineWidth: 8)
                    Circle().trim(from: 0, to: ratio)
                        .stroke(stockQualityColor(ratio), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text(hzPct(ratio, decimals: 0)).font(.system(.headline, design: .rounded).monospacedDigit())
                }
                .frame(width: 70, height: 70)
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(total.points.formatted(.number.precision(.fractionLength(0...1)))) / \(total.max.formatted(.number.precision(.fractionLength(0...1)))) points")
                        .font(.headline.monospacedDigit())
                    let c = statusCounts()
                    HStack(spacing: 6) {
                        stockStatusChip("Premium \(c.premium)", .green)
                        stockStatusChip("Standard \(c.standard)", .blue)
                        stockStatusChip("Failed \(c.failed)", .red)
                        if c.missing > 0 { stockStatusChip("Not filled \(c.missing)", .gray) }
                    }
                }
                Spacer()
            }
            .blur(radius: privacyMode ? 6 : 0)

            ForEach(grouped.indices, id: \.self) { gi in
                let group = grouped[gi]
                let s = score(group.criteria)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(group.section).font(.subheadline.bold())
                        Spacer()
                        Text(s.max > 0 ? hzPct(s.points / s.max, decimals: 0) : "—")
                            .font(.caption.bold().monospacedDigit())
                            .foregroundColor(stockQualityColor(s.max > 0 ? s.points / s.max : 0))
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 8)], spacing: 8) {
                        ForEach(group.criteria) { crit in
                            StockCriterionTile(criterion: crit, value: values[crit.id.uuidString], privacyMode: privacyMode)
                        }
                    }
                }
            }
        }
    }
}

func stockQualityColor(_ q: Double) -> Color { q >= 0.75 ? .green : (q >= 0.5 ? .orange : .red) }

func stockStatusChip(_ text: String, _ color: Color) -> some View {
    Text(text).font(.caption2.bold())
        .padding(.horizontal, 7).padding(.vertical, 2)
        .background(color.opacity(0.14), in: Capsule())
        .foregroundColor(color)
}

struct StockCriterionTile: View {
    let criterion: FundamentalCriterion
    let value: Double?
    let privacyMode: Bool

    private var status: ScoreEngine.ScoreStatus {
        guard let v = value else { return .none }
        return ScoreEngine.getScoreStatus(value: v, criterion: criterion).status
    }

    private var statusColor: Color {
        switch status {
        case .premium: return .green
        case .standard: return .blue
        case .failed: return .red
        case .none: return .gray
        }
    }

    private func format(_ v: Double) -> String {
        switch criterion.type {
        case .boolean: return v == 1.0 ? "Yes" : "No"
        case .percentage: return (v / 100.0).formatted(.percent.precision(.fractionLength(0...2)))
        case .number: return v.formatted(.number.precision(.fractionLength(0...2)))
        }
    }

    private var thresholdText: String {
        if criterion.type == .boolean { return "Expected: Yes" }
        let op = criterion.isHigherBetter ? "≥" : "≤"
        return "Premium \(op) \(format(criterion.premiumThreshold)) • Standard \(op) \(format(criterion.standardThreshold))"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle().fill(statusColor).frame(width: 8, height: 8).padding(.top, 5)
            VStack(alignment: .leading, spacing: 2) {
                Text(criterion.name).font(.caption).foregroundColor(.secondary).lineLimit(1)
                Text(value.map(format) ?? "—")
                    .font(.system(.body, design: .rounded).weight(.semibold).monospacedDigit())
                    .foregroundColor(value == nil ? .secondary : statusColor)
                    .blur(radius: privacyMode ? 6 : 0)
                Text(thresholdText).font(.caption2).foregroundColor(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(9)
        .background(Color.gray.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
        .help("Weight \(criterion.weight.formatted(.number.precision(.fractionLength(0...1))))")
    }
}

// MARK: - Valuation (mêmes données que la page Valuation)

struct StockValuationSection: View {
    let position: Position
    let livePrice: Double
    let marginOfSafety: Double
    let privacyMode: Bool

    private var ccy: String { position.currency }
    private var price: Double { livePrice > 0 ? livePrice : position.currentPrice }
    private func upside(_ target: Double) -> Double? { target > 0 && price > 0 ? target / price - 1 : nil }
    private func ratio(_ v: Double, _ d: Int = 1) -> String { v > 0 ? v.formatted(.number.precision(.fractionLength(d))) : "—" }
    private func signColor(_ v: Double) -> Color { v > 0 ? .green : (v < 0 ? .red : .primary) }

    var body: some View {
        let fair = position.fairPrice(marginOfSafety: marginOfSafety)
        let hasFair = position.valGuruFocusPrice > 0 || position.valTipRanksPrice > 0
        StockDetailSectionCard(title: "Valuation", icon: "scalemass.fill", color: .green) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                StockStatTile(label: "Target price", value: position.valTargetPrice > 0 ? stockPriceText(position.valTargetPrice, ccy) : "—")
                if let u = upside(position.valTargetPrice) { StockStatTile(label: "Target upside", value: hzPct(u, signed: true), color: signColor(u)) }
                StockStatTile(label: "GuruFocus value", value: position.valGuruFocusPrice > 0 ? stockPriceText(position.valGuruFocusPrice, ccy) : "—")
                StockStatTile(label: "TipRanks target", value: position.valTipRanksPrice > 0 ? stockPriceText(position.valTipRanksPrice, ccy) : "—")
                StockStatTile(label: "Fair price (MoS \(marginOfSafety.formatted(.number.precision(.fractionLength(0))))%)",
                              value: hasFair ? stockPriceText(fair, ccy) : "—",
                              help: "Average of GuruFocus and TipRanks, minus your margin of safety")
                if hasFair, let u = upside(fair) { StockStatTile(label: "Fair price upside", value: hzPct(u, signed: true), color: signColor(u)) }
                StockStatTile(label: "P/E (current)", value: ratio(position.valCurrentPE))
                StockStatTile(label: "P/E (forward)", value: ratio(position.valForwardPE))
                StockStatTile(label: "P/E (10Y avg)", value: ratio(position.valHistoricalPE10Y))
                if position.valCurrentPE > 0 && position.valHistoricalPE10Y > 0 {
                    StockStatTile(label: "P/E upside to 10Y avg", value: hzPct(position.peUpside, signed: true), color: signColor(position.peUpside),
                                  help: "(10Y avg P/E − current P/E) / current P/E")
                }
                StockStatTile(label: "PEG", value: ratio(position.valPeg, 2))
                if position.valPeg > 0 && position.valCurrentPE > 0 {
                    StockStatTile(label: "Implied growth", value: position.impliedGrowth.formatted(.number.precision(.fractionLength(1))) + "%",
                                  help: "Current P/E / PEG")
                }
                StockStatTile(label: "P/FCF", value: ratio(position.valPFcf))
                if position.earningsYield > 0 { StockStatTile(label: "Earnings yield", value: hzPct(position.earningsYield)) }
                if position.fcfYield > 0 { StockStatTile(label: "FCF yield", value: hzPct(position.fcfYield)) }
            }
        }
    }
}

// MARK: - Thesis détaillée

struct StockThesisSection: View {
    let journal: InvestmentJournal
    let privacyMode: Bool

    private var anatomy: [(String, String)] {
        [("Value proposition", journal.valueProposition), ("Target market", journal.targetMarket),
         ("Customers", journal.customers), ("Customer concentration", journal.customerConcentration),
         ("Leadership", journal.leadership), ("Ownership", journal.ownership),
         ("Revenue segmentation", journal.revenueSegmentation), ("Competitors", journal.competitors),
         ("Competitive position", journal.competitivePosition), ("Sector dynamics", journal.sectorDynamics)]
            .filter { !$0.1.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private var moats: [(String, String)] {
        [("Network effect", journal.hasNetworkEffect, journal.networkEffectNotes),
         ("Switching costs", journal.hasSwitchingCosts, journal.switchingCostsNotes),
         ("Intangibles", journal.hasIntangibles, journal.intangiblesNotes),
         ("Cost advantage", journal.hasCostAdvantage, journal.costAdvantageNotes),
         ("Efficient scale", journal.hasEfficientScale, journal.efficientScaleNotes)]
            .filter { $0.1 }.map { ($0.0, $0.2) }
    }

    private var recentLogs: [JournalEntry] { Array(journal.logEntries.sorted { $0.date > $1.date }.prefix(5)) }

    var body: some View {
        StockDetailSectionCard(title: "Thesis", icon: "book.closed.fill", color: .purple) {
            HStack(spacing: 10) {
                if journal.thesisStatus != .none {
                    stockStatusChip(journal.thesisStatus.rawValue, journal.thesisStatus.color)
                }
                Text("\(journal.completedCount)/\(journal.completenessItems.count) sections filled")
                    .font(.caption).foregroundColor(thesisCompletenessColor(journal.completeness))
                Text("\(journal.logEntries.count) notes").font(.caption).foregroundColor(.secondary)
                if let last = journal.lastLogDate {
                    Text("Last note " + last.formatted(.relative(presentation: .named))).font(.caption).foregroundColor(.secondary)
                }
                Spacer()
            }

            Group {
                if !anatomy.isEmpty {
                    thesisBlock("Business anatomy", icon: "building.2") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 10, alignment: .top)], alignment: .leading, spacing: 10) {
                            ForEach(anatomy.indices, id: \.self) { i in textTile(anatomy[i].0, anatomy[i].1) }
                        }
                    }
                }
                if !moats.isEmpty {
                    thesisBlock("Moat", icon: "shield.lefthalf.filled") {
                        ForEach(moats.indices, id: \.self) { i in bullet(moats[i].0, moats[i].1, color: .purple) }
                    }
                }
                if !journal.bearCaseThreats.isEmpty {
                    thesisBlock("Bear case & threats", icon: "exclamationmark.triangle") {
                        ForEach(journal.bearCaseThreats, id: \.self) { t in bullet(t, journal.bearCaseNotes[t] ?? "", color: .red) }
                    }
                }
                if !journal.exitStrategyRules.isEmpty {
                    thesisBlock("Exit rules", icon: "door.left.hand.open") {
                        ForEach(journal.exitStrategyRules, id: \.self) { r in bullet(r, journal.exitStrategyNotes[r] ?? "", color: .orange) }
                    }
                }
                if !journal.postMortem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    thesisBlock("Post-mortem", icon: "text.magnifyingglass") {
                        Text(journal.postMortem).font(.callout)
                    }
                }
                if !recentLogs.isEmpty {
                    thesisBlock("Latest notes", icon: "list.bullet.rectangle") {
                        ForEach(recentLogs, id: \.id) { entry in logRow(entry) }
                    }
                }
            }
            .blur(radius: privacyMode ? 6 : 0)
        }
    }

    private func thesisBlock<C: View>(_ title: String, icon: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon).font(.subheadline.bold()).foregroundColor(.secondary)
            content()
        }
        .padding(.top, 4)
    }

    private func textTile(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.bold()).foregroundColor(.purple)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.gray.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
    }

    private func bullet(_ title: String, _ note: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Circle().fill(color).frame(width: 7, height: 7).padding(.top, 6)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.bold())
                if !note.isEmpty { Text(note).font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
        }
    }

    private func logRow(_ entry: JournalEntry) -> some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(entry.sentiment.color).frame(width: 4)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.date.formatted(date: .abbreviated, time: .omitted)).font(.caption.monospacedDigit()).foregroundColor(.secondary)
                    if !entry.tag.isEmpty { stockStatusChip(entry.tag, .purple) }
                    if entry.sentiment != .none { stockStatusChip(entry.sentiment.rawValue, entry.sentiment.color) }
                }
                Text(entry.content).font(.callout).lineLimit(4)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Historique des résultats (events Calendar "Quarterly Earnings")

struct StockEarningsSection: View {
    let events: [CalendarEvent]

    private var earnings: [CalendarEvent] {
        events.filter { $0.type.isResults && ($0.estEPS != nil || $0.actEPS != nil || $0.estRevenue != nil || $0.actRevenue != nil) }
            .sorted { $0.date < $1.date }
    }

    private func surprise(_ est: Double?, _ act: Double?) -> Double? {
        guard let e = est, let a = act, e != 0 else { return nil }
        return (a - e) / abs(e)
    }

    private var beats: (beat: Int, total: Int) {
        let reported = earnings.compactMap { surprise($0.estEPS, $0.actEPS) }
        return (reported.filter { $0 >= 0 }.count, reported.count)
    }

    private func quarterLabel(_ e: CalendarEvent) -> String {
        let d = e.date
        let cal = Calendar.current
        if e.type == .annualResults { return "FY \(cal.component(.year, from: d) % 100)" }
        let q = (cal.component(.month, from: d) - 1) / 3 + 1
        return "Q\(q) \(cal.component(.year, from: d) % 100)"
    }

    private func eps(_ v: Double?) -> String { v.map { $0.formatted(.number.precision(.fractionLength(2))) } ?? "—" }
    private func revenue(_ v: Double?) -> String { v.map { $0.formatted(.currency(code: "USD").notation(.compactName).precision(.fractionLength(2))) } ?? "—" }

    var body: some View {
        if !earnings.isEmpty {
            StockDetailSectionCard(title: "Earnings History", icon: "chart.bar.doc.horizontal", color: .blue) {
                if beats.total > 0 {
                    HStack(spacing: 8) {
                        stockStatusChip("EPS beat \(beats.beat)/\(beats.total)", beats.beat * 2 >= beats.total ? .green : .orange)
                        Text("From your Calendar earnings and annual results events").font(.caption).foregroundColor(.secondary)
                        Spacer()
                    }
                }
                if earnings.contains(where: { $0.estEPS != nil || $0.actEPS != nil }) { epsChart }
                table
            }
        }
    }

    private var epsChart: some View {
        Chart {
            ForEach(earnings) { e in
                if let est = e.estEPS {
                    PointMark(x: .value("Quarter", quarterLabel(e)), y: .value("EPS", est))
                        .symbol(.circle).symbolSize(90)
                        .foregroundStyle(Color.gray.opacity(0.45))
                }
                if let act = e.actEPS {
                    PointMark(x: .value("Quarter", quarterLabel(e)), y: .value("EPS", act))
                        .symbolSize(90)
                        .foregroundStyle((surprise(e.estEPS, act) ?? 0) >= 0 ? Color.green : Color.red)
                }
            }
        }
        .chartYAxis { AxisMarks(position: .leading) }
        .frame(height: 150)
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 10) {
                HStack(spacing: 4) { Circle().fill(Color.gray.opacity(0.45)).frame(width: 8, height: 8); Text("Estimated EPS") }
                HStack(spacing: 4) { Circle().fill(Color.green).frame(width: 8, height: 8); Text("Actual (beat)") }
                HStack(spacing: 4) { Circle().fill(Color.red).frame(width: 8, height: 8); Text("Actual (miss)") }
            }
            .font(.caption2).foregroundColor(.secondary)
        }
    }

    private var table: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 7) {
            GridRow {
                Text("Date"); Text("EPS est.").gridColumnAlignment(.trailing); Text("EPS act.").gridColumnAlignment(.trailing)
                Text("Surprise").gridColumnAlignment(.trailing); Text("Revenue est.").gridColumnAlignment(.trailing)
                Text("Revenue act.").gridColumnAlignment(.trailing); Text("Surprise").gridColumnAlignment(.trailing); Text("")
            }
            .font(.caption.bold()).foregroundColor(.secondary)
            Divider()
            ForEach(earnings.reversed()) { e in
                let epsS = surprise(e.estEPS, e.actEPS)
                let revS = surprise(e.estRevenue, e.actRevenue)
                GridRow {
                    Text(e.date.formatted(date: .abbreviated, time: .omitted) + (e.type == .annualResults ? " (FY)" : "")).monospacedDigit()
                    Text(eps(e.estEPS)).monospacedDigit().foregroundColor(.secondary)
                    Text(eps(e.actEPS)).monospacedDigit().fontWeight(.semibold)
                    surpriseText(epsS)
                    Text(revenue(e.estRevenue)).monospacedDigit().foregroundColor(.secondary)
                    Text(revenue(e.actRevenue)).monospacedDigit().fontWeight(.semibold)
                    surpriseText(revS)
                    if e.actEPS == nil && e.actRevenue == nil {
                        stockStatusChip(e.date >= Date() ? "Upcoming" : "Not reported", .gray)
                    } else if let s = epsS ?? revS {
                        stockStatusChip(s >= 0 ? "Beat" : "Miss", s >= 0 ? .green : .red)
                    } else {
                        Text("")
                    }
                }
                .font(.callout)
            }
        }
    }

    private func surpriseText(_ v: Double?) -> some View {
        Text(v.map { hzPct($0, signed: true) } ?? "—")
            .monospacedDigit()
            .foregroundColor(v == nil ? .secondary : (v! >= 0 ? .green : .red))
    }
}

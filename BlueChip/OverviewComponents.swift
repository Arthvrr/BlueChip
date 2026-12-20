import SwiftUI

// =========================================================================
// OVERVIEW : cartes (variations du jour, à faire, 30 prochains jours, santé, chat IA)
// =========================================================================

struct OverviewCard<Content: View, Trailing: View>: View {
    let title: String
    let icon: String
    var color: Color = .blue
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(title, systemImage: icon).font(.headline).foregroundStyle(color)
                Spacer()
                trailing
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(NSColor.controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.gray.opacity(0.15), lineWidth: 1))
    }
}

/// Variation du jour d'une position : (variation du cours en devise du titre, %, contribution en devise préférée)
func overviewDayMove(_ pos: Position, _ vm: PortfolioViewModel) -> (delta: Double, pct: Double, contribution: Double)? {
    guard let prev = vm.previousCloseByTicker[pos.ticker], prev > 0, pos.currentPrice > 0 else { return nil }
    let delta = pos.currentPrice - prev
    return (delta, delta / prev, delta * pos.quantity * pos.conversionRate)
}

// MARK: - Variations du jour

struct OverviewDailyMoversCard: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let privacyMode: Bool

    private var rows: [(pos: Position, move: (delta: Double, pct: Double, contribution: Double)?)] {
        viewModel.positions.map { ($0, overviewDayMove($0, viewModel)) }
            .sorted { ($0.move?.contribution ?? -.infinity) > ($1.move?.contribution ?? -.infinity) }
    }
    private var total: Double { rows.reduce(0) { $0 + ($1.move?.contribution ?? 0) } }

    var body: some View {
        OverviewCard(title: "Today's Moves", icon: "arrow.up.arrow.down", color: .blue) {
            Text(hzMoney(total, viewModel.preferredCurrency, signed: true))
                .font(.headline.monospacedDigit())
                .foregroundColor(total >= 0 ? .green : .red)
                .blur(radius: privacyMode ? 6 : 0)
        } content: {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                GridRow {
                    Text("Position"); Text("Price").gridColumnAlignment(.trailing)
                    Text("Today").gridColumnAlignment(.trailing); Text("Impact").gridColumnAlignment(.trailing)
                    Text("Weight").gridColumnAlignment(.trailing)
                }
                .font(.caption.bold()).foregroundColor(.secondary)
                Divider()
                let allRows = rows
                ForEach(allRows.indices, id: \.self) { i in
                    let row = allRows[i]
                    let weight = viewModel.totalValue > 0 ? row.pos.currentValueEUR / viewModel.totalValue : 0
                    GridRow {
                        HStack(spacing: 8) {
                            Circle().fill(viewModel.color(for: row.pos.ticker)).frame(width: 8, height: 8)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(row.pos.ticker).fontWeight(.bold).stockDetailLink(row.pos.ticker)
                                if !row.pos.companyName.isEmpty {
                                    Text(row.pos.companyName).font(.caption2).foregroundColor(.secondary).lineLimit(1)
                                }
                            }
                        }
                        Text(stockPriceText(row.pos.currentPrice, row.pos.currency)).monospacedDigit()
                            .blur(radius: privacyMode ? 5 : 0)
                        if let m = row.move {
                            let c: Color = m.delta >= 0 ? .green : .red
                            Text("\(m.delta >= 0 ? "+" : "−")\(abs(m.delta).formatted(.number.precision(.fractionLength(2)))) (\(hzPct(m.pct, signed: true)))")
                                .font(.callout.monospacedDigit().weight(.semibold))
                                .foregroundColor(c)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(c.opacity(0.12)))
                                .blur(radius: privacyMode ? 5 : 0)
                            Text(hzMoney(m.contribution, viewModel.preferredCurrency, signed: true)).monospacedDigit()
                                .foregroundColor(c).blur(radius: privacyMode ? 5 : 0)
                        } else {
                            Text("—").foregroundColor(.secondary)
                            Text("—").foregroundColor(.secondary)
                        }
                        Text(hzPct(weight, decimals: 1)).monospacedDigit().foregroundColor(.secondary)
                            .blur(radius: privacyMode ? 5 : 0)
                    }
                    .font(.callout)
                }
            }
            Text("Impact = price change since yesterday's close × your shares, in \(viewModel.preferredCurrency). Sorted from best to worst contributor.")
                .font(.caption2).foregroundColor(.secondary)
        }
    }
}

// MARK: - 30 prochains jours

struct OverviewUpcomingCard: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let privacyMode: Bool

    private var events: [CalendarEvent] {
        let start = Calendar.current.startOfDay(for: Date())
        let end = start.addingTimeInterval(30 * 86_400)
        return viewModel.calendarEvents.filter { $0.date >= start && $0.date < end }.sorted { $0.date < $1.date }
    }

    private var dividendsThisMonth: Double {
        let month = Calendar.current.component(.month, from: Date())
        let tax = max(0, 1 - viewModel.dividendTaxRate / 100)
        return viewModel.positions.filter { $0.dividendMonths.contains(month) }
            .reduce(0) { $0 + $1.totalDividendEUR / Double(max(1, $1.dividendMonths.count)) * tax }
    }

    var body: some View {
        OverviewCard(title: "Next 30 Days", icon: "calendar", color: .red) {
            EmptyView()
        } content: {
            HStack {
                Text("Expected net dividends this month").font(.caption).foregroundColor(.secondary)
                Spacer()
                Text(hzMoney(dividendsThisMonth, viewModel.preferredCurrency)).font(.callout.bold().monospacedDigit())
                    .foregroundColor(.green).blur(radius: privacyMode ? 5 : 0)
            }
            if events.isEmpty {
                Text("No events in the next 30 days.").font(.callout).foregroundColor(.secondary)
            } else {
                VStack(spacing: 6) {
                    ForEach(events.prefix(8)) { e in
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 2).fill(e.type.color).frame(width: 4, height: 22)
                            Text(e.ticker).font(.callout.bold()).stockDetailLink(e.ticker)
                            Text(e.type.rawValue).font(.caption).foregroundColor(.secondary).lineLimit(1)
                            Spacer()
                            let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: e.date).day ?? 0
                            Text(days == 0 ? "Today" : "in \(days)d").font(.caption2.bold())
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(e.type.color.opacity(0.14)))
                                .blur(radius: privacyMode ? 4 : 0)
                            Text(e.date.formatted(.dateTime.day().month(.abbreviated))).font(.caption.monospacedDigit()).foregroundColor(.secondary)
                                .blur(radius: privacyMode ? 4 : 0)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Santé du portefeuille

struct OverviewHealthCard: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let journals: [InvestmentJournal]
    let privacyMode: Bool
    var onOpenTab: (AppTab) -> Void

    @AppStorage("valuation_marginOfSafety") private var valuationMoS: Double = 10.0

    private var total: Double { viewModel.totalValue }
    private var positions: [Position] { viewModel.positions }
    private func weight(_ p: Position) -> Double { total > 0 ? p.currentValueEUR / total : 0 }
    private func pct(_ v: Double, _ d: Int = 0) -> String { hzPct(v, decimals: d) }

    // Diversification
    private var sortedByWeight: [Position] { positions.sorted { $0.currentValueEUR > $1.currentValueEUR } }
    private var effectivePositions: Double {
        let hhi = positions.reduce(0.0) { $0 + pow(weight($1), 2) }
        return hhi > 0 ? 1 / hhi : 0
    }
    private func distinctCount(_ values: [String]) -> Int { Set(values.filter { !$0.isEmpty }).count }

    // Qualité
    private var qualityScores: [(pos: Position, score: Double)] {
        positions.compactMap { p in stockQualityScore(values: p.fundamentalValues, criteria: viewModel.fundamentalCriteria).map { (p, $0) } }
    }
    private var weightedQuality: Double? {
        let w = qualityScores.reduce(0.0) { $0 + $1.pos.currentValueEUR }
        guard w > 0 else { return nil }
        return qualityScores.reduce(0.0) { $0 + $1.score * $1.pos.currentValueEUR } / w
    }

    // Valorisation
    private var valued: [Position] { positions.filter { $0.valGuruFocusPrice > 0 || $0.valTipRanksPrice > 0 } }
    private var undervaluedShare: Double? {
        let valuedTotal = valued.reduce(0) { $0 + $1.currentValueEUR }
        guard valuedTotal > 0 else { return nil }
        return valued.filter { $0.fairPriceUpside(marginOfSafety: valuationMoS) > 0 }.reduce(0) { $0 + $1.currentValueEUR } / valuedTotal
    }

    // Thèses
    private func journal(_ p: Position) -> InvestmentJournal? { journals.first { $0.ticker.uppercased() == p.ticker.uppercased() } }
    private var thesisCoverage: Double {
        guard !positions.isEmpty else { return 0 }
        return positions.reduce(0.0) { $0 + (journal($1)?.completeness ?? 0) } / Double(positions.count)
    }

    var body: some View {
        OverviewCard(title: "Portfolio Health", icon: "heart.text.square", color: .pink) {
            Text("Click a block to open its page").font(.caption).foregroundColor(.secondary)
        } content: {
            Grid(horizontalSpacing: 14, verticalSpacing: 14) {
                GridRow {
                    diversificationGauge
                    qualityGauge
                }
                GridRow {
                    valuationGauge
                    thesisGauge
                }
            }
        }
    }

    private var diversificationGauge: some View {
        let largest = sortedByWeight.first
        let ratio = largest.map { max(0, min(1, 1 - (weight($0) - 0.10) / 0.30)) } ?? 0
        let top3 = sortedByWeight.prefix(3).reduce(0.0) { $0 + weight($1) }
        return OverviewGauge(
            title: "Diversification", subtitle: "How spread out your money is", ratio: ratio, privacyMode: privacyMode,
            rows: [
                ("Largest position", largest.map { "\($0.ticker) • \(pct(weight($0)))" } ?? "—"),
                ("Top 3 positions", pct(top3)),
                ("Positions / effective", "\(positions.count) / \(effectivePositions.formatted(.number.precision(.fractionLength(1))))"),
                ("Sectors • Countries", "\(distinctCount(positions.map(\.sector))) • \(distinctCount(positions.map(\.country)))")
            ],
            hint: "Score drops as your largest position goes above 10%. \"Effective\" = how many equal-sized positions your portfolio behaves like.",
            linkLabel: "Composition") { onOpenTab(.composition) }
    }

    private var qualityGauge: some View {
        let best = qualityScores.max { $0.score < $1.score }
        let worst = qualityScores.min { $0.score < $1.score }
        let strong = qualityScores.filter { $0.score >= 0.7 }.count
        return OverviewGauge(
            title: "Quality", subtitle: "Fundamentals score, weighted by position size", ratio: weightedQuality ?? 0, privacyMode: privacyMode,
            rows: [
                ("Weighted score", weightedQuality.map { pct($0) } ?? "—"),
                ("Best", best.map { "\($0.pos.ticker) • \(pct($0.score))" } ?? "—"),
                ("Weakest", worst.map { "\($0.pos.ticker) • \(pct($0.score))" } ?? "—"),
                ("Scored 70% or more", "\(strong) of \(qualityScores.count)")
            ],
            hint: positions.count > qualityScores.count ? "\(positions.count - qualityScores.count) position(s) have no Fundamentals score yet." : "Every position has a Fundamentals score.",
            linkLabel: "Fundamentals") { onOpenTab(.fundamentals) }
    }

    private var valuationGauge: some View {
        let upsides = valued.map { ($0, $0.fairPriceUpside(marginOfSafety: valuationMoS)) }
        let cheapest = upsides.max { $0.1 < $1.1 }
        let dearest = upsides.min { $0.1 < $1.1 }
        let under = upsides.filter { $0.1 > 0 }.count
        return OverviewGauge(
            title: "Valuation", subtitle: "Share of your money below fair price", ratio: undervaluedShare ?? 0, privacyMode: privacyMode,
            rows: [
                ("Below fair price", undervaluedShare.map { pct($0) } ?? "—"),
                ("Most undervalued", cheapest.map { "\($0.0.ticker) • \(hzPct($0.1, signed: true, decimals: 0))" } ?? "—"),
                ("Most overvalued", dearest.map { "\($0.0.ticker) • \(hzPct($0.1, signed: true, decimals: 0))" } ?? "—"),
                ("Positions below fair price", "\(under) of \(valued.count)")
            ],
            hint: "Fair price from your Valuation page, with your \(valuationMoS.formatted())% margin of safety.",
            linkLabel: "Valuation") { onOpenTab(.valuation) }
    }

    private var thesisGauge: some View {
        let withThesis = positions.filter { journal($0) != nil }
        let review = withThesis.filter { journal($0)?.thesisStatus == .underReview }.count
        let broken = withThesis.filter { journal($0)?.thesisStatus == .broken }.count
        let missing = positions.filter { journal($0) == nil }.map(\.ticker)
        return OverviewGauge(
            title: "Thesis Coverage", subtitle: "How complete your investment theses are", ratio: thesisCoverage, privacyMode: privacyMode,
            rows: [
                ("Average completeness", pct(thesisCoverage)),
                ("Positions with a thesis", "\(withThesis.count) of \(positions.count)"),
                ("Under review • Broken", "\(review) • \(broken)"),
                ("Missing", missing.isEmpty ? "None" : missing.prefix(4).joined(separator: ", ") + (missing.count > 4 ? "…" : ""))
            ],
            hint: "Write down why you own each stock, its risks and when you would sell.",
            linkLabel: "Thesis") { onOpenTab(.thesis) }
    }
}

struct OverviewGauge: View {
    let title: String
    let subtitle: String
    let ratio: Double
    let privacyMode: Bool
    let rows: [(String, String)]
    let hint: String
    let linkLabel: String
    let action: () -> Void

    @State private var hovering = false
    private var color: Color { ratio >= 0.7 ? .green : (ratio >= 0.4 ? .orange : .red) }

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 18) {
                ZStack {
                    Circle().stroke(Color.gray.opacity(0.15), lineWidth: 10)
                    Circle().trim(from: 0, to: min(max(ratio, 0), 1))
                        .stroke(color, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text(hzPct(ratio, decimals: 0)).font(.system(size: 18, weight: .bold, design: .rounded).monospacedDigit())
                }
                .frame(width: 92, height: 92)
                .blur(radius: privacyMode ? 8 : 0)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(title).font(.headline)
                            Text(subtitle).font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        HStack(spacing: 3) {
                            Text(linkLabel)
                            Image(systemName: "chevron.right")
                        }
                        .font(.caption.bold()).foregroundColor(hovering ? .accentColor : .secondary)
                    }
                    Divider()
                    ForEach(rows.indices, id: \.self) { i in
                        HStack {
                            Text(rows[i].0).font(.callout).foregroundColor(.secondary)
                            Spacer()
                            Text(rows[i].1).font(.callout.weight(.semibold).monospacedDigit()).lineLimit(1)
                                .blur(radius: privacyMode ? 5 : 0)
                        }
                    }
                    Text(hint).font(.caption2).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.gray.opacity(hovering ? 0.12 : 0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// MARK: - Chat AI Copilot

/// Contexte texte du portefeuille envoyé à l'IA (page Overview et chat)
func overviewAIContext(_ vm: PortfolioViewModel, journals: [InvestmentJournal]) -> String {
    let code = vm.preferredCurrency
    let invested = vm.manuallyInvested > 0 ? vm.manuallyInvested : vm.positionsInvestedSum
    var s = "\n--- PORTFOLIO OVERVIEW ---\n"
    s += "Total value: \(vm.currentTotalCapital.formatted(.currency(code: code))) | Cash: \(vm.availableCash.formatted(.currency(code: code))) | Invested: \(invested.formatted(.currency(code: code)))\n"
    s += "Unrealized P/L: \((vm.currentTotalCapital - invested).formatted(.currency(code: code)))\n"
    if let d = vm.dailyChange { s += "Today: \(d.value.formatted(.currency(code: code))) (\(d.percent.formatted(.percent.precision(.fractionLength(2)))))\n" }
    s += "\n--- POSITIONS ---\n"
    for p in vm.positions.sorted(by: { $0.currentValueEUR > $1.currentValueEUR }) {
        let w = vm.totalValue > 0 ? p.currentValueEUR / vm.totalValue : 0
        var line = "- \(p.ticker) (\(p.sector.isEmpty ? "n/a" : p.sector), \(p.country.isEmpty ? "n/a" : p.country)): weight \(w.formatted(.percent.precision(.fractionLength(1)))), P/L \(p.roiPercent.formatted(.percent.precision(.fractionLength(1))))"
        if let m = overviewDayMove(p, vm) { line += ", today \(m.pct.formatted(.percent.precision(.fractionLength(2))))" }
        if let q = stockQualityScore(values: p.fundamentalValues, criteria: vm.fundamentalCriteria) { line += ", quality \(q.formatted(.percent.precision(.fractionLength(0))))" }
        if let j = journals.first(where: { $0.ticker.uppercased() == p.ticker.uppercased() }), j.thesisStatus != .none { line += ", thesis \(j.thesisStatus.rawValue)" }
        s += line + "\n"
    }
    if !vm.watchlistItems.isEmpty {
        s += "\n--- WATCHLIST ---\n"
        for w in vm.watchlistItems { s += "- \(w.ticker): price \(w.currentPrice.formatted()) \(w.currency), target \(w.targetPrice.formatted())\n" }
    }
    let start = Calendar.current.startOfDay(for: Date())
    // Prochaines dates clés de chaque position (12 mois glissants), types bien distincts
    s += "\n--- NEXT KEY DATES PER POSITION (from the BlueChip calendar) ---\n"
    s += "Note: 'earnings', 'annual earnings' and 'results' all refer to the earnings publication dates below; the Q4 release (Jan-Mar) also presents the full-year results.\n"
    func next(_ ticker: String, _ types: [CalendarEventType]) -> String {
        guard let e = vm.calendarEvents.filter({ $0.ticker.uppercased() == ticker.uppercased() && types.contains($0.type) && $0.date >= start })
            .min(by: { $0.date < $1.date }) else { return "not recorded" }
        return "\(e.date.formatted(date: .abbreviated, time: .omitted)) (\(e.type.rawValue))"
    }
    for p in vm.positions.sorted(by: { $0.ticker < $1.ticker }) {
        s += "- \(p.ticker): next earnings publication \(next(p.ticker, [.earnings, .annualResults])); next dividend payment \(next(p.ticker, [.dividend]))\n"
    }
    let upcoming = vm.calendarEvents.filter { $0.date >= start && $0.date < start.addingTimeInterval(30 * 86_400) }.sorted { $0.date < $1.date }
    if !upcoming.isEmpty {
        s += "\n--- NEXT 30 DAYS ---\n"
        for e in upcoming { s += "- \(e.date.formatted(date: .abbreviated, time: .omitted)): \(e.ticker) \(e.type.rawValue)\n" }
    }
    return s
}

struct OverviewCopilotChat: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let journals: [InvestmentJournal]

    @AppStorage("geminiApiKey") private var geminiApiKey: String = ""
    @AppStorage(AIProvider.storageKey) private var aiProvider: String = AIProvider.apple.rawValue
    @State private var messages: [ChatMessage] = []
    @State private var input = ""
    @State private var isThinking = false

    private let historyKey = "OverviewChat"

    private var systemPrompt: String {
        """
        You are the AI Copilot Assistant of the macOS portfolio app 'BlueChip'. Answer the user's questions about their portfolio
        clearly and concisely, using the data below. Speak directly, no generic disclaimers.
        Formatting: no markdown headings, no horizontal lines, bold for tickers and key figures, short bullet lists.
        """ + overviewAIContext(viewModel, journals: journals)
    }

    var body: some View {
        OverviewCard(title: "AI Copilot Assistant", icon: "sparkles", color: .indigo) {
            HStack(spacing: 10) {
                if !messages.isEmpty {
                    Button { messages = []; ChatHistoryManager.shared.clear(for: historyKey) } label: { Image(systemName: "trash") }
                        .buttonStyle(.plain).foregroundColor(.secondary).help("Clear the conversation")
                }
                Button("Analyze this page") { NotificationCenter.default.post(name: NSNotification.Name("OpenAICopilot"), object: nil) }
                    .controlSize(.small)
            }
        } content: {
            if let setupMessage = AIProvider.setupMessage(provider: aiProvider, geminiKey: geminiApiKey) {
                Label(setupMessage, systemImage: aiProvider == AIProvider.gemini.rawValue ? "key.fill" : "apple.intelligence")
                    .font(.callout).foregroundColor(.orange)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 12) {
                            if messages.isEmpty {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Ask anything about your portfolio, for example:").font(.callout).foregroundColor(.secondary)
                                    ForEach([DailyRecap.prompt, "What drove my performance today?", "Which position should I reinforce with my cash?", "Am I too concentrated somewhere?"], id: \.self) { q in
                                        Button(q) { input = q; send() }.buttonStyle(.link).font(.callout)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            ForEach(messages) { m in ChatBubble(message: m).id(m.id) }
                            if isThinking {
                                HStack { ProgressView().controlSize(.small); Text("Thinking…").font(.caption).foregroundColor(.secondary); Spacer() }
                                    .id("thinking")
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .frame(height: 300)
                    .onChange(of: messages.count) { _, _ in
                        withAnimation { proxy.scrollTo(messages.last?.id, anchor: .bottom) }
                    }
                }
                HStack(spacing: 10) {
                    TextField("Ask the Copilot…", text: $input)
                        .textFieldStyle(.plain)
                        .padding(9)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.gray.opacity(0.08)))
                        .onSubmit { send() }
                        .disabled(isThinking)
                    Button { send() } label: {
                        Image(systemName: "paperplane.fill").foregroundColor(.white).padding(9)
                            .background(RoundedRectangle(cornerRadius: 8).fill(input.isEmpty || isThinking ? Color.gray.opacity(0.4) : Color.indigo))
                    }
                    .buttonStyle(.plain)
                    .disabled(input.isEmpty || isThinking)
                }
            }
        }
        .onAppear {
            if messages.isEmpty, let saved = ChatHistoryManager.shared.load(for: historyKey) { messages = saved }
        }
    }

    private func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isThinking else { return }
        input = ""
        messages.append(ChatMessage(role: "user", text: text))
        isThinking = true
        let history = messages
        var prompt = systemPrompt
        let key = geminiApiKey
        let isRecap = DailyRecap.isRecapRequest(text)
        Task {
            // Récap du jour : instructions dédiées, nourries de données de marché fraîches (Yahoo Finance)
            if isRecap { prompt = await DailyRecap.systemPrompt(viewModel: viewModel) }
            let reply: String
            do { reply = try await GeminiService.shared.generateChatResponse(systemPrompt: prompt, messages: history, apiKey: key) }
            catch { reply = "⚠️ Error: \(error.localizedDescription)" }
            messages.append(ChatMessage(role: "model", text: reply))
            ChatHistoryManager.shared.save(messages, for: historyKey)
            isThinking = false
        }
    }
}

import AppIntents
import Foundation

// =========================================================================
// SIRI, RACCOURCIS ET SPOTLIGHT (App Intents de l'app)
// Les réponses lisent l'instantané partagé avec les widgets (App Group),
// mis à jour par l'app quelques secondes après chaque changement.
// Mode privé activé = aucun chiffre n'est lu ni affiché.
// Les intents "Add…" (OpenBlueChipActionIntent) sont dans BlueChipControlIntents.swift.
// =========================================================================

/// Isolé sur le MainActor (comme WidgetSnapshot dans l'app) : les intents l'appellent depuis un perform @MainActor
enum SiriData {
    static func snapshot() -> WidgetSnapshot? {
        var snap: WidgetSnapshot? = nil
        if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: WidgetSnapshot.appGroup)?
            .appendingPathComponent("widget_snapshot.json"), let data = try? Data(contentsOf: url) {
            snap = try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
        }
        if snap == nil, let data = UserDefaults(suiteName: WidgetSnapshot.appGroup)?.data(forKey: WidgetSnapshot.key) {
            snap = try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
        }
        return snap
    }

    static var privacyOn: Bool {
        (UserDefaults(suiteName: BlueChipShared.appGroup)?.object(forKey: BlueChipShared.privacyKey) as? Bool)
            ?? UserDefaults.standard.bool(forKey: "privacyMode")
    }

    static let privacyAnswer = "Privacy mode is on in BlueChip, so I won't show or read your numbers. Turn it off in BlueChip or in Control Center first."
    static let noDataAnswer = "BlueChip has no data to share yet. Open BlueChip once, then try again."

    static func money(_ v: Double, _ code: String, signed: Bool = false) -> String {
        let style = FloatingPointFormatStyle<Double>.Currency(code: code).precision(.fractionLength(abs(v) >= 10_000 ? 0 : 2))
        return signed ? v.formatted(style.sign(strategy: .always())) : v.formatted(style)
    }

    static func pct(_ v: Double, signed: Bool = true) -> String {
        let style = FloatingPointFormatStyle<Double>.Percent().precision(.fractionLength(2))
        return signed ? v.formatted(style.sign(strategy: .always())) : v.formatted(style)
    }

    static func stocksValue(_ s: WidgetSnapshot) -> Double { s.positions.reduce(0) { $0 + $1.quantity * $1.price * $1.rate } }

    static func dayImpact(_ s: WidgetSnapshot) -> (value: Double, pct: Double) {
        let impact = s.positions.reduce(0.0) { acc, p in
            guard let pc = p.previousClose, pc > 0 else { return acc }
            return acc + p.quantity * (p.price - pc) * p.rate
        }
        let before = stocksValue(s) + s.cash - impact
        return (impact, before > 0 ? impact / before : 0)
    }

    static func updated(_ s: WidgetSnapshot) -> String {
        "(updated \(s.updatedAt.formatted(date: .omitted, time: .shortened)))"
    }

    /// Réponse commune : mode privé, absence de données, sinon le texte construit
    static func answer(_ build: (WidgetSnapshot) -> String) -> String {
        if privacyOn { return privacyAnswer }
        guard let s = snapshot() else { return noDataAnswer }
        return build(s)
    }
}

// MARK: - Questions

nonisolated struct GetPortfolioValueIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Portfolio Value"
    static let description = IntentDescription("Tells you the total value of your BlueChip portfolio and today's change.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let text = SiriData.answer { s in
            let d = SiriData.dayImpact(s)
            var t = "Your portfolio is worth \(SiriData.money(s.totalValue, s.currency)), \(SiriData.money(d.value, s.currency, signed: true)) (\(SiriData.pct(d.pct))) today."
            if let pl = s.unrealizedPL { t += " Unrealized gain: \(SiriData.money(pl, s.currency, signed: true))." }
            return t + " " + SiriData.updated(s)
        }
        return .result(value: text, dialog: "\(text)")
    }
}

nonisolated struct GetTodaysMovesIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Today's Moves"
    static let description = IntentDescription("Tells you how your portfolio moves today, with the best and worst positions.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let text = SiriData.answer { s in
            let d = SiriData.dayImpact(s)
            let moves = s.positions.compactMap { p -> (String, Double)? in
                guard let pc = p.previousClose, pc > 0 else { return nil }
                return (p.ticker, (p.price - pc) / pc)
            }.sorted { $0.1 > $1.1 }
            var t = "Today: \(SiriData.money(d.value, s.currency, signed: true)) (\(SiriData.pct(d.pct)))."
            if let best = moves.first { t += " Best: \(best.0) \(SiriData.pct(best.1))." }
            if let worst = moves.last, moves.count > 1 { t += " Worst: \(worst.0) \(SiriData.pct(worst.1))." }
            return t + " " + SiriData.updated(s)
        }
        return .result(value: text, dialog: "\(text)")
    }
}

nonisolated struct GetPerformanceYTDIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Performance YTD"
    static let description = IntentDescription("Tells you your time-weighted return since January 1st, compared with the S&P 500.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let text = SiriData.answer { s in
            guard let ytd = s.ytdPerformance else { return "Open the Overview page in BlueChip once to build your performance history." }
            var t = "Your portfolio is \(SiriData.pct(ytd)) since January 1st (deposits excluded)."
            if let b = s.ytdBenchmark { t += " The S&P 500 is \(SiriData.pct(b)), so you are \(SiriData.pct(ytd - b)) versus the index." }
            return t
        }
        return .result(value: text, dialog: "\(text)")
    }
}

nonisolated struct GetDividendsIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Dividends"
    static let description = IntentDescription("Tells you the net dividends expected this month and received this year.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let text = SiriData.answer { s in
            let year = Calendar.current.component(.year, from: Date())
            var t = "This month you should receive \(SiriData.money(s.dividendsMonth, s.currency)) of net dividends"
            t += s.dividendPayers.isEmpty ? "." : " from \(s.dividendPayers.map(\.ticker).joined(separator: ", "))."
            if let months = s.dividendYears?.first(where: { $0.year == year })?.months {
                t += " Received in \(year): \(SiriData.money(months.reduce(0, +), s.currency)) net."
            }
            return t
        }
        return .result(value: text, dialog: "\(text)")
    }
}

nonisolated struct GetNextEventsIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Next Events"
    static let description = IntentDescription("Lists the next earnings, dividends and other events from your BlueChip calendar.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        // Mode privé : on ne donne rien, dates comprises (règle de l'app)
        let text = SiriData.answer { s in
            let today = Calendar.current.startOfDay(for: Date())
            let next = s.events.filter { $0.date >= today }.prefix(5)
            guard !next.isEmpty else { return "No events in the next 60 days." }
            return "Next events: " + next.map { "\($0.ticker) \($0.type) on \($0.date.formatted(.dateTime.day().month(.wide)))" }.joined(separator: "; ") + "."
        }
        return .result(value: text, dialog: "\(text)")
    }
}

// MARK: - Ouvrir une page

nonisolated enum BlueChipPage: String, AppEnum {
    case overview, composition, fundamentals, growth, dividends, valuation, projection, simulation
    case watchlist, exposure, transactions, benchmark, calendar, wealth, thesis

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "BlueChip Page"
    static let caseDisplayRepresentations: [BlueChipPage: DisplayRepresentation] = [
        .overview: "Overview", .composition: "Composition", .fundamentals: "Fundamentals", .growth: "Growth",
        .dividends: "Dividends", .valuation: "Valuation", .projection: "Projection", .simulation: "Simulation",
        .watchlist: "Watchlist", .exposure: "Exposure", .transactions: "Transactions", .benchmark: "Benchmark",
        .calendar: "Calendar", .wealth: "Wealth", .thesis: "Thesis"
    ]
}

nonisolated struct OpenBlueChipPageIntent: AppIntent {
    static let title: LocalizedStringResource = "Open BlueChip Page"
    static let description = IntentDescription("Opens BlueChip on the page you choose.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Page", default: .overview)
    var page: BlueChipPage

    init() {}
    init(page: BlueChipPage) { self.page = page }

    @MainActor
    func perform() async throws -> some IntentResult {
        try? await Task.sleep(for: .seconds(0.8))
        NotificationCenter.default.post(name: NSNotification.Name("NavigateToSpotlightPage"), object: "page_\(page.rawValue)")
        return .result()
    }
}

nonisolated struct OpenStockIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Stock in BlueChip"
    static let description = IntentDescription("Opens the BlueChip detail sheet of a stock (chart, key figures, your position).")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Ticker", description: "For example MSFT or ASML")
    var ticker: String

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        try? await Task.sleep(for: .seconds(0.8))
        NotificationCenter.default.post(name: NSNotification.Name("OpenPositionFromSpotlight"), object: ticker.uppercased())
        return .result()
    }
}

// MARK: - Phrases Siri (anglais ici, français dans AppShortcuts.xcstrings)

nonisolated struct BlueChipShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: GetPortfolioValueIntent(), phrases: [
            "What's my portfolio worth in \(.applicationName)",
            "\(.applicationName) portfolio value",
            "How much is my \(.applicationName) portfolio worth"
        ], shortTitle: "Portfolio Value", systemImageName: "briefcase.fill")
        AppShortcut(intent: GetTodaysMovesIntent(), phrases: [
            "How is \(.applicationName) doing today",
            "\(.applicationName) today's moves"
        ], shortTitle: "Today's Moves", systemImageName: "arrow.up.arrow.down")
        AppShortcut(intent: GetPerformanceYTDIntent(), phrases: [
            "\(.applicationName) performance this year",
            "What's my \(.applicationName) performance"
        ], shortTitle: "Performance YTD", systemImageName: "chart.line.uptrend.xyaxis")
        AppShortcut(intent: GetDividendsIntent(), phrases: [
            "\(.applicationName) dividends",
            "How much dividends in \(.applicationName)"
        ], shortTitle: "Dividends", systemImageName: "banknote")
        AppShortcut(intent: GetNextEventsIntent(), phrases: [
            "\(.applicationName) next events",
            "What's next in \(.applicationName)"
        ], shortTitle: "Next Events", systemImageName: "calendar")
        AppShortcut(intent: OpenBlueChipActionIntent(action: .addTransaction), phrases: [
            "Add a transaction in \(.applicationName)",
            "New \(.applicationName) transaction"
        ], shortTitle: "Add Transaction", systemImageName: "arrow.left.arrow.right")
        AppShortcut(intent: OpenBlueChipActionIntent(action: .addTodo), phrases: [
            "Add a to do in \(.applicationName)",
            "New \(.applicationName) to do"
        ], shortTitle: "Add To Do", systemImageName: "checklist")
        AppShortcut(intent: OpenBlueChipPageIntent(), phrases: [
            "Open \(\.$page) in \(.applicationName)",
            "Show \(.applicationName) \(\.$page)"
        ], shortTitle: "Open Page", systemImageName: "rectangle.stack")
        AppShortcut(intent: OpenStockIntent(), phrases: [
            "Open a stock in \(.applicationName)"
        ], shortTitle: "Open Stock", systemImageName: "magnifyingglass")
    }
}

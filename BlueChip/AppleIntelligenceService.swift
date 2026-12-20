import Foundation
import FoundationModels

// =========================================================================
// MOTEUR IA DU COPILOT
// Apple Intelligence (modèle d'Apple exécuté sur le Mac, gratuit, privé, hors ligne)
// ou Google Gemini (cloud, clé API). Choix dans Settings > AI Copilot.
// Tous les appels passent par GeminiService.generateChatResponse, qui aiguille ici.
// =========================================================================

enum AIProvider: String, CaseIterable, Identifiable {
    case apple, gemini

    static let storageKey = "aiProvider"
    var id: String { rawValue }

    var label: String {
        switch self {
        case .apple: return "Apple Intelligence (on this Mac)"
        case .gemini: return "Google Gemini (cloud)"
        }
    }

    static var current: AIProvider {
        AIProvider(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .apple
    }

    /// Message à afficher quand le moteur choisi n'est pas prêt (nil = prêt à discuter)
    static func setupMessage(provider raw: String, geminiKey: String) -> String? {
        switch AIProvider(rawValue: raw) ?? .apple {
        case .gemini:
            return geminiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Add your Google Gemini API key in Settings (⌘,), or switch the AI engine to Apple Intelligence."
                : nil
        case .apple:
            return AppleIntelligenceService.unavailableReason
        }
    }
}

enum AppleIntelligenceService {

    /// nil si le modèle d'Apple est prêt, sinon la raison (en clair pour l'utilisateur)
    static var unavailableReason: String? {
        switch SystemLanguageModel.default.availability {
        case .available:
            return nil
        case .unavailable(.deviceNotEligible):
            return "This Mac doesn't support Apple Intelligence. Choose Google Gemini as AI engine in Settings (⌘,)."
        case .unavailable(.appleIntelligenceNotEnabled):
            return "Turn on Apple Intelligence in System Settings > Apple Intelligence & Siri, or choose Google Gemini in Settings (⌘,)."
        case .unavailable(.modelNotReady):
            return "Apple Intelligence is still downloading its model. Try again in a few minutes."
        default:
            return "Apple Intelligence is unavailable right now. You can choose Google Gemini in Settings (⌘,)."
        }
    }

    static var isAvailable: Bool { unavailableReason == nil }

    /// Règles ajoutées aux instructions de chaque page (le modèle local est plus petit que Gemini)
    private static let guidance = """
        Answer in the language of the user's last message. Be concise and structured: short paragraphs \
        and bullet points. Use only the portfolio data given above; never invent numbers or dates. \
        For any question about dates (earnings, annual results, dividends, events), call the lookupCalendar tool \
        with daysAhead 366 and answer with one line per stock: ticker, date and event type. \
        "Earnings", "annual earnings", "results" and "annual results" all mean the earnings publications: \
        give the next date found, whether it is labelled Quarterly Earnings or Annual Results. For most companies \
        the Q4 earnings release (January to March) also presents the full-year results; mention it. \
        A dividend payment is not an earnings publication. Say "not recorded" only for stocks the tool lists as missing. \
        For recent news about a company, call latestNews; for a live price of any stock or index, call liveQuote. \
        Mention that news comes from Yahoo Finance. \
        This is not financial advice: give balanced, practical observations.
        """

    /// Consignes du récap du jour : texte en paragraphes, uniquement à partir des données fournies
    private static let recapGuidance = """
        Answer in the language of the user's last message. Write 3 to 4 paragraphs of flowing prose, \
        with no headings, no bullet points and no lists. Never output internal labels or markers. \
        Use only the facts given above; never invent numbers, \
        dates, earnings releases, narratives or sector trends. If there are no market headlines, skip that paragraph. \
        Do not add any disclaimer.
        """

    /// Le modèle sur l'appareil a une fenêtre de contexte limitée : on essaie avec tout le contexte,
    /// puis avec des versions de plus en plus courtes si elle est dépassée.
    static func respond(systemPrompt: String, messages: [ChatMessage]) async throws -> String {
        if let reason = unavailableReason {
            throw NSError(domain: "AppleIntelligence", code: 1, userInfo: [NSLocalizedDescriptionKey: reason])
        }
        // Récap du jour : les données sont déjà dans les instructions, on écrit un texte suivi sans outils
        let isRecap = systemPrompt.hasPrefix(DailyRecap.marker)
        // Le marqueur sert seulement à choisir les consignes : on le retire avant d'appeler le modèle
        let systemPrompt = isRecap ? String(systemPrompt.dropFirst(DailyRecap.marker.count)) : systemPrompt
        let budgets: [(instructions: Int, history: Int, perMessage: Int)] = isRecap
            ? [(9_000, 1, 600), (6_000, 1, 400), (3_500, 1, 300)]
            : [(9_000, 6, 1_200), (5_000, 2, 800), (2_500, 1, 500)]
        var lastError: Error? = nil
        for budget in budgets {
            let instructions = String(systemPrompt.prefix(budget.instructions)) + "\n\n" + (isRecap ? recapGuidance : guidance)
            let prompt = conversationPrompt(messages, keep: budget.history, perMessage: budget.perMessage)
            do {
                let session = LanguageModelSession(tools: isRecap ? [] : makeTools(), instructions: instructions)
                let response = try await session.respond(to: prompt, options: GenerationOptions(temperature: 0.3))
                return response.content
            } catch let error as LanguageModelSession.GenerationError {
                if case .exceededContextWindowSize = error { lastError = error; continue }
                throw friendly(error)
            }
        }
        throw NSError(domain: "AppleIntelligence", code: 2, userInfo: [NSLocalizedDescriptionKey:
            "This page has too much data for Apple Intelligence. Clear the conversation or use Google Gemini for this page. (\(lastError?.localizedDescription ?? ""))"])
    }

    /// Historique rendu en texte (les derniers messages), terminé par la question à traiter
    private static func conversationPrompt(_ messages: [ChatMessage], keep: Int, perMessage: Int) -> String {
        let recent = messages.suffix(keep)
        guard recent.count > 1 else {
            return String((recent.last?.text ?? "Analyze the current page data.").prefix(perMessage * 2))
        }
        var lines = ["Conversation so far:"]
        for m in recent.dropLast() {
            lines.append("\(m.role == "user" ? "User" : "Assistant"): \(m.text.prefix(perMessage))")
        }
        lines.append("")
        lines.append("Reply to the user's last message:")
        lines.append(String((recent.last?.text ?? "").prefix(perMessage * 2)))
        return lines.joined(separator: "\n")
    }

    private static func friendly(_ error: LanguageModelSession.GenerationError) -> Error {
        let message: String
        switch error {
        case .guardrailViolation:
            message = "Apple Intelligence declined to answer this request. Try rephrasing it."
        case .unsupportedLanguageOrLocale:
            message = "Apple Intelligence doesn't support this language yet. Try asking in English."
        default:
            message = error.localizedDescription
        }
        return NSError(domain: "AppleIntelligence", code: 3, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

// MARK: - Outil "calendrier" pour Apple Intelligence
// Le modèle local va chercher lui-même les dates exactes dans le calendrier BlueChip
// au lieu de deviner à partir d'un long contexte.

/// Copie simple (Sendable) d'un événement du calendrier
nonisolated struct AICalendarEvent: Sendable {
    let date: Date
    let ticker: String
    let type: String
}

nonisolated struct CalendarLookupTool: Tool {
    let name = "lookupCalendar"
    let description = "Finds dated events in the user's BlueChip calendar: earnings, annual results, dividend payments, ex-dividend dates, splits."

    @Generable
    nonisolated struct Arguments {
        @Guide(description: "Stock ticker to filter on, for example MSFT. Empty string for all stocks.")
        var ticker: String
        @Guide(description: "Kind of event: all, earnings (quarterly earnings and annual results), dividends (payments and ex-dividend dates) or other.")
        var kind: String
        @Guide(description: "Number of days ahead to search. Use 366 unless the user asks for a shorter period.")
        var daysAhead: Int
    }

    let events: [AICalendarEvent]
    let heldTickers: [String]

    func call(arguments: Arguments) async throws -> String {
        let start = Calendar.current.startOfDay(for: Date())
        // Moins de 7 jours demandés = probablement une valeur par défaut mal choisie : on prend l'année glissante
        let days = arguments.daysAhead < 7 ? 366 : min(arguments.daysAhead, 366)
        let end = start.addingTimeInterval(Double(days) * 86_400)
        let ticker = arguments.ticker.trimmingCharacters(in: .whitespaces).uppercased()
        let kind = arguments.kind.lowercased()

        func matches(_ type: String) -> Bool {
            let t = type.lowercased()
            if kind.contains("earning") || kind.contains("result") || kind.contains("annual") { return t.contains("earnings") || t.contains("results") }
            if kind.contains("dividend") { return t.contains("dividend") }
            if kind.contains("other") { return !t.contains("earnings") && !t.contains("results") && !t.contains("dividend") }
            return true
        }

        let found = events
            .filter { $0.date >= start && $0.date < end && matches($0.type) && (ticker.isEmpty || $0.ticker.uppercased() == ticker) }
            .sorted { $0.date < $1.date }
        var lines = found.prefix(40).map { "\($0.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())): \($0.ticker) \($0.type)" }
        if lines.isEmpty { lines.append("No matching event in the calendar.") }

        // Signale les titres détenus sans date de ce type, pour éviter que le modèle n'invente
        if ticker.isEmpty, kind.contains("earning") || kind.contains("result") || kind.contains("annual") || kind.contains("dividend") {
            let covered = Set(found.map { $0.ticker.uppercased() })
            let missing = heldTickers.filter { !covered.contains($0.uppercased()) }
            if !missing.isEmpty { lines.append("No date recorded in this period for: \(missing.joined(separator: ", ")).") }
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Outils internet (Yahoo Finance) pour Apple Intelligence
// Seul le ticker est envoyé à Yahoo : le portefeuille reste sur le Mac.

nonisolated enum YahooAI {
    static func get(_ url: URL) async -> [String: Any]? {
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 12
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
    static func clean(_ t: String) -> String {
        t.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
    }
}

nonisolated struct StockNewsTool: Tool {
    let name = "latestNews"
    let description = "Gets the latest news headlines about a stock from the internet (Yahoo Finance)."

    @Generable
    nonisolated struct Arguments {
        @Guide(description: "Stock ticker, for example MSFT.")
        var ticker: String
    }

    func call(arguments: Arguments) async throws -> String {
        let t = arguments.ticker.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        // Flux RSS Yahoo Finance d'abord (la recherche renvoie parfois une liste vide)
        let news = t.isEmpty ? [] : await YahooNews.company(t)
        guard !news.isEmpty else { return "No recent news found for \(arguments.ticker)." }
        return news.prefix(6).map { n in
            "- \(n.date.formatted(date: .abbreviated, time: .omitted)) \(n.publisher): \(n.title)"
        }.joined(separator: "\n")
    }
}

nonisolated struct StockQuoteTool: Tool {
    let name = "liveQuote"
    let description = "Gets the live price of any stock or index from the internet (Yahoo Finance): price, change today, 52-week range."

    @Generable
    nonisolated struct Arguments {
        @Guide(description: "Ticker, for example AAPL, ASML or ^GSPC for the S&P 500.")
        var ticker: String
    }

    func call(arguments: Arguments) async throws -> String {
        let t = YahooAI.clean(arguments.ticker)
        guard !t.isEmpty, let url = URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(t)?range=1d&interval=1d"),
              let json = await YahooAI.get(url), let chart = json["chart"] as? [String: Any],
              let meta = (chart["result"] as? [[String: Any]])?.first?["meta"] as? [String: Any],
              let price = (meta["regularMarketPrice"] as? NSNumber)?.doubleValue else {
            return "No quote found for \(arguments.ticker)."
        }
        let currency = meta["currency"] as? String ?? ""
        let prev = (meta["previousClose"] as? NSNumber ?? meta["chartPreviousClose"] as? NSNumber)?.doubleValue
        var line = "\(arguments.ticker.uppercased()): \(price.formatted(.number.precision(.fractionLength(2)))) \(currency)"
        if let prev, prev > 0 { line += ", today \(((price - prev) / prev).formatted(.percent.precision(.fractionLength(2)).sign(strategy: .always())))" }
        if let lo = (meta["fiftyTwoWeekLow"] as? NSNumber)?.doubleValue, let hi = (meta["fiftyTwoWeekHigh"] as? NSNumber)?.doubleValue {
            line += ", 52-week range \(lo.formatted(.number.precision(.fractionLength(2)))) to \(hi.formatted(.number.precision(.fractionLength(2))))"
        }
        return line
    }
}

extension AppleIntelligenceService {
    /// Données de l'app pour les outils (renseigné au lancement par l'AppDelegate)
    static weak var viewModel: PortfolioViewModel?

    static func makeTools() -> [any Tool] {
        guard let vm = viewModel else { return [StockNewsTool(), StockQuoteTool()] }
        let events = vm.calendarEvents.map { AICalendarEvent(date: $0.date, ticker: $0.ticker, type: $0.type.rawValue) }
        return [CalendarLookupTool(events: events, heldTickers: vm.positions.map(\.ticker)), StockNewsTool(), StockQuoteTool()]
    }
}

import Foundation

// =========================================================================
// MARK: - RÉCAP DU JOUR (Copilot)
// =========================================================================
// Rassemble des faits vérifiés pour la dernière séance de bourse : indices, taux, devises,
// matières premières, gros titres du marché (Yahoo Finance), mouvements et actualités
// des positions, événements réellement enregistrés dans le calendrier. Le modèle rédige
// ensuite 3 à 4 paragraphes à partir de ces seules données.

enum DailyRecap {
    /// Question affichée dans les suggestions du Copilot
    nonisolated static let prompt = "Give me my daily recap: what moved today, why, and what to watch next."
    /// Préfixe des instructions : AppleIntelligenceService adapte alors ses consignes (texte suivi, pas d'outils)
    nonisolated static let marker = "[[DAILY_RECAP]]"

    static func isRecapRequest(_ text: String) -> Bool {
        let t = text.lowercased()
        return t == prompt.lowercased() || t.contains("daily recap") || t.contains("récap du jour") || t.contains("recap du jour")
    }

    /// Instructions complètes pour le récap (remplacent celles de la page)
    static func systemPrompt(viewModel vm: PortfolioViewModel) async -> String {
        // Apple Intelligence (modèle local, petite fenêtre de contexte) : données plus compactes pour que tout tienne
        let compact = AIProvider.current == .apple
        let market = await DailyRecapData.fetchMarket(headlineLimit: compact ? 8 : 15)
        let tickers: [String]
        if compact {
            // Actualités des 3 plus gros mouvements seulement
            tickers = vm.positions.sorted { abs(move(of: $0, vm) ?? 0) > abs(move(of: $1, vm) ?? 0) }
                .prefix(3).map { $0.ticker.trimmingCharacters(in: .whitespaces).uppercased() }
        } else {
            tickers = Array(Set(vm.positions.map { $0.ticker.trimmingCharacters(in: .whitespaces).uppercased() })).sorted()
        }
        let companyNews = await DailyRecapData.fetchCompanyNews(tickers, perTicker: compact ? 1 : 2)
        let sessionDay = market.sessionDate ?? Date()
        return marker + "\n" + """
        You are the AI Copilot of the portfolio app 'BlueChip'. Write the user's daily market recap.
        FORMAT: 3 to 4 paragraphs of flowing prose, no headings, no bullet points, no lists. Bold only tickers and key figures.
        Paragraph 1: how the markets closed on the session of \(fmt(sessionDay)) and why, based on the headlines. Do NOT list every instrument: \
        cite the S&P 500, the Nasdaq and one European index with their % change, then only the other instruments that moved by more than 1% \
        or that matter for the story (VIX, 10-year yield, oil, gold, EUR/USD, Bitcoin). Index levels are points, never percentages.
        Paragraph 2: the main market news of the day (macro, central banks, sectors, big companies).
        Paragraph 3: the user's portfolio on that session: the total gain or loss, the 2 or 3 biggest movers with their % change and the \
        amount gained or lost on the user's shares (an amount, not a price), and the company news that explains them.
        Paragraph 4 (short): what to watch next, only from the upcoming events listed below.
        RULES: use only the facts below. Never say a company reported earnings unless it is listed under EVENTS ON THE SESSION DAY.
        Always give the % change next to every index or instrument you cite.
        If a move has no matching headline, describe it without inventing a cause. If MARKET HEADLINES is "none", skip paragraph 2 \
        entirely (do not say that there were no headlines) and do not describe any narrative, sector trend or sentiment. Do not add any disclaimer. Write numbers exactly as given.
        Answer in the language of the user's message.

        """ + market.text + "\n" + portfolioSection(vm, sessionDay: sessionDay) + "\n" + companyNews
    }

    private static func move(of pos: Position, _ vm: PortfolioViewModel) -> Double? {
        guard let prev = vm.previousCloseByTicker[pos.ticker], prev > 0, pos.currentPrice > 0 else { return nil }
        return pos.currentPrice / prev - 1
    }

    private static func fmt(_ d: Date) -> String {
        d.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
    }

    private static func number(_ v: Double, decimals: Int = 2) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .decimal
        f.minimumFractionDigits = decimals
        f.maximumFractionDigits = decimals
        return f.string(from: NSNumber(value: v)) ?? String(v)
    }

    private static func portfolioSection(_ vm: PortfolioViewModel, sessionDay: Date) -> String {
        var lines: [String] = ["PORTFOLIO MOVES ON THE SESSION (change vs previous close, in \(vm.preferredCurrency)):"]
        let moves = vm.positions.compactMap { pos -> (String, Double, Double)? in
            guard let prev = vm.previousCloseByTicker[pos.ticker], prev > 0, pos.currentPrice > 0 else { return nil }
            let pct = pos.currentPrice / prev - 1
            let amount = pos.quantity * (pos.currentPrice - prev) * pos.conversionRate
            return (pos.ticker, pct, amount)
        }.sorted { abs($0.1) > abs($1.1) }
        if moves.isEmpty { lines.append("No daily change available (prices not refreshed yet).") }
        for m in moves {
            lines.append("\(m.0): price change \(m.1 >= 0 ? "+" : "")\(number(m.1 * 100))%, gain or loss on the user's shares \(m.2 >= 0 ? "+" : "")\(number(m.2, decimals: 0)) \(vm.preferredCurrency)")
        }
        let total = moves.reduce(0) { $0 + $1.2 }
        lines.append("Whole portfolio on the session: \(total >= 0 ? "+" : "")\(number(total, decimals: 0)) \(vm.preferredCurrency)")

        let cal = Calendar.current
        let held = Set(vm.positions.map { $0.ticker.uppercased() })
        let events = vm.calendarEvents.filter { held.contains($0.ticker.uppercased()) }
        let sameDay = events.filter { cal.isDate($0.date, inSameDayAs: sessionDay) }
        lines.append("EVENTS ON THE SESSION DAY: " + (sameDay.isEmpty ? "none" : sameDay.map { "\($0.ticker) \($0.type.rawValue)" }.joined(separator: "; ")))
        let start = cal.startOfDay(for: Date())
        let upcoming = events.filter { $0.date >= start && $0.date <= start.addingTimeInterval(14 * 86_400) }.sorted { $0.date < $1.date }
        lines.append("UPCOMING EVENTS (next 14 days): " + (upcoming.isEmpty ? "none recorded" :
            upcoming.prefix(10).map { "\($0.date.formatted(.dateTime.day().month(.abbreviated))) \($0.ticker) \($0.type.rawValue)" }.joined(separator: "; ")))
        return lines.joined(separator: "\n")
    }
}

/// Données de marché récupérées hors du fil principal
nonisolated enum DailyRecapData {
    struct Market: Sendable {
        let text: String
        let sessionDate: Date?
    }

    /// (symbole, nom, unité du niveau)
    private static let instruments: [(String, String, String)] = [
        ("^GSPC", "S&P 500", "points"), ("^IXIC", "Nasdaq", "points"), ("^DJI", "Dow Jones", "points"),
        ("URTH", "MSCI World ETF", "USD"), ("^STOXX50E", "Euro Stoxx 50", "points"), ("^FCHI", "CAC 40", "points"),
        ("^GDAXI", "DAX", "points"), ("^N225", "Nikkei 225", "points"), ("^VIX", "VIX volatility index", "points"),
        ("^TNX", "US 10-year Treasury yield", "%"), ("EURUSD=X", "EUR/USD", "dollars per euro"),
        ("CL=F", "WTI crude oil", "USD per barrel"), ("GC=F", "Gold", "USD per ounce"), ("BTC-USD", "Bitcoin", "USD")
    ]

    /// Nombre au format anglais avec séparateur de milliers (7,301.33)
    private static func number(_ v: Double, decimals: Int = 2) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .decimal
        f.minimumFractionDigits = decimals
        f.maximumFractionDigits = decimals
        return f.string(from: NSNumber(value: v)) ?? String(v)
    }

    private static func get(_ url: URL) async -> [String: Any]? {
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 12
        guard let response = try? await URLSession.shared.data(for: request) else { return nil }
        return try? JSONSerialization.jsonObject(with: response.0) as? [String: Any]
    }

    /// Dernière clôture, clôture précédente et date de la dernière séance
    private static func lastSession(_ symbol: String) async -> (last: Double, previous: Double, date: Date)? {
        guard let encoded = symbol.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(encoded)?range=5d&interval=1d"),
              let json = await get(url),
              let result = ((json["chart"] as? [String: Any])?["result"] as? [[String: Any]])?.first,
              let stamps = result["timestamp"] as? [NSNumber],
              let closes = ((result["indicators"] as? [String: Any])?["quote"] as? [[String: Any]])?.first?["close"] as? [Any] else { return nil }
        let points = zip(stamps, closes).compactMap { s, c -> (Date, Double)? in
            guard let v = (c as? NSNumber)?.doubleValue, v > 0 else { return nil }
            return (Date(timeIntervalSince1970: s.doubleValue), v)
        }
        guard points.count >= 2 else { return nil }
        let meta = result["meta"] as? [String: Any]
        let live = (meta?["regularMarketPrice"] as? NSNumber)?.doubleValue
        let last = points[points.count - 1], prev = points[points.count - 2]
        return (live ?? last.1, prev.1, last.0)
    }

    static func fetchMarket(headlineLimit: Int = 15) async -> Market {
        // Indices, taux, devises, matières premières (en parallèle)
        let quotes = await withTaskGroup(of: (String, (last: Double, previous: Double, date: Date)?).self) { group in
            for (symbol, _, _) in instruments { group.addTask { (symbol, await lastSession(symbol)) } }
            var out: [String: (last: Double, previous: Double, date: Date)] = [:]
            for await (s, q) in group { if let q { out[s] = q } }
            return out
        }
        let sessionDate = quotes["^GSPC"]?.date ?? quotes["^STOXX50E"]?.date
        var lines = ["MARKETS (closing level of the last session, then change vs the previous close):"]
        for (symbol, name, unit) in instruments {
            guard let q = quotes[symbol] else { continue }
            if symbol == "^TNX" {
                let bp = (q.last - q.previous) * 100
                lines.append("\(name): closed at \(number(q.last))%, change \(bp >= 0 ? "+" : "")\(number(bp, decimals: 0)) basis points")
                continue
            }
            let change = (q.last / q.previous - 1) * 100
            let level = number(q.last, decimals: symbol == "EURUSD=X" ? 4 : 2)
            lines.append("\(name): closed at \(level) \(unit), change \(change >= 0 ? "+" : "")\(number(change))%")
        }

        // Gros titres du marché (2 jours avant la séance jusqu'à maintenant, sans doublons)
        let cutoff = (sessionDate ?? Date()).addingTimeInterval(-2 * 86_400)
        let news = await YahooNews.market().filter { $0.date >= cutoff }
        lines.append("MARKET HEADLINES (Yahoo Finance):")
        if news.isEmpty { lines.append("none") }
        for h in news.prefix(headlineLimit) { lines.append("- \(h.publisher): \(h.title)") }
        return Market(text: lines.joined(separator: "\n"), sessionDate: sessionDate)
    }

    /// 2 titres récents par position (3 derniers jours)
    static func fetchCompanyNews(_ tickers: [String], perTicker: Int = 2) async -> String {
        let cutoff = Date().addingTimeInterval(-3 * 86_400)
        let results = await withTaskGroup(of: (String, [String]).self) { group in
            for t in tickers {
                group.addTask {
                    let titles = await YahooNews.company(t).filter { $0.date >= cutoff }.prefix(perTicker).map { "\($0.publisher): \($0.title)" }
                    return (t, Array(titles))
                }
            }
            var out: [String: [String]] = [:]
            for await (t, titles) in group { out[t] = titles }
            return out
        }
        var lines = ["COMPANY HEADLINES (last 3 days, Yahoo Finance):"]
        for t in tickers {
            let titles = results[t] ?? []
            lines.append(titles.isEmpty ? "\(t): no recent headline" : "\(t): " + titles.joined(separator: " | "))
        }
        return lines.joined(separator: "\n")
    }
}

// =========================================================================
// MARK: - ACTUALITÉS YAHOO FINANCE (flux RSS + recherche en secours)
// =========================================================================

nonisolated enum YahooNews {
    struct Headline: Sendable {
        let title: String
        let publisher: String
        let date: Date
    }

    private static func data(_ urlString: String) async -> Data? {
        guard let url = URL(string: urlString) else { return nil }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 12
        guard let response = try? await URLSession.shared.data(for: request),
              (response.1 as? HTTPURLResponse)?.statusCode ?? 200 == 200 else { return nil }
        return response.0
    }

    /// Recherche Yahoo (peut renvoyer une liste vide selon les régions)
    static func search(_ query: String, count: Int = 8) async -> [Headline] {
        guard let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let raw = await data("https://query1.finance.yahoo.com/v1/finance/search?q=\(q)&quotesCount=0&newsCount=\(count)"),
              let json = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
              let news = json["news"] as? [[String: Any]] else { return [] }
        return news.compactMap { n in
            guard let title = n["title"] as? String else { return nil }
            let ts = (n["providerPublishTime"] as? NSNumber)?.doubleValue
            return Headline(title: title, publisher: n["publisher"] as? String ?? "Yahoo Finance",
                            date: ts.map { Date(timeIntervalSince1970: $0) } ?? Date())
        }
    }

    /// Flux RSS des titres Yahoo Finance pour un ou plusieurs symboles
    static func rss(symbols: [String]) async -> [Headline] {
        let list = symbols.joined(separator: ",").addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: ".-=,"))) ?? ""
        guard !list.isEmpty, let raw = await data("https://feeds.finance.yahoo.com/rss/2.0/headline?s=\(list)&region=US&lang=en-US") else { return [] }
        return parseRSS(raw)
    }

    /// Titres d'une société : flux RSS, sinon recherche
    static func company(_ ticker: String) async -> [Headline] {
        let fromRSS = await rss(symbols: [ticker])
        return fromRSS.isEmpty ? await search(ticker, count: 6) : fromRSS
    }

    /// Titres du marché dans son ensemble, du plus récent au plus ancien, sans doublons
    static func market() async -> [Headline] {
        var all: [Headline] = []
        if let raw = await data("https://finance.yahoo.com/news/rssindex") { all += parseRSS(raw) }
        all += await rss(symbols: ["^GSPC", "^DJI", "^IXIC", "^STOXX50E"])
        if all.count < 6 {
            for q in ["stock market today", "Wall Street", "European stocks", "Federal Reserve"] { all += await search(q) }
        }
        var seen = Set<String>()
        return all.filter { seen.insert($0.title.lowercased()).inserted }.sorted { $0.date > $1.date }
    }

    // MARK: Lecture RSS (simple, sans dépendance)

    static func parseRSS(_ raw: Data) -> [Headline] {
        guard let xml = String(data: raw, encoding: .utf8) else { return [] }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return xml.components(separatedBy: "<item>").dropFirst().compactMap { item in
            guard let title = tag("title", in: item) else { return nil }
            let date = tag("pubDate", in: item).flatMap { formatter.date(from: $0) } ?? Date()
            return Headline(title: title, publisher: tag("source", in: item) ?? "Yahoo Finance", date: date)
        }
    }

    private static func tag(_ name: String, in text: String) -> String? {
        guard let open = text.range(of: "<\(name)"),
              let openEnd = text.range(of: ">", range: open.upperBound..<text.endIndex),
              let close = text.range(of: "</\(name)>", range: openEnd.upperBound..<text.endIndex) else { return nil }
        var value = String(text[openEnd.upperBound..<close.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("<![CDATA["), value.hasSuffix("]]>") { value = String(value.dropFirst(9).dropLast(3)) }
        for (entity, char) in [("&amp;", "&"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&lt;", "<"), ("&gt;", ">")] {
            value = value.replacingOccurrences(of: entity, with: char)
        }
        return value.isEmpty ? nil : value
    }
}

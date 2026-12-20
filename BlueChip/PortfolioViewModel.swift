import SwiftUI
import Combine
import SwiftData

// =========================================================================
// MARK: - CURRENCY HELPERS
// =========================================================================

enum CurrencyConverter {
    /// Yahoo quotes some markets in minor units (e.g. LSE in pence "GBp").
    /// Returns the ISO major currency and the divisor to go from the quote unit to the major unit.
    static func normalize(_ code: String) -> (major: String, divisor: Double) {
        switch code {
        case "GBp", "GBX": return ("GBP", 100)
        case "ZAc", "ZAC": return ("ZAR", 100)
        case "ILA": return ("ILS", 100)
        default: return (code.uppercased(), 1)
        }
    }
}

// =========================================================================
// MARK: - YAHOO FINANCE SERVICE
// =========================================================================

struct YahooQuoteData {
    let price: Double
    let currency: String
    let previousClose: Double?
    let marketTime: Date?
    var instrumentType: String? = nil   // EQUITY, ETF, MUTUALFUND, CRYPTOCURRENCY...
}

class YahooFinanceService {
    
    private func makeRequest(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        return request
    }
    
    private func chartURL(for ticker: String, range: String) -> URL? {
        let cleanTicker = ticker.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTicker.isEmpty,
              let encoded = cleanTicker.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(encoded)?interval=1d&range=\(range)")
    }
    
    private func fetchChartResult(for ticker: String, range: String) async -> [String: Any]? {
        guard let url = chartURL(for: ticker, range: range) else { return nil }
        do {
            let (data, response) = try await URLSession.shared.data(for: makeRequest(url))
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                debugLog("Yahoo HTTP \(http.statusCode) for \(ticker)")
                return nil
            }
            let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any]
            let chart = json?["chart"] as? [String: Any]
            return (chart?["result"] as? [[String: Any]])?.first
        } catch {
            debugLog("Yahoo Error (\(ticker)): \(error.localizedDescription)")
            return nil
        }
    }
    
    /// Current quote + previous session close (used for the real daily change).
    func fetchStockData(for ticker: String) async -> YahooQuoteData? {
        guard let result = await fetchChartResult(for: ticker, range: "1d"),
              let meta = result["meta"] as? [String: Any],
              let price = (meta["regularMarketPrice"] as? NSNumber)?.doubleValue else { return nil }
        
        let previousClose = (meta["previousClose"] as? NSNumber)?.doubleValue
            ?? (meta["chartPreviousClose"] as? NSNumber)?.doubleValue
        let marketTime = (meta["regularMarketTime"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
        
        return YahooQuoteData(price: price,
                              currency: meta["currency"] as? String ?? "EUR",
                              previousClose: previousClose,
                              marketTime: marketTime,
                              instrumentType: meta["instrumentType"] as? String)
    }
    
    /// Daily closes (adjusted when available), keyed by UTC day "yyyy-MM-dd".
    func fetchDailyCloses(for ticker: String, range: String = "1y") async -> [String: Double]? {
        guard let result = await fetchChartResult(for: ticker, range: range),
              let timestamps = result["timestamp"] as? [NSNumber],
              let indicators = result["indicators"] as? [String: Any] else { return nil }
        
        let adjClose = ((indicators["adjclose"] as? [[String: Any]])?.first?["adjclose"] as? [Any])
        let close = ((indicators["quote"] as? [[String: Any]])?.first?["close"] as? [Any])
        guard let values = adjClose ?? close, values.count == timestamps.count else { return nil }
        
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        
        var closes: [String: Double] = [:]
        for (ts, raw) in zip(timestamps, values) {
            guard let value = (raw as? NSNumber)?.doubleValue, value > 0 else { continue }
            closes[formatter.string(from: Date(timeIntervalSince1970: ts.doubleValue))] = value
        }
        return closes.isEmpty ? nil : closes
    }
    
    /// Rate converting 1 unit of `base` (as quoted by Yahoo, minor units included) into `target`.
    /// Returns nil when no rate is available (network failure and no cached rate), so callers keep their last good rate.
    func fetchExchangeRate(from base: String, to target: String) async -> Double? {
        let (baseMajor, baseDivisor) = CurrencyConverter.normalize(base)
        let (targetMajor, targetDivisor) = CurrencyConverter.normalize(target)
        if baseMajor == targetMajor { return targetDivisor / baseDivisor }
        
        let cacheKey = "fx_cache_\(baseMajor)\(targetMajor)"
        var rate: Double? = await fetchStockData(for: "\(baseMajor)\(targetMajor)=X")?.price
        if rate == nil || rate! <= 0,
           let inverse = await fetchStockData(for: "\(targetMajor)\(baseMajor)=X")?.price, inverse > 0 {
            rate = 1.0 / inverse
        }
        
        if let r = rate, r > 0 {
            UserDefaults.standard.set(r, forKey: cacheKey) // Dernier taux valide connu
        } else {
            let cached = UserDefaults.standard.double(forKey: cacheKey)
            rate = cached > 0 ? cached : nil
        }
        
        guard let r = rate else { return nil }
        return r * targetDivisor / baseDivisor
    }
}

@MainActor
class PortfolioViewModel: ObservableObject {
    
    var modelContext: ModelContext?
    @Published var settings: AppSettings?
    
    // NOUVEAU : Variable publiée pour rafraîchir l'UI immédiatement au changement
    @Published var preferredCurrency: String = "EUR" {
        didSet {
            settings?.preferredCurrency = preferredCurrency
            Task { await refreshPrices() }
        }
    }
    
    // ==========================================
    // VARIABLES PUBLIÉES (Synchronisées avec SwiftData)
    // ==========================================
    
    @Published var positions: [Position] = [] { didSet { updateDividendsViewData() } }
    
    @Published var availableCash: Double = 0.0 { didSet { settings?.availableCash = availableCash; updateDividendsViewData() } }
    @Published var manuallyInvested: Double = 0.0 { didSet { settings?.manuallyInvested = manuallyInvested } }
    
    @Published var currentGoalType: GoalType = .totalValue { didSet { settings?.goalType = currentGoalType } }
    @Published var currentGoalTarget: Double = 10000.0 { didSet { settings?.goalTarget = currentGoalTarget } }
    
    @Published var dividendGoalType: DividendGoalType = .dividendsAnnual { didSet { settings?.dividendGoalType = dividendGoalType } }
    @Published var dividendGoalTarget: Double = 1000.0 { didSet { settings?.dividendGoalTarget = dividendGoalTarget } }
    
    @Published var dividendYears: [DividendYear] = []
    @Published var dividendStartYear: Int = Calendar.current.component(.year, from: Date()) { didSet { settings?.dividendStartYear = dividendStartYear; setupDividendYears(); setupGrowthYears() } }

    
    @Published var growthGoalType: GrowthGoalType = .targetReturnPercent { didSet { settings?.growthGoalType = growthGoalType } }
    @Published var growthGoalTarget: Double = 10.0 { didSet { settings?.growthGoalTarget = growthGoalTarget } }
    @Published var growthYears: [GrowthYear] = []
    
    @Published var benchmarkIndices: [BenchmarkIndex] = []
    @Published var benchmarkGoalType: BenchmarkGoalType = .averageAlpha { didSet { settings?.benchmarkGoalType = benchmarkGoalType } }
    @Published var benchmarkGoalTarget: Double = 2.5 { didSet { settings?.benchmarkGoalTarget = benchmarkGoalTarget } }
    
    @Published var transactions: [Transaction] = []
    @Published var transactionCustomColumns: [String] = ["State Tax", "Broker Tax", "Other Taxes"] { didSet { settings?.transactionCustomColumns = transactionCustomColumns } }

    @Published var transactionGoalType: TransactionGoalType = .count { didSet { settings?.transactionGoalType = transactionGoalType } }
    @Published var transactionGoalTarget: Double = 50 { didSet { settings?.transactionGoalTarget = transactionGoalTarget } }
    
    @Published var watchlistItems: [WatchlistItem] = []
    @Published var calendarEvents: [CalendarEvent] = []
    @Published var fundamentalCriteria: [FundamentalCriterion] = []
    
    @Published var wealthGoalType: WealthGoalType = .netWorth { didSet { settings?.wealthGoalType = wealthGoalType } } // <-- NOUVEAU
    @Published var wealthGoalTarget: Double = 100000 { didSet { settings?.wealthGoalTarget = wealthGoalTarget } }
    @Published var manualWealthAssets: [WealthAsset] = []
    @Published var manualWealthLiabilities: [WealthLiability] = []
    @Published var safeWithdrawalRate: Double = 4.0 { didSet { settings?.safeWithdrawalRate = safeWithdrawalRate } }
    
    @Published var isLoading = false
    @Published var sortOrder = [KeyPathComparator(\Position.ticker)] { didSet { positions.sort(using: sortOrder) } }
    @Published var expectedMonthlyDividendSeries: [ExpectedMonthlyDividendSeries] = []
    @Published var stockYieldsData: [StockYieldDataItem] = []
    
    @Published var newLiabilityName: String = ""
    @Published var newLiabilityAmount: Double? = nil
    
    @Published var showSettings: Bool = false
    
    @Published var dividendTaxRate: Double = 15.0 { didSet { settings?.dividendTaxRate = dividendTaxRate; updateDividendsViewData() } }
    @Published var userTimeZoneIdentifier: String = TimeZone.current.identifier { didSet { settings?.userTimeZoneIdentifier = userTimeZoneIdentifier } }
    
    @Published var isUnlocked: Bool = false
    
    private let yahooService = YahooFinanceService()
    
    // Variation du jour : clôture précédente par ticker (rafraîchie à chaque refreshPrices)
    private(set) var previousCloseByTicker: [String: Double] = [:]
    private(set) var latestMarketTime: Date? = nil

    // Variation du jour : référence "fin de journée précédente" (voir updateDailySnapshots)
    @Published var dailyBaseline: DailySnapshot? = PortfolioViewModel.loadSnapshotForInit()
    // Dernier rafraîchissement réussi des cours
    @Published var lastPriceRefresh: Date? = nil
    
    // Matrice de corrélation réelle (rendements journaliers sur 1 an)
    @Published var correlationMatrix: [CorrelationItem] = []
    @Published var isLoadingCorrelations: Bool = false
    private var correlationTickersKey: String = ""
    private var correlationLoadedAt: Date? = nil
    
    // ==========================================
    // INITIALISATION SWIFTDATA
    // ==========================================
    
    init() {}
    
    // MÉTHODE POUR LA BARRE DES MENUS
    func fetchData(context: ModelContext) {
        do {
            let positionDescriptor = FetchDescriptor<Position>()
            self.positions = try context.fetch(positionDescriptor)
            
            let eventDescriptor = FetchDescriptor<CalendarEvent>()
            self.calendarEvents = try context.fetch(eventDescriptor)
            
            // NOUVEAU : On fetch la Watchlist !
            let watchlistDescriptor = FetchDescriptor<WatchlistItem>()
            self.watchlistItems = try context.fetch(watchlistDescriptor)
            
            let settingsFetch = FetchDescriptor<AppSettings>()
            if let existingSettings = try? context.fetch(settingsFetch).first {
                self.settings = existingSettings
                if let tax = existingSettings.dividendTaxRate { self.dividendTaxRate = tax }
                self.availableCash = existingSettings.availableCash
                
                // NOUVEAU : On fetch l'investissement manuel pour le calcul correct du ROI
                self.manuallyInvested = existingSettings.manuallyInvested
                
                // NOUVEAU : Charger la devise globale
                if let prefCurr = existingSettings.preferredCurrency { self.preferredCurrency = prefCurr }
            }
        } catch {
            debugLog("Erreur de chargement des données dans le ViewModel (Menu Bar) : \(error)")
        }
    }
    
    func initializeData(context: ModelContext) {
        guard modelContext == nil else { return } // Évite la double initialisation
        self.modelContext = context
        
        // 1. CHARGEMENT DES SETTINGS
        let settingsFetch = FetchDescriptor<AppSettings>()
        if let existingSettings = try? context.fetch(settingsFetch).first {
            self.settings = existingSettings
        } else {
            let newSettings = AppSettings()
            context.insert(newSettings)
            self.settings = newSettings
        }
        
        // 2. CHARGEMENT DE TOUS LES TABLEAUX DEPUIS LA BASE DE DONNÉES EN PREMIER !!!
        // (Il est vital de le faire avant d'assigner les variables simples pour éviter les déclenchements didSet à vide)
        self.positions = (try? context.fetch(FetchDescriptor<Position>())) ?? []
        self.positions.sort(using: sortOrder)
        
        self.dividendYears = (try? context.fetch(FetchDescriptor<DividendYear>())) ?? []
        self.growthYears = (try? context.fetch(FetchDescriptor<GrowthYear>())) ?? []
        self.benchmarkIndices = (try? context.fetch(FetchDescriptor<BenchmarkIndex>())) ?? []
        self.transactions = (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
        self.watchlistItems = (try? context.fetch(FetchDescriptor<WatchlistItem>())) ?? []
        self.calendarEvents = (try? context.fetch(FetchDescriptor<CalendarEvent>())) ?? []
        self.fundamentalCriteria = (try? context.fetch(FetchDescriptor<FundamentalCriterion>())) ?? []
        self.manualWealthAssets = (try? context.fetch(FetchDescriptor<WealthAsset>())) ?? []
        self.manualWealthLiabilities = (try? context.fetch(FetchDescriptor<WealthLiability>())) ?? []
        
        // 3. SYNCHRONISATION DES VARIABLES SIMPLES
        self.availableCash = settings!.availableCash
        self.manuallyInvested = settings!.manuallyInvested
        if let gType = settings!.goalType { self.currentGoalType = gType }
        if let gTarget = settings!.goalTarget { self.currentGoalTarget = gTarget }
        if let dType = settings!.dividendGoalType { self.dividendGoalType = dType }
        if let dTarget = settings!.dividendGoalTarget { self.dividendGoalTarget = dTarget }
        if let dStart = settings!.dividendStartYear { self.dividendStartYear = dStart }
        if let grType = settings!.growthGoalType { self.growthGoalType = grType }
        if let grTarget = settings!.growthGoalTarget { self.growthGoalTarget = grTarget }
        if let bTarget = settings!.benchmarkGoalTarget { self.benchmarkGoalTarget = bTarget }
        if let txCols = settings!.transactionCustomColumns { self.transactionCustomColumns = txCols }
        if let txType = settings!.transactionGoalType { self.transactionGoalType = txType }
        if let txTarget = settings!.transactionGoalTarget { self.transactionGoalTarget = txTarget }
        if let wType = settings!.wealthGoalType { self.wealthGoalType = wType }
        if let wTarget = settings!.wealthGoalTarget { self.wealthGoalTarget = wTarget }
        if let swr = settings!.safeWithdrawalRate { self.safeWithdrawalRate = swr }
        
        if let tax = settings!.dividendTaxRate { self.dividendTaxRate = tax }
        if let tz = settings!.userTimeZoneIdentifier { self.userTimeZoneIdentifier = tz }
        
        if let bmkType = settings!.benchmarkGoalType { self.benchmarkGoalType = bmkType }
        if let bmkTarget = settings!.benchmarkGoalTarget { self.benchmarkGoalTarget = bmkTarget }
        
        // NOUVEAU : Assigner la devise globale
        if let prefCurr = settings!.preferredCurrency { self.preferredCurrency = prefCurr }
        
        // Anciennes valeurs de critères sans historique : on les date toutes de la même façon dès le lancement,
        // au lieu de les dater du jour où l'on ouvre leur historique pour la première fois.
        repairFundamentalHistoryDatesOnce()
        seedLegacyFundamentalHistory()
        
        // 4. SETUP FINAL
        setupDividendYears()
        setupGrowthYears()
        updateDividendsViewData()
        Task { await refreshPrices() }
        
        refreshSpotlightIndex()
    }
    
    /// Réparation ponctuelle (une seule fois) : les entrées uniques datées du 18 déc. 2026 ont été créées
    /// par l'ancien code (date du jour à la 1re ouverture de l'historique). On les redate au 15 nov. 2026.
    func repairFundamentalHistoryDatesOnce() {
        let flagKey = "didRepairFundamentalHistoryDates_20261218"
        guard !UserDefaults.standard.bool(forKey: flagKey) else { return }
        
        var badDay = DateComponents(); badDay.year = 2026; badDay.month = 12; badDay.day = 18
        guard let badDate = Calendar.current.date(from: badDay) else { return }
        
        for pos in positions {
            var history = pos.fundamentalHistory
            var changed = false
            let countByCriterion = Dictionary(grouping: history, by: { $0.criterionId }).mapValues { $0.count }
            for i in history.indices
            where countByCriterion[history[i].criterionId] == 1
               && Calendar.current.isDate(history[i].date, inSameDayAs: badDate) {
                history[i].date = legacyFundamentalHistoryDate
                changed = true
            }
            if changed { pos.fundamentalHistory = history }
        }
        UserDefaults.standard.set(true, forKey: flagKey)
    }
    
    /// Crée une entrée d'historique (datée legacyFundamentalHistoryDate) pour chaque valeur de critère qui n'en a pas.
    func seedLegacyFundamentalHistory() {
        for pos in positions {
            guard let values = pos.fundamentalValues, !values.isEmpty else { continue }
            let keysWithHistory = Set(pos.fundamentalHistory.map { $0.criterionId })
            for (critKey, value) in values where !keysWithHistory.contains(critKey) {
                pos.fundamentalHistory.append(FundamentalValueHistory(criterionId: critKey, date: legacyFundamentalHistoryDate, value: value))
            }
        }
    }
    
    // ==========================================
    // GESTION DES AJOUTS / SUPPRESSIONS (CRUD)
    // ==========================================

    func getThesis(for ticker: String) -> InvestmentJournal? {
        guard let context = modelContext else { return nil }
        
        // On cherche dans SwiftData la thèse qui correspond exactement au ticker
        let predicate = #Predicate<InvestmentJournal> { $0.ticker == ticker }
        var fetchDescriptor = FetchDescriptor<InvestmentJournal>(predicate: predicate)
        fetchDescriptor.fetchLimit = 1 // Optimisation : on s'arrête au premier trouvé
        
        return try? context.fetch(fetchDescriptor).first
    }

    
    // --- POSITIONS ---
    func addPosition(ticker: String, quantity: Double, pru: Double, dividend: Double, dividendGrowth5Y: Double, country: String, sector: String, marketCap: String, purchaseDate: Date) {
        let newPos = Position(ticker: ticker.uppercased(), quantity: quantity, averageCost: pru, currentPrice: pru, annualDividendNet: dividend, country: country, sector: sector, marketCap: marketCap, purchaseDate: purchaseDate, dividendGrowth5Y: dividendGrowth5Y)
        modelContext?.insert(newPos)
        positions.append(newPos)
        positions.sort(using: sortOrder)
        Task { await refreshPrices() }
        refreshSpotlightIndex()
    }
    func updatePosition(id: UUID, quantity: Double, pru: Double, dividend: Double, dividendGrowth5Y: Double, country: String, sector: String, marketCap: String, dividendMonths: Set<Int>, purchaseDate: Date) {
        if let idx = positions.firstIndex(where: { $0.id == id }) {
            positions[idx].quantity = quantity; positions[idx].averageCost = pru; positions[idx].annualDividendNet = dividend; positions[idx].country = country; positions[idx].sector = sector; positions[idx].marketCap = marketCap; positions[idx].dividendMonths = dividendMonths; positions[idx].purchaseDate = purchaseDate;
            positions.sort(using: sortOrder)
            objectWillChange.send() // Force UI Update
        }
        refreshSpotlightIndex()
    }
    func deletePosition(id: UUID) {
        if let pos = positions.first(where: { $0.id == id }) {
            modelContext?.delete(pos)
            positions.removeAll { $0.id == id }
        }
        refreshSpotlightIndex()
    }
    
    func updateRevenueExposures(for positionId: UUID, exposures: [RevenueSegment]) {
        if let idx = positions.firstIndex(where: { $0.id == positionId }) {
            positions[idx].revenueExposures = exposures
            objectWillChange.send()
        }
    }
    
    func updateFundamentalValue(for positionId: UUID, criterionId: UUID, value: Double) {
        if let idx = positions.firstIndex(where: { $0.id == positionId }) {
            if positions[idx].fundamentalValues == nil { positions[idx].fundamentalValues = [:] }
            positions[idx].fundamentalValues?[criterionId.uuidString] = value
            objectWillChange.send()
        }
    }
    
    // --- TRANSACTIONS ---
    func addTransaction(_ transaction: Transaction) {
        modelContext?.insert(transaction)
        transactions.append(transaction)
        refreshSpotlightIndex()
    }
    func deleteTransaction(id: UUID) {
        if let tx = transactions.first(where: { $0.id == id }) {
            modelContext?.delete(tx)
            transactions.removeAll { $0.id == id }
        }
        refreshSpotlightIndex()
    }
    
    // --- WEALTH & LIABILITIES ---
    func addNewLiability() {
        guard !newLiabilityName.isEmpty, let amount = newLiabilityAmount else { return }
        let liability = WealthLiability(name: newLiabilityName, amount: amount)
        modelContext?.insert(liability)
        manualWealthLiabilities.append(liability)
        newLiabilityName = ""
        newLiabilityAmount = nil
    }
    func deleteLiability(id: UUID) {
        if let liab = manualWealthLiabilities.first(where: { $0.id == id }) {
            modelContext?.delete(liab)
            manualWealthLiabilities.removeAll { $0.id == id }
        }
    }
    func addWealthAsset(_ asset: WealthAsset) {
        modelContext?.insert(asset)
        manualWealthAssets.append(asset)
    }
    func deleteWealthAsset(id: UUID) {
        if let asset = manualWealthAssets.first(where: { $0.id == id }) {
            modelContext?.delete(asset)
            manualWealthAssets.removeAll { $0.id == id }
        }
    }
    
    // --- BENCHMARK ---
    func addBenchmarkIndex(_ index: BenchmarkIndex) {
        modelContext?.insert(index)
        benchmarkIndices.append(index)
    }
    func deleteBenchmarkIndex(id: UUID) {
        if let idx = benchmarkIndices.first(where: { $0.id == id }) {
            modelContext?.delete(idx)
            benchmarkIndices.removeAll { $0.id == id }
        }
    }

    // ==========================================
    // SETUP ET CALCULS (AVEC AUTO-NETTOYAGE)
    // ==========================================
    
    func setupDividendYears() {
        let currentYear = Calendar.current.component(.year, from: Date())
        let endYear = currentYear + 30
        var newYears: [DividendYear] = []
        
        for y in dividendStartYear...endYear {
            // S'il y a des doublons fantômes créés par le bug précédent, on garde celui avec tes vraies données
            let duplicates = dividendYears.filter { $0.year == y }.sorted { $0.total > $1.total }
            
            if let bestExisting = duplicates.first {
                newYears.append(bestExisting)
                // Nettoie silencieusement les autres lignes vides en base de données
                for dup in duplicates.dropFirst() { modelContext?.delete(dup) }
            } else {
                let ny = DividendYear(year: y)
                modelContext?.insert(ny)
                newYears.append(ny)
            }
        }
        
        dividendYears = newYears.sorted { $0.year < $1.year }
    }
    
    func setupGrowthYears() {
        let currentYear = Calendar.current.component(.year, from: Date())
        let endYear = currentYear + 30
        var newYears: [GrowthYear] = []
        
        for y in dividendStartYear...endYear {
            // Même logique : on récupère la ligne qui contient ton vrai capital
            let duplicates = growthYears.filter { $0.year == y }.sorted { ($0.invested + $0.endWallet) > ($1.invested + $1.endWallet) }
            
            if let bestExisting = duplicates.first {
                newYears.append(bestExisting)
                for dup in duplicates.dropFirst() { modelContext?.delete(dup) }
            } else {
                let gy = GrowthYear(year: y, startWallet: 0, invested: 0, endWallet: 0, totalInvest: 0)
                modelContext?.insert(gy)
                newYears.append(gy)
            }
        }
        
        growthYears = newYears.sorted { $0.year < $1.year }
    }
    
    func refreshPrices() async {
        isLoading = true
        
        // MODIFIÉ : On garde le nom usdToEurRate pour la BDD, mais on stocke la conversion vers la Devise Préférée !
        let targetCurrency = preferredCurrency
        
        // On combine les tickers des positions ET de la watchlist
        let positionTickers = positions.map { $0.ticker }
        let watchlistTickers = watchlistItems.map { $0.ticker }
        let allTickers = Array(Set(positionTickers + watchlistTickers))
        
        // Petit cache pour ne pas faire d'appels Yahoo répétés pour la même paire de devises
        var exchangeRatesCache: [String: Double] = [:]
        // Classe d'actif de chaque ticker (Stocks, ETFs, Crypto...) pour la page Composition
        var assetTypes: [String: String] = [:]
        
        for ticker in allTickers {
            guard let data = await yahooService.fetchStockData(for: ticker) else { continue }
            if let type = data.instrumentType { assetTypes[ticker] = type }
            
            // Taux devise de cotation -> devise préférée (gère GBp/GBX en pence). nil = taux indisponible.
            let cacheKey = "\(data.currency)-\(targetCurrency)"
            var conversionRate: Double? = exchangeRatesCache[cacheKey]
            if conversionRate == nil {
                conversionRate = await yahooService.fetchExchangeRate(from: data.currency, to: targetCurrency)
                if let rate = conversionRate { exchangeRatesCache[cacheKey] = rate }
            }
            
            // Clôture précédente pour la vraie variation du jour
            if let previousClose = data.previousClose, previousClose > 0 {
                previousCloseByTicker[ticker] = previousClose
            } else {
                previousCloseByTicker.removeValue(forKey: ticker)
            }
            if let marketTime = data.marketTime {
                latestMarketTime = max(latestMarketTime ?? marketTime, marketTime)
            }
            
            // Mise à jour des positions
            for i in positions.indices where positions[i].ticker == ticker {
                positions[i].currentPrice = data.price
                positions[i].currency = data.currency
                // usdToEurRate = convertisseur générique vers la devise préférée.
                // Si le taux est indisponible, on garde le dernier taux valide au lieu de forcer 1.0.
                if let rate = conversionRate { positions[i].usdToEurRate = rate }
            }
            
            // Mise à jour de la watchlist
            for i in watchlistItems.indices where watchlistItems[i].ticker == ticker {
                watchlistItems[i].currentPrice = data.price
                watchlistItems[i].currency = data.currency
            }
        }
        
        rememberAssetTypes(assetTypes)
        positions.sort(using: sortOrder)
        updateDividendsViewData()
        isLoading = false
        lastPriceRefresh = Date()
        updateDailySnapshots()
        
        checkAlertsAndNotify()
    }
    
    func updateDividendsViewData() {
        let monthsShort = Calendar.current.shortMonthSymbols
        var newExpectedSeries: [ExpectedMonthlyDividendSeries] = []
        
        // Calcul du multiplicateur de taxe (ex: 15% de taxe -> on garde 85% soit 0.85)
        let taxMultiplier = max(0.0, 1.0 - (dividendTaxRate / 100.0))
        
        for pos in positions {
            guard pos.annualDividendNet > 0, !pos.dividendMonths.isEmpty else { continue }
            
            // 1. Calcul du dividende annuel total BRUT en Devises globales
            // annualDividendNet stocke le brut local par action, on le convertit en brut total global
            let rate = pos.conversionRate // Ce taux convertit la devise locale vers la devise globale de l'app
            let brutPerYearGlobal = pos.quantity * pos.annualDividendNet * rate
            
            // 2. Calcul du dividende annuel total NET en Devises Globales
            let netPerYearGlobal = brutPerYearGlobal * taxMultiplier
            
            // 3. Division par le nombre de mois de versements pour avoir le montant par mois
            let monthsCount = Double(pos.dividendMonths.count)
            let brutPerMonthGlobal = brutPerYearGlobal / monthsCount
            let netPerMonthGlobal = netPerYearGlobal / monthsCount
            
            for m in pos.dividendMonths {
                guard m >= 1 && m <= 12 else { continue }
                let monthName = monthsShort[m-1]
                newExpectedSeries.append(ExpectedMonthlyDividendSeries(month: m, monthName: monthName, type: "Net", ticker: pos.ticker, amount: netPerMonthGlobal))
                newExpectedSeries.append(ExpectedMonthlyDividendSeries(month: m, monthName: monthName, type: "Gross", ticker: pos.ticker, amount: brutPerMonthGlobal))
            }
        }
        self.expectedMonthlyDividendSeries = newExpectedSeries.sorted { $0.month < $1.month }
        
        // On s'assure de multiplier par 100 pour obtenir un pourcentage
        self.stockYieldsData = positions.filter { $0.currentValueEUR > 0 }
            .map { StockYieldDataItem(ticker: $0.ticker, yield: $0.stockYieldEUR * 100.0) }
            .sorted { $0.ticker < $1.ticker }
    }
    
    // ==========================================
    // MARK: - MATRICE DE CORRÉLATION (données réelles)
    // ==========================================
    
    /// Charge les clôtures journalières sur 1 an et calcule la corrélation de Pearson des rendements journaliers.
    /// Résultat mis en cache (12 h) tant que la liste des tickers ne change pas.
    func loadCorrelationsIfNeeded(force: Bool = false) async {
        let tickers = Array(Set(positions.map { $0.ticker })).sorted()
        let key = tickers.joined(separator: ",")
        if !force, key == correlationTickersKey, let loadedAt = correlationLoadedAt,
           Date().timeIntervalSince(loadedAt) < 12 * 3600 { return }
        guard !isLoadingCorrelations else { return }
        guard tickers.count >= 2 else {
            correlationMatrix = tickers.map { CorrelationItem(t1: $0, t2: $0, correlation: 1.0) }
            correlationTickersKey = key
            correlationLoadedAt = Date()
            return
        }
        
        isLoadingCorrelations = true
        let service = yahooService
        var closesByTicker: [String: [String: Double]] = [:]
        await withTaskGroup(of: (String, [String: Double]?).self) { group in
            for ticker in tickers {
                group.addTask { (ticker, await service.fetchDailyCloses(for: ticker, range: "1y")) }
            }
            for await (ticker, closes) in group {
                if let closes { closesByTicker[ticker] = closes }
            }
        }
        
        var items: [CorrelationItem] = []
        for t1 in tickers {
            for t2 in tickers {
                if t1 == t2 {
                    items.append(CorrelationItem(t1: t1, t2: t2, correlation: 1.0))
                } else if let c1 = closesByTicker[t1], let c2 = closesByTicker[t2],
                          let corr = Self.pearsonCorrelationOfReturns(c1, c2) {
                    items.append(CorrelationItem(t1: t1, t2: t2, correlation: corr))
                }
                // Pas assez d'historique commun : la case reste vide plutôt que d'inventer une valeur
            }
        }
        
        correlationMatrix = items
        correlationTickersKey = key
        correlationLoadedAt = Date()
        isLoadingCorrelations = false
    }
    
    /// Corrélation des rendements journaliers sur les jours de cotation communs (min. 20 rendements).
    nonisolated static func pearsonCorrelationOfReturns(_ a: [String: Double], _ b: [String: Double]) -> Double? {
        let commonDays = Set(a.keys).intersection(b.keys).sorted()
        guard commonDays.count >= 21 else { return nil }
        
        var ra: [Double] = []
        var rb: [Double] = []
        for i in 1..<commonDays.count {
            guard let a0 = a[commonDays[i - 1]], let a1 = a[commonDays[i]],
                  let b0 = b[commonDays[i - 1]], let b1 = b[commonDays[i]],
                  a0 > 0, b0 > 0 else { continue }
            ra.append(a1 / a0 - 1)
            rb.append(b1 / b0 - 1)
        }
        guard ra.count >= 20 else { return nil }
        
        let n = Double(ra.count)
        let meanA = ra.reduce(0, +) / n
        let meanB = rb.reduce(0, +) / n
        var cov = 0.0, varA = 0.0, varB = 0.0
        for i in ra.indices {
            let da = ra[i] - meanA, db = rb[i] - meanB
            cov += da * db; varA += da * da; varB += db * db
        }
        guard varA > 0, varB > 0 else { return nil }
        return cov / (varA * varB).squareRoot()
    }
    
    // === PROPRIÉTÉS CALCULÉES ===
    
    // === NOUVEAUX CALCULS GLOBAUX POUR LA PAGE GROWTH ===
    var allTimeReturnEUR: Double {
        currentTotalCapital - (manuallyInvested > 0 ? manuallyInvested : positionsInvestedSum)
    }
    
    var averageReturnPercent: Double {
        let currentYear = Calendar.current.component(.year, from: Date())
        let activeYears = growthYears.filter { yearData in
            let effectiveEnd = yearData.year == currentYear ? currentTotalCapital : yearData.endWallet
            return yearData.year <= currentYear && (yearData.startWallet > 0 || yearData.invested > 0 || effectiveEnd > 0)
        }
        guard !activeYears.isEmpty else { return 0 }
        
        let totalPct = activeYears.reduce(0.0) { sum, yearData in
            let effectiveEnd = (yearData.year == currentYear) ? currentTotalCapital : yearData.endWallet
            let base = yearData.startWallet + yearData.invested
            guard base > 0 else { return sum }
            return sum + ((effectiveEnd - base) / base)
        }
        return totalPct / Double(activeYears.count)
    }
    
    var cagr: Double {
        let currentYear = Calendar.current.component(.year, from: Date())
        let activeYearsCount = max(1, currentYear - dividendStartYear + 1)
        let totalInvested = manuallyInvested > 0 ? manuallyInvested : positionsInvestedSum
        let allTimeReturnPct = totalInvested > 0 ? (allTimeReturnEUR / totalInvested) : 0
        return pow(1.0 + max(allTimeReturnPct, -0.999), 1.0 / Double(activeYearsCount)) - 1.0
    }
    
    var allWealthAssets: [WealthAsset] {
        let stocksAsset = WealthAsset(name: "Brokerage Account", invested: manuallyInvested, current: currentTotalCapital, isAutoFilled: true)
        return [stocksAsset] + manualWealthAssets
    }
    
    var totalAssets: Double { allWealthAssets.reduce(0) { $0 + $1.current } }
    var totalWealthInvested: Double { allWealthAssets.reduce(0) { $0 + $1.invested } }
    var totalWealthVariationEUR: Double { totalAssets - totalWealthInvested }
    var totalWealthVariationPercent: Double { totalWealthInvested > 0 ? (totalWealthVariationEUR / totalWealthInvested) : 0 }
    var wealthStockWeight: Double { totalAssets > 0 ? (currentTotalCapital / totalAssets) : 0 }
    var bestWealthAsset: String { allWealthAssets.max(by: { $0.variationPercent < $1.variationPercent })?.name ?? "-" }
    
    var totalLiabilities: Double { manualWealthLiabilities.reduce(0) { $0 + $1.amount } }
    var trueNetWorth: Double { totalAssets - totalLiabilities }
    var debtToAssetRatio: Double { totalAssets > 0 ? (totalLiabilities / totalAssets) : 0 }
    var wealthGoalProgress: Double { wealthGoalTarget > 0 ? (trueNetWorth / wealthGoalTarget) : 0 }
    var fireAnnualIncome: Double { trueNetWorth * (safeWithdrawalRate / 100.0) }
    var fireMonthlyIncome: Double { fireAnnualIncome / 12.0 }
    var positionsInvestedSum: Double { positions.reduce(0) { $0 + $1.investedAmountEUR } }
    var totalValue: Double { positions.reduce(0) { $0 + $1.currentValueEUR } }
    var currentTotalCapital: Double { totalValue + availableCash }
    var totalROIValue: Double { totalValue - positionsInvestedSum }
    var totalROIPercent: Double { positionsInvestedSum > 0 ? totalROIValue / positionsInvestedSum : 0 }
    var positionCount: Int { positions.count }
    var totalDividends: Double { positions.reduce(0) { $0 + $1.totalDividendEUR } }
    var portfolioYield: Double { currentTotalCapital > 0 ? totalDividends / currentTotalCapital : 0 }
    
    func color(for ticker: String) -> Color {
        let sortedTickers = Array(Set(positions.map { $0.ticker })).sorted()
        if let idx = sortedTickers.firstIndex(of: ticker) { return positionColors[idx % positionColors.count] }
        return .gray
    }
    
    var currentGoalValue: Double {
        switch currentGoalType {
        case .totalValue: return currentTotalCapital
        case .invested: return manuallyInvested
        }
    }
    
    var allocationByPosition: [ChartDataItem] {
        var items = positions.map { ChartDataItem(name: $0.ticker, value: $0.currentValueEUR) }
        if availableCash > 0 { items.append(ChartDataItem(name: "Cash", value: availableCash)) }
        return items.sorted { $0.value > $1.value }
    }
    var allocationByCountry: [ChartDataItem] {
        var dict: [String: Double] = [:]; for pos in positions { dict[pos.country.isEmpty ? "Unknown" : pos.country.uppercased(), default: 0] += pos.currentValueEUR }
        if availableCash > 0 { dict["Cash", default: 0] += availableCash }
        return dict.map { ChartDataItem(name: $0.key, value: $0.value) }.sorted { $0.value > $1.value }
    }
    var allocationBySector: [ChartDataItem] {
        var dict: [String: Double] = [:]; for pos in positions { dict[pos.sector.isEmpty ? "Unknown" : pos.sector.capitalized, default: 0] += pos.currentValueEUR }
        if availableCash > 0 { dict["Cash", default: 0] += availableCash }
        return dict.map { ChartDataItem(name: $0.key, value: $0.value) }.sorted { $0.value > $1.value }
    }
    var allocationByMarketCap: [ChartDataItem] {
        var dict: [String: Double] = [:]; for pos in positions { dict[pos.marketCap.isEmpty ? "Unknown" : pos.marketCap.capitalized, default: 0] += pos.currentValueEUR }
        if availableCash > 0 { dict["Cash", default: 0] += availableCash }
        return dict.map { ChartDataItem(name: $0.key, value: $0.value) }.sorted { $0.value > $1.value }
    }
    var priceComparisonData: [PriceCompareItem] {
        var items: [PriceCompareItem] = []; for pos in positions { items.append(PriceCompareItem(ticker: pos.ticker, category: "Avg Cost", value: pos.averageCost)); items.append(PriceCompareItem(ticker: pos.ticker, category: "Current", value: pos.currentPrice)) }
        return items
    }
    var scatterData: [ScatterItem] {
        let total = totalValue; guard total > 0 else { return [] }; return positions.map { ScatterItem(ticker: $0.ticker, weight: $0.currentValueEUR / total, roi: $0.roiPercent) }
    }
    var valueSourceDonutData: [ValueSourceItem] {
        let invested = manuallyInvested
        let pvLatente = totalValue - manuallyInvested
        var items: [ValueSourceItem] = []
        items.append(ValueSourceItem(category: "Total Invested", value: invested))
        if pvLatente > 0 { items.append(ValueSourceItem(category: "Unrealized P/L", value: pvLatente)) }
        return items
    }
    
    var capitalStatusData: [ChartDataItem] {
        let inProfit = positions.filter { $0.roiValue >= 0 }.reduce(0) { $0 + $1.currentValueEUR }
        let underwater = positions.filter { $0.roiValue < 0 }.reduce(0) { $0 + $1.currentValueEUR }
        var items: [ChartDataItem] = []
        if inProfit > 0 { items.append(ChartDataItem(name: "In-Profit", value: inProfit)) }
        if underwater > 0 { items.append(ChartDataItem(name: "Underwater", value: underwater)) }
        return items
    }
    
    
    // ==========================================
    // DANGER ZONE : RÉINITIALISATION TOTALE
    // ==========================================
    func wipeAllData() {
        guard let context = modelContext else { return }
        
        // 1. Supprimer toutes les entités de SwiftData
        positions.forEach { context.delete($0) }
        dividendYears.forEach { context.delete($0) }
        growthYears.forEach { context.delete($0) }
        benchmarkIndices.forEach { context.delete($0) }
        transactions.forEach { context.delete($0) }
        watchlistItems.forEach { context.delete($0) }
        calendarEvents.forEach { context.delete($0) }
        fundamentalCriteria.forEach { context.delete($0) }
        manualWealthAssets.forEach { context.delete($0) }
        manualWealthLiabilities.forEach { context.delete($0) }
        // Thèses (les JournalEntry sont supprimées en cascade)
        ((try? context.fetch(FetchDescriptor<InvestmentJournal>())) ?? []).forEach { context.delete($0) }
        
        // 2. Vider les tableaux locaux de l'interface
        positions.removeAll()
        dividendYears.removeAll()
        growthYears.removeAll()
        benchmarkIndices.removeAll()
        transactions.removeAll()
        watchlistItems.removeAll()
        calendarEvents.removeAll()
        fundamentalCriteria.removeAll()
        manualWealthAssets.removeAll()
        manualWealthLiabilities.removeAll()
        
        // 3. Remettre les compteurs à zéro
        availableCash = 0.0
        manuallyInvested = 0.0
        correlationMatrix = []
        correlationTickersKey = ""
        previousCloseByTicker = [:]
        
        // Persiste les suppressions tout de suite (évite les conflits d'identifiants uniques lors d'une restauration)
        try? context.save()
        
        // 4. Recréer les années vierges et rafraîchir
        setupDividendYears()
        setupGrowthYears()
        updateDividendsViewData()
        
        objectWillChange.send()
    }
    
    
    // ==========================================
    // MARK: - NOTIFICATIONS & ALERTES RÉACTIVES
    // ==========================================

    // Persisté dans UserDefaults pour ne pas renvoyer les mêmes alertes à chaque lancement
    // Clés propres au portefeuille actif (suffixe vide pour le portefeuille d'origine)
    private static var notifiedAlertsKey: String { "notifiedAlerts" + PortfolioStore.keySuffix }
    private var notifiedAlerts: Set<String> = Set(UserDefaults.standard.stringArray(forKey: PortfolioViewModel.notifiedAlertsKey) ?? []) {
        didSet { UserDefaults.standard.set(Array(notifiedAlerts), forKey: PortfolioViewModel.notifiedAlertsKey) }
    }
    
    // =====================================================================
    // MARK: - VARIATION DU JOUR (2 valeurs persistées seulement)
    // =====================================================================
    // dailyBaseline = dernière valeur connue du jour précédent ("fin de journée hier")
    // dailyLatest   = dernière valeur connue du jour en cours
    // Au premier refresh d'un nouveau jour, dailyLatest devient la nouvelle référence.

    struct DailySnapshot: Codable, Equatable {
        var day: String      // yyyy-MM-dd (heure locale)
        var value: Double
        var date: Date
    }

    private static var dailyBaselineKey: String { "daily_baseline_snapshot" + PortfolioStore.keySuffix }
    private static var dailyLatestKey: String { "daily_latest_snapshot" + PortfolioStore.keySuffix }

    static func loadSnapshotForInit() -> DailySnapshot? { loadSnapshot(dailyBaselineKey) }

    private static func loadSnapshot(_ key: String) -> DailySnapshot? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(DailySnapshot.self, from: data)
    }
    private static func saveSnapshot(_ snap: DailySnapshot?, _ key: String) {
        if let snap, let data = try? JSONEncoder().encode(snap) {
            UserDefaults.standard.set(data, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    private static func dayKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    /// Met à jour les 2 instantanés après un refresh des cours.
    func updateDailySnapshots() {
        guard !positions.isEmpty else { return }
        let now = Date()
        let today = Self.dayKey(now)
        let value = currentTotalCapital
        var baseline = Self.loadSnapshot(Self.dailyBaselineKey)
        var latest = Self.loadSnapshot(Self.dailyLatestKey)

        if let last = latest, last.day != today {
            // Nouveau jour : la dernière valeur de la veille devient la référence
            baseline = last
        }
        latest = DailySnapshot(day: today, value: value, date: now)

        Self.saveSnapshot(baseline, Self.dailyBaselineKey)
        Self.saveSnapshot(latest, Self.dailyLatestKey)
        dailyBaseline = baseline
    }

    /// Variation du jour = valeur actuelle − valeur de fin de journée précédente.
    var dailyChange: (value: Double, percent: Double, since: Date)? {
        guard let base = dailyBaseline, base.value > 0, base.day != Self.dayKey(Date()) else { return nil }
        let diff = currentTotalCapital - base.value
        return (diff, diff / base.value, base.date)
    }

    // =====================================================================
    // MARK: - ALERTES
    // =====================================================================

    private func money(_ v: Double, signed: Bool = false) -> String {
        let f = FloatingPointFormatStyle<Double>.Currency(code: preferredCurrency)
        return signed ? v.formatted(f.sign(strategy: .always())) : v.formatted(f)
    }

    private func notify(_ kind: NotificationKind, id: String, title: String, subtitle: String = "", body: String, redacted: String? = nil) {
        guard !notifiedAlerts.contains(id) else { return }
        NotificationManager.shared.sendImmediateNotification(kind: kind, title: title, subtitle: subtitle, body: body, redactedBody: redacted)
        notifiedAlerts.insert(id)
    }

    func checkAlertsAndNotify() {
        // 1. Target prices
        for pos in positions {
            let alertId = "pos_target_\(pos.ticker)"
            // Réarme l'alerte quand le cours repasse nettement au-dessus de la cible (+3 %)
            if let target = pos.targetPrice, target > 0, pos.currentPrice > target * 1.03 { notifiedAlerts.remove(alertId) }
            if let target = pos.targetPrice, target > 0, pos.currentPrice <= target {
                notify(.positionTarget, id: alertId,
                       title: "🎯 Target Reached: \(pos.ticker)", subtitle: "Portfolio Position",
                       body: "The price of \(pos.ticker) (\(pos.currentPrice.formatted(.currency(code: pos.currency.isEmpty ? "USD" : pos.currency)))) has hit your target of \(target.formatted()).")
            }
        }
        
        for item in watchlistItems {
            let alertId = "watch_target_\(item.ticker)"
            if item.targetPrice > 0, item.currentPrice > item.targetPrice * 1.03 { notifiedAlerts.remove(alertId) }
            if item.targetPrice > 0, item.currentPrice <= item.targetPrice {
                notify(.watchlistTarget, id: alertId,
                       title: "📉 Buying Opportunity: \(item.ticker)", subtitle: "Watchlist Alert",
                       body: "\(item.ticker) dropped to \(item.currentPrice.formatted(.currency(code: item.currency.isEmpty ? "USD" : item.currency))), hitting your target of \(item.targetPrice.formatted()).")
            }
        }
        
        // 2. Volatilité du jour (seuil réglable)
        if let daily = dailyChange, abs(daily.percent) >= NotificationPrefs.volatilityThreshold / 100 {
            let volAlertId = "volatility_\(Self.dayKey(Date()))"
            if !notifiedAlerts.contains(volAlertId) {
                let isUp = daily.percent > 0
                let pct = daily.percent.formatted(.percent.precision(.fractionLength(2)).sign(strategy: .always()))
                notifiedAlerts = notifiedAlerts.filter { !$0.hasPrefix("volatility_") }
                notify(.volatility, id: volAlertId,
                       title: "\(isUp ? "🚀" : "🎢") High Volatility Detected", subtitle: "Daily Market Action",
                       body: "Your portfolio moved by \(pct) (\(money(daily.value, signed: true))) today.",
                       redacted: "Your portfolio moved by \(pct) today.")
            }
        }

        // 3. Concentration (une position dépasse X % du portefeuille)
        let threshold = NotificationPrefs.concentrationThreshold / 100
        if totalValue > 0 {
            for pos in positions {
                let weight = pos.currentValueEUR / totalValue
                let alertId = "concentration_\(pos.ticker)"
                if weight < threshold - 0.02 { notifiedAlerts.remove(alertId) }
                if weight >= threshold {
                    notify(.concentration, id: alertId,
                           title: "⚖️ Concentration Alert: \(pos.ticker)", subtitle: "Portfolio Balance",
                           body: "\(pos.ticker) now weighs \(weight.formatted(.percent.precision(.fractionLength(1)))) of your portfolio, above your \(Int(NotificationPrefs.concentrationThreshold))% limit.")
                }
            }
        }
        
        // 4. Objectifs
        if currentGoalTarget > 0, currentGoalValue >= currentGoalTarget {
            notify(.goalComposition, id: "goal_reached_\(currentGoalTarget)_\(currentGoalType.rawValue)",
                   title: "🏆 Goal Reached!", subtitle: "Congratulations!",
                   body: "Your portfolio has surpassed your goal of \(money(currentGoalTarget)).",
                   redacted: "Your portfolio has surpassed your Composition goal.")
        }
        
        if growthGoalTarget > 0 {
            let currentValue: Double
            let formattedGoal: String
            switch growthGoalType {
            case .targetReturnPercent:
                currentValue = averageReturnPercent * 100
                formattedGoal = "\(growthGoalTarget.formatted(.number.precision(.fractionLength(2))))%"
            case .targetReturnCurrency:
                let currentYear = Calendar.current.component(.year, from: Date())
                if let yearData = growthYears.first(where: { $0.year == currentYear }) {
                    currentValue = currentTotalCapital - (yearData.startWallet + yearData.invested)
                } else { currentValue = 0 }
                formattedGoal = money(growthGoalTarget)
            case .cagr:
                currentValue = cagr * 100
                formattedGoal = "\(growthGoalTarget.formatted(.number.precision(.fractionLength(2))))%"
            }
            if currentValue >= growthGoalTarget {
                notify(.goalGrowth, id: "growth_goal_reached_\(growthGoalTarget)_\(growthGoalType.rawValue)",
                       title: "🚀 Growth Goal Reached!", subtitle: "Growth",
                       body: "Your portfolio has surpassed your growth goal of \(formattedGoal).",
                       redacted: "Your portfolio has surpassed your growth goal.")
            }
        }
        
        if dividendGoalTarget > 0 {
            let currentValue: Double
            let isPercent: Bool
            let goalDescription: String
            switch dividendGoalType {
            case .dividendsAnnual:
                currentValue = totalDividends; isPercent = false; goalDescription = "expected annual dividend"
            case .portfolioYield:
                currentValue = portfolioYield * 100; isPercent = true; goalDescription = "portfolio yield"
            case .currentYearTotal:
                let currentYear = Calendar.current.component(.year, from: Date())
                currentValue = dividendYears.first(where: { $0.year == currentYear })?.total ?? 0
                isPercent = false; goalDescription = "dividends received this year"
            case .allTimeTotal:
                currentValue = dividendYears.reduce(0) { $0 + $1.total }
                isPercent = false; goalDescription = "total all-time received dividends"
            }
            let formattedGoal = isPercent ? "\(dividendGoalTarget.formatted(.number.precision(.fractionLength(2))))%" : money(dividendGoalTarget)
            if currentValue >= dividendGoalTarget {
                notify(.goalDividends, id: "dividend_goal_reached_\(dividendGoalTarget)_\(dividendGoalType.rawValue)",
                       title: "💸 Dividend Goal Reached!", subtitle: "Passive Income Tracker",
                       body: "Congratulations! You have hit your \(goalDescription) goal of \(formattedGoal).",
                       redacted: "Congratulations! You have hit your \(goalDescription) goal.")
            }
        }
        
        if transactionGoalTarget > 0 {
            let currentValue: Double
            switch transactionGoalType {
            case .count: currentValue = Double(transactions.count)
            case .totalInvested: currentValue = transactions.filter { $0.type == .buy }.reduce(0) { $0 + $1.amountEUR }
            case .totalSold: currentValue = transactions.filter { $0.type == .sell }.reduce(0) { $0 + $1.amountEUR }
            case .totalFees: currentValue = transactions.reduce(0) { $0 + $1.customFields.values.reduce(0, +) }
            }
            let formattedGoal = transactionGoalType == .count ? "\(Int(transactionGoalTarget)) transactions" : money(transactionGoalTarget)
            if currentValue >= transactionGoalTarget {
                if transactionGoalType == .totalFees {
                    // Objectif "plafond" : on prévient d'un dépassement, pas d'une réussite
                    notify(.goalTransactions, id: "transaction_limit_exceeded_\(transactionGoalTarget)",
                           title: "⚠️ Fees Limit Exceeded", subtitle: "Ledger History",
                           body: "Your fees & taxes (\(money(currentValue))) are above your limit of \(formattedGoal).",
                           redacted: "Your fees & taxes are above your limit.")
                } else {
                    notify(.goalTransactions, id: "transaction_goal_reached_\(transactionGoalTarget)_\(transactionGoalType.rawValue)",
                           title: "🧾 Transaction Goal Reached!", subtitle: "Ledger History",
                           body: "You have hit your target of \(formattedGoal).",
                           redacted: "You have hit your transaction goal.")
                }
            }
        }
        
        if benchmarkGoalTarget > 0 {
            let currentYear = Calendar.current.component(.year, from: Date())
            let activeYears = Array(dividendStartYear...max(dividendStartYear, currentYear))
            func yearReturn(_ year: Int) -> Double {
                guard let yearData = growthYears.first(where: { $0.year == year }) else { return 0 }
                let effectiveEnd = year == currentYear ? currentTotalCapital : yearData.endWallet
                let base = yearData.startWallet + yearData.invested
                return base > 0 ? ((effectiveEnd - base) / base) * 100.0 : 0
            }
            let bestIndex = benchmarkIndices.max { $0.averageReturn(years: activeYears) < $1.averageReturn(years: activeYears) }
            let portfolioAvgReturn = activeYears.isEmpty ? 0 : activeYears.map(yearReturn).reduce(0, +) / Double(activeYears.count)
            let currentValue: Double
            let goalDescription: String
            switch benchmarkGoalType {
            case .averageAlpha:
                currentValue = portfolioAvgReturn - (bestIndex?.averageReturn(years: activeYears) ?? 0)
                goalDescription = "average alpha"
            case .currentYearAlpha:
                currentValue = yearReturn(currentYear) - (bestIndex?.returns[currentYear] ?? 0)
                goalDescription = "current year alpha"
            case .positiveAlphaYears:
                currentValue = Double(activeYears.filter { yearReturn($0) - (bestIndex?.returns[$0] ?? 0) > 0 }.count)
                goalDescription = "positive alpha years"
            }
            let formattedGoal = benchmarkGoalType == .positiveAlphaYears ? "\(Int(benchmarkGoalTarget)) years" : "\(benchmarkGoalTarget.formatted(.number.precision(.fractionLength(2))))%"
            if currentValue >= benchmarkGoalTarget {
                notify(.goalBenchmark, id: "benchmark_goal_reached_\(benchmarkGoalTarget)_\(benchmarkGoalType.rawValue)",
                       title: "📈 Benchmark Goal Reached!", subtitle: "Outperformance Tracker",
                       body: "Congratulations! You have hit your \(goalDescription) goal of \(formattedGoal).")
            }
        }
        
        if wealthGoalTarget > 0 {
            switch wealthGoalType {
            case .debtAssetsRatio:
                // Objectif "plafond" : alerte quand le ratio dépasse la limite
                let ratio = debtToAssetRatio * 100
                let alertId = "wealth_debt_limit_\(wealthGoalTarget)"
                if ratio < wealthGoalTarget { notifiedAlerts.remove(alertId) }
                if ratio >= wealthGoalTarget {
                    notify(.goalWealth, id: alertId,
                           title: "⚠️ Debt Ratio Above Limit", subtitle: "Financial Independence",
                           body: "Your debt-to-assets ratio (\(ratio.formatted(.number.precision(.fractionLength(1))))%) is above your limit of \(wealthGoalTarget.formatted(.number.precision(.fractionLength(1))))%.")
                }
            default:
                let currentValue: Double
                let goalDescription: String
                switch wealthGoalType {
                case .netWorth: currentValue = trueNetWorth; goalDescription = "true net worth"
                case .totalAssets: currentValue = totalAssets; goalDescription = "total assets"
                default: currentValue = fireMonthlyIncome; goalDescription = "monthly passive income"
                }
                if currentValue >= wealthGoalTarget {
                    notify(.goalWealth, id: "wealth_goal_reached_\(wealthGoalTarget)_\(wealthGoalType.rawValue)",
                           title: "🏰 Wealth Goal Reached!", subtitle: "Financial Independence",
                           body: "Congratulations! You have hit your \(goalDescription) goal of \(money(wealthGoalTarget)).",
                           redacted: "Congratulations! You have hit your \(goalDescription) goal.")
                }
            }
        }
        
        // 5. Notifications périodiques (calculées au moment de l'envoi)
        runPeriodicNotifications()
    }

    // =====================================================================
    // MARK: - NOTIFICATIONS PÉRIODIQUES (contenu calculé à l'envoi)
    // =====================================================================
    // Un minuteur vérifie chaque minute si un envoi est dû. Si l'app n'était pas ouverte
    // à l'heure prévue, la notification part dès la réouverture (dans une fenêtre de rattrapage).

    private var periodicTimer: Timer?

    func startPeriodicNotifications() {
        // Les anciennes versions programmaient des notifications répétitives au contenu figé : on les supprime
        NotificationManager.shared.cancelScheduledNotification(identifier: "weekly_recap")
        NotificationManager.shared.cancelScheduledNotification(identifier: "monthly_dividend_outlook")
        guard periodicTimer == nil else { return }
        periodicTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.runPeriodicNotifications() }
        }
    }

    private func lastSent(_ key: String) -> Date { UserDefaults.standard.object(forKey: "notif_lastSent_\(key)") as? Date ?? .distantPast }
    private func markSent(_ key: String, _ date: Date = Date()) { UserDefaults.standard.set(date, forKey: "notif_lastSent_\(key)") }

    /// Dernière occurrence passée de (jour de semaine, heure)
    private func lastWeeklyOccurrence(weekday: Int, hour: Int, now: Date = Date()) -> Date? {
        var comps = DateComponents(); comps.weekday = weekday; comps.hour = hour; comps.minute = 0
        return Calendar.current.nextDate(after: now, matching: comps, matchingPolicy: .nextTime, direction: .backward)
    }

    /// Dernière occurrence passée de (jour du mois, heure)
    private func lastMonthlyOccurrence(day: Int, hour: Int, now: Date = Date()) -> Date? {
        var comps = DateComponents(); comps.day = day; comps.hour = hour; comps.minute = 0
        return Calendar.current.nextDate(after: now, matching: comps, matchingPolicy: .nextTime, direction: .backward)
    }

    /// Vrai si l'échéance est passée, pas encore envoyée, et pas trop ancienne
    private func isDue(_ key: String, _ due: Date?, catchUp: TimeInterval) -> Bool {
        guard let due else { return false }
        let now = Date()
        return now >= due && now.timeIntervalSince(due) <= catchUp && lastSent(key) < due
    }

    func runPeriodicNotifications() {
        guard modelContext != nil, !positions.isEmpty else { return }
        let now = Date()
        let cal = Calendar.current

        // A. Weekly recap
        let recapDue = lastWeeklyOccurrence(weekday: NotificationPrefs.weeklyRecapWeekday, hour: NotificationPrefs.weeklyRecapHour)
        if isDue("weeklyRecap", recapDue, catchUp: 2 * 86_400) {
            let previous = UserDefaults.standard.object(forKey: "notif_recap_lastCapital") as? Double
            var body = "Your portfolio is worth \(money(currentTotalCapital))."
            var redacted = "Your weekly recap is ready."
            if let previous, previous > 0 {
                let diff = currentTotalCapital - previous
                let pct = (diff / previous).formatted(.percent.precision(.fractionLength(1)).sign(strategy: .always()))
                body += " Change since last recap: \(money(diff, signed: true)) (\(pct))."
                redacted = "Your portfolio changed by \(pct) since last recap."
            }
            NotificationManager.shared.sendImmediateNotification(kind: .weeklyRecap, title: "📊 Weekly Recap", body: body, redactedBody: redacted)
            UserDefaults.standard.set(currentTotalCapital, forKey: "notif_recap_lastCapital")
            markSent("weeklyRecap")
        }

        // B. Monthly dividend outlook (mois en cours)
        let outlookDue = lastMonthlyOccurrence(day: NotificationPrefs.dividendOutlookDay, hour: NotificationPrefs.dividendOutlookHour)
        if isDue("dividendOutlook", outlookDue, catchUp: 3 * 86_400) {
            let month = cal.component(.month, from: now)
            let taxMultiplier = max(0.0, 1.0 - (dividendTaxRate / 100.0))
            let paying = positions.filter { $0.dividendMonths.contains(month) }
            let gross = paying.reduce(0.0) { $0 + $1.totalDividendEUR / max(1.0, Double($1.dividendMonths.count)) }
            if !paying.isEmpty {
                let tickers = paying.map { $0.ticker }.prefix(5).joined(separator: ", ") + (paying.count > 5 ? " and others" : "")
                let monthName = cal.monthSymbols[month - 1].capitalized
                NotificationManager.shared.sendImmediateNotification(
                    kind: .dividendOutlook, title: "💸 \(monthName) Dividend Outlook",
                    body: "Expected: \(money(gross * taxMultiplier)) Net (\(money(gross)) Gross) from \(tickers).",
                    redactedBody: "\(paying.count) position(s) should pay you this month: \(tickers).")
            }
            markSent("dividendOutlook")
        }

        // C. Dividends this week (événements "Dividend Payment" du Calendar)
        let weekDue = lastWeeklyOccurrence(weekday: NotificationPrefs.dividendsWeekWeekday, hour: NotificationPrefs.dividendsWeekHour)
        if isDue("dividendsThisWeek", weekDue, catchUp: 86_400) {
            let end = now.addingTimeInterval(7 * 86_400)
            let events = calendarEvents.filter { $0.type == .dividend && $0.date >= cal.startOfDay(for: now) && $0.date <= end }
            if !events.isEmpty {
                let taxMultiplier = max(0.0, 1.0 - (dividendTaxRate / 100.0))
                let total = events.reduce(0.0) { sum, evt in
                    guard let pos = positions.first(where: { $0.ticker == evt.ticker }) else { return sum }
                    return sum + pos.totalDividendEUR / max(1.0, Double(pos.dividendMonths.count)) * taxMultiplier
                }
                let tickers = Array(Set(events.map { $0.ticker })).sorted().joined(separator: ", ")
                NotificationManager.shared.sendImmediateNotification(
                    kind: .dividendsThisWeek, title: "🗓️ Dividends This Week",
                    body: "\(events.count) payment(s) expected from \(tickers): about \(money(total)) net.",
                    redactedBody: "\(events.count) payment(s) expected this week from \(tickers).")
            }
            markSent("dividendsThisWeek")
        }

        // D. Ex-dividend demain (la veille à l'heure choisie)
        if cal.component(.hour, from: now) >= NotificationPrefs.exDividendHour,
           let tomorrow = cal.date(byAdding: .day, value: 1, to: now) {
            for evt in calendarEvents where evt.type == .exDividend && cal.isDate(evt.date, inSameDayAs: tomorrow) {
                notify(.exDividendTomorrow, id: "exdiv_\(evt.id.uuidString)",
                       title: "✂️ Ex-Dividend Tomorrow: \(evt.ticker)", subtitle: "Calendar",
                       body: "Own \(evt.ticker) by today's close to receive its next dividend.")
            }
        }

        // E. Thèse "Under Review" sans note depuis X jours (vérifiée une fois par jour)
        if lastSent("thesisReviewCheck") < cal.startOfDay(for: now), let context = modelContext {
            let limit = cal.date(byAdding: .day, value: -NotificationPrefs.thesisReviewDays, to: now) ?? now
            let theses = (try? context.fetch(FetchDescriptor<InvestmentJournal>())) ?? []
            for thesis in theses where thesis.thesisStatus == .underReview {
                let last = thesis.logEntries.map { $0.date }.max() ?? .distantPast
                guard last < limit else { continue }
                let key = "thesisReview_\(thesis.ticker)"
                guard lastSent(key) < limit else { continue } // au plus une fois par période
                NotificationManager.shared.sendImmediateNotification(
                    kind: .thesisReview, title: "🔍 Review your \(thesis.ticker) thesis",
                    body: "\(thesis.ticker) has been Under Review with no new note for \(NotificationPrefs.thesisReviewDays)+ days. Time to decide: reinforce, trim or sell?")
                markSent(key)
            }
            markSent("thesisReviewCheck")
        }
    }

    /// Changement de portefeuille : remet tout l'état à zéro puis recharge depuis la base du nouveau portefeuille.
    /// `settings` est mis à nil d'abord pour que les didSet n'écrivent rien dans l'ancien portefeuille.
    func reloadForPortfolioSwitch(context: ModelContext) {
        try? modelContext?.save()
        settings = nil
        modelContext = nil

        positions = []; dividendYears = []; growthYears = []; benchmarkIndices = []; transactions = []
        watchlistItems = []; calendarEvents = []; fundamentalCriteria = []
        manualWealthAssets = []; manualWealthLiabilities = []

        availableCash = 0; manuallyInvested = 0
        currentGoalType = .totalValue; currentGoalTarget = 10000
        dividendGoalType = .dividendsAnnual; dividendGoalTarget = 1000
        dividendStartYear = Calendar.current.component(.year, from: Date())
        growthGoalType = .targetReturnPercent; growthGoalTarget = 10
        benchmarkGoalType = .averageAlpha; benchmarkGoalTarget = 2.5
        transactionCustomColumns = ["State Tax", "Broker Tax", "Other Taxes"]
        transactionGoalType = .count; transactionGoalTarget = 50
        wealthGoalType = .netWorth; wealthGoalTarget = 100000; safeWithdrawalRate = 4.0
        dividendTaxRate = 15.0
        userTimeZoneIdentifier = TimeZone.current.identifier

        previousCloseByTicker = [:]
        latestMarketTime = nil
        lastPriceRefresh = nil
        dailyBaseline = PortfolioViewModel.loadSnapshotForInit()
        notifiedAlerts = Set(UserDefaults.standard.stringArray(forKey: PortfolioViewModel.notifiedAlertsKey) ?? [])
        correlationMatrix = []
        correlationTickersKey = ""
        correlationLoadedAt = nil
        PortfolioHistoryStore.shared.reset()
        MenuIntradayStore.shared.reset()

        initializeData(context: context)
    }

    func refreshSpotlightIndex() {
        SpotlightManager.shared.indexPortfolio(
            positions: self.positions,
            transactions: self.transactions,
            watchlistItems: self.watchlistItems,
            calendarEvents: self.calendarEvents, preferredCurrency: self.preferredCurrency
        )
    }
    
}


extension PortfolioViewModel {
    // Clés UserDefaults / @AppStorage incluses dans la sauvegarde JSON
    static let backupStringKeys = ["appTheme", "geminiApiKey", "wl_urlGuruFocus", "wl_urlTipRanks", "wl_urlValuation"]
    static let backupBoolKeys = ["privacyMode", "forcePrivacyOnStartup", "requireAuthOnStartup", "proj_enableMonthlyContrib", "proj_enableDRIP", "proj_enableInflation"] + NotificationPrefs.allBoolKeys
    static let backupDoubleKeys = ["valuation_marginOfSafety", "watchlist_marginOfSafety", "proj_timeHorizonYears", "proj_monthlyContribAmount", "proj_inflationRate"] + NotificationPrefs.allDoubleKeys + NotificationPrefs.allIntKeys
    static let dividendTrackerPrefix = "divTracker_"
    
    // MARK: - FULL APP BACKUP (EXPORT)
    func generateFullBackup() -> Data? {
        var backup = LegacyPortfolioSaveData()
        
        // 1. App Settings & Goals
        backup.availableCash = availableCash
        backup.manuallyInvested = manuallyInvested
        backup.goalType = currentGoalType
        backup.goalTarget = currentGoalTarget
        backup.dividendGoalType = dividendGoalType
        backup.dividendGoalTarget = dividendGoalTarget
        backup.dividendStartYear = dividendStartYear
        backup.growthGoalType = growthGoalType
        backup.growthGoalTarget = growthGoalTarget
        backup.benchmarkGoalType = benchmarkGoalType
        backup.benchmarkGoalTarget = benchmarkGoalTarget
        backup.transactionGoalType = transactionGoalType
        backup.transactionGoalTarget = transactionGoalTarget
        backup.transactionCustomColumns = transactionCustomColumns
        backup.wealthGoalType = wealthGoalType
        backup.wealthGoalTarget = wealthGoalTarget
        backup.safeWithdrawalRate = safeWithdrawalRate
        backup.preferredCurrency = preferredCurrency
        
        // 2. Arrays & Data
        backup.positions = positions.map { pos in
            LegacyPosition(id: pos.id, ticker: pos.ticker, quantity: pos.quantity, averageCost: pos.averageCost, currentPrice: pos.currentPrice, currency: pos.currency, usdToEurRate: pos.usdToEurRate, annualDividendNet: pos.annualDividendNet, country: pos.country, sector: pos.sector, marketCap: pos.marketCap, dividendMonths: pos.dividendMonths, purchaseDate: pos.purchaseDate, dividendGrowth5Y: pos.dividendGrowth5Y, revenueExposures: pos.revenueExposures, fundamentalValues: pos.fundamentalValues, fundamentalHistory: pos.fundamentalHistory, targetPrice: pos.targetPrice, guruFocusPrice: pos.guruFocusPrice, tipRanksPrice: pos.tipRanksPrice, currentPE: pos.currentPE, forwardPE: pos.forwardPE, historicalPE10Y: pos.historicalPE10Y, peg: pos.peg, pFcf: pos.pFcf, companyName: pos.companyName, logoData: pos.logoData, logoScale: pos.logoScale, investorRelationsURL: pos.investorRelationsURL)
        }
        backup.transactions = transactions.map { LegacyTransaction(id: $0.id, date: $0.date, type: $0.type, ticker: $0.ticker, quantity: $0.quantity, amountEUR: $0.amountEUR, note: $0.note, customFields: $0.customFields) }
        backup.dividendYears = dividendYears.map { LegacyDividendYear(id: $0.id, year: $0.year, jan: $0.jan, feb: $0.feb, mar: $0.mar, apr: $0.apr, may: $0.may, jun: $0.jun, jul: $0.jul, aug: $0.aug, sep: $0.sep, oct: $0.oct, nov: $0.nov, dec: $0.dec) }
        backup.growthYears = growthYears.map { LegacyGrowthYear(id: $0.id, year: $0.year, startWallet: $0.startWallet, invested: $0.invested, endWallet: $0.endWallet, totalInvest: $0.totalInvest) }
        backup.benchmarkIndices = benchmarkIndices.map { LegacyBenchmarkIndex(id: $0.id, name: $0.name, returns: $0.returns, referenceLink: $0.referenceLink) }
        backup.watchlistItems = watchlistItems.map {
                    LegacyWatchlistItem(id: $0.id, ticker: $0.ticker, currentPrice: $0.currentPrice, targetPrice: $0.targetPrice, currentPE: $0.currentPE, forwardPE: $0.forwardPE, historicalPE10Y: $0.historicalPE10Y, guruFocusPrice: $0.guruFocusPrice, tipRanksPrice: $0.tipRanksPrice, peg: $0.peg, currency: $0.currency, note: $0.note, fundamentalValues: $0.fundamentalValues)
                }
        backup.calendarEvents = calendarEvents.map { LegacyCalendarEvent(id: $0.id, date: $0.date, type: $0.type, ticker: $0.ticker, note: $0.note, hasTime: $0.hasTime, urlLink: $0.urlLink, estRevenue: $0.estRevenue, actRevenue: $0.actRevenue, estEPS: $0.estEPS, actEPS: $0.actEPS) }
        backup.fundamentalCriteria = fundamentalCriteria.map { LegacyFundamentalCriterion(id: $0.id, name: $0.name, section: $0.section, weight: $0.weight, type: $0.type, isHigherBetter: $0.isHigherBetter, premiumThreshold: $0.premiumThreshold, standardThreshold: $0.standardThreshold, referenceLink: $0.referenceLink, order: $0.order) }
        backup.manualWealthAssets = manualWealthAssets.map { LegacyWealthAsset(id: $0.id, name: $0.name, invested: $0.invested, current: $0.current, isAutoFilled: $0.isAutoFilled) }
        backup.manualWealthLiabilities = manualWealthLiabilities.map { LegacyWealthLiability(id: $0.id, name: $0.name, amount: $0.amount, initialAmount: $0.initialAmount) }
        
        // 3. Global AppSettings manquants
        backup.dividendTaxRate = dividendTaxRate
        backup.userTimeZoneIdentifier = userTimeZoneIdentifier
        
        // 4. Capture universelle des UserDefaults (AppStorage)
        var prefs: [String: String] = [:]
        let ud = UserDefaults.standard
        
        // Chaînes de caractères
        for key in Self.backupStringKeys {
            if let str = ud.string(forKey: key) { prefs[key] = str }
        }
        // Booléens
        for key in Self.backupBoolKeys {
            prefs[key] = String(ud.bool(forKey: key))
        }
        // Doubles
        for key in Self.backupDoubleKeys where ud.object(forKey: key) != nil {
            prefs[key] = String(ud.double(forKey: key))
        }
        
        backup.userPreferences = prefs
        backup.backupVersion = 2
        
        // 5. Thèses d'investissement (InvestmentJournal + JournalEntry)
        let journals = (try? modelContext?.fetch(FetchDescriptor<InvestmentJournal>())) ?? []
        backup.investmentJournals = journals.map { j in
            LegacyInvestmentJournal(
                ticker: j.ticker,
                valueProposition: j.valueProposition, targetMarket: j.targetMarket, customers: j.customers, customerConcentration: j.customerConcentration,
                leadership: j.leadership, ownership: j.ownership, revenueSegmentation: j.revenueSegmentation, competitors: j.competitors,
                competitivePosition: j.competitivePosition, sectorDynamics: j.sectorDynamics,
                postMortem: j.postMortem, thesisStatusRaw: j.thesisStatusRaw,
                hasNetworkEffect: j.hasNetworkEffect, hasSwitchingCosts: j.hasSwitchingCosts, hasIntangibles: j.hasIntangibles, hasCostAdvantage: j.hasCostAdvantage, hasEfficientScale: j.hasEfficientScale,
                networkEffectNotes: j.networkEffectNotes, switchingCostsNotes: j.switchingCostsNotes, intangiblesNotes: j.intangiblesNotes, costAdvantageNotes: j.costAdvantageNotes, efficientScaleNotes: j.efficientScaleNotes,
                bearCaseThreats: j.bearCaseThreats, exitStrategyRules: j.exitStrategyRules,
                bearCaseNotes: j.bearCaseNotes, exitStrategyNotes: j.exitStrategyNotes,
                logEntries: j.logEntries.map { LegacyJournalEntry(id: $0.id, date: $0.date, tag: $0.tag, content: $0.content, sentimentRaw: $0.sentimentRaw) }
            )
        }
        
        // 6. Historique du Copilot IA (fichiers JSON par onglet)
        var chats: [String: [ChatMessage]] = [:]
        for tab in AppTab.allCases {
            if let messages = ChatHistoryManager.shared.load(for: tab.rawValue), !messages.isEmpty {
                chats[tab.rawValue] = messages
            }
        }
        backup.aiChatHistories = chats
        
        // 7. Suivi mensuel des dividendes reçus (UserDefaults "divTracker_*")
        var tracker: [String: [String: Double]] = [:]
        for (key, value) in ud.dictionaryRepresentation() where key.hasPrefix(Self.dividendTrackerPrefix) {
            if let data = value as? Data, let dict = try? JSONDecoder().decode([String: Double].self, from: data) {
                tracker[key] = dict
            }
        }
        backup.dividendTrackerData = tracker
        
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted // Rend le fichier lisible par un humain
        return try? encoder.encode(backup)
    }

    // MARK: - FULL APP RESTORE (IMPORT)
    func restoreFullBackup(from data: Data) throws {
        // 1. Tente de décoder le fichier (si c'est corrompu, ça s'arrête ici sans rien effacer)
        let backup = try JSONDecoder().decode(LegacyPortfolioSaveData.self, from: data)
        guard let context = modelContext else { throw CocoaError(.coreDataError) }
        
        // 2. Efface les données actuelles SEULEMENT si le décodage a réussi
        wipeAllData()
        
        // 3. Restaurer les réglages
        if let v = backup.availableCash { self.availableCash = v }
        if let v = backup.manuallyInvested { self.manuallyInvested = v }
        if let v = backup.goalType { self.currentGoalType = v }
        if let v = backup.goalTarget { self.currentGoalTarget = v }
        if let v = backup.dividendGoalType { self.dividendGoalType = v }
        if let v = backup.dividendGoalTarget { self.dividendGoalTarget = v }
        if let v = backup.dividendStartYear { self.dividendStartYear = v }
        if let v = backup.growthGoalType { self.growthGoalType = v }
        if let v = backup.growthGoalTarget { self.growthGoalTarget = v }
        if let v = backup.benchmarkGoalType { self.benchmarkGoalType = v }
        if let v = backup.benchmarkGoalTarget { self.benchmarkGoalTarget = v }
        if let v = backup.transactionGoalType { self.transactionGoalType = v }
        if let v = backup.transactionGoalTarget { self.transactionGoalTarget = v }
        if let v = backup.transactionCustomColumns { self.transactionCustomColumns = v }
        if let v = backup.wealthGoalType { self.wealthGoalType = v }
        if let v = backup.wealthGoalTarget { self.wealthGoalTarget = v }
        if let v = backup.safeWithdrawalRate { self.safeWithdrawalRate = v }
        if let v = backup.preferredCurrency { self.preferredCurrency = v }
        
        if let tax = backup.dividendTaxRate { self.dividendTaxRate = tax }
        if let tz = backup.userTimeZoneIdentifier { self.userTimeZoneIdentifier = tz }
        
        // Restaurer les UserDefaults (AppStorage)
        if let prefs = backup.userPreferences {
            let ud = UserDefaults.standard
            for (key, val) in prefs {
                if Self.backupStringKeys.contains(key) {
                    ud.set(val, forKey: key)
                } else if Self.backupBoolKeys.contains(key) {
                    ud.set(val == "true", forKey: key)
                } else if Self.backupDoubleKeys.contains(key) {
                    if let doubleVal = Double(val) { ud.set(doubleVal, forKey: key) }
                }
            }
        }
        
        // 4. Restaurer les entités complexes
        if let legPos = backup.positions {
            for lp in legPos {
                let pos = Position(id: lp.id, ticker: lp.ticker, quantity: lp.quantity, averageCost: lp.averageCost, currentPrice: lp.currentPrice, currency: lp.currency, usdToEurRate: lp.usdToEurRate, annualDividendNet: lp.annualDividendNet, country: lp.country, sector: lp.sector, marketCap: lp.marketCap, dividendMonths: lp.dividendMonths, purchaseDate: lp.purchaseDate, dividendGrowth5Y: lp.dividendGrowth5Y, revenueExposures: lp.revenueExposures, fundamentalValues: lp.fundamentalValues)
                pos.targetPrice = lp.targetPrice; pos.guruFocusPrice = lp.guruFocusPrice; pos.tipRanksPrice = lp.tipRanksPrice; pos.currentPE = lp.currentPE; pos.forwardPE = lp.forwardPE; pos.historicalPE10Y = lp.historicalPE10Y; pos.peg = lp.peg; pos.pFcf = lp.pFcf
                pos.fundamentalHistory = lp.fundamentalHistory ?? []
                pos.companyName = lp.companyName ?? ""; pos.logoData = lp.logoData; pos.logoScale = lp.logoScale ?? 1.0; pos.investorRelationsURL = lp.investorRelationsURL
                context.insert(pos); self.positions.append(pos)
            }
        }
        
        if let legTx = backup.transactions {
            for ltx in legTx {
                let tx = Transaction(id: ltx.id, date: ltx.date, type: ltx.type, ticker: ltx.ticker, quantity: ltx.quantity, amountEUR: ltx.amountEUR, note: ltx.note, customFields: ltx.customFields)
                context.insert(tx); self.transactions.append(tx)
            }
        }
        
        // Supprime les années par défaut créées par wipeAllData()
        self.dividendYears.forEach { context.delete($0) }; self.dividendYears.removeAll()
        self.growthYears.forEach { context.delete($0) }; self.growthYears.removeAll()
        
        if let legDy = backup.dividendYears, !legDy.isEmpty {
            for ldy in legDy {
                let dy = DividendYear(id: ldy.id, year: ldy.year, jan: ldy.jan, feb: ldy.feb, mar: ldy.mar, apr: ldy.apr, may: ldy.may, jun: ldy.jun, jul: ldy.jul, aug: ldy.aug, sep: ldy.sep, oct: ldy.oct, nov: ldy.nov, dec: ldy.dec)
                context.insert(dy); self.dividendYears.append(dy)
            }
        } else { setupDividendYears() }
        
        if let legGy = backup.growthYears, !legGy.isEmpty {
            for lgy in legGy {
                let gy = GrowthYear(id: lgy.id, year: lgy.year, startWallet: lgy.startWallet, invested: lgy.invested, endWallet: lgy.endWallet, totalInvest: lgy.totalInvest)
                context.insert(gy); self.growthYears.append(gy)
            }
        } else { setupGrowthYears() }
        
        if let legBmk = backup.benchmarkIndices {
            for lb in legBmk {
                let bmk = BenchmarkIndex(id: lb.id, name: lb.name, returns: lb.returns, referenceLink: lb.referenceLink ?? "")
                context.insert(bmk); self.benchmarkIndices.append(bmk)
            }
        }
        if let legWl = backup.watchlistItems {
            for lw in legWl {
                let wl = WatchlistItem(id: lw.id, ticker: lw.ticker, currentPrice: lw.currentPrice, targetPrice: lw.targetPrice, currentPE: lw.currentPE, forwardPE: lw.forwardPE, historicalPE10Y: lw.historicalPE10Y, guruFocusPrice: lw.guruFocusPrice, tipRanksPrice: lw.tipRanksPrice, peg: lw.peg, currency: lw.currency, note: lw.note, fundamentalValues: lw.fundamentalValues)
                context.insert(wl)
                self.watchlistItems.append(wl)
            }
        }
        if let legCal = backup.calendarEvents {
            for lc in legCal {
                let cal = CalendarEvent(id: lc.id, date: lc.date, type: lc.type, ticker: lc.ticker, note: lc.note)
                cal.hasTime = lc.hasTime ?? false; cal.urlLink = lc.urlLink ?? ""
                cal.estRevenue = lc.estRevenue; cal.actRevenue = lc.actRevenue; cal.estEPS = lc.estEPS; cal.actEPS = lc.actEPS
                context.insert(cal); self.calendarEvents.append(cal)
            }
        }
        if let legFund = backup.fundamentalCriteria {
            for lf in legFund {
                let crit = FundamentalCriterion(id: lf.id, name: lf.name, section: lf.section, weight: lf.weight, type: lf.type, isHigherBetter: lf.isHigherBetter, premiumThreshold: lf.premiumThreshold, standardThreshold: lf.standardThreshold, referenceLink: lf.referenceLink ?? "", order: lf.order ?? 0)
                context.insert(crit); self.fundamentalCriteria.append(crit)
            }
        }
        if let legWA = backup.manualWealthAssets {
            for lwa in legWA {
                let wa = WealthAsset(id: lwa.id, name: lwa.name, invested: lwa.invested, current: lwa.current, isAutoFilled: lwa.isAutoFilled)
                context.insert(wa); self.manualWealthAssets.append(wa)
            }
        }
        if let legWL = backup.manualWealthLiabilities {
            for lwl in legWL {
                let wl = WealthLiability(id: lwl.id, name: lwl.name, amount: lwl.amount, initialAmount: lwl.initialAmount)
                context.insert(wl); self.manualWealthLiabilities.append(wl)
            }
        }
        
        // Thèses d'investissement
        if let legJournals = backup.investmentJournals {
            for lj in legJournals {
                let j = InvestmentJournal(ticker: lj.ticker)
                j.valueProposition = lj.valueProposition ?? ""; j.targetMarket = lj.targetMarket ?? ""; j.customers = lj.customers ?? ""
                j.customerConcentration = lj.customerConcentration ?? ""; j.leadership = lj.leadership ?? ""; j.ownership = lj.ownership ?? ""
                j.revenueSegmentation = lj.revenueSegmentation ?? ""; j.competitors = lj.competitors ?? ""
                j.competitivePosition = lj.competitivePosition ?? ""; j.sectorDynamics = lj.sectorDynamics ?? ""
                j.postMortem = lj.postMortem ?? ""; j.thesisStatusRaw = lj.thesisStatusRaw ?? ThesisStatus.none.rawValue
                j.hasNetworkEffect = lj.hasNetworkEffect ?? false; j.hasSwitchingCosts = lj.hasSwitchingCosts ?? false
                j.hasIntangibles = lj.hasIntangibles ?? false; j.hasCostAdvantage = lj.hasCostAdvantage ?? false; j.hasEfficientScale = lj.hasEfficientScale ?? false
                j.networkEffectNotes = lj.networkEffectNotes ?? ""; j.switchingCostsNotes = lj.switchingCostsNotes ?? ""
                j.intangiblesNotes = lj.intangiblesNotes ?? ""; j.costAdvantageNotes = lj.costAdvantageNotes ?? ""; j.efficientScaleNotes = lj.efficientScaleNotes ?? ""
                j.bearCaseThreats = lj.bearCaseThreats ?? []; j.exitStrategyRules = lj.exitStrategyRules ?? []
                j.bearCaseNotes = lj.bearCaseNotes ?? [:]; j.exitStrategyNotes = lj.exitStrategyNotes ?? [:]
                context.insert(j)
                for le in lj.logEntries ?? [] {
                    let entry = JournalEntry(date: le.date, tag: le.tag, content: le.content)
                    entry.id = le.id
                    entry.sentimentRaw = le.sentimentRaw ?? EventSentiment.none.rawValue
                    context.insert(entry)
                    j.logEntries.append(entry)
                }
            }
        }
        
        // Historique du Copilot IA
        if let chats = backup.aiChatHistories {
            for (tab, messages) in chats where !messages.isEmpty {
                ChatHistoryManager.shared.save(messages, for: tab)
            }
        }
        
        // Suivi mensuel des dividendes reçus
        if let tracker = backup.dividendTrackerData {
            for (key, dict) in tracker where key.hasPrefix(Self.dividendTrackerPrefix) {
                if let data = try? JSONEncoder().encode(dict) { UserDefaults.standard.set(data, forKey: key) }
            }
        }
        
        try? context.save()
        
        // 5. Rafraîchissement final de l'interface
        self.positions.sort(using: self.sortOrder)
        self.dividendYears.sort { $0.year < $1.year }
        self.growthYears.sort { $0.year < $1.year }
        self.updateDividendsViewData()
        Task { await self.refreshPrices() }
        self.refreshSpotlightIndex()
    }
}

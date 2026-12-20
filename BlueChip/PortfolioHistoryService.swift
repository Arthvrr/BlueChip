import SwiftUI
import Combine

// =========================================================================
// HISTORIQUE DU PORTEFEUILLE : reconstruit à partir des transactions + cours Yahoo
// (rien n'est stocké : recalculé à la demande, mis en cache en mémoire)
// =========================================================================

struct PortfolioHistory {
    /// Valeur totale jour par jour (titres + cash reconstitué), en devise préférée
    var values: [StockPricePoint]
    /// Apports nets cumulés (dépôts − retraits)
    var deposits: [StockPricePoint]
    /// Indice de performance "time-weighted" (base 100) : neutralise l'effet des dépôts/retraits
    var performance: [StockPricePoint]
    var computedAt: Date
    /// Gain cumulé par titre depuis le début (plus-values latentes + réalisées + dividendes), en devise préférée
    var tickerContribution: [String: [StockPricePoint]] = [:]
    /// Effet de change cumulé sur les titres détenus (variation des devises uniquement)
    var fxEffect: [StockPricePoint] = []
    /// S&P 500 (clôtures quotidiennes) pour le bêta
    var benchmark: [StockPricePoint] = []
    /// Taux de change quotidiens par devise de cotation (vers la devise préférée)
    var fxRates: [String: [StockPricePoint]] = [:]
    /// Dividendes cumulés par titre (pour détailler les contributeurs)
    var tickerDividends: [String: [StockPricePoint]] = [:]
    /// Quantités restantes d'après les transactions (pour repérer un reliquat après une vente)
    var finalQuantities: [String: Double] = [:]
}

final class PortfolioHistoryStore: ObservableObject {
    static let shared = PortfolioHistoryStore()

    @Published var history: PortfolioHistory? = nil
    @Published var isLoading = false
    @Published var missingTickers: [String] = []

    /// Courbes 1D / 1W (cours intraday Yahoo), rechargées au plus toutes les 2 minutes
    @Published var intraday: [String: PortfolioHistory] = [:]
    @Published var intradayLoading = false

    private var signature = ""
    private var intradaySignature: [String: String] = [:]
    private let service = StockDetailService()

    private func makeSignature(_ vm: PortfolioViewModel) -> String {
        let txs = vm.transactions
        let sum = txs.reduce(0.0) { $0 + $1.amountEUR + $1.quantity }
        let day = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        return "\(txs.count)|\(sum)|\(vm.preferredCurrency)|\(day)"
    }

    /// Vide les courbes en mémoire (changement de portefeuille)
    func reset() {
        history = nil
        missingTickers = []
        intraday = [:]
        signature = ""
        intradaySignature = [:]
    }

    func load(viewModel vm: PortfolioViewModel, force: Bool = false) async {
        let sig = makeSignature(vm)
        if !force, sig == signature, history != nil { return }
        guard !isLoading else { return }
        let txs = vm.transactions.sorted { $0.date < $1.date }
        guard let firstDate = txs.first?.date else { history = nil; return }
        // Position clôturée (absente du portefeuille) : après sa dernière vente, on considère qu'il ne reste
        // aucune action, même si la quantité vendue saisie est un peu plus petite que celle achetée.
        let heldNow = Set(vm.positions.map { $0.ticker.trimmingCharacters(in: .whitespaces).uppercased() })
        var lastSellIndex: [String: Int] = [:]
        for (i, tx) in txs.enumerated() where tx.type == .sell {
            lastSellIndex[tx.ticker.trimmingCharacters(in: .whitespaces).uppercased()] = i
        }

        isLoading = true
        defer { isLoading = false }

        let cal = Calendar.current
        let start = cal.startOfDay(for: firstDate).addingTimeInterval(-7 * 86_400)
        let params = "period1=\(Int(start.timeIntervalSince1970))&period2=\(Int(Date().timeIntervalSince1970))"
        let pref = vm.preferredCurrency
        let prefMajor = CurrencyConverter.normalize(pref).major

        // 1. Cours quotidiens de chaque titre acheté/vendu
        let tickers = Set(txs.filter { ($0.type == .buy || $0.type == .sell) && !$0.ticker.isEmpty }
            .map { $0.ticker.trimmingCharacters(in: .whitespaces).uppercased() })
        var prices: [String: [StockPricePoint]] = [:]
        var currencies: [String: String] = [:]
        var missing: [String] = []
        for t in tickers.sorted() {
            if let r = await service.fetchChart(ticker: t, params: params, interval: "1d"), !r.points.isEmpty {
                prices[t] = r.points
                currencies[t] = r.info.currency
            } else {
                missing.append(t)
            }
        }

        // 2. Taux de change quotidiens (devise du titre -> devise préférée)
        var fxSeries: [String: [StockPricePoint]] = [:]
        var fxFallback: [String: Double] = [:]
        for code in Set(currencies.values) {
            let (major, divisor) = CurrencyConverter.normalize(code)
            if major == prefMajor { fxFallback[code] = 1.0 / divisor; continue }
            if let r = await service.fetchChart(ticker: "\(major)\(prefMajor)=X", params: params, interval: "1d"), !r.points.isEmpty {
                fxSeries[code] = r.points.map { StockPricePoint(date: $0.date, close: $0.close / divisor) }
            }
            fxFallback[code] = await YahooFinanceService().fetchExchangeRate(from: code, to: pref) ?? 1.0
        }

        // 3. S&P 500 pour le bêta et la comparaison YTD, converti dans la devise du portefeuille
        var benchmark: [StockPricePoint] = []
        if let r = await service.fetchChart(ticker: "^GSPC", params: params, interval: "1d") {
            benchmark = await service.convertSeries(r.points, from: r.info.currency.isEmpty ? "USD" : r.info.currency, to: pref, params: params, interval: "1d")
        }

        // 4. Rejeu jour par jour
        var qty: [String: Double] = [:]
        var cash = 0.0
        var netDeposits = 0.0
        var txIndex = 0
        var priceIndex: [String: Int] = [:]
        var fxIndex: [String: Int] = [:]

        func lastValue(_ series: [StockPricePoint], _ idx: inout Int, before end: Date) -> Double? {
            while idx + 1 < series.count, series[idx + 1].date < end { idx += 1 }
            guard !series.isEmpty else { return nil }
            return series[idx].date < end ? series[idx].close : series.first?.close // avant le 1er cours : 1er cours connu
        }

        var values: [StockPricePoint] = []
        var deposits: [StockPricePoint] = []
        var performance: [StockPricePoint] = []
        var perfIndex = 100.0
        var previousValue: Double? = nil
        var previousDeposits = 0.0

        var tickerCum: [String: Double] = [:]
        var tickerPrevValue: [String: Double] = [:]
        var tickerPrevRate: [String: Double] = [:]
        var tickerSeries: [String: [StockPricePoint]] = [:]
        var fxCum = 0.0
        var fxOut: [StockPricePoint] = []
        var tickerDivCum: [String: Double] = [:]
        var tickerDivSeries: [String: [StockPricePoint]] = [:]

        var day = cal.startOfDay(for: firstDate)
        let today = cal.startOfDay(for: Date())
        while day <= today {
            guard let end = cal.date(byAdding: .day, value: 1, to: day) else { break }
            let qtyBefore = qty
            var flows: [String: Double] = [:] // argent net mis dans chaque titre ce jour-là (dividendes en négatif)
            // Transactions du jour
            while txIndex < txs.count, txs[txIndex].date < end {
                let tx = txs[txIndex]
                let fees = tx.customFields.values.reduce(0, +)
                let t = tx.ticker.trimmingCharacters(in: .whitespaces).uppercased()
                switch tx.type {
                case .deposit: cash += tx.amountEUR; netDeposits += tx.amountEUR
                case .withdrawal: cash -= tx.amountEUR; netDeposits -= tx.amountEUR
                case .buy: cash -= tx.amountEUR + fees; qty[t, default: 0] += tx.quantity; flows[t, default: 0] += tx.amountEUR + fees
                case .sell:
                    cash += tx.amountEUR - fees; qty[t, default: 0] -= tx.quantity; flows[t, default: 0] -= tx.amountEUR - fees
                    if !heldNow.contains(t), lastSellIndex[t] == txIndex { qty[t] = 0 }
                case .dividend:
                    cash += tx.amountEUR
                    if !t.isEmpty { flows[t, default: 0] -= tx.amountEUR; tickerDivCum[t, default: 0] += tx.amountEUR }
                case .other: break
                }
                txIndex += 1
            }

            // Valeur de chaque titre + contribution du jour + effet de change
            var stocks = 0.0
            for t in Set(qty.keys).union(flows.keys) {
                guard let series = prices[t] else { continue }
                let q = qty[t] ?? 0
                var pi = priceIndex[t] ?? 0
                let close = lastValue(series, &pi, before: end) ?? 0
                priceIndex[t] = pi
                let code = currencies[t] ?? pref
                var rate = fxFallback[code] ?? 1.0
                if let fx = fxSeries[code] {
                    var fi = fxIndex[code] ?? 0
                    rate = lastValue(fx, &fi, before: end) ?? rate
                    fxIndex[code] = fi
                }
                let v = abs(q) > 1e-9 ? q * close * rate : 0
                stocks += v
                if let prevRate = tickerPrevRate[t], let qb = qtyBefore[t], abs(qb) > 1e-9 {
                    fxCum += qb * close * (rate - prevRate)
                }
                tickerCum[t, default: 0] += v - (tickerPrevValue[t] ?? 0) - (flows[t] ?? 0)
                tickerPrevValue[t] = v
                tickerPrevRate[t] = rate
            }

            if !cal.isDateInWeekend(day) || day == today {
                let value = stocks + cash
                let flow = netDeposits - previousDeposits
                if let prev = previousValue, prev > 0 {
                    let r = (value - flow) / prev
                    if r.isFinite && r > 0 { perfIndex *= r }
                }
                if value > 0 {
                    values.append(StockPricePoint(date: day, close: value))
                    deposits.append(StockPricePoint(date: day, close: netDeposits))
                    performance.append(StockPricePoint(date: day, close: perfIndex))
                    fxOut.append(StockPricePoint(date: day, close: fxCum))
                    for (t, c) in tickerCum { tickerSeries[t, default: []].append(StockPricePoint(date: day, close: c)) }
                    for (t, d) in tickerDivCum { tickerDivSeries[t, default: []].append(StockPricePoint(date: day, close: d)) }
                    previousValue = value
                    previousDeposits = netDeposits
                } else {
                    previousDeposits = netDeposits
                }
            }
            day = end
        }

        missingTickers = missing
        var result = PortfolioHistory(values: values, deposits: deposits, performance: performance, computedAt: Date())
        result.tickerContribution = tickerSeries
        result.fxEffect = fxOut
        result.tickerDividends = tickerDivSeries
        result.finalQuantities = qty
        result.benchmark = benchmark
        var rates: [String: [StockPricePoint]] = [:]
        for (code, series) in fxSeries { rates[CurrencyConverter.normalize(code).major] = series }
        result.fxRates = rates
        history = result
        signature = sig
    }

    // MARK: Intraday (1D / 1W)

    func loadIntraday(range: StockChartRange, viewModel vm: PortfolioViewModel, force: Bool = false) async {
        guard range.isIntraday else { return }
        let key = range.rawValue
        let slot = Int(Date().timeIntervalSince1970 / 120)
        let sig = "\(makeSignature(vm))|\(slot)"
        if !force, intradaySignature[key] == sig, intraday[key] != nil { return }
        guard !intradayLoading else { return }
        let txs = vm.transactions.sorted { $0.date < $1.date }
        guard !txs.isEmpty else { intraday[key] = nil; return }

        intradayLoading = true
        defer { intradayLoading = false }

        let q = range.query(customStart: Date(), customEnd: Date())
        let pref = vm.preferredCurrency
        let windowStart = Date().addingTimeInterval(-9 * 86_400)
        func norm(_ t: String) -> String { t.trimmingCharacters(in: .whitespaces).uppercased() }

        // Titres détenus aujourd'hui ou échangés pendant la période
        var held: [String: Double] = [:]
        for tx in txs where tx.type == .buy || tx.type == .sell {
            held[norm(tx.ticker), default: 0] += tx.type == .buy ? tx.quantity : -tx.quantity
        }
        let heldNow = Set(vm.positions.map { norm($0.ticker) })
        var tickers = Set(held.filter { abs($0.value) > 1e-9 }.map { $0.key }).intersection(heldNow)
        for tx in txs where (tx.type == .buy || tx.type == .sell) && tx.date >= windowStart { tickers.insert(norm(tx.ticker)) }
        tickers.remove("")

        var prices: [String: [StockPricePoint]] = [:]
        var baseline: [String: Double] = [:]
        var rates: [String: Double] = [:]
        var rateByCurrency: [String: Double] = [:]
        for t in tickers.sorted() {
            guard let r = await service.fetchChart(ticker: t, params: q.params, interval: q.interval), !r.points.isEmpty else { continue }
            prices[t] = r.points
            baseline[t] = r.info.previousClose ?? r.points.first?.close
            let code = r.info.currency.isEmpty ? pref : r.info.currency
            if rateByCurrency[code] == nil {
                rateByCurrency[code] = await YahooFinanceService().fetchExchangeRate(from: code, to: pref) ?? 1.0
            }
            rates[t] = rateByCurrency[code] ?? 1.0
        }

        // Axe du temps : tous les horodatages connus + un point de départ (clôture précédente)
        let stamps = Array(Set(prices.values.flatMap { $0.map(\.date) })).sorted()
        guard let firstStamp = stamps.first else { intraday[key] = nil; return }
        let step: TimeInterval = range == .d1 ? 300 : 900
        let timeline = [firstStamp.addingTimeInterval(-step)] + stamps

        var qty: [String: Double] = [:]
        var cash = 0.0, netDeposits = 0.0
        var txIndex = 0
        var lastPrice = baseline
        var cursor: [String: Int] = [:]

        var values: [StockPricePoint] = [], deposits: [StockPricePoint] = [], performance: [StockPricePoint] = []
        var perfIndex = 100.0
        var previousValue: Double? = nil
        var previousDeposits = 0.0

        for (i, t) in timeline.enumerated() {
            while txIndex < txs.count, txs[txIndex].date <= t {
                let tx = txs[txIndex]
                let fees = tx.customFields.values.reduce(0, +)
                let tk = norm(tx.ticker)
                switch tx.type {
                case .deposit: cash += tx.amountEUR; netDeposits += tx.amountEUR
                case .withdrawal: cash -= tx.amountEUR; netDeposits -= tx.amountEUR
                case .buy: cash -= tx.amountEUR + fees; qty[tk, default: 0] += tx.quantity
                case .sell: cash += tx.amountEUR - fees; qty[tk, default: 0] -= tx.quantity
                case .dividend: cash += tx.amountEUR
                case .other: break
                }
                txIndex += 1
            }
            if i > 0 { // le 1er point garde les clôtures précédentes
                for (tk, series) in prices {
                    var c = cursor[tk] ?? 0
                    while c < series.count, series[c].date <= t { lastPrice[tk] = series[c].close; c += 1 }
                    cursor[tk] = c
                }
            }
            var stocks = 0.0
            for (tk, qn) in qty where abs(qn) > 1e-9 {
                guard let p = lastPrice[tk] else { continue }
                stocks += qn * p * (rates[tk] ?? 1.0)
            }
            let value = stocks + cash
            let flow = netDeposits - previousDeposits
            if let prev = previousValue, prev > 0 {
                let r = (value - flow) / prev
                if r.isFinite && r > 0 { perfIndex *= r }
            }
            if value > 0 {
                values.append(StockPricePoint(date: t, close: value))
                deposits.append(StockPricePoint(date: t, close: netDeposits))
                performance.append(StockPricePoint(date: t, close: perfIndex))
                previousValue = value
            }
            previousDeposits = netDeposits
        }

        intraday[key] = PortfolioHistory(values: values, deposits: deposits, performance: performance, computedAt: Date())
        intradaySignature[key] = sig
    }
}

// MARK: - Conversion d'un indice dans la devise du portefeuille
// Un indice coté en USD (S&P 500…) doit être converti en € pour être comparé à un portefeuille en € :
// sinon on compare une performance en € à une performance en $ (l'effet de change est ignoré).

extension StockDetailService {
    /// Convertit une série (cotée en `currency`) dans `target`, avec le taux de change du même jour (ou le dernier connu).
    func convertSeries(_ points: [StockPricePoint], from currency: String, to target: String, params: String, interval: String) async -> [StockPricePoint] {
        let (major, divisor) = CurrencyConverter.normalize(currency)
        let targetMajor = CurrencyConverter.normalize(target).major
        guard !points.isEmpty, !major.isEmpty else { return points }
        if major == targetMajor {
            return divisor == 1 ? points : points.map { StockPricePoint(date: $0.date, close: $0.close / divisor) }
        }
        guard let fx = await fetchChart(ticker: "\(major)\(targetMajor)=X", params: params, interval: interval)?.points
                .sorted(by: { $0.date < $1.date }), let firstRate = fx.first?.close, firstRate > 0 else { return points }
        var j = 0
        var rate = firstRate
        return points.sorted(by: { $0.date < $1.date }).map { p in
            while j < fx.count, fx[j].date <= p.date { if fx[j].close > 0 { rate = fx[j].close }; j += 1 }
            return StockPricePoint(date: p.date, close: p.close / divisor * rate)
        }
    }
}


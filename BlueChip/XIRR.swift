import Foundation

// =========================================================================
// MARK: - XIRR (rendement annualisé pondéré par les flux)
// =========================================================================
// Tient compte de la date et du montant de chaque achat, vente et dividende :
// c'est le taux annuel r tel que la somme des flux actualisés vaut 0.
// Achats = flux négatifs, ventes et dividendes = flux positifs, valeur actuelle = dernier flux positif.

nonisolated enum XIRR {
    struct Flow: Sendable {
        let date: Date
        let amount: Double
    }

    static func rate(_ flows: [Flow]) -> Double? {
        guard flows.contains(where: { $0.amount < 0 }), flows.contains(where: { $0.amount > 0 }),
              let start = flows.map(\.date).min() else { return nil }
        let points = flows.map { (years: $0.date.timeIntervalSince(start) / (365.25 * 86_400), amount: $0.amount) }

        func npv(_ r: Double) -> Double { points.reduce(0) { $0 + $1.amount / pow(1 + r, $1.years) } }
        func derivative(_ r: Double) -> Double { points.reduce(0) { $0 - $1.years * $1.amount / pow(1 + r, $1.years + 1) } }

        // 1. Newton (rapide dans la plupart des cas)
        var r = 0.1
        for _ in 0..<100 {
            let f = npv(r), d = derivative(r)
            guard f.isFinite, d.isFinite, abs(d) > 1e-12 else { break }
            let next = r - f / d
            guard next.isFinite, next > -0.9999 else { break }
            if abs(next - r) < 1e-9 { return next }
            r = next
        }

        // 2. Dichotomie (si Newton ne converge pas)
        var lo = -0.9999, hi = 100.0
        var fLo = npv(lo)
        let fHi = npv(hi)
        guard fLo.isFinite, fHi.isFinite, fLo * fHi < 0 else { return nil }
        for _ in 0..<300 {
            let mid = (lo + hi) / 2
            let fMid = npv(mid)
            if abs(fMid) < 1e-7 { return mid }
            if fLo * fMid < 0 { hi = mid } else { lo = mid; fLo = fMid }
        }
        return (lo + hi) / 2
    }
}

extension PortfolioViewModel {
    /// Pas de XIRR si le premier flux a moins de 30 jours : annualiser quelques jours donne des chiffres absurdes
    private static let xirrMinimumDays = 30.0

    private func normalizedTicker(_ t: String) -> String { t.trimmingCharacters(in: .whitespaces).uppercased() }

    /// Flux d'un ticker : achats, ventes et dividendes enregistrés. Sans aucun achat enregistré,
    /// on utilise la position elle-même (montant investi à la date d'achat).
    private func xirrFlows(ticker: String, position: Position?) -> [XIRR.Flow] {
        let key = normalizedTicker(ticker)
        var flows: [XIRR.Flow] = []
        var hasBuy = false
        for tx in transactions where normalizedTicker(tx.ticker) == key {
            switch tx.type {
            case .buy: flows.append(XIRR.Flow(date: tx.date, amount: -abs(tx.amountEUR))); hasBuy = true
            case .sell: flows.append(XIRR.Flow(date: tx.date, amount: abs(tx.amountEUR)))
            case .dividend: flows.append(XIRR.Flow(date: tx.date, amount: abs(tx.amountEUR)))
            default: break
            }
        }
        if !hasBuy, let position, position.investedAmountEUR > 0 {
            flows.append(XIRR.Flow(date: position.purchaseDate, amount: -position.investedAmountEUR))
        }
        if let position, position.currentValueEUR > 0 {
            flows.append(XIRR.Flow(date: Date(), amount: position.currentValueEUR))
        }
        return flows
    }

    private func longEnough(_ flows: [XIRR.Flow]) -> Bool {
        guard let first = flows.map(\.date).min() else { return false }
        return Date().timeIntervalSince(first) >= Self.xirrMinimumDays * 86_400
    }

    /// XIRR d'une position détenue (fraction : 0.12 = 12 % par an)
    func xirr(for position: Position) -> Double? {
        let flows = xirrFlows(ticker: position.ticker, position: position)
        return longEnough(flows) ? XIRR.rate(flows) : nil
    }

    /// XIRR du portefeuille (positions détenues + positions vendues, hors cash)
    var portfolioXIRR: Double? {
        let held = Dictionary(positions.map { (normalizedTicker($0.ticker), $0) }, uniquingKeysWith: { a, _ in a })
        let tickers = Set(held.keys).union(transactions.map { normalizedTicker($0.ticker) }.filter { !$0.isEmpty })
        let flows = tickers.flatMap { xirrFlows(ticker: $0, position: held[$0]) }
        return longEnough(flows) ? XIRR.rate(flows) : nil
    }
}

import SwiftUI
import Combine
import WidgetKit

// =========================================================================
// PONT APP -> WIDGETS
// L'app écrit un instantané JSON de ses données dans l'App Group partagé ;
// les widgets le lisent (et rafraîchissent eux-mêmes les cours Yahoo).
// ⚠️ La struct WidgetSnapshot existe aussi dans BlueChipWidgets/WidgetSnapshot.swift :
//    garder les deux copies identiques.
// =========================================================================

struct WidgetSnapshot: Codable, Equatable {
    struct Position: Codable, Equatable {
        var ticker: String
        var name: String
        var quantity: Double
        var currency: String
        var price: Double
        var previousClose: Double?
        var rate: Double          // conversion vers la devise préférée (prix × rate)
        var sector: String? = nil
    }
    struct Event: Codable, Equatable {
        var ticker: String
        var type: String
        var date: Date
        var hasTime: Bool
    }
    struct DividendPayer: Codable, Equatable {
        var ticker: String
        var amount: Double        // net, devise préférée
        var date: Date?           // date de versement si connue (Calendar)
    }
    struct Point: Codable, Equatable {
        var date: Date
        var value: Double
    }
    /// Dividendes nets saisis à la main, mois par mois (12 valeurs, janvier en premier)
    struct DividendYearData: Codable, Equatable {
        var year: Int
        var months: [Double]
    }
    struct WatchItem: Codable, Equatable {
        var ticker: String
        var currency: String
        var price: Double
        var previousClose: Double?
        var targetPrice: Double
    }
    struct Goal: Codable, Equatable {
        var page: String
        var title: String
        var current: Double
        var target: Double
        var kind: String          // "currency" | "percent" (valeurs × 100) | "count"
        var isLimit: Bool
    }

    var updatedAt: Date
    var currency: String
    var privacyMode: Bool
    var totalValue: Double
    var cash: Double
    var dayChange: Double?
    var dayChangePercent: Double?
    var positions: [Position]
    var ytdPerformance: Double?
    var ytdBenchmark: Double?
    var ytdCurve: [Point]
    var benchmarkCurve: [Point]
    var dividendsMonth: Double
    var dividendPayers: [DividendPayer]
    var events: [Event]
    // Ajouts (optionnels pour rester lisibles avec un ancien instantané)
    var unrealizedPL: Double? = nil
    var costBasis: Double? = nil
    var valueCurve: [Point]? = nil       // valeur du portefeuille sur 3 mois
    var dividendYears: [DividendYearData]? = nil
    var watchlist: [WatchItem]? = nil
    var goals: [Goal]? = nil

    static let appGroup = "group.com.arthur.BlueChip"
    static let key = "widget_snapshot_v1"
}

final class WidgetBridge {
    static let shared = WidgetBridge()

    private var lastData: Data? = nil
    private var lastReload = Date.distantPast
    private var pendingReload: DispatchWorkItem? = nil
    private static let reloadInterval: TimeInterval = 5
    private var cancellables: Set<AnyCancellable> = []

    /// Écoute les changements du ViewModel et de l'historique (débounce) pour garder les widgets à jour.
    func start(viewModel: PortfolioViewModel) {
        guard cancellables.isEmpty else { return }
        // throttle (et non debounce) : si le ViewModel publie sans arrêt, un debounce ne se déclenchait
        // jamais et l'historique (YTD) n'arrivait pas aux widgets. Le saut asynchrone laisse
        // la modification s'appliquer (objectWillChange est émis AVANT le changement).
        viewModel.objectWillChange
            .merge(with: PortfolioHistoryStore.shared.objectWillChange)
            .throttle(for: .seconds(2), scheduler: RunLoop.main, latest: true)
            .sink { [weak viewModel] _ in
                DispatchQueue.main.async {
                    guard let viewModel else { return }
                    WidgetBridge.shared.update(viewModel: viewModel)
                }
            }
            .store(in: &cancellables)
        // L'historique (courbe YTD) arrive en différé : mise à jour dédiée dès qu'il est calculé
        PortfolioHistoryStore.shared.$history
            .compactMap { $0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak viewModel] _ in
                guard let viewModel else { return }
                WidgetBridge.shared.update(viewModel: viewModel)
            }
            .store(in: &cancellables)
        update(viewModel: viewModel)
    }

    func update(viewModel vm: PortfolioViewModel) {
        guard !vm.positions.isEmpty || vm.currentTotalCapital > 0 else { return }
        let snapshot = makeSnapshot(vm)
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        // On compare sans la date de mise à jour pour ne recharger les widgets que si quelque chose a changé
        var comparable = snapshot; comparable.updatedAt = .distantPast
        let comparableData = try? JSONEncoder().encode(comparable)
        guard comparableData != lastData else { return }
        lastData = comparableData
        // Fichier dans le conteneur partagé (le plus fiable entre processus) + UserDefaults du groupe en secours
        if let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: WidgetSnapshot.appGroup) {
            try? data.write(to: dir.appendingPathComponent("widget_snapshot.json"), options: .atomic)
        } else {
            print("⚠️ WidgetBridge: App Group \(WidgetSnapshot.appGroup) unavailable (check Signing & Capabilities)")
        }
        UserDefaults(suiteName: WidgetSnapshot.appGroup)?.set(data, forKey: WidgetSnapshot.key)
        // Rechargement au plus toutes les 5 s (l'app au premier plan ne consomme pas le budget WidgetKit).
        // Si on est dans cette fenêtre, le rechargement est reporté (et non abandonné).
        let elapsed = Date().timeIntervalSince(lastReload)
        if elapsed > Self.reloadInterval {
            pendingReload?.cancel(); pendingReload = nil
            lastReload = Date()
            WidgetCenter.shared.reloadAllTimelines()
        } else if pendingReload == nil {
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    self?.pendingReload = nil
                    self?.lastReload = Date()
                    WidgetCenter.shared.reloadAllTimelines()
                }
            }
            pendingReload = work
            DispatchQueue.main.asyncAfter(deadline: .now() + (Self.reloadInterval - elapsed) + 0.5, execute: work)
        }
    }

    private func makeSnapshot(_ vm: PortfolioViewModel) -> WidgetSnapshot {
        let cal = Calendar.current
        let now = Date()
        let month = cal.component(.month, from: now)
        let tax = max(0, 1 - vm.dividendTaxRate / 100)

        let positions = vm.positions.map { p in
            WidgetSnapshot.Position(ticker: p.ticker, name: p.companyName, quantity: p.quantity, currency: p.currency,
                                    price: p.currentPrice, previousClose: vm.previousCloseByTicker[p.ticker], rate: p.conversionRate,
                                    sector: p.sector.isEmpty ? nil : p.sector)
        }

        // YTD (time-weighted) + S&P 500, rebasés à 100 au 1er janvier
        var ytdCurve: [WidgetSnapshot.Point] = []
        var benchCurve: [WidgetSnapshot.Point] = []
        var ytd: Double? = nil, ytdBench: Double? = nil
        if let history = PortfolioHistoryStore.shared.history,
           let jan1 = cal.date(from: cal.dateComponents([.year], from: now)) {
            let perf = history.performance
            if let base = perf.last(where: { $0.date < jan1 }) ?? perf.first, base.close > 0 {
                ytdCurve = perf.filter { $0.date >= jan1 }.map { .init(date: $0.date, value: $0.close / base.close * 100) }
                if let last = perf.last { ytd = last.close / base.close - 1 }
            }
            let bench = history.benchmark
            if let base = bench.last(where: { $0.date < jan1 }) ?? bench.first, base.close > 0 {
                benchCurve = bench.filter { $0.date >= jan1 }.map { .init(date: $0.date, value: $0.close / base.close * 100) }
                if let last = bench.last { ytdBench = last.close / base.close - 1 }
            }
        }

        // Dividendes nets attendus ce mois-ci, par titre
        let monthEvents = vm.calendarEvents.filter { $0.type == .dividend && cal.isDate($0.date, equalTo: now, toGranularity: .month) }
        let payers = vm.positions.filter { $0.dividendMonths.contains(month) }.map { p in
            WidgetSnapshot.DividendPayer(ticker: p.ticker,
                                         amount: p.totalDividendEUR / Double(max(1, p.dividendMonths.count)) * tax,
                                         date: monthEvents.first { $0.ticker.uppercased() == p.ticker.uppercased() }?.date)
        }.sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }

        let start = cal.startOfDay(for: now)
        let events = vm.calendarEvents
            .filter { $0.date >= start && $0.date < start.addingTimeInterval(60 * 86_400) }
            .sorted { $0.date < $1.date }
            .prefix(12)
            .map { WidgetSnapshot.Event(ticker: $0.ticker, type: $0.type.rawValue, date: $0.date, hasTime: $0.hasTime) }

        // Valeur du portefeuille sur 3 mois (allégée à ~90 points)
        var valueCurve: [WidgetSnapshot.Point]? = nil
        if let values = PortfolioHistoryStore.shared.history?.values,
           let start = cal.date(byAdding: .month, value: -3, to: now) {
            let recent = values.filter { $0.date >= start }
            if recent.count > 1 { valueCurve = overviewDownsample(recent, limit: 90).map { .init(date: $0.date, value: $0.close) } }
        }

        // Dividendes nets mois par mois (année en cours + précédente)
        let year = cal.component(.year, from: now)
        let divYears = vm.dividendYears.filter { $0.year >= year - 1 }.sorted { $0.year < $1.year }.map {
            WidgetSnapshot.DividendYearData(year: $0.year, months: [$0.jan, $0.feb, $0.mar, $0.apr, $0.may, $0.jun, $0.jul, $0.aug, $0.sep, $0.oct, $0.nov, $0.dec])
        }

        let watch = vm.watchlistItems.map {
            WidgetSnapshot.WatchItem(ticker: $0.ticker, currency: $0.currency, price: $0.currentPrice,
                                     previousClose: vm.previousCloseByTicker[$0.ticker], targetPrice: $0.targetPrice)
        }

        let goals = vm.goalSummaries.map {
            WidgetSnapshot.Goal(page: $0.page, title: $0.title, current: $0.current, target: $0.target, kind: $0.kindKey, isLimit: $0.isLimit)
        }

        let daily = vm.dailyChange
        var snap = WidgetSnapshot(
            updatedAt: now, currency: vm.preferredCurrency,
            privacyMode: UserDefaults.standard.bool(forKey: "privacyMode"),
            totalValue: vm.currentTotalCapital, cash: vm.availableCash,
            dayChange: daily?.value, dayChangePercent: daily?.percent,
            positions: positions, ytdPerformance: ytd, ytdBenchmark: ytdBench,
            ytdCurve: ytdCurve, benchmarkCurve: benchCurve,
            dividendsMonth: payers.reduce(0) { $0 + $1.amount }, dividendPayers: payers,
            events: Array(events))
        snap.unrealizedPL = vm.totalROIValue
        snap.costBasis = vm.positionsInvestedSum
        snap.valueCurve = valueCurve
        snap.dividendYears = divYears
        snap.watchlist = watch
        snap.goals = goals
        return snap
    }
}

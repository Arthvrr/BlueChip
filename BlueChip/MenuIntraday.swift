import SwiftUI
import Charts
import Combine

// =========================================================================
// MENU BAR EXTRA : indices du jour
// =========================================================================

struct MenuIntradayPoint: Identifiable {
    let date: Date
    let pct: Double
    var id: Date { date }
}

struct MenuIndexQuote: Identifiable {
    let name: String
    let pct: Double?
    var id: String { name }
}

final class MenuIntradayStore: ObservableObject {
    static let shared = MenuIntradayStore()

    @Published var points: [MenuIntradayPoint] = []
    @Published var sessionStart: Date? = nil
    @Published var sessionEnd: Date? = nil
    @Published var indices: [MenuIndexQuote] = []
    @Published var isLoading = false

    private var lastFetch: Date? = nil
    private let service = StockDetailService()

    /// Oublie la courbe du jour (changement de portefeuille) pour la recharger à la prochaine ouverture
    func reset() {
        points = []
        lastFetch = nil
    }

    static let indexList: [(symbol: String, name: String)] = [
        ("^GSPC", "S&P 500"), ("^IXIC", "Nasdaq"), ("URTH", "MSCI World"), ("^STOXX50E", "Euro Stoxx 50")
    ]

    /// Ouverture / clôture de la séance US (9h30–16h, heure de New York) pour le jour donné
    static func usSession(containing date: Date) -> (open: Date, close: Date)? {
        guard let ny = TimeZone(identifier: "America/New_York") else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = ny
        let day = cal.startOfDay(for: date)
        guard let open = cal.date(bySettingHour: 9, minute: 30, second: 0, of: day),
              let close = cal.date(bySettingHour: 16, minute: 0, second: 0, of: day) else { return nil }
        return (open, close)
    }

    func refresh(viewModel: PortfolioViewModel, force: Bool = false) async {
        if !force, let last = lastFetch, Date().timeIntervalSince(last) < 180 { return }
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        lastFetch = Date()

        // 1. Indices du jour (le S&P 500 sert aussi de référence pour la séance US)
        var quotes: [MenuIndexQuote] = []
        for idx in Self.indexList {
            let r = await service.fetchChart(ticker: idx.symbol, params: "range=1d", interval: "5m")
            var pct: Double? = nil
            if let r, let prev = r.info.previousClose, prev > 0, r.info.price > 0 { pct = r.info.price / prev - 1 }
            quotes.append(MenuIndexQuote(name: idx.name, pct: pct))
        }
        indices = quotes

    }
}

// MARK: - Vue : indices du jour

struct MenuIndicesRow: View {
    @ObservedObject var store: MenuIntradayStore
    let privacyMode: Bool

    var body: some View {
        if !store.indices.isEmpty {
            HStack(spacing: 4) {
                ForEach(store.indices) { q in
                    let color: Color = (q.pct ?? 0) >= 0 ? .green : .red
                    VStack(spacing: 1) {
                        Text(q.name).font(.system(size: 8, weight: .medium)).foregroundColor(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                        Text(q.pct.map { $0.formatted(.percent.precision(.fractionLength(2)).sign(strategy: .always())) } ?? "—")
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundColor(q.pct == nil ? .secondary : color)
                            .blur(radius: privacyMode ? 4 : 0)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 8).fill((q.pct == nil ? Color.primary : color).opacity(0.08)))
                }
            }
        }
    }
}

import SwiftUI
import Combine

// =========================================================================
// STOCK DETAIL : routeur d'ouverture + service Yahoo (historique & infos marché)
// =========================================================================

struct StockDetailTicker: Identifiable, Equatable {
    let ticker: String
    var id: String { ticker }
}

/// Ouvre la fiche d'une action depuis n'importe où (recherche globale, tableaux…)
final class StockDetailRouter: ObservableObject {
    static let shared = StockDetailRouter()
    @Published var selected: StockDetailTicker? = nil

    func open(_ ticker: String, delay: Double = 0) {
        let clean = ticker.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !clean.isEmpty else { return }
        if delay > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self.selected = StockDetailTicker(ticker: clean) }
        } else {
            selected = StockDetailTicker(ticker: clean)
        }
    }
}

// MARK: - Ticker cliquable (ouvre la fiche Stock Detail)

struct StockDetailLinkModifier: ViewModifier {
    let ticker: String
    @State private var hovering = false

    @ViewBuilder
    func body(content: Content) -> some View {
        let clean = ticker.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty {
            content
        } else {
            content
                .underline(hovering)
                .onHover { inside in
                    hovering = inside
                    if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                }
                .onTapGesture { StockDetailRouter.shared.open(clean) }
                .help("Open \(clean) details")
        }
    }
}

extension View {
    /// Rend un ticker cliquable : un clic ouvre la fiche Stock Detail.
    func stockDetailLink(_ ticker: String) -> some View {
        modifier(StockDetailLinkModifier(ticker: ticker))
    }
}

// MARK: - Périodes du graphe

enum StockChartRange: String, CaseIterable, Identifiable {
    case d1 = "1D", w1 = "1W", m1 = "1M", m3 = "3M", ytd = "YTD", y1 = "1Y", y3 = "3Y", y5 = "5Y", all = "ALL", custom = "Custom"
    var id: String { rawValue }

    var isIntraday: Bool { self == .d1 || self == .w1 }

    /// Paramètres Yahoo (range ou period1/period2) + intervalle
    func query(customStart: Date, customEnd: Date) -> (params: String, interval: String) {
        let now = Date()
        func period(_ start: Date, _ end: Date = now) -> String {
            "period1=\(Int(start.timeIntervalSince1970))&period2=\(Int(end.timeIntervalSince1970))"
        }
        switch self {
        case .d1: return ("range=1d", "5m")
        case .w1: return ("range=5d", "15m")
        case .m1: return ("range=1mo", "60m")
        case .m3: return ("range=3mo", "1d")
        case .ytd: return ("range=ytd", "1d")
        case .y1: return ("range=1y", "1d")
        case .y3: return (period(Calendar.current.date(byAdding: .year, value: -3, to: now) ?? now), "1d")
        case .y5: return ("range=5y", "1wk")
        case .all: return ("range=max", "1mo")
        case .custom:
            let start = min(customStart, customEnd), end = max(customStart, customEnd)
            let days = end.timeIntervalSince(start) / 86_400
            let recent = now.timeIntervalSince(start) < 55 * 86_400 // l'intraday Yahoo ne remonte qu'à ~60 jours
            let interval: String
            if days <= 2 && recent { interval = "5m" }
            else if days <= 10 && recent { interval = "30m" }
            else if days <= 3 * 365 { interval = "1d" }
            else if days <= 10 * 365 { interval = "1wk" }
            else { interval = "1mo" }
            // period2 inclut toute la journée de fin
            let endOfDay = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: end)) ?? end
            return (period(start, min(endOfDay, now)), interval)
        }
    }
}

// MARK: - Données

struct StockPricePoint: Identifiable, Equatable {
    let date: Date
    let close: Double
    var id: Date { date }
}

struct StockDividendPoint: Identifiable {
    let date: Date
    let amount: Double
    var id: Date { date }
}

struct StockMarketInfo {
    var name: String = ""
    var exchange: String = ""
    var currency: String = ""
    var price: Double = 0
    var previousClose: Double? = nil
    var dayHigh: Double? = nil
    var dayLow: Double? = nil
    var week52High: Double? = nil
    var week52Low: Double? = nil
    var volume: Double? = nil
    var instrumentType: String = ""
}

struct StockChartResponse {
    var info: StockMarketInfo
    var points: [StockPricePoint]
    var dividends: [StockDividendPoint]
}

// MARK: - Service

final class StockDetailService {
    private func request(_ url: URL) -> URLRequest {
        var r = URLRequest(url: url)
        r.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
        r.timeoutInterval = 20
        return r
    }

    func fetchChart(ticker: String, params: String, interval: String) async -> StockChartResponse? {
        guard let encoded = ticker.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(encoded)?\(params)&interval=\(interval)&events=div&includePrePost=false")
        else { return nil }
        do {
            let (data, response) = try await URLSession.shared.data(for: request(url))
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                debugLog("Yahoo chart HTTP \(http.statusCode) for \(ticker)")
                return nil
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let chart = json["chart"] as? [String: Any],
                  let result = (chart["result"] as? [[String: Any]])?.first,
                  let meta = result["meta"] as? [String: Any] else { return nil }

            func num(_ key: String) -> Double? { (meta[key] as? NSNumber)?.doubleValue }
            var info = StockMarketInfo()
            info.name = (meta["longName"] as? String) ?? (meta["shortName"] as? String) ?? ""
            info.exchange = (meta["fullExchangeName"] as? String) ?? (meta["exchangeName"] as? String) ?? ""
            info.currency = meta["currency"] as? String ?? ""
            info.price = num("regularMarketPrice") ?? 0
            info.previousClose = num("previousClose") ?? num("chartPreviousClose")
            info.dayHigh = num("regularMarketDayHigh")
            info.dayLow = num("regularMarketDayLow")
            info.week52High = num("fiftyTwoWeekHigh")
            info.week52Low = num("fiftyTwoWeekLow")
            info.volume = num("regularMarketVolume")
            info.instrumentType = meta["instrumentType"] as? String ?? ""

            var points: [StockPricePoint] = []
            if let timestamps = result["timestamp"] as? [NSNumber],
               let indicators = result["indicators"] as? [String: Any],
               let closes = (indicators["quote"] as? [[String: Any]])?.first?["close"] as? [Any] {
                for (ts, raw) in zip(timestamps, closes) {
                    guard let v = (raw as? NSNumber)?.doubleValue, v > 0 else { continue }
                    points.append(StockPricePoint(date: Date(timeIntervalSince1970: ts.doubleValue), close: v))
                }
            }

            var dividends: [StockDividendPoint] = []
            if let events = result["events"] as? [String: Any],
               let divs = events["dividends"] as? [String: Any] {
                for (_, value) in divs {
                    guard let d = value as? [String: Any],
                          let amount = (d["amount"] as? NSNumber)?.doubleValue,
                          let date = (d["date"] as? NSNumber)?.doubleValue else { continue }
                    dividends.append(StockDividendPoint(date: Date(timeIntervalSince1970: date), amount: amount))
                }
            }
            return StockChartResponse(info: info, points: points.sorted { $0.date < $1.date },
                                      dividends: dividends.sorted { $0.date < $1.date })
        } catch {
            debugLog("Yahoo chart error (\(ticker)): \(error.localizedDescription)")
            return nil
        }
    }
}

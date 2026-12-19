import Foundation

// =========================================================================
// Instantané partagé app -> widgets (App Group "group.com.arthur.BlueChip").
// ⚠️ Copie de la struct définie dans BlueChip/WidgetBridge.swift : garder les deux identiques.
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

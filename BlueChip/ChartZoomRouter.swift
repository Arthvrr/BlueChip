import SwiftUI
import Combine

// =========================================================================
// MARK: - ROUTAGE RECHERCHE -> GRAPHIQUE EN MODE ZOOM
// =========================================================================
// Quand on choisit un graphique dans la recherche globale (Cmd+F), on change d'onglet
// puis la page concernée ouvre ce graphique en plein écran (sa sheet "chartToZoom").

struct ChartZoomRequest {
    let tab: AppTab
    let chartID: String   // rawValue du case de l'enum *ChartZoomType de la page
    let token = UUID()    // rend chaque demande unique (même graphique demandé deux fois)
}

final class ChartZoomRouter: ObservableObject {
    static let shared = ChartZoomRouter()
    
    @Published var pending: ChartZoomRequest? = nil
    
    /// Titre affiché dans la recherche -> case de l'enum de zoom, par onglet.
    /// (Un même titre peut exister sur deux onglets, ex: "Stock Radar Profiles".)
    private let chartIDs: [AppTab: [String: String]] = [
        .composition: [
            "Weight by Position": "positions",
            "Geographic Exposure": "countries",
            "Sector Allocation": "sectors",
            "Market Cap Allocation": "marketCaps",
            "Asset Classes": "assetClasses",
            "Performance by Asset Class": "assetClassPerformance",
            "Concentration": "concentration",
            "Position Size Distribution": "weightDistribution",
            "Currency Exposure": "currencies",
            "Estimated Asset Correlation": "correlation",
            "Avg Cost vs Current Price": "priceCompare",
            "Return on Investment (P/L)": "roiCombo",
            "Portfolio Weight vs Unrealized Performance": "scatter",
            "Capital Status (Profit vs Underwater)": "capitalStatus",
            "Performance Heatmap": "heatmap",
            "Daily P/L by Holding Period": "dailyRoi"
        ],
        .fundamentals: [
            "Quality Score Comparison": "totalScore",
            "Score Composition Profile": "scoreComposition",
            "Quality Matrix (Score vs Weight)": "qualityMatrix",
            "Stock Quality by Segment (%)": "lineChart",
            "Weighted Portfolio Scorecard": "polarChart",
            "Stock Radar Profiles": "radarChart"
        ],
        .growth: [
            "Cash vs Stocks": "cashVsStocks",
            "Value Source": "capitalVsGains",
            "Gains Source": "gainsProvenance",
            "Annual Returns": "annualReturnsCombo",
            "Invested vs Portfolio Value": "investedVsValue",
            "Wealth Accumulation Waterfall": "wealthWaterfall",
            "MoIC Trend (Money on Money)": "momMultiple",
            "The Tipping Point (Effort vs Market) • Growth": "tippingPoint",
            "The Compounding Stack (100%)": "compoundingPie"
        ],
        .dividends: [
            "Expected Monthly Income (Net vs Gross)": "expectedMonthly",
            "Current Stock Yield (by Ticker)": "stockYield",
            "Spreadsheet: Received This Year": "monthly",
            "Spreadsheet: Annual Received History": "yearly",
            "Total Dividends by Position": "totalDividends",
            "Yield On Cost (YOC)": "yoc",
            "All-Time Dividend History & Trend": "allTimeHistory",
            "Dividend Calendar Heatmap": "heatmap",
            "Cumulative Monthly Seasonality": "seasonality",
            "Dividend Growth Rate (YoY DGR)": "dgr"
        ],
        .valuation: [
            "Price vs Analyst Consensus": "priceComparison",
            "Historical PE Valuation Gauge": "peBullet",
            "Yield Barometer (Earnings vs Cash)": "yieldBarometer",
            "Quality Matrix (Cash vs Accounting)": "cashMatrix",
            "PEG Ratio Matrix (Price vs Growth)": "pegScatter",
            "Portfolio Discount Heatmap": "valuationHeatmap",
            "Current vs Target Price": "targetPriceLine",
            "Valuation Range Distribution": "valuationDistribution"
        ],
        .projection: [
            "Portfolio Capital Growth": "capitalProjection",
            "Annual Dividend Income Growth": "dividendProjection",
            "Total Cumulative Dividends Collected": "cumulativeDividends",
            "Projected Yield On Cost (YOC)": "projectedYOC"
        ],
        .simulation: [
            "Current Weight by Position": "currentPositions",
            "Simulated Weight by Position": "simulatedPositions",
            "Current Sector Allocation": "currentSectors",
            "Simulated Sector Allocation": "simulatedSectors",
            "Total Value Comparison": "totalValueCompare",
            "Portfolio Yield Impact": "yieldImpact",
            "Simulated Cash Investments": "cashAllocation",
            "Simulated Dividends by Position": "simulatedDividends"
        ],
        .watchlist: [
            "Valuation & Target Prices Comparison": "priceComparison",
            "PE Valuation (Current vs Fwd vs 10Y)": "peComparison",
            "PEG Ratio (PEG < 1.0 = Undervalued)": "pegComparison",
            "Potential Upside % (Target vs Fair Price)": "potentialUpside",
            "Analyzed Stock vs Portfolio Avg": "labScore",
            "Stock Radar Profiles": "labRadar"
        ],
        .exposure: [
            "Weighted Portfolio Exposure (USA vs ROW)": "donutExposure",
            "Detailed Geographic Breakdown by Stock": "stackedBarExposure",
            "Global Exposure Heatmap (Treemap)": "geographicTreemap",
            "Sector × Geography Risk Matrix": "sectorRegionMatrix"
        ],
        .transactions: [
            "Transactions per Year": "annualCount",
            "Summary by Type": "typeSummary",
            "Buys over Time": "buysOverTime",
            "Fees & Taxes Breakdown": "taxBreakdown",
            "Deployed Capital Allocation": "capitalAllocation",
            "Days Held per Asset": "holdingPeriod",
            "Trade Balance (Buys vs Sells)": "tradeBalance",
            "Cumulative Capital Injected": "cumulativeCapital",
            "Tax Drag Index (Fees / Volume)": "taxDrag",
            "Activity Heatmap": "activityHeatmap"
        ],
        .benchmark: [
            "Annual Return (%)": "annualBars",
            "10,000 Simulated Growth": "growth10k" // titre préfixé par le symbole de devise
        ],
        .wealth: [
            "Assets Allocation (Macro)": "allocation",
            "Return on Investment (ROI % by Asset)": "roi"
        ]
    ]
    
    /// Ouvre le graphique correspondant à un résultat de recherche. Renvoie false si ce n'est pas un graphique connu.
    @discardableResult
    func requestZoom(tab: AppTab, title: String) -> Bool {
        guard let map = chartIDs[tab] else { return false }
        let chartID = map[title] ?? map.first(where: { title.hasSuffix($0.key) })?.value
        guard let chartID else { return false }
        
        // Petit délai : laisse la recherche se fermer et l'onglet s'afficher avant d'ouvrir la sheet de zoom
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            self.pending = ChartZoomRequest(tab: tab, chartID: chartID)
        }
        return true
    }
}

extension View {
    /// À placer juste avant `.sheet(item: $chartToZoom)` : ouvre le zoom demandé depuis la recherche.
    func chartZoomRoute<Zoom: RawRepresentable>(tab: AppTab, zoom: Binding<Zoom?>) -> some View where Zoom.RawValue == String {
        onReceive(ChartZoomRouter.shared.$pending) { request in
            guard let request, request.tab == tab, let target = Zoom(rawValue: request.chartID) else { return }
            DispatchQueue.main.async {
                ChartZoomRouter.shared.pending = nil
                zoom.wrappedValue = target
            }
        }
    }
}

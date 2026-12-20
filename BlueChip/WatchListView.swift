import SwiftUI
import SwiftData
import Charts
import Combine // <-- CORRECTION : Requis pour objectWillChange.send()

// =========================================================================
// MARK: - WATCHLIST DATA MODEL
// =========================================================================

@Model final class WatchlistItem: Identifiable {
    @Attribute(.unique) var id: UUID
    var ticker: String
    var currentPrice: Double
    var targetPrice: Double
    var currentPE: Double
    var forwardPE: Double
    var historicalPE10Y: Double
    var guruFocusPrice: Double
    var tipRanksPrice: Double
    var peg: Double
    var currency: String
    var note: String
    
    var fundamentalValues: [String: Double]?
    
    init(id: UUID = UUID(), ticker: String, currentPrice: Double, targetPrice: Double, currentPE: Double, forwardPE: Double, historicalPE10Y: Double, guruFocusPrice: Double, tipRanksPrice: Double, peg: Double, currency: String, note: String = "", fundamentalValues: [String: Double]? = nil) {
        self.id = id
        self.ticker = ticker
        self.currentPrice = currentPrice
        self.targetPrice = targetPrice
        self.currentPE = currentPE
        self.forwardPE = forwardPE
        self.historicalPE10Y = historicalPE10Y
        self.guruFocusPrice = guruFocusPrice
        self.tipRanksPrice = tipRanksPrice
        self.peg = peg
        self.currency = currency
        self.note = note
        self.fundamentalValues = fundamentalValues
    }
    
    func fairPrice(marginOfSafety: Double) -> Double {
        let avgValuation = (guruFocusPrice + tipRanksPrice) / 2.0
        return avgValuation * (1.0 - (marginOfSafety / 100.0))
    }
    
    @Transient var targetUpsidePercent: Double {
        guard currentPrice > 0 else { return 0 }
        return (targetPrice - currentPrice) / currentPrice
    }
    
    func fairPriceUpsidePercent(marginOfSafety: Double) -> Double {
        guard currentPrice > 0 else { return 0 }
        let fp = fairPrice(marginOfSafety: marginOfSafety)
        return (fp - currentPrice) / currentPrice
    }
}

enum WatchListChartZoomType: String, Identifiable {
    case priceComparison, peComparison, pegComparison, potentialUpside, labScore, labRadar
    var id: String { self.rawValue }
}

enum WatchListSortColumn {
    case ticker, current, target, fairPrice, peAct, peFwd, pe10Y, peg, upside
}

// =========================================================================
// MARK: - COMPOSANT RÉUTILISABLE POUR LES LIENS
// =========================================================================

struct DataSourceLinkButton: View {
    let template: String
    let ticker: String
    
    var body: some View {
        if !template.isEmpty && !ticker.isEmpty {
            let urlString = template.replacingOccurrences(of: "{ticker}", with: ticker)
            if let url = URL(string: urlString) {
                HStack(spacing: 6) {
                    Link(destination: url) {
                        Image(systemName: "safari").foregroundColor(.blue)
                    }.help("Open link in Safari")
                    
                    Button(action: {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(url.absoluteString, forType: .string)
                    }) {
                        Image(systemName: "doc.on.clipboard").foregroundColor(.blue)
                    }
                    .buttonStyle(.plain)
                    .help("Copy link to clipboard")
                }
                .padding(.leading, 8)
            }
        }
    }
}

// =========================================================================
// MARK: - MAIN WATCHLIST VIEW
// =========================================================================

struct WatchListView: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    @Environment(\.modelContext) private var context
    
    @AppStorage("watchlist_marginOfSafety") private var marginOfSafety: Double = 10.0

    @State private var searchText: String = ""
    @State private var showAddSheet: Bool = false
    @State private var editingItem: WatchlistItem? = nil
    @State private var chartToZoom: WatchListChartZoomType? = nil
    @State private var isRefreshingPrices: Bool = false
    
    @State private var labSelectedItemID: UUID? = nil

    var filteredItems: [WatchlistItem] {
        if searchText.isEmpty { return viewModel.watchlistItems }
        return viewModel.watchlistItems.filter { $0.ticker.localizedCaseInsensitiveContains(searchText) || $0.note.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: 24) {
                
                WatchListDashboardSection(
                    items: viewModel.watchlistItems,
                    marginOfSafety: marginOfSafety,
                    privacyMode: $privacyMode
                )
                
                WatchListControlsSection(
                    marginOfSafety: $marginOfSafety,
                    searchText: $searchText,
                    isRefreshing: $isRefreshingPrices,
                    onAdd: { showAddSheet = true },
                    onRefresh: { refreshPrices() }
                )
                
                WatchListTableSection(
                    items: filteredItems,
                    marginOfSafety: marginOfSafety,
                    privacyMode: $privacyMode,
                    onEdit: { editingItem = $0 },
                    onDelete: { id in
                        if let itemToDelete = viewModel.watchlistItems.first(where: { $0.id == id }) {
                            context.delete(itemToDelete)
                            viewModel.watchlistItems.removeAll { $0.id == id }
                        }
                    }
                )
                
                WatchListChartsSection(
                    viewModel: viewModel,
                    items: viewModel.watchlistItems,
                    marginOfSafety: marginOfSafety,
                    privacyMode: $privacyMode,
                    chartToZoom: $chartToZoom
                )
                
                WatchlistQualityLabSection(
                    viewModel: viewModel,
                    selectedItemID: $labSelectedItemID,
                    chartToZoom: $chartToZoom,
                    privacyMode: $privacyMode
                )
            }
            .padding()
        }
        .rememberScroll(tab: .watchlist)
        .sheet(isPresented: $showAddSheet) {
            AddEditWatchListItemView(viewModel: viewModel, item: nil)
        }
        .sheet(item: $editingItem) { item in
            AddEditWatchListItemView(viewModel: viewModel, item: item)
        }
        .chartZoomRoute(tab: .watchlist, zoom: $chartToZoom)
        .sheet(item: $chartToZoom) { type in
            WatchListFullScreenChartView(
                zoomType: type,
                items: viewModel.watchlistItems,
                marginOfSafety: marginOfSafety,
                privacyMode: $privacyMode,
                viewModel: viewModel,
                labSelectedItemID: $labSelectedItemID
            )
        }
    }
    
    func refreshPrices() {
        isRefreshingPrices = true
        Task {
            let service = YahooFinanceService()
            for idx in viewModel.watchlistItems.indices {
                if let data = await service.fetchStockData(for: viewModel.watchlistItems[idx].ticker) {
                    await MainActor.run {
                        viewModel.watchlistItems[idx].currentPrice = data.price
                        viewModel.watchlistItems[idx].currency = data.currency
                    }
                }
            }
            await MainActor.run { isRefreshingPrices = false }
        }
    }
}

// =========================================================================
// MARK: - DASHBOARD SYNTHÈSE
// =========================================================================

struct WatchListDashboardSection: View {
    let items: [WatchlistItem]
    let marginOfSafety: Double
    @Binding var privacyMode: Bool
    
    var totalCount: Int { items.count }
    var undervaluedCount: Int { items.filter { $0.currentPrice < $0.fairPrice(marginOfSafety: marginOfSafety) }.count }
    var avgUpsideToTarget: Double { guard !items.isEmpty else { return 0 }; return items.reduce(0.0) { $0 + $1.targetUpsidePercent } / Double(items.count) }
    var avgPEG: Double { guard !items.isEmpty else { return 0 }; return items.reduce(0.0) { $0 + $1.peg } / Double(items.count) }
    var avgCurrentPE: Double { guard !items.isEmpty else { return 0 }; return items.reduce(0.0) { $0 + $1.currentPE } / Double(items.count) }
    var avgForwardPE: Double { guard !items.isEmpty else { return 0 }; return items.reduce(0.0) { $0 + $1.forwardPE } / Double(items.count) }
    var bargainPEGCount: Int { items.filter { $0.peg > 0 && $0.peg <= 1.0 }.count }
    
    var topPickTicker: String {
        guard !items.isEmpty else { return "-" }
        if let topStock = items.max(by: { $0.fairPriceUpsidePercent(marginOfSafety: marginOfSafety) < $1.fairPriceUpsidePercent(marginOfSafety: marginOfSafety) }) {
            return topStock.ticker
        }
        return "-"
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 16) {
                DashboardCard(title: "Watchlist Companies", value: "\(totalCount)", titleIcon: nil, privacyMode: $privacyMode, explanation: "Number of companies you are watching but do not own.", details: [])
                DashboardCard(title: "Undervalued (Fair Price)", value: "\(undervaluedCount) / \(totalCount)", titleIcon: nil, privacyMode: $privacyMode, explanation: "Watched companies trading below their fair price: average of GuruFocus and TipRanks estimates, minus your \(Int(marginOfSafety))% margin of safety.", details: items.filter { $0.currentPrice < $0.fairPrice(marginOfSafety: marginOfSafety) }.map { HeaderCardDetail(label: $0.ticker, value: hzPct($0.fairPriceUpsidePercent(marginOfSafety: marginOfSafety), signed: true, decimals: 1)) })
                DashboardCard(title: "Avg. Target Upside", value: avgUpsideToTarget.formatted(.percent.precision(.fractionLength(1)).sign(strategy: .always())), titleIcon: nil, privacyMode: $privacyMode, explanation: "Average distance between current price and your target price across the watchlist.", details: items.sorted { $0.targetUpsidePercent > $1.targetUpsidePercent }.prefix(6).map { HeaderCardDetail(label: $0.ticker, value: hzPct($0.targetUpsidePercent, signed: true, decimals: 1)) })
                DashboardCard(title: "Avg. Watchlist PEG", value: avgPEG.formatted(.number.precision(.fractionLength(2))), titleIcon: nil, privacyMode: $privacyMode, explanation: "Average PEG ratio (PE ÷ expected earnings growth) of watched companies. Around 1 or below is often seen as fairly priced for its growth.", details: items.filter { $0.peg > 0 }.sorted { $0.peg < $1.peg }.prefix(6).map { HeaderCardDetail(label: $0.ticker, value: $0.peg.formatted(.number.precision(.fractionLength(2)))) })
            }
            HStack(spacing: 16) {
                DashboardCard(title: "Avg. Current PE", value: avgCurrentPE > 0 ? avgCurrentPE.formatted(.number.precision(.fractionLength(1))) + "x" : "0", titleIcon: nil, privacyMode: $privacyMode, explanation: "Simple average of the trailing PE ratios of watched companies.", details: items.filter { $0.currentPE > 0 }.sorted { $0.currentPE < $1.currentPE }.prefix(6).map { HeaderCardDetail(label: $0.ticker, value: $0.currentPE.formatted(.number.precision(.fractionLength(1))) + "x") })
                DashboardCard(title: "Avg. Forward PE", value: avgForwardPE > 0 ? avgForwardPE.formatted(.number.precision(.fractionLength(1))) + "x" : "0", titleIcon: nil, privacyMode: $privacyMode, explanation: "Average PE based on next year's expected earnings. Lower than the current PE means earnings are expected to grow.", details: [HeaderCardDetail(label: "Avg. current PE", value: avgCurrentPE.formatted(.number.precision(.fractionLength(1))) + "x"), HeaderCardDetail(label: "Avg. forward PE", value: avgForwardPE.formatted(.number.precision(.fractionLength(1))) + "x", isTotal: true)])
                DashboardCard(title: "PEG ≤ 1.0 (Bargains)", value: "\(bargainPEGCount)", titleIcon: nil, privacyMode: $privacyMode, explanation: "Companies whose PEG is 1 or lower: their valuation looks cheap relative to their expected growth.", details: items.filter { $0.peg > 0 && $0.peg <= 1.0 }.map { HeaderCardDetail(label: $0.ticker, value: $0.peg.formatted(.number.precision(.fractionLength(2)))) })
                DashboardCard(title: "Top Pick (Fair Price)", value: topPickTicker, titleIcon: nil, privacyMode: $privacyMode, explanation: "The watched company with the biggest upside to its fair price.", details: items.sorted { $0.fairPriceUpsidePercent(marginOfSafety: marginOfSafety) > $1.fairPriceUpsidePercent(marginOfSafety: marginOfSafety) }.prefix(5).map { HeaderCardDetail(label: $0.ticker, value: hzPct($0.fairPriceUpsidePercent(marginOfSafety: marginOfSafety), signed: true, decimals: 1)) })
            }
        }
    }
}

// =========================================================================
// MARK: - PANNEAU DE CONTRÔLE
// =========================================================================

struct WatchListControlsSection: View {
    @Binding var marginOfSafety: Double
    @Binding var searchText: String
    @Binding var isRefreshing: Bool
    let onAdd: () -> Void
    let onRefresh: () -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Margin of Safety:").fontWeight(.semibold)
                        Text("\(Int(marginOfSafety))%").font(.title3).fontWeight(.bold).foregroundColor(.orange)
                        Spacer()
                    }
                    Slider(value: $marginOfSafety, in: 0...50, step: 1).tint(.orange)
                }.frame(maxWidth: .infinity)
                
                Divider().frame(height: 40)
                
                HStack(spacing: 12) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                        TextField("Search ticker, note…", text: $searchText).textFieldStyle(.plain).frame(width: 150)
                    }.padding(6).background(Color(NSColor.windowBackgroundColor)).cornerRadius(8)
                    
                    Button(action: onAdd) { Label("Add Stock", systemImage: "plus") }.buttonStyle(.borderedProminent)
                }
            }
        }.padding().background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

// =========================================================================
// MARK: - TABLEAU DES ACTIONS (AVEC TRI INTERACTIF ET HAUTEUR DYNAMIQUE)
// =========================================================================

struct WatchListTableSection: View {
    let items: [WatchlistItem]
    let marginOfSafety: Double
    @Binding var privacyMode: Bool
    let onEdit: (WatchlistItem) -> Void
    let onDelete: (UUID) -> Void
    
    @State private var sortColumn: WatchListSortColumn = .ticker
    @State private var sortAscending: Bool = true
    
    var sortedItems: [WatchlistItem] {
        items.sorted { a, b in
            let fpA = a.fairPrice(marginOfSafety: marginOfSafety)
            let fpB = b.fairPrice(marginOfSafety: marginOfSafety)
            let upA = a.fairPriceUpsidePercent(marginOfSafety: marginOfSafety)
            let upB = b.fairPriceUpsidePercent(marginOfSafety: marginOfSafety)
            
            let isAsc = sortAscending
            switch sortColumn {
            case .ticker: return isAsc ? a.ticker < b.ticker : a.ticker > b.ticker
            case .current: return isAsc ? a.currentPrice < b.currentPrice : a.currentPrice > b.currentPrice
            case .target: return isAsc ? a.targetPrice < b.targetPrice : a.targetPrice > b.targetPrice
            case .fairPrice: return isAsc ? fpA < fpB : fpA > fpB
            case .peAct: return isAsc ? a.currentPE < b.currentPE : a.currentPE > b.currentPE
            case .peFwd: return isAsc ? a.forwardPE < b.forwardPE : a.forwardPE > b.forwardPE
            case .pe10Y: return isAsc ? a.historicalPE10Y < b.historicalPE10Y : a.historicalPE10Y > b.historicalPE10Y
            case .peg: return isAsc ? a.peg < b.peg : a.peg > b.peg
            case .upside: return isAsc ? upA < upB : upA > upB
            }
        }
    }
    
    private func sortHeader(title: String, column: WatchListSortColumn, alignment: Alignment = .trailing, width: CGFloat? = nil) -> some View {
        Button(action: {
            if sortColumn == column {
                sortAscending.toggle()
            } else {
                sortColumn = column
                sortAscending = true
            }
        }) {
            HStack(spacing: 4) {
                if alignment == .trailing || alignment == .center { Spacer() }
                Text(title).fontWeight(.bold)
                if sortColumn == column {
                    Image(systemName: sortAscending ? "chevron.up" : "chevron.down").font(.caption2)
                }
                if alignment == .leading || alignment == .center { Spacer() }
            }
            .foregroundColor(.secondary)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: width == nil ? .infinity : width, alignment: alignment)
    }

    var body: some View {
        let isPrivate = privacyMode
        
        VStack(alignment: .leading, spacing: 8) {
            Text("Watchlist Valuation Table").font(.title2).fontWeight(.bold).foregroundColor(.secondary).padding(.bottom, 4)
            
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    sortHeader(title: "Ticker", column: .ticker, alignment: .leading, width: 70)
                    sortHeader(title: "Current", column: .current)
                    sortHeader(title: "Target", column: .target)
                    sortHeader(title: "Fair Price", column: .fairPrice)
                    sortHeader(title: "PE Act.", column: .peAct)
                    sortHeader(title: "PE Fwd", column: .peFwd)
                    sortHeader(title: "PE 10Y", column: .pe10Y)
                    sortHeader(title: "PEG", column: .peg)
                    sortHeader(title: "Upside", column: .upside)
                }
                .font(.subheadline)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color(NSColor.windowBackgroundColor))
                
                Divider()
                
                if sortedItems.isEmpty {
                    Text("No companies in Watchlist. Click '+ Add Stock' to get started.").foregroundColor(.secondary).padding(30)
                } else {
                    VStack(spacing: 0) {
                        ForEach(sortedItems) { item in
                            let fairP = item.fairPrice(marginOfSafety: marginOfSafety)
                            let upside = item.fairPriceUpsidePercent(marginOfSafety: marginOfSafety)
                            
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.ticker).fontWeight(.bold).stockDetailLink(item.ticker)
                                    if !item.note.isEmpty { Text(item.note).font(.caption2).foregroundColor(.secondary).lineLimit(1) }
                                }.frame(width: 70, alignment: .leading)
                                
                                Text(item.currentPrice.formatted(.currency(code: item.currency).precision(.fractionLength(2)))).fontWeight(.semibold).blur(radius: isPrivate ? 6 : 0).frame(maxWidth: .infinity, alignment: .trailing)
                                Text(item.targetPrice.formatted(.currency(code: item.currency).precision(.fractionLength(2)))).foregroundColor(.purple).blur(radius: isPrivate ? 6 : 0).frame(maxWidth: .infinity, alignment: .trailing)
                                
                                Text(fairP.formatted(.currency(code: item.currency).precision(.fractionLength(2)))).fontWeight(.bold).foregroundColor(.primary).blur(radius: isPrivate ? 6 : 0).frame(maxWidth: .infinity, alignment: .trailing)
                                Text(item.currentPE.formatted(.number.precision(.fractionLength(1)))).foregroundColor(.primary).blur(radius: isPrivate ? 6 : 0).frame(maxWidth: .infinity, alignment: .trailing)
                                Text(item.forwardPE.formatted(.number.precision(.fractionLength(1)))).foregroundColor(.primary).blur(radius: isPrivate ? 6 : 0).frame(maxWidth: .infinity, alignment: .trailing)
                                Text(item.historicalPE10Y.formatted(.number.precision(.fractionLength(1)))).foregroundColor(.primary).blur(radius: isPrivate ? 6 : 0).frame(maxWidth: .infinity, alignment: .trailing)
                                Text(item.peg.formatted(.number.precision(.fractionLength(2)))).fontWeight(.semibold).foregroundColor(.primary).blur(radius: isPrivate ? 6 : 0).frame(maxWidth: .infinity, alignment: .trailing)
                                
                                Text(upside.formatted(.percent.precision(.fractionLength(1)).sign(strategy: .always()))).fontWeight(.bold).padding(.horizontal, 6).padding(.vertical, 2).background((upside >= 0 ? Color.green : Color.red).opacity(0.15)).foregroundColor(upside >= 0 ? .green : .red).cornerRadius(4).blur(radius: isPrivate ? 6 : 0).frame(maxWidth: .infinity, alignment: .trailing)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) { onEdit(item) }
                            .contextMenu {
                                Button("Edit") { onEdit(item) }
                                Button(role: .destructive) { onDelete(item.id) } label: { Label("Delete", systemImage: "trash") }
                            }
                            Divider()
                        }
                    }
                }
            }
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(8)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.2), lineWidth: 1))
        }
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
        .shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

// =========================================================================
// MARK: - SECTION LES 4 GRAPHIQUES ORIGINAUX
// =========================================================================

struct WatchListChartsSection: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let items: [WatchlistItem]
    let marginOfSafety: Double
    @Binding var privacyMode: Bool
    @Binding var chartToZoom: WatchListChartZoomType?

    var body: some View {
        VStack(spacing: 24) {
            
            // Rangée 1
            VStack(alignment: .leading, spacing: 12) {
                Text("Valuation & Market Targets").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
                
                HStack(spacing: 24) {
                    VStack(alignment: .leading) {
                        WatchListPriceComparisonChart(viewModel: viewModel, items: items, marginOfSafety: marginOfSafety, privacyMode: $privacyMode, expandedChart: $chartToZoom)
                    }
                    
                    VStack(alignment: .leading) {
                        WatchListPEComparisonChart(items: items, privacyMode: $privacyMode, expandedChart: $chartToZoom)
                    }
                }
            }
            
            // Rangée 2
            VStack(alignment: .leading, spacing: 12) {
                Text("Growth & Upside Potential").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
                
                HStack(spacing: 24) {
                    VStack(alignment: .leading) {
                        WatchListPEGChart(items: items, privacyMode: $privacyMode, expandedChart: $chartToZoom)
                    }
                    
                    VStack(alignment: .leading) {
                        WatchListUpsideChart(items: items, marginOfSafety: marginOfSafety, privacyMode: $privacyMode, expandedChart: $chartToZoom)
                    }
                }
            }
        }
    }
}

struct PriceSeriesItem: Identifiable { let id = UUID(); let ticker: String; let type: String; let price: Double; let currency: String }

struct WatchListPriceComparisonChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let items: [WatchlistItem]; let marginOfSafety: Double; @Binding var privacyMode: Bool; var isExpanded: Bool = false; @Binding var expandedChart: WatchListChartZoomType?
    @State private var hiddenSeries: Set<String> = []; @State private var hoveredTicker: String? = nil
    
    var seriesData: [PriceSeriesItem] {
        var result: [PriceSeriesItem] = []
        for item in items {
            result.append(PriceSeriesItem(ticker: item.ticker, type: "Current Price", price: item.currentPrice, currency: item.currency))
            result.append(PriceSeriesItem(ticker: item.ticker, type: "Target Price", price: item.targetPrice, currency: item.currency))
            result.append(PriceSeriesItem(ticker: item.ticker, type: "GuruFocus", price: item.guruFocusPrice, currency: item.currency))
            result.append(PriceSeriesItem(ticker: item.ticker, type: "TipRanks", price: item.tipRanksPrice, currency: item.currency))
            result.append(PriceSeriesItem(ticker: item.ticker, type: "Fair Price", price: item.fairPrice(marginOfSafety: marginOfSafety), currency: item.currency))
        }
        return result
    }
    
    let allTypes = ["Current Price", "Target Price", "GuruFocus", "TipRanks", "Fair Price"]
    func color(for type: String) -> Color { switch type { case "Current Price": return .blue; case "Target Price": return .purple; case "GuruFocus": return .gray; case "TipRanks": return .teal; case "Fair Price": return .green; default: return .primary } }

    var body: some View {
        let filteredSeries = seriesData.filter { !hiddenSeries.contains($0.type) }
        VStack(alignment: .leading, spacing: 8) {
            HStack { if !isExpanded { Text("Valuation & Target Prices Comparison").font(.headline).foregroundColor(.secondary) }; Spacer(); if !isExpanded { Button(action: { expandedChart = .priceComparison }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain) } }.padding(.bottom, 4)
            InteractiveLegendView(items: allTypes, colorMap: color, hiddenItems: $hiddenSeries).padding(.bottom, 4)
            
            if items.isEmpty { Spacer(); Text("No data").foregroundColor(.secondary).frame(maxWidth: .infinity, alignment: .center); Spacer() } else {
                Chart(filteredSeries) { item in
                    BarMark(x: .value("Ticker", item.ticker), y: .value("Price", item.price))
                        .foregroundStyle(color(for: item.type))
                        .position(by: .value("Type", item.type))
                        .cornerRadius(4)
                    
                    if let hTicker = hoveredTicker, item.ticker == hTicker {
                        RuleMark(x: .value("Ticker", hTicker)).foregroundStyle(Color.secondary.opacity(0.3)).zIndex(-1)
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let location):
                                    if let ticker: String = proxy.value(atX: location.x) { hoveredTicker = ticker }
                                case .ended:
                                    hoveredTicker = nil
                                }
                            }
                        
                        if let hTicker = hoveredTicker, let item = items.first(where: { $0.ticker == hTicker }) {
                            if let xPosition = proxy.position(forX: hTicker) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(hTicker).font(.caption.bold())
                                    Text("Current: \(item.currentPrice.formatted(.currency(code: item.currency)))").font(.caption2).foregroundColor(.blue).blur(radius: privacyMode ? 6 : 0)
                                    Text("Target: \(item.targetPrice.formatted(.currency(code: item.currency)))").font(.caption2).foregroundColor(.purple).blur(radius: privacyMode ? 6 : 0)
                                    Text("GuruFocus: \(item.guruFocusPrice.formatted(.currency(code: item.currency)))").font(.caption2).foregroundColor(.gray).blur(radius: privacyMode ? 6 : 0)
                                    Text("TipRanks: \(item.tipRanksPrice.formatted(.currency(code: item.currency)))").font(.caption2).foregroundColor(.teal).blur(radius: privacyMode ? 6 : 0)
                                    Text("Fair Price: \(item.fairPrice(marginOfSafety: marginOfSafety).formatted(.currency(code: item.currency)))").font(.caption2).foregroundColor(.green).blur(radius: privacyMode ? 6 : 0)
                                }
                                .padding(8).background(Color(NSColor.windowBackgroundColor).opacity(0.95)).cornerRadius(8).shadow(radius: 4)
                                .position(x: max(60, min(geometry.size.width - 60, xPosition)), y: 45)
                            }
                        }
                    }
                }
                .chartLegend(.hidden).chartYAxis { AxisMarks(position: .leading) { value in AxisGridLine(); AxisTick(); if let val = value.as(Double.self) { AxisValueLabel(val.formatted(.currency(code: viewModel.preferredCurrency).notation(.compactName))) } } }
            }
            HStack { Text("Hover over bars for comparison").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }.padding().frame(minHeight: isExpanded ? 500 : 360, maxHeight: isExpanded ? .infinity : 360).background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

struct WatchListPEComparisonChart: View {
    let items: [WatchlistItem]; @Binding var privacyMode: Bool; var isExpanded: Bool = false; @Binding var expandedChart: WatchListChartZoomType?
    @State private var hiddenSeries: Set<String> = []; @State private var hoveredTicker: String? = nil
    
    struct PESeriesItem: Identifiable { let id = UUID(); let ticker: String; let type: String; let pe: Double }
    var seriesData: [PESeriesItem] { var result: [PESeriesItem] = []; for item in items { result.append(PESeriesItem(ticker: item.ticker, type: "Current PE", pe: item.currentPE)); result.append(PESeriesItem(ticker: item.ticker, type: "Forward PE", pe: item.forwardPE)); result.append(PESeriesItem(ticker: item.ticker, type: "10Y Avg PE", pe: item.historicalPE10Y)) }; return result }
    func color(for type: String) -> Color { switch type { case "Current PE": return .orange; case "Forward PE": return .teal; case "10Y Avg PE": return .indigo; default: return .gray } }

    var body: some View {
        let filtered = seriesData.filter { !hiddenSeries.contains($0.type) }; let legendTypes = ["Current PE", "Forward PE", "10Y Avg PE"]
        VStack(alignment: .leading, spacing: 8) {
            HStack { if !isExpanded { Text("PE Valuation (Current vs Fwd vs 10Y)").font(.headline).foregroundColor(.secondary) }; Spacer(); if !isExpanded { Button(action: { expandedChart = .peComparison }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain) } }.padding(.bottom, 4)
            InteractiveLegendView(items: legendTypes, colorMap: color, hiddenItems: $hiddenSeries).padding(.bottom, 4)
            
            if items.isEmpty { Spacer(); Text("No data").foregroundColor(.secondary).frame(maxWidth: .infinity, alignment: .center); Spacer() } else {
                Chart(filtered) { item in
                    BarMark(x: .value("Ticker", item.ticker), y: .value("PE", item.pe))
                        .foregroundStyle(color(for: item.type))
                        .position(by: .value("Type", item.type))
                        .cornerRadius(4)
                    
                    if let hTicker = hoveredTicker, item.ticker == hTicker {
                        RuleMark(x: .value("Ticker", hTicker)).foregroundStyle(Color.secondary.opacity(0.4))
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let location):
                                    if let ticker: String = proxy.value(atX: location.x) { hoveredTicker = ticker }
                                case .ended:
                                    hoveredTicker = nil
                                }
                            }
                        
                        if let hTicker = hoveredTicker, let watchItem = items.first(where: { $0.ticker == hTicker }) {
                            if let xPosition = proxy.position(forX: hTicker) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(watchItem.ticker).font(.caption.bold())
                                    Text("Current PE: \(watchItem.currentPE.formatted(.number.precision(.fractionLength(2))))x").font(.caption2).foregroundColor(.orange).blur(radius: privacyMode ? 6 : 0)
                                    Text("Forward PE: \(watchItem.forwardPE.formatted(.number.precision(.fractionLength(2))))x").font(.caption2).foregroundColor(.teal).blur(radius: privacyMode ? 6 : 0)
                                    Text("10Y Avg PE: \(watchItem.historicalPE10Y.formatted(.number.precision(.fractionLength(2))))x").font(.caption2).foregroundColor(.indigo).blur(radius: privacyMode ? 6 : 0)
                                }
                                .padding(8).background(Color(NSColor.windowBackgroundColor).opacity(0.95)).cornerRadius(8).shadow(radius: 4)
                                .position(x: max(60, min(geometry.size.width - 60, xPosition)), y: 35)
                            }
                        }
                    }
                }
                .chartLegend(.hidden)
            }
            HStack { Text("Forward PE < Current PE indicates expected growth").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }.padding().frame(minHeight: isExpanded ? 500 : 360, maxHeight: isExpanded ? .infinity : 360).background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

struct WatchListPEGChart: View {
    let items: [WatchlistItem]; @Binding var privacyMode: Bool; var isExpanded: Bool = false; @Binding var expandedChart: WatchListChartZoomType?
    @State private var hoveredTicker: String? = nil
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { if !isExpanded { Text("PEG Ratio (PEG < 1.0 = Undervalued)").font(.headline).foregroundColor(.secondary) }; Spacer(); if !isExpanded { Button(action: { expandedChart = .pegComparison }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain) } }.padding(.bottom, 4)
            
            if items.isEmpty { Spacer(); Text("No data").foregroundColor(.secondary).frame(maxWidth: .infinity, alignment: .center); Spacer() } else {
                Chart(items) { item in
                    BarMark(x: .value("Ticker", item.ticker), y: .value("PEG", item.peg))
                        .foregroundStyle(item.peg <= 1.0 ? Color.green.opacity(0.8) : (item.peg > 2.0 ? Color.orange.opacity(0.8) : Color.blue.opacity(0.8)))
                        .cornerRadius(4)
                    
                    RuleMark(y: .value("Fair PEG", 1.0)).foregroundStyle(Color.green).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    
                    if let hTicker = hoveredTicker, item.ticker == hTicker {
                        RuleMark(x: .value("Ticker", hTicker)).foregroundStyle(Color.secondary.opacity(0.3)).zIndex(-1)
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let location):
                                    if let ticker: String = proxy.value(atX: location.x) { hoveredTicker = ticker }
                                case .ended:
                                    hoveredTicker = nil
                                }
                            }
                        
                        if let hTicker = hoveredTicker, let watchItem = items.first(where: { $0.ticker == hTicker }) {
                            if let xPosition = proxy.position(forX: hTicker) {
                                VStack(alignment: .leading) {
                                    Text("\(watchItem.ticker) PEG: \(watchItem.peg.formatted(.number.precision(.fractionLength(2))))")
                                        .font(.caption.bold())
                                        .foregroundColor(watchItem.peg <= 1.0 ? .green : .primary)
                                        .blur(radius: privacyMode ? 6 : 0)
                                }
                                .padding(8).background(Color(NSColor.windowBackgroundColor).opacity(0.95)).cornerRadius(6).shadow(radius: 4)
                                .position(x: max(60, min(geometry.size.width - 60, xPosition)), y: 20)
                            }
                        }
                    }
                }
            }
            HStack { HStack(spacing: 12) { HStack(spacing: 4) { Circle().fill(Color.green).frame(width: 8, height: 8); Text("PEG ≤ 1.0 (Bargain)").font(.caption).foregroundColor(.secondary) }; HStack(spacing: 4) { Circle().fill(Color.blue).frame(width: 8, height: 8); Text("1.0 < PEG ≤ 2.0").font(.caption).foregroundColor(.secondary) }; HStack(spacing: 4) { Circle().fill(Color.orange).frame(width: 8, height: 8); Text("PEG > 2.0 (Expensive)").font(.caption).foregroundColor(.secondary) } }; Spacer(); BlueChipWatermark() }
        }.padding().frame(minHeight: isExpanded ? 500 : 360, maxHeight: isExpanded ? .infinity : 360).background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

struct UpsideSeriesItem: Identifiable { let id = UUID(); let ticker: String; let type: String; let upside: Double }

struct WatchListUpsideChart: View {
    let items: [WatchlistItem]; let marginOfSafety: Double; @Binding var privacyMode: Bool; var isExpanded: Bool = false; @Binding var expandedChart: WatchListChartZoomType?
    @State private var hiddenSeries: Set<String> = []; @State private var hoveredTicker: String? = nil
    
    var seriesData: [UpsideSeriesItem] { var result: [UpsideSeriesItem] = []; for item in items { result.append(UpsideSeriesItem(ticker: item.ticker, type: "Target Upside %", upside: item.targetUpsidePercent * 100)); result.append(UpsideSeriesItem(ticker: item.ticker, type: "Fair Price Upside %", upside: item.fairPriceUpsidePercent(marginOfSafety: marginOfSafety) * 100)) }; return result }
    func color(for type: String) -> Color { type == "Target Upside %" ? .purple : .green }

    var body: some View {
        let isPrivate = privacyMode; let filtered = seriesData.filter { !hiddenSeries.contains($0.type) }
        VStack(alignment: .leading, spacing: 8) {
            HStack { if !isExpanded { Text("Potential Upside % (Target vs Fair Price)").font(.headline).foregroundColor(.secondary) }; Spacer(); if !isExpanded { Button(action: { expandedChart = .potentialUpside }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain) } }.padding(.bottom, 4)
            InteractiveLegendView(items: ["Target Upside %", "Fair Price Upside %"], colorMap: color, hiddenItems: $hiddenSeries).padding(.bottom, 4)
            
            if items.isEmpty { Spacer(); Text("No data").foregroundColor(.secondary).frame(maxWidth: .infinity, alignment: .center); Spacer() } else {
                Chart(filtered) { item in
                    BarMark(x: .value("Ticker", item.ticker), y: .value("Upside %", item.upside))
                        .foregroundStyle(item.upside >= 0 ? color(for: item.type).opacity(0.8) : Color.red.opacity(0.8))
                        .position(by: .value("Type", item.type))
                        .cornerRadius(4)
                    
                    RuleMark(y: .value("Zero", 0)).foregroundStyle(Color.gray.opacity(0.5))
                    
                    if let hTicker = hoveredTicker, item.ticker == hTicker {
                        RuleMark(x: .value("Ticker", hTicker)).foregroundStyle(Color.secondary.opacity(0.3)).zIndex(-1)
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let location):
                                    if let ticker: String = proxy.value(atX: location.x) { hoveredTicker = ticker }
                                case .ended:
                                    hoveredTicker = nil
                                }
                            }
                        
                        if let hTicker = hoveredTicker, let watchItem = items.first(where: { $0.ticker == hTicker }) {
                            if let xPosition = proxy.position(forX: hTicker) {
                                VStack(alignment: .leading, spacing: 2) {
                                    let tUp = watchItem.targetUpsidePercent * 100
                                    let fUp = watchItem.fairPriceUpsidePercent(marginOfSafety: marginOfSafety) * 100
                                    Text(watchItem.ticker).font(.caption.bold())
                                    Text("To Target: \(tUp.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always())))%").font(.caption2).foregroundColor(.purple).blur(radius: isPrivate ? 6 : 0)
                                    Text("To Fair Price: \(fUp.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always())))%").font(.caption2).foregroundColor(.green).blur(radius: isPrivate ? 6 : 0)
                                }
                                .padding(8).background(Color(NSColor.windowBackgroundColor).opacity(0.95)).cornerRadius(8).shadow(radius: 3)
                                .position(x: max(60, min(geometry.size.width - 60, xPosition)), y: 35)
                            }
                        }
                    }
                }
                .chartLegend(.hidden)
            }
            HStack { Text("Positive % indicates discount / upside potential").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }.padding().frame(minHeight: isExpanded ? 500 : 360, maxHeight: isExpanded ? .infinity : 360).background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

// =========================================================================
// MARK: - 5. LE LABORATOIRE DE QUALITÉ FONDAMENTALE (IN-PAGE)
// =========================================================================

struct WatchlistQualityLabSection: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var selectedItemID: UUID?
    @Binding var chartToZoom: WatchListChartZoomType?
    @Binding var privacyMode: Bool
    
    var selectedItemIndex: Int? {
        viewModel.watchlistItems.firstIndex(where: { $0.id == selectedItemID })
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Quality Analysis Laboratory").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
            
            if viewModel.watchlistItems.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "testtube.2").font(.system(size: 40)).foregroundColor(.secondary.opacity(0.5))
                    Text("Add stocks to your watchlist first to analyze their fundamentals.")
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 200)
                .background(Color(NSColor.windowBackgroundColor))
                .cornerRadius(12)
            } else if viewModel.fundamentalCriteria.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "checklist").font(.system(size: 40)).foregroundColor(.secondary.opacity(0.5))
                    Text("Define your quality criteria in the Fundamentals tab first.")
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 200)
                .background(Color(NSColor.windowBackgroundColor))
                .cornerRadius(12)
            } else {
                HStack {
                    Text("Select a stock to analyze:")
                        .fontWeight(.semibold)
                    Picker("", selection: $selectedItemID) {
                        Text("Select a stock...").tag(UUID?(nil))
                        ForEach(viewModel.watchlistItems) { item in
                            Text(item.ticker).tag(UUID?(item.id))
                        }
                    }
                    .frame(width: 200)
                    .labelsHidden()
                }
                .padding(.bottom, 8)
                
                if let idx = selectedItemIndex {
                    VStack(spacing: 32) {
                        
                        WatchlistLabForm(viewModel: viewModel, itemIndex: idx)
                        
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Fundamental Strengths & Weaknesses").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
                            WatchlistLabComparison(viewModel: viewModel, itemIndex: idx)
                        }
                        
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Quality Scoring & Radar Profiles").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
                            
                            HStack(alignment: .top, spacing: 24) {
                                VStack(alignment: .leading) {
                                    //HStack { Text("Analyzed Stock vs Portfolio Avg").font(.headline).foregroundColor(.secondary); Spacer() }
                                    WatchlistLabScoreChart(viewModel: viewModel, itemIndex: idx, privacyMode: $privacyMode, expandedChart: $chartToZoom)
                                }
                                VStack(alignment: .leading) {
                                    //HStack { Text("Stock Radar Profiles").font(.headline).foregroundColor(.secondary); Spacer() }
                                    WatchlistLabRadarChart(viewModel: viewModel, itemIndex: idx, privacyMode: $privacyMode, expandedChart: $chartToZoom)
                                }
                            }
                        }
                    }
                } else {
                    Text("Please select a stock from the dropdown above to start the analysis.")
                        .italic()
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 150)
                        .background(Color(NSColor.windowBackgroundColor))
                        .cornerRadius(8)
                }
            }
        }
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
        .shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
        .onAppear {
            if selectedItemID == nil && !viewModel.watchlistItems.isEmpty {
                selectedItemID = viewModel.watchlistItems.first?.id
            }
        }
    }
}

// --- SOUS-VUE : FORMULAIRE DE CRITÈRES (AVEC LIENS DYNAMIQUES) ---
struct WatchlistLabForm: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let itemIndex: Int
    
    var groupedCriteria: [(section: String, criteria: [FundamentalCriterion])] {
        let dict = Dictionary(grouping: viewModel.fundamentalCriteria, by: { $0.section })
        return dict.map { (section: $0.key, criteria: $0.value.sorted(by: {
            if $0.order == $1.order { return $0.name < $1.name }
            return $0.order < $1.order
        })) }.sorted { group1, group2 in
            let min1 = group1.criteria.map { $0.order }.min() ?? Int.max
            let min2 = group2.criteria.map { $0.order }.min() ?? Int.max
            if min1 == min2 { return group1.section < group2.section }
            return min1 < min2
        }
    }
    
    func getVal(for crit: FundamentalCriterion) -> Double {
        // NOUVEAU : On vérifie que l'index existe toujours
        guard viewModel.watchlistItems.indices.contains(itemIndex) else { return 0.0 }
        return viewModel.watchlistItems[itemIndex].fundamentalValues?[crit.id.uuidString] ?? 0.0
    }
    
    func setVal(for crit: FundamentalCriterion, value: Double) {
        // NOUVEAU : On vérifie que l'index existe toujours
        guard viewModel.watchlistItems.indices.contains(itemIndex) else { return }
        
        if viewModel.watchlistItems[itemIndex].fundamentalValues == nil {
            viewModel.watchlistItems[itemIndex].fundamentalValues = [:]
        }
        viewModel.watchlistItems[itemIndex].fundamentalValues?[crit.id.uuidString] = value
        viewModel.objectWillChange.send()
    }

    
    func points(for crit: FundamentalCriterion) -> Double {
        ScoreEngine.getScoreStatus(value: getVal(for: crit), criterion: crit).points
    }

    func status(for crit: FundamentalCriterion) -> ScoreEngine.ScoreStatus {
        ScoreEngine.getScoreStatus(value: getVal(for: crit), criterion: crit).status
    }

    var body: some View {
        if viewModel.watchlistItems.indices.contains(itemIndex) {
            let ticker = viewModel.watchlistItems[itemIndex].ticker
            let criteria = viewModel.fundamentalCriteria
            let score = criteria.reduce(0) { $0 + points(for: $1) }
            let maxScore = criteria.reduce(0) { $0 + $1.weight * 2.0 }

            VStack(alignment: .leading, spacing: 20) {
                LabScoreSummary(
                    ticker: ticker,
                    score: score,
                    maxScore: maxScore,
                    premium: criteria.filter { status(for: $0) == .premium }.count,
                    standard: criteria.filter { status(for: $0) == .standard }.count,
                    failed: criteria.filter { status(for: $0) == .failed }.count
                )

                ForEach(groupedCriteria, id: \.section) { group in
                    LabSectionCard(
                        section: group.section,
                        columns: group.criteria.count,
                        score: group.criteria.reduce(0) { $0 + points(for: $1) },
                        maxScore: group.criteria.reduce(0) { $0 + $1.weight * 2.0 }
                    ) {
                        ForEach(group.criteria) { crit in
                            LabMetricTile(
                                criterion: crit,
                                ticker: ticker,
                                value: Binding(get: { getVal(for: crit) }, set: { setVal(for: crit, value: $0) }),
                                status: status(for: crit),
                                points: points(for: crit)
                            )
                        }
                    }
                }
            }
        }
    }
}

// --- LAB : COMPOSANTS DE DESIGN ---

private func labStatusColor(_ status: ScoreEngine.ScoreStatus) -> Color {
    switch status {
    case .premium: return .green
    case .standard: return .orange
    case .failed: return .red
    case .none: return .secondary
    }
}

private func labStatusLabel(_ status: ScoreEngine.ScoreStatus) -> String {
    switch status {
    case .premium: return "Premium"
    case .standard: return "Standard"
    case .failed: return "Failed"
    case .none: return "—"
    }
}

/// Bandeau de synthèse : anneau de score + répartition des statuts.
struct LabScoreSummary: View {
    let ticker: String
    let score: Double
    let maxScore: Double
    let premium: Int
    let standard: Int
    let failed: Int

    private var ratio: Double { maxScore > 0 ? min(max(score / maxScore, 0), 1) : 0 }
    private var ringColor: Color { ratio >= 0.7 ? .green : (ratio >= 0.4 ? .orange : .red) }

    var body: some View {
        HStack(spacing: 20) {
            ZStack {
                Circle().stroke(Color.secondary.opacity(0.15), lineWidth: 8)
                Circle()
                    .trim(from: 0, to: ratio)
                    .stroke(AngularGradient(colors: [ringColor.opacity(0.6), ringColor], center: .center),
                            style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.spring(), value: ratio)
                Text(ratio.formatted(.percent.precision(.fractionLength(0))))
                    .font(.system(size: 17, weight: .bold, design: .rounded))
            }
            .frame(width: 70, height: 70)

            VStack(alignment: .leading, spacing: 4) {
                Text(ticker).font(.system(size: 24, weight: .bold, design: .rounded))
                Text("Quality score: \(score.formatted(.number.precision(.fractionLength(1)))) / \(maxScore.formatted(.number.precision(.fractionLength(0)))) pts")
                    .font(.subheadline).foregroundColor(.secondary)
            }

            Spacer()

            HStack(spacing: 10) {
                statusChip("Premium", premium, .green)
                statusChip("Standard", standard, .orange)
                statusChip("Failed", failed, .red)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(LinearGradient(colors: [ringColor.opacity(0.08), Color(NSColor.windowBackgroundColor)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.gray.opacity(0.15), lineWidth: 1))
    }

    private func statusChip(_ label: String, _ count: Int, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(count)").font(.system(size: 20, weight: .bold, design: .rounded)).foregroundColor(color)
            Text(label).font(.caption2).foregroundColor(.secondary)
        }
        .frame(width: 72, height: 52)
        .background(RoundedRectangle(cornerRadius: 10).fill(color.opacity(0.08)))
    }
}

/// Une section (Basis, Growth…) : en-tête avec score de section + grille de tuiles.
struct LabSectionCard<Content: View>: View {
    let section: String
    var columns: Int = 3
    let score: Double
    let maxScore: Double
    @ViewBuilder let content: () -> Content

    private var ratio: Double { maxScore > 0 ? min(max(score / maxScore, 0), 1) : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(section.uppercased())
                    .font(.caption).fontWeight(.bold).tracking(1.2)
                    .foregroundColor(.secondary)
                Spacer()
                Text("\(score.formatted(.number.precision(.fractionLength(1)))) / \(maxScore.formatted(.number.precision(.fractionLength(0)))) pts")
                    .font(.caption.monospacedDigit()).foregroundColor(.secondary)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.secondary.opacity(0.15))
                        Capsule()
                            .fill(LinearGradient(colors: [.blue, .purple], startPoint: .leading, endPoint: .trailing))
                            .frame(width: geo.size.width * CGFloat(ratio))
                    }
                }
                .frame(width: 90, height: 6)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: max(1, min(columns, 4))), spacing: 12) {
                content()
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(NSColor.windowBackgroundColor).opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.gray.opacity(0.12), lineWidth: 1))
    }
}

/// Tuile d'un critère : nom + liens, saisie, statut et seuils.
struct LabMetricTile: View {
    let criterion: FundamentalCriterion
    let ticker: String
    @Binding var value: Double
    let status: ScoreEngine.ScoreStatus
    let points: Double

    @State private var isHovering = false

    private var accent: Color { labStatusColor(status) }
    private var unit: String { criterion.type == .percentage ? "%" : "" }
    private var referenceURL: URL? {
        guard !criterion.referenceLink.isEmpty, !ticker.isEmpty else { return nil }
        return URL(string: criterion.referenceLink.replacingOccurrences(of: "{ticker}", with: ticker))
    }

    private func fmt(_ v: Double) -> String {
        v.formatted(.number.precision(.fractionLength(0...2))) + unit
    }

    private var thresholdText: String {
        if criterion.type == .boolean { return "Yes = Premium" }
        let op = criterion.isHigherBetter ? "≥" : "≤"
        return "Premium \(op) \(fmt(criterion.premiumThreshold))  ·  Standard \(op) \(fmt(criterion.standardThreshold))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 6) {
                Circle().fill(accent).frame(width: 8, height: 8).padding(.top, 5)
                Text(criterion.name)
                    .font(.subheadline).fontWeight(.semibold)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if let url = referenceURL {
                    Link(destination: url) { Image(systemName: "safari") }
                        .help("Open source for \(ticker)")
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(url.absoluteString, forType: .string)
                    } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(.plain)
                        .help("Copy link")
                }
            }
            .font(.caption)
            .foregroundColor(.primary)

            valueEditor

            HStack(spacing: 8) {
                Text(labStatusLabel(status) + (points > 0 ? "  +\(points.formatted(.number.precision(.fractionLength(0...1)))) pts" : ""))
                    .font(.caption2).fontWeight(.semibold)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(accent.opacity(0.15)))
                    .foregroundColor(accent)
                Spacer(minLength: 0)
            }

            Text(thresholdText)
                .font(.caption2).foregroundColor(.secondary)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(NSColor.controlBackgroundColor)))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(accent.opacity(isHovering ? 0.6 : 0.25), lineWidth: isHovering ? 1.5 : 1)
        )
        .shadow(color: Color.black.opacity(isHovering ? 0.08 : 0.03), radius: isHovering ? 6 : 2, x: 0, y: 1)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovering)
    }

    @ViewBuilder
    private var valueEditor: some View {
        if criterion.type == .boolean {
            Picker("", selection: Binding<Bool>(get: { value == 1.0 }, set: { value = $0 ? 1.0 : 0.0 })) {
                Text("Yes").tag(true)
                Text("No").tag(false)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                TextField("0", value: $value, format: .number)
                    .textFieldStyle(.plain)
                    .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                if !unit.isEmpty {
                    Text(unit).font(.title3).foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(NSColor.textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.2), lineWidth: 1))
        }
    }
}


// --- NOUVELLE SOUS-VUE : COMPARAISON AUTOMATIQUE VS PORTFOLIO ---
struct WatchlistLabComparison: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let itemIndex: Int
    
    func getWeightedAverage(for crit: FundamentalCriterion) -> Double {
        let totalVal = viewModel.positions.reduce(0) { $0 + $1.currentValueEUR }
        guard totalVal > 0 else { return 0 }
        return viewModel.positions.reduce(0) { sum, pos in
            let w = pos.currentValueEUR / totalVal
            let v = pos.fundamentalValues?[crit.id.uuidString] ?? 0.0
            return sum + (v * w)
        }
    }
    
    func formatValue(_ val: Double, type: CriterionType) -> String {
        if type == .percentage { return val.formatted(.number.precision(.fractionLength(2))) + "%" }
        return val.formatted(.number.precision(.fractionLength(2)))
    }
    
    var body: some View {
        if viewModel.watchlistItems.indices.contains(itemIndex) {
            let stock = viewModel.watchlistItems[itemIndex]
            
            // Calculs pour catégoriser Strengths (+) et Weaknesses (-)
            let comparisons = viewModel.fundamentalCriteria.filter { $0.type != .boolean }.compactMap { crit -> (isStrength: Bool, text: String)? in
                let stockVal = stock.fundamentalValues?[crit.id.uuidString] ?? 0.0
                let avgVal = getWeightedAverage(for: crit)
                
                if stockVal == 0.0 && avgVal == 0.0 { return nil }
                
                let isBetter = crit.isHigherBetter ? (stockVal >= avgVal) : (stockVal <= avgVal)
                let betterOrWorse = isBetter ? "better" : "worse"
                
                let text = "Your watchlist stock (\(stock.ticker)) has a \(betterOrWorse) **\(crit.name)** than your portfolio's weighted avg. (\(formatValue(stockVal, type: crit.type)) vs \(formatValue(avgVal, type: crit.type)))"
                
                return (isStrength: isBetter, text: text)
            }
            
            let strengths = comparisons.filter { $0.isStrength }
            let weaknesses = comparisons.filter { !$0.isStrength }
            
            HStack(alignment: .top, spacing: 20) {
                // COLONNE + (Strengths)
                VStack(alignment: .leading, spacing: 12) {
                    Text("Strengths (+)").font(.headline).foregroundColor(.green) // <-- Remis à headline
                    ForEach(strengths.indices, id: \.self) { i in
                        HStack(alignment: .top) {
                            Image(systemName: "plus.circle.fill").foregroundColor(.green).padding(.top, 3)
                            if let mdText = try? AttributedString(markdown: strengths[i].text) {
                                Text(mdText).font(.body).foregroundColor(.secondary)
                            } else {
                                Text(strengths[i].text).font(.body).foregroundColor(.secondary)
                            }
                        }
                    }
                    if strengths.isEmpty { Text("No strengths found vs portfolio.").font(.body).foregroundColor(.secondary.opacity(0.5)).italic() }
                }
                .frame(maxWidth: .infinity, alignment: .top)
                
                Divider()
                
                // COLONNE - (Weaknesses)
                VStack(alignment: .leading, spacing: 12) {
                    Text("Weaknesses (-)").font(.headline).foregroundColor(.red) // <-- Remis à headline
                    ForEach(weaknesses.indices, id: \.self) { i in
                        HStack(alignment: .top) {
                            Image(systemName: "minus.circle.fill").foregroundColor(.red).padding(.top, 3)
                            if let mdText = try? AttributedString(markdown: weaknesses[i].text) {
                                Text(mdText).font(.body).foregroundColor(.secondary)
                            } else {
                                Text(weaknesses[i].text).font(.body).foregroundColor(.secondary)
                            }
                        }
                    }
                    if weaknesses.isEmpty { Text("No weaknesses found vs portfolio.").font(.body).foregroundColor(.secondary.opacity(0.5)).italic() }
                }
                .frame(maxWidth: .infinity, alignment: .top)
            }
            .padding(16)
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.gray.opacity(0.15), lineWidth: 1))
        }
    }
}


// --- SOUS-VUE : GRAPHIQUE BARRE SCORE (AVEC ZOOM ET SURVOL) ---
struct WatchlistLabScoreChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let itemIndex: Int
    @Binding var privacyMode: Bool
    var isExpanded: Bool = false
    @Binding var expandedChart: WatchListChartZoomType?
    
    @State private var hoveredTarget: String? = nil
    
    var analyzedScore: Double {
        // NOUVEAU : Sécurité de l'index
        guard viewModel.watchlistItems.indices.contains(itemIndex) else { return 0.0 }
        
        var total = 0.0
        for crit in viewModel.fundamentalCriteria {
            if let val = viewModel.watchlistItems[itemIndex].fundamentalValues?[crit.id.uuidString] {
                total += ScoreEngine.getScoreStatus(value: val, criterion: crit).points
            }
        }
        return total
    }

    
    var portfolioWeightedScore: Double {
        let totalVal = viewModel.positions.reduce(0) { $0 + $1.currentValueEUR }
        guard totalVal > 0 else { return 0 }
        
        return viewModel.positions.reduce(0) { sum, pos in
            let w = pos.currentValueEUR / totalVal
            var posScore = 0.0
            for crit in viewModel.fundamentalCriteria {
                if let val = pos.fundamentalValues?[crit.id.uuidString] {
                    posScore += ScoreEngine.getScoreStatus(value: val, criterion: crit).points
                }
            }
            return sum + (posScore * w)
        }
    }
    
    var maxPossibleScore: Double {
        viewModel.fundamentalCriteria.reduce(0) { $0 + ($1.weight * 2.0) }
    }
    
    var body: some View {
        let tickerStr = viewModel.watchlistItems.indices.contains(itemIndex) ? viewModel.watchlistItems[itemIndex].ticker : ""
        
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if !isExpanded { Text("Analyzed Stock vs Portfolio Avg").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded {
                    Button(action: { expandedChart = .labScore }) {
                        Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary)
                    }.buttonStyle(.plain)
                }
            }
            .padding(.bottom, 4)
            
            Chart {
                BarMark(
                    x: .value("Target", tickerStr),
                    y: .value("Score", analyzedScore)
                )
                .foregroundStyle(Color.purple.gradient)
                .cornerRadius(4)
                
                BarMark(
                    x: .value("Target", "Portfolio Avg"),
                    y: .value("Score", portfolioWeightedScore)
                )
                .foregroundStyle(Color.blue.gradient)
                .cornerRadius(4)
                
                if let hTarget = hoveredTarget {
                    RuleMark(x: .value("Target", hTarget)).foregroundStyle(.secondary.opacity(0.3)).zIndex(-1)
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let location):
                                if let target: String = proxy.value(atX: location.x) { hoveredTarget = target }
                            case .ended:
                                hoveredTarget = nil
                            }
                        }
                    
                    if let hTarget = hoveredTarget {
                        if let xPosition = proxy.position(forX: hTarget) {
                            let score = hTarget == tickerStr ? analyzedScore : portfolioWeightedScore
                            VStack {
                                Text(hTarget).font(.caption.bold())
                                Text("\(score.formatted(.number.precision(.fractionLength(1)))) pts").font(.caption2).blur(radius: privacyMode ? 6 : 0)
                            }
                            .padding(6).background(Color(NSColor.windowBackgroundColor).opacity(0.95)).cornerRadius(6).shadow(radius: 4)
                            .position(x: max(50, min(geometry.size.width - 50, xPosition)), y: 30)
                        }
                    }
                }
            }
            .chartYScale(domain: [0, max(maxPossibleScore, 1)])
            
            Spacer()
            BlueChipWatermark()
        }
        .padding()
        .frame(minHeight: isExpanded ? 500 : 360, maxHeight: isExpanded ? .infinity : 360)
        .background(Color(NSColor.windowBackgroundColor))
        .cornerRadius(12)
    }
}

// --- SOUS-VUE : GRAPHIQUE RADAR (AVEC ZOOM ET LÉGENDE INTERACTIVE) ---
struct WatchlistLabRadarChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let itemIndex: Int
    @Binding var privacyMode: Bool
    var isExpanded: Bool = false
    @Binding var expandedChart: WatchListChartZoomType?
    
    @State private var hiddenTickers: Set<String> = []
    
    var analyzedTicker: String {
        viewModel.watchlistItems.indices.contains(itemIndex) ? viewModel.watchlistItems[itemIndex].ticker : ""
    }

    
    var allTickers: [String] {
        var list = viewModel.positions.map { $0.ticker }
        if !list.contains(analyzedTicker) { list.append(analyzedTicker) }
        return list.sorted()
    }
    
    func colorForTicker(_ ticker: String) -> Color {
        if ticker == analyzedTicker { return .purple }
        return viewModel.color(for: ticker)
    }
    
    var uniqueSections: [String] {
        Array(Set(viewModel.fundamentalCriteria.map { $0.section })).sorted()
    }
    
    func getScorePct(for ticker: String, section: String) -> Double {
        let crits = viewModel.fundamentalCriteria.filter { $0.section == section }
        let maxScore = crits.reduce(0) { $0 + ($1.weight * 2.0) }
        guard maxScore > 0 else { return 0 }
        
        var total = 0.0
        if ticker == analyzedTicker {
            for crit in crits {
                // NOUVEAU : On vérifie que l'index existe toujours avant de lire les valeurs
                if viewModel.watchlistItems.indices.contains(itemIndex),
                   let val = viewModel.watchlistItems[itemIndex].fundamentalValues?[crit.id.uuidString] {
                    total += ScoreEngine.getScoreStatus(value: val, criterion: crit).points
                }
            }
        } else if let pos = viewModel.positions.first(where: { $0.ticker == ticker }) {
            for crit in crits {
                if let val = pos.fundamentalValues?[crit.id.uuidString] {
                    total += ScoreEngine.getScoreStatus(value: val, criterion: crit).points
                }
            }
        }
        return total / maxScore
    }

    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if !isExpanded { Text("Stock Radar Profiles").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded {
                    Button(action: { expandedChart = .labRadar }) {
                        Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary)
                    }.buttonStyle(.plain)
                }
            }
            .padding(.bottom, 4)
            
            InteractiveLegendView(items: allTickers, colorMap: colorForTicker, hiddenItems: $hiddenTickers)
                .padding(.bottom, 8)
            
            GeometryReader { geo in
                let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                let radius = max(0, min(geo.size.width, geo.size.height) / 2 - 25)
                let dataCount = uniqueSections.count
                
                if dataCount > 0 {
                    ZStack {
                        // Toiles d'araignées
                        ForEach(1...5, id: \.self) { i in
                            WL_RadarPolygon(dataCount: dataCount, radius: radius * CGFloat(i) / 5)
                                .stroke(Color.gray.opacity(0.2), lineWidth: 1)
                        }
                        
                        // Axes
                        ForEach(0..<dataCount, id: \.self) { i in
                            let angle = CGFloat(i) * (2 * .pi / CGFloat(dataCount)) - .pi / 2
                            Path { p in
                                p.move(to: center)
                                p.addLine(to: CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle)))
                            }.stroke(Color.gray.opacity(0.2), lineWidth: 1)
                            
                            Text(uniqueSections[i])
                                .font(.system(size: 9))
                                .foregroundColor(.secondary)
                                .position(x: center.x + (radius + 20) * cos(angle), y: center.y + (radius + 20) * sin(angle))
                        }
                        
                        // Formes des données
                        ForEach(allTickers.filter { !hiddenTickers.contains($0) }, id: \.self) { ticker in
                            let values = uniqueSections.map { getScorePct(for: ticker, section: $0) }
                            let color = colorForTicker(ticker)
                            
                            WL_RadarDataPolygon(values: values, radius: radius)
                                .fill(color.opacity(ticker == analyzedTicker ? 0.3 : 0.05))
                            WL_RadarDataPolygon(values: values, radius: radius)
                                .stroke(color, lineWidth: ticker == analyzedTicker ? 3 : 1.5)
                        }
                    }
                } else {
                    Text("No sections")
                        .foregroundColor(.secondary)
                        .position(x: center.x, y: center.y)
                }
            }
            .frame(maxHeight: .infinity)
            
            Spacer()
            BlueChipWatermark()
        }
        .padding()
        .frame(minHeight: isExpanded ? 500 : 360, maxHeight: isExpanded ? .infinity : 360)
        .background(Color(NSColor.windowBackgroundColor))
        .cornerRadius(12)
    }
}

// Formes dédiées pour le Radar
struct WL_RadarPolygon: Shape {
    let dataCount: Int
    let radius: CGFloat
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        guard dataCount > 0 else { return path }
        for i in 0..<dataCount {
            let angle = CGFloat(i) * (2 * .pi / CGFloat(dataCount)) - .pi / 2
            let point = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}

struct WL_RadarDataPolygon: Shape {
    let values: [Double]
    let radius: CGFloat
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        guard !values.isEmpty else { return path }
        for (i, val) in values.enumerated() {
            let angle = CGFloat(i) * (2 * .pi / CGFloat(values.count)) - .pi / 2
            let point = CGPoint(x: center.x + radius * CGFloat(val) * cos(angle), y: center.y + radius * CGFloat(val) * sin(angle))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}

// =========================================================================
// MARK: - FORMULAIRE AJOUT / ÉDITION STOCK WATCHLIST STANDARD
// =========================================================================

struct AddEditWatchListItemView: View {
    @Environment(\.dismiss) var dismiss
    @Environment(\.modelContext) private var context // <-- NOUVEAU
    @ObservedObject var viewModel: PortfolioViewModel
    let item: WatchlistItem?

    @State private var ticker: String = ""
    @State private var currentPrice: Double = 0.0
    @State private var targetPrice: Double = 0.0
    @State private var currentPE: Double = 0.0
    @State private var forwardPE: Double = 0.0
    @State private var historicalPE10Y: Double = 0.0
    @State private var guruFocusPrice: Double = 0.0
    @State private var tipRanksPrice: Double = 0.0
    @State private var peg: Double = 1.0
    @State private var currency: String = ""
    @State private var note: String = ""
    @State private var isFetching: Bool = false
    
    // NOUVEAU : Liens d'information globaux stockés localement
    @AppStorage("wl_urlGuruFocus") private var urlGuruFocus: String = ""
    @AppStorage("wl_urlTipRanks") private var urlTipRanks: String = ""
    @AppStorage("wl_urlValuation") private var urlValuation: String = ""

    var isEditing: Bool { item != nil }

    var body: some View {
        VStack(spacing: 0) {
            HStack { Text(isEditing ? "Edit Watchlist Stock" : "Add Stock to Watchlist").font(.title2).fontWeight(.bold); Spacer(); Button(action: { dismiss() }) { Image(systemName: "xmark.circle.fill").font(.title2).foregroundColor(.secondary) }.buttonStyle(.plain) }.padding()
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    GroupBox("Company Ticker") {
                        HStack {
                            TextField("e.g. AAPL, ASML.AS", text: $ticker)
                                .textFieldStyle(.roundedBorder)
                                .onChange(of: ticker) { ticker = ticker.uppercased() }
                            Button(action: fetchYahooData) {
                                HStack(spacing: 4) { Image(systemName: "arrow.clockwise"); Text("Fetch Price") }
                            }.buttonStyle(.borderedProminent).disabled(ticker.isEmpty || isFetching)
                        }
                    }
                    
                    GroupBox("Price & Targets") {
                        VStack(spacing: 10) {
                            HStack {
                                Text("Current Price:").frame(width: 130, alignment: .leading)
                                TextField("Current Price", value: $currentPrice, format: .number).textFieldStyle(.roundedBorder)
                                TextField("Currency", text: $currency).textFieldStyle(.roundedBorder).frame(width: 60)
                            }
                            HStack {
                                Text("Target Price:").frame(width: 130, alignment: .leading)
                                TextField("Target Price", value: $targetPrice, format: .number).textFieldStyle(.roundedBorder)
                            }
                            HStack {
                                Text("GuruFocus Price:").frame(width: 130, alignment: .leading)
                                TextField("GuruFocus Price", value: $guruFocusPrice, format: .number).textFieldStyle(.roundedBorder)
                                DataSourceLinkButton(template: urlGuruFocus, ticker: ticker)
                            }
                            HStack {
                                Text("TipRanks Price:").frame(width: 130, alignment: .leading)
                                TextField("TipRanks Price", value: $tipRanksPrice, format: .number).textFieldStyle(.roundedBorder)
                                DataSourceLinkButton(template: urlTipRanks, ticker: ticker)
                            }
                        }
                    }
                    
                    GroupBox {
                        VStack(spacing: 10) {
                            HStack { Text("Current PE:").frame(width: 130, alignment: .leading); TextField("Current PE", value: $currentPE, format: .number).textFieldStyle(.roundedBorder) }
                            HStack { Text("Forward PE:").frame(width: 130, alignment: .leading); TextField("Forward PE", value: $forwardPE, format: .number).textFieldStyle(.roundedBorder) }
                            HStack { Text("10Y Avg PE:").frame(width: 130, alignment: .leading); TextField("10Y Avg PE", value: $historicalPE10Y, format: .number).textFieldStyle(.roundedBorder) }
                            HStack { Text("PEG Ratio:").frame(width: 130, alignment: .leading); TextField("PEG Ratio", value: $peg, format: .number).textFieldStyle(.roundedBorder) }
                        }
                    } label: {
                        HStack {
                            Text("Valuation Ratios")
                            DataSourceLinkButton(template: urlValuation, ticker: ticker)
                        }
                    }
                    
                    let sym = AppCurrency(rawValue: viewModel.preferredCurrency)?.symbol ?? "€"
                    GroupBox("Note / Investment Thesis") { TextField("e.g. Moat, AI Growth, Buy under 150\(sym)...", text: $note).textFieldStyle(.roundedBorder) }
                    
                    // NOUVEAU : Configuration des liens globaux
                    DisclosureGroup("⚙️ Configure Global Data Links") {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Use `{ticker}` in the URL. These templates apply to all watchlist stocks.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            
                            HStack {
                                Text("GuruFocus:").frame(width: 100, alignment: .leading).font(.caption)
                                TextField("https://www.gurufocus.com/stock/{ticker}/summary", text: $urlGuruFocus).textFieldStyle(.roundedBorder)
                            }
                            HStack {
                                Text("TipRanks:").frame(width: 100, alignment: .leading).font(.caption)
                                TextField("https://www.tipranks.com/stocks/{ticker}/forecast", text: $urlTipRanks).textFieldStyle(.roundedBorder)
                            }
                            HStack {
                                Text("Valuation:").frame(width: 100, alignment: .leading).font(.caption)
                                TextField("https://financecharts.com/stocks/{ticker}/valuation", text: $urlValuation).textFieldStyle(.roundedBorder)
                            }
                        }.padding(.vertical, 8)
                    }
                    
                }.padding()
            }

            Divider()
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if isEditing {
                    Button("Delete Position") {
                        if let item = item {
                            context.delete(item)
                            viewModel.watchlistItems.removeAll { $0.id == item.id }
                        }
                        dismiss()
                    }.foregroundColor(.red).padding(.trailing, 16)
                }
                Button("Save") { save() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }.padding()
        }.frame(minWidth: 480, idealWidth: 480, minHeight: 480, idealHeight: 620).onAppear { populate() }
    }

    func populate() {
        if let item = item {
            ticker = item.ticker; currentPrice = item.currentPrice; targetPrice = item.targetPrice; currentPE = item.currentPE; forwardPE = item.forwardPE; historicalPE10Y = item.historicalPE10Y; guruFocusPrice = item.guruFocusPrice; tipRanksPrice = item.tipRanksPrice; peg = item.peg; currency = item.currency; note = item.note
        } else {
            currency = viewModel.preferredCurrency
        }
    }

    func fetchYahooData() {
        isFetching = true
        Task { let service = YahooFinanceService(); if let data = await service.fetchStockData(for: ticker) { await MainActor.run { currentPrice = data.price; currency = data.currency; isFetching = false } } else { await MainActor.run { isFetching = false } } }
    }

    func save() {
        if isEditing, let evt = item {
            evt.ticker = ticker.uppercased()
            evt.currentPrice = currentPrice
            evt.targetPrice = targetPrice
            evt.currentPE = currentPE
            evt.forwardPE = forwardPE
            evt.historicalPE10Y = historicalPE10Y
            evt.guruFocusPrice = guruFocusPrice
            evt.tipRanksPrice = tipRanksPrice
            evt.peg = peg
            evt.currency = currency
            evt.note = note
            viewModel.objectWillChange.send()
        } else {
            let newItem = WatchlistItem(
                ticker: ticker.uppercased(),
                currentPrice: currentPrice,
                targetPrice: targetPrice,
                currentPE: currentPE,
                forwardPE: forwardPE,
                historicalPE10Y: historicalPE10Y,
                guruFocusPrice: guruFocusPrice,
                tipRanksPrice: tipRanksPrice,
                peg: peg,
                currency: currency,
                note: note
            )
            context.insert(newItem)
            viewModel.watchlistItems.append(newItem)
        }
        dismiss()
    }
}

// =========================================================================
// MARK: - FULL SCREEN ZOOM MODAL
// =========================================================================

struct WatchListFullScreenChartView: View {
    @Environment(\.dismiss) var dismiss
    let zoomType: WatchListChartZoomType
    let items: [WatchlistItem]
    let marginOfSafety: Double
    @Binding var privacyMode: Bool
    
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var labSelectedItemID: UUID?

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Text(titleForZoom).font(.title).fontWeight(.bold)
                Spacer()
                Button(action: { dismiss() }) { Image(systemName: "xmark.circle.fill").font(.title).foregroundColor(.secondary) }.buttonStyle(.plain)
            }
            
            switch zoomType {
            case .priceComparison:
                WatchListPriceComparisonChart(viewModel: viewModel, items: items, marginOfSafety: marginOfSafety, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
            case .peComparison:
                WatchListPEComparisonChart(items: items, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
            case .pegComparison:
                WatchListPEGChart(items: items, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
            case .potentialUpside:
                WatchListUpsideChart(items: items, marginOfSafety: marginOfSafety, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
            case .labScore:
                if let id = labSelectedItemID, let idx = items.firstIndex(where: { $0.id == id }) {
                    WatchlistLabScoreChart(viewModel: viewModel, itemIndex: idx, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
                } else {
                    Text("No stock selected").foregroundColor(.secondary)
                }
            case .labRadar:
                if let id = labSelectedItemID, let idx = items.firstIndex(where: { $0.id == id }) {
                    WatchlistLabRadarChart(viewModel: viewModel, itemIndex: idx, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
                } else {
                    Text("No stock selected").foregroundColor(.secondary)
                }
            }
        }.padding(30).frame(minWidth: 900, minHeight: 700)
    }
    
    var titleForZoom: String {
        switch zoomType {
        case .priceComparison: return "Valuation & Target Prices Comparison"
        case .peComparison: return "PE Valuation (Current vs Fwd vs 10Y)"
        case .pegComparison: return "PEG Ratio Analysis"
        case .potentialUpside: return "Potential Upside % (Target vs Fair Price)"
        case .labScore: return "Analyzed Stock vs Portfolio Avg"
        case .labRadar: return "Stock Radar Profile"
        }
    }
}

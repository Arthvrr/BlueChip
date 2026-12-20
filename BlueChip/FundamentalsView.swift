import SwiftUI
import SwiftData
import Charts
import Combine

// =========================================================================
// MARK: - LOGIQUE DE SCORING INTERNE
// =========================================================================

struct ScoreEngine {
    static func getScoreStatus(value: Double, criterion: FundamentalCriterion) -> (points: Double, status: ScoreStatus) {
        if criterion.type == .boolean {
            if value == 1.0 {
                return (2.0 * criterion.weight, .premium)
            } else {
                return (0.0, .failed)
            }
        } else {
            if criterion.isHigherBetter {
                if value >= criterion.premiumThreshold { return (2.0 * criterion.weight, .premium) }
                else if value >= criterion.standardThreshold { return (1.0 * criterion.weight, .standard) }
                else { return (0.0, .failed) }
            } else {
                if value <= criterion.premiumThreshold { return (2.0 * criterion.weight, .premium) }
                else if value <= criterion.standardThreshold { return (1.0 * criterion.weight, .standard) }
                else { return (0.0, .failed) }
            }
        }
    }
    
    enum ScoreStatus { case premium, standard, failed, none }
}

enum FundamentalsChartZoomType: String, Identifiable {
    case totalScore, sectionScore, lineChart, polarChart, radarChart, qualityMatrix, scoreComposition
    var id: String { self.rawValue }
}

// =========================================================================
// MARK: - MAIN FUNDAMENTALS VIEW
// =========================================================================

struct FundamentalsView: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    @Environment(\.modelContext) private var context
    
    @State private var showAddCriterion: Bool = false
    @State private var showReorderSheet: Bool = false
    @State private var editingCriterion: FundamentalCriterion? = nil
    @State private var editingCell: (position: Position, criterion: FundamentalCriterion)? = nil
    @State private var viewingHistoryCell: (position: Position, criterion: FundamentalCriterion)? = nil
    @State private var chartToZoom: FundamentalsChartZoomType? = nil
    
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
    
    func color(for section: String) -> Color {
        let sortedSections = Array(Set(viewModel.fundamentalCriteria.map { $0.section })).sorted()
        if let idx = sortedSections.firstIndex(of: section) {
            let colors: [Color] = [.blue, .green, .purple, .orange, .pink, .teal, .mint, .indigo]
            return colors[idx % colors.count].opacity(0.2)
        }
        return .gray.opacity(0.2)
    }
    
    func solidColor(for section: String) -> Color {
        let sortedSections = Array(Set(viewModel.fundamentalCriteria.map { $0.section })).sorted()
        if let idx = sortedSections.firstIndex(of: section) {
            let colors: [Color] = [.blue, .green, .purple, .orange, .pink, .teal, .mint, .indigo]
            return colors[idx % colors.count]
        }
        return .gray
    }
    
    func colorForTicker(_ ticker: String) -> Color {
        return viewModel.color(for: ticker)
    }
    
    var maxPossibleScore: Double {
        viewModel.fundamentalCriteria.reduce(0) { $0 + ($1.weight * 2.0) }
    }
    
    func getTotalScore(for pos: Position) -> Double {
        var total = 0.0
        for crit in viewModel.fundamentalCriteria {
            if let val = pos.fundamentalValues?[crit.id.uuidString] {
                total += ScoreEngine.getScoreStatus(value: val, criterion: crit).points
            }
        }
        return total
    }
    
    func getSectionMaxScore(section: String) -> Double {
        let crits = viewModel.fundamentalCriteria.filter { $0.section == section }
        return crits.reduce(0) { $0 + ($1.weight * 2.0) }
    }
    
    func getStockSectionScorePct(pos: Position, section: String) -> Double {
        let crits = viewModel.fundamentalCriteria.filter { $0.section == section }
        var total = 0.0
        for crit in crits {
            if let val = pos.fundamentalValues?[crit.id.uuidString] {
                total += ScoreEngine.getScoreStatus(value: val, criterion: crit).points
            }
        }
        let maxScore = getSectionMaxScore(section: section)
        guard maxScore > 0 else { return 0 }
        return (total / maxScore) * 100.0
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: 24) {
                
                // 1. DASHBOARD
                FundamentalsDashboardSection(
                    viewModel: viewModel,
                    privacyMode: $privacyMode,
                    maxPossibleScore: maxPossibleScore,
                    getTotalScore: getTotalScore
                )
                
                // 2. SPREADSHEET
                FundamentalsSpreadsheetSection(
                    viewModel: viewModel,
                    groupedCriteria: groupedCriteria,
                    colorForSection: color,
                    getTotalScore: getTotalScore,
                    privacyMode: $privacyMode,
                    onCellTap: { pos, crit in editingCell = (pos, crit) },
                    onHistoryTap: { pos, crit in viewingHistoryCell = (pos, crit) },
                    onCriterionTap: { crit in editingCriterion = crit },
                    onAddCriterion: { showAddCriterion = true },
                    onReorder: { showReorderSheet = true }
                )
                
                // 3. SECTIONS GRAPHIQUES
                VStack(alignment: .leading, spacing: 12) {
                    Text("Quality & Composition Breakdown").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
                    HStack(alignment: .top, spacing: 24) {
                        FundamentalsTotalScoreChart(
                            viewModel: viewModel,
                            maxPossibleScore: maxPossibleScore,
                            getTotalScore: getTotalScore,
                            privacyMode: $privacyMode,
                            expandedChart: $chartToZoom
                        )
                        
                        FundamentalsScoreCompositionChart(
                            viewModel: viewModel,
                            uniqueSections: Array(Set(viewModel.fundamentalCriteria.map { $0.section })).sorted(),
                            solidColorForSection: solidColor,
                            getStockSectionScorePct: getStockSectionScorePct,
                            privacyMode: $privacyMode,
                            expandedChart: $chartToZoom
                        )
                    }
                }
                
                VStack(alignment: .leading, spacing: 12) {
                    Text("Quality Matrix & Segment Analysis").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
                    HStack(alignment: .top, spacing: 24) {
                        FundamentalsQualityMatrixChart(
                            viewModel: viewModel,
                            maxPossibleScore: maxPossibleScore,
                            getTotalScore: getTotalScore,
                            colorForTicker: colorForTicker,
                            privacyMode: $privacyMode,
                            expandedChart: $chartToZoom
                        )
                        
                        FundamentalsLineChart(
                            viewModel: viewModel,
                            uniqueSections: Array(Set(viewModel.fundamentalCriteria.map { $0.section })).sorted(),
                            getStockSectionScorePct: getStockSectionScorePct,
                            colorForTicker: colorForTicker,
                            privacyMode: $privacyMode,
                            expandedChart: $chartToZoom
                        )
                    }
                }
                
                VStack(alignment: .leading, spacing: 12) {
                    Text("Radar & Polar Quality Profiles").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
                    HStack(alignment: .top, spacing: 24) {
                        FundamentalsPolarChart(
                            viewModel: viewModel,
                            uniqueSections: Array(Set(viewModel.fundamentalCriteria.map { $0.section })).sorted(),
                            getStockSectionScorePct: getStockSectionScorePct,
                            colorForSection: color,
                            privacyMode: $privacyMode,
                            expandedChart: $chartToZoom
                        )
                        
                        FundamentalsRadarChart(
                            viewModel: viewModel,
                            uniqueSections: Array(Set(viewModel.fundamentalCriteria.map { $0.section })).sorted(),
                            getStockSectionScorePct: getStockSectionScorePct,
                            colorForTicker: colorForTicker,
                            privacyMode: $privacyMode,
                            expandedChart: $chartToZoom
                        )
                    }
                }
            }
            .padding()
        }
        .rememberScroll(tab: .fundamentals)
        .sheet(isPresented: $showAddCriterion) { CriterionFormSheet(viewModel: viewModel, criterionToEdit: nil) }
        .sheet(item: $editingCriterion) { crit in CriterionFormSheet(viewModel: viewModel, criterionToEdit: crit) }
        .sheet(isPresented: $showReorderSheet) { ReorderScreenerSheet(viewModel: viewModel) }
        .sheet(item: Binding<EditingCellWrapper?>(
            get: { viewingHistoryCell != nil ? EditingCellWrapper(position: viewingHistoryCell!.position, criterion: viewingHistoryCell!.criterion) : nil },
            set: { _ in viewingHistoryCell = nil }
        )) { wrapper in
            FundamentalHistorySheet(
                viewModel: viewModel,
                position: wrapper.position,
                criterion: wrapper.criterion,
                privacyMode: $privacyMode
            )
        }
        .chartZoomRoute(tab: .fundamentals, zoom: $chartToZoom)
        .sheet(item: $chartToZoom) { type in
            FundamentalsFullScreenChartView(
                zoomType: type,
                viewModel: viewModel,
                maxPossibleScore: maxPossibleScore,
                getTotalScore: getTotalScore,
                colorForSection: color,
                solidColorForSection: solidColor,
                uniqueSections: Array(Set(viewModel.fundamentalCriteria.map { $0.section })).sorted(),
                getStockSectionScorePct: getStockSectionScorePct,
                colorForTicker: colorForTicker,
                privacyMode: $privacyMode
            )
        }
    }
    
    // Fonction qui extrait la dernière valeur d'un critère pour une position donnée
    func getLatestFundamentalValue(for pos: Position, criterionId: String) -> Double? {
        let history = pos.fundamentalHistory.filter { $0.criterionId == criterionId }
        return history.max(by: { $0.date < $1.date })?.value
    }
}

// Fonction qui extrait la dernière valeur d'un critère pour une position donnée
func getLatestFundamentalValue(for pos: Position, criterionId: String) -> Double? {
    let history = pos.fundamentalHistory.filter { $0.criterionId == criterionId }
    return history.max(by: { $0.date < $1.date })?.value
}

struct EditingCellWrapper: Identifiable {
    let id = UUID()
    let position: Position
    let criterion: FundamentalCriterion
}

// =========================================================================
// MARK: - DASHBOARD SECTION (MODIFIÉ: Retour à 8 cases)
// =========================================================================

struct FundamentalsDashboardSection: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    let maxPossibleScore: Double
    let getTotalScore: (Position) -> Double
    
    var body: some View {
        VStack(spacing: 16) {
            let trackedStocks = viewModel.positions.filter { ($0.fundamentalValues?.count ?? 0) > 0 }
            
            let avgScore = trackedStocks.isEmpty ? 0 : trackedStocks.reduce(0) { $0 + getTotalScore($1) } / Double(trackedStocks.count)
            let avgScorePct = maxPossibleScore > 0 ? (avgScore / maxPossibleScore) : 0
            
            let bestStock = trackedStocks.max(by: { getTotalScore($0) < getTotalScore($1) })
            let bestScore = bestStock != nil ? getTotalScore(bestStock!) : 0
            
            HStack(spacing: 16) {
                DashboardCard(title: "Tracked Criteria", value: "\(viewModel.fundamentalCriteria.count)", privacyMode: $privacyMode, explanation: "Number of fundamental criteria in your screener. Each one scores up to 2 × its weight per stock.", details: Dictionary(grouping: viewModel.fundamentalCriteria, by: { $0.section }).sorted { $0.key < $1.key }.map { HeaderCardDetail(label: $0.key, value: "\($0.value.count) criteria") })
                DashboardCard(title: "Stocks Analyzed", value: "\(trackedStocks.count) / \(viewModel.positions.count)", privacyMode: $privacyMode, explanation: "Positions with at least one fundamental value filled in, out of all your positions.", details: [HeaderCardDetail(label: "Not analyzed yet", value: viewModel.positions.filter { ($0.fundamentalValues?.count ?? 0) == 0 }.map { $0.ticker }.joined(separator: ", ").isEmpty ? "None" : viewModel.positions.filter { ($0.fundamentalValues?.count ?? 0) == 0 }.map { $0.ticker }.joined(separator: ", "))])
                DashboardCard(title: "Avg Portfolio Quality", value: "\(avgScore.formatted(.number.precision(.fractionLength(1)))) / \(Int(maxPossibleScore))", privacyMode: $privacyMode, explanation: "Average total score of your analyzed stocks. Each criterion gives points according to your thresholds, up to 2 × its weight.", details: [HeaderCardDetail(label: "Analyzed stocks", value: "\(trackedStocks.count)"), HeaderCardDetail(label: "Max possible score", value: "\(Int(maxPossibleScore))"), HeaderCardDetail(label: "Average score", value: avgScore.formatted(.number.precision(.fractionLength(1))), isTotal: true)])
                DashboardCard(title: "Avg Quality Score (%)", value: avgScorePct.formatted(.percent.precision(.fractionLength(1))), privacyMode: $privacyMode, explanation: "The average score expressed as a percentage of the maximum possible score.", details: [HeaderCardDetail(label: "Average score", value: avgScore.formatted(.number.precision(.fractionLength(1)))), HeaderCardDetail(label: "÷ Max possible", value: "\(Int(maxPossibleScore))"), HeaderCardDetail(label: "= Quality", value: hzPct(avgScorePct, decimals: 1), isTotal: true)])
            }
            
            HStack(spacing: 16) {
                DashboardCard(title: "Top Quality Stock", value: bestStock?.ticker ?? "-", privacyMode: $privacyMode, explanation: "The analyzed position with the highest total fundamental score.", details: trackedStocks.sorted { getTotalScore($0) > getTotalScore($1) }.prefix(5).map { HeaderCardDetail(label: $0.ticker, value: getTotalScore($0).formatted(.number.precision(.fractionLength(1))) + " / \(Int(maxPossibleScore))") })
                DashboardCard(title: "Top Stock Score", value: bestStock != nil ? "\(bestScore.formatted(.number.precision(.fractionLength(1))))" : "-", privacyMode: $privacyMode, explanation: "Total score of your best stock, out of the maximum possible score.", details: [HeaderCardDetail(label: "Stock", value: bestStock?.ticker ?? "-"), HeaderCardDetail(label: "Score", value: bestScore.formatted(.number.precision(.fractionLength(1))) + " / \(Int(maxPossibleScore))"), HeaderCardDetail(label: "As %", value: hzPct(maxPossibleScore > 0 ? bestScore / maxPossibleScore : 0, decimals: 1), isTotal: true)])
                DashboardCard(title: "Strongest Section", value: getStrongestSection(), privacyMode: $privacyMode, explanation: "The criteria section where your portfolio scores best: points earned in that section ÷ points possible, across all positions.", details: sectionRanking().map { HeaderCardDetail(label: $0.key, value: hzPct($0.value, decimals: 1)) })
                DashboardCard(title: "Weakest Section", value: getWeakestSection(), privacyMode: $privacyMode, explanation: "The criteria section where your portfolio scores worst. It is a good place to look for weaknesses.", details: sectionRanking().map { HeaderCardDetail(label: $0.key, value: hzPct($0.value, decimals: 1)) })
            }
        }
    }
    
    func getStrongestSection() -> String { return sectionRanking().first?.key ?? "-" }
    func getWeakestSection() -> String { return sectionRanking().last?.key ?? "-" }
    
    func sectionRanking() -> [(key: String, value: Double)] {
        var sectionScores: [String: Double] = [:]
        var sectionMax: [String: Double] = [:]
        
        for crit in viewModel.fundamentalCriteria {
            sectionMax[crit.section, default: 0] += (crit.weight * 2.0 * Double(viewModel.positions.count))
            for pos in viewModel.positions {
                if let val = pos.fundamentalValues?[crit.id.uuidString] {
                    sectionScores[crit.section, default: 0] += ScoreEngine.getScoreStatus(value: val, criterion: crit).points
                }
            }
        }
        
        var pctDict: [String: Double] = [:]
        for (sec, score) in sectionScores {
            let maxScore = sectionMax[sec] ?? 1
            pctDict[sec] = score / maxScore
        }
        
        return pctDict.sorted {
            if abs($0.value - $1.value) > 0.0001 { return $0.value > $1.value }
            return $0.key < $1.key
        }
    }
}

// =========================================================================
// MARK: - THE SPREADSHEET (TABLEAU)
// =========================================================================

struct InfoHeaderCell: View {
    let title: String
    let width: CGFloat
    var body: some View {
        Text(title).font(.caption).fontWeight(.bold).frame(width: width, height: 30)
            .background(Color(NSColor.windowBackgroundColor)).border(Color.gray.opacity(0.2), width: 0.5)
    }
}

struct CriterionHeaderCell: View {
    let crit: FundamentalCriterion
    let width: CGFloat
    let bgColor: Color
    let onEdit: () -> Void
    
    var body: some View {
        Text(crit.name).font(.caption).fontWeight(.bold).frame(width: width, height: 30)
            .background(bgColor.opacity(0.5)).border(Color.gray.opacity(0.2), width: 0.5)
            .help("Weight: \(crit.weight) | Premium: \(crit.premiumThreshold) | Standard: \(crit.standardThreshold) | Double-click to Edit")
            .contentShape(Rectangle())
            .onTapGesture(count: 2, perform: onEdit)
    }
}

struct WeightedAverageCell: View {
    let crit: FundamentalCriterion
    let positions: [Position]
    let totalValue: Double
    let width: CGFloat
    let height: CGFloat
    @Binding var privacyMode: Bool
    
    var body: some View {
        Text(textToShow)
            .font(.subheadline).fontWeight(.bold).foregroundColor(.primary)
            .blur(radius: privacyMode ? 6 : 0)
            .frame(width: width, height: height)
            .background(Color(NSColor.windowBackgroundColor))
            .border(Color.gray.opacity(0.2), width: 0.5)
    }
    
    var textToShow: String {
        if crit.type == .boolean { return "-" }
        else {
            let weightedVal = positions.reduce(0.0) { sum, pos in
                let w = totalValue > 0 ? pos.currentValueEUR / totalValue : 0
                let v = pos.fundamentalValues?[crit.id.uuidString] ?? 0.0
                return sum + (v * w)
            }
            return formatValue(weightedVal, type: crit.type)
        }
    }
    
    func formatValue(_ value: Double?, type: CriterionType) -> String {
        guard let v = value else { return "-" }
        switch type {
        case .boolean: return v == 1.0 ? "Yes" : "No"
        case .percentage: return (v / 100.0).formatted(.percent.precision(.fractionLength(2)))
        case .number: return v.formatted(.number.precision(.fractionLength(2)))
        }
    }
}

struct FundamentalsSpreadsheetSection: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let groupedCriteria: [(section: String, criteria: [FundamentalCriterion])]
    let colorForSection: (String) -> Color
    let getTotalScore: (Position) -> Double
    @Binding var privacyMode: Bool
    let onCellTap: (Position, FundamentalCriterion) -> Void
    let onHistoryTap: (Position, FundamentalCriterion) -> Void
    let onCriterionTap: (FundamentalCriterion) -> Void
    
    let onAddCriterion: () -> Void
    let onReorder: () -> Void
    
    let rowHeight: CGFloat = 40
    let colWidthInfo: CGFloat = 85
    let colWidthCrit: CGFloat = 110
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            
            // MODIFIÉ : Titre du Screener et boutons sur la même ligne
            HStack {
                Text("Screener Data").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
                Spacer()
                Button(action: onReorder) {
                    HStack { Image(systemName: "arrow.up.arrow.down"); Text("Reorder Layout") }
                }.buttonStyle(.bordered)
                
                Button(action: onAddCriterion) {
                    HStack { Image(systemName: "plus"); Text("Add Criterion") }
                }.buttonStyle(.borderedProminent)
            }
            
            if viewModel.fundamentalCriteria.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "tablecells.badge.ellipsis").font(.system(size: 40)).foregroundColor(.secondary.opacity(0.5))
                    Text("No criteria defined. Click 'Add Criterion' to build your screener.").foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 250)
                .background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.gray.opacity(0.2), lineWidth: 1))
            } else {
                ScrollView([.horizontal, .vertical], showsIndicators: true) {
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            Text("INFO").font(.subheadline).fontWeight(.bold).foregroundColor(.secondary).frame(width: colWidthInfo * 3, height: 30)
                                .background(Color(NSColor.windowBackgroundColor)).border(Color.gray.opacity(0.2), width: 0.5)
                            
                            ForEach(groupedCriteria, id: \.section) { group in
                                Text(group.section).font(.subheadline).fontWeight(.bold).frame(width: CGFloat(group.criteria.count) * colWidthCrit, height: 30)
                                    .background(colorForSection(group.section)).border(Color.gray.opacity(0.2), width: 0.5)
                            }
                        }
                        
                        HStack(spacing: 0) {
                            InfoHeaderCell(title: "Ticker", width: colWidthInfo)
                            InfoHeaderCell(title: "Quality", width: colWidthInfo)
                            InfoHeaderCell(title: "Weight", width: colWidthInfo)
                            
                            ForEach(groupedCriteria, id: \.section) { group in
                                ForEach(group.criteria) { crit in
                                    CriterionHeaderCell(crit: crit, width: colWidthCrit, bgColor: colorForSection(group.section)) {
                                        onCriterionTap(crit)
                                    }
                                }
                            }
                        }
                        
                        ForEach(viewModel.positions) { pos in
                            HStack(spacing: 0) {
                                Text(pos.ticker).font(.subheadline).fontWeight(.bold).frame(width: colWidthInfo, height: rowHeight).stockDetailLink(pos.ticker)
                                    .background(Color(NSColor.windowBackgroundColor)).border(Color.gray.opacity(0.2), width: 0.5)
                                
                                Text(getTotalScore(pos).formatted(.number.precision(.fractionLength(1))))
                                    .font(.subheadline).fontWeight(.bold).blur(radius: privacyMode ? 6 : 0)
                                    .frame(width: colWidthInfo, height: rowHeight).background(Color(NSColor.windowBackgroundColor)).border(Color.gray.opacity(0.2), width: 0.5)
                                
                                let totalStocksValue = viewModel.positions.reduce(0) { $0 + $1.currentValueEUR }
                                let weight = totalStocksValue > 0 ? (pos.currentValueEUR / totalStocksValue) : 0
                                Text(weight.formatted(.percent.precision(.fractionLength(2))))
                                    .font(.subheadline).blur(radius: privacyMode ? 6 : 0)
                                    .frame(width: colWidthInfo, height: rowHeight).background(Color(NSColor.windowBackgroundColor)).border(Color.gray.opacity(0.2), width: 0.5)
                                
                                ForEach(groupedCriteria, id: \.section) { group in
                                    ForEach(group.criteria) { crit in
                                        FundamentalsDataCell(
                                            pos: pos,
                                            crit: crit,
                                            privacyMode: $privacyMode,
                                            colWidthCrit: colWidthCrit,
                                            rowHeight: rowHeight,
                                            onCellTap: { onCellTap(pos, crit) },
                                            onHistoryTap: { onHistoryTap(pos, crit) }
                                        )
                                    }
                                }
                            }
                        }
                        
                        Divider()
                        
                        HStack(spacing: 0) {
                            Text("WEIGHTED AVG")
                                .font(.caption).fontWeight(.bold).foregroundColor(.primary)
                                .frame(width: colWidthInfo, height: rowHeight)
                                .background(Color(NSColor.windowBackgroundColor))
                                .border(Color.gray.opacity(0.2), width: 0.5)
                            
                            let totalVal = viewModel.positions.reduce(0) { $0 + $1.currentValueEUR }
                            let weightedScore = viewModel.positions.reduce(0) { sum, pos in
                                let w = totalVal > 0 ? pos.currentValueEUR / totalVal : 0
                                return sum + (getTotalScore(pos) * w)
                            }
                            Text(weightedScore.formatted(.number.precision(.fractionLength(1))))
                                .font(.subheadline).fontWeight(.bold).foregroundColor(.primary)
                                .blur(radius: privacyMode ? 6 : 0)
                                .frame(width: colWidthInfo, height: rowHeight)
                                .background(Color(NSColor.windowBackgroundColor))
                                .border(Color.gray.opacity(0.2), width: 0.5)
                            
                            Text("100%")
                                .font(.subheadline).fontWeight(.bold).foregroundColor(.primary)
                                .frame(width: colWidthInfo, height: rowHeight)
                                .background(Color(NSColor.windowBackgroundColor))
                                .border(Color.gray.opacity(0.2), width: 0.5)
                            
                            ForEach(groupedCriteria, id: \.section) { group in
                                ForEach(group.criteria) { crit in
                                    WeightedAverageCell(
                                        crit: crit,
                                        positions: viewModel.positions,
                                        totalValue: totalVal,
                                        width: colWidthCrit,
                                        height: rowHeight,
                                        privacyMode: $privacyMode
                                    )
                                }
                            }
                        }
                    }
                }
                .background(Color(NSColor.controlBackgroundColor)).cornerRadius(8).overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.2), lineWidth: 1)).frame(maxHeight: 450)
            }
        }
    }
    
    func formatValue(_ value: Double?, type: CriterionType) -> String {
        guard let v = value else { return "-" }
        switch type {
        case .boolean: return v == 1.0 ? "Yes" : "No"
        case .percentage: return (v / 100.0).formatted(.percent.precision(.fractionLength(2)))
        case .number: return v.formatted(.number.precision(.fractionLength(2)))
        }
    }
    
    func statusColor(_ status: ScoreEngine.ScoreStatus) -> Color {
        switch status {
        case .premium: return .green
        case .standard: return .blue
        case .failed: return .red
        case .none: return .secondary
        }
    }
    
    // Sépare le calcul pour éviter le timeout du compilateur
    private func getDisplayData(for pos: Position, crit: FundamentalCriterion) -> (value: Double?, text: String, color: Color) {
        let history = pos.fundamentalHistory.filter { $0.criterionId == crit.id.uuidString }
        let latestVal = history.max(by: { $0.date < $1.date })?.value
        
        let statusInfo = latestVal != nil ? ScoreEngine.getScoreStatus(value: latestVal!, criterion: crit) : (0.0, .none)
        let color = statusColor(statusInfo.status)
        let text = formatValue(latestVal, type: crit.type)
        
        return (latestVal, text, color)
    }
}

// =========================================================================
// MARK: - SHEET : RÉORGANISER LES COLONNES
// =========================================================================

struct ReorderScreenerSheet: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject var viewModel: PortfolioViewModel
    
    @State private var sections: [String] = []
    @State private var criteriaDict: [String: [FundamentalCriterion]] = [:]
    
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Reorder Columns & Criteria").font(.title2).fontWeight(.bold)
                Spacer()
                Button("Done") { saveAndDismiss() }.buttonStyle(.borderedProminent)
            }.padding(20)
            Divider()
            
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("1. Categories (Drag to reorder)").font(.headline).foregroundColor(.secondary)
                    List {
                        ForEach(sections, id: \.self) { sec in Text(sec).fontWeight(.bold) }
                        .onMove { indices, newOffset in sections.move(fromOffsets: indices, toOffset: newOffset) }
                    }.listStyle(.bordered).cornerRadius(8)
                }
                
                VStack(alignment: .leading, spacing: 10) {
                    Text("2. Criteria (Drag within category)").font(.headline).foregroundColor(.secondary)
                    List {
                        ForEach(sections, id: \.self) { sec in
                            Section(header: Text(sec).fontWeight(.bold).foregroundColor(.primary)) {
                                if let crits = criteriaDict[sec] {
                                    ForEach(crits) { crit in Text(crit.name) }
                                    .onMove { indices, newOffset in criteriaDict[sec]?.move(fromOffsets: indices, toOffset: newOffset) }
                                }
                            }
                        }
                    }.listStyle(.bordered).cornerRadius(8)
                }
            }.padding(20)
        }.frame(width: 700, height: 500).onAppear { setupData() }
    }
    
    func setupData() {
        let grouped = Dictionary(grouping: viewModel.fundamentalCriteria, by: { $0.section })
        let sortedGroups = grouped.map { (section: $0.key, criteria: $0.value.sorted(by: { if $0.order == $1.order { return $0.name < $1.name }; return $0.order < $1.order })) }.sorted { group1, group2 in
            let min1 = group1.criteria.map { $0.order }.min() ?? Int.max; let min2 = group2.criteria.map { $0.order }.min() ?? Int.max
            if min1 == min2 { return group1.section < group2.section }; return min1 < min2
        }
        self.sections = sortedGroups.map { $0.section }
        var dict: [String: [FundamentalCriterion]] = [:]
        for group in sortedGroups { dict[group.section] = group.criteria }
        self.criteriaDict = dict
    }
    
    func saveAndDismiss() {
        var newOrderIndex = 0
        for sec in sections {
            if let crits = criteriaDict[sec] {
                for crit in crits {
                    if let actualCrit = viewModel.fundamentalCriteria.first(where: { $0.id == crit.id }) {
                        actualCrit.order = newOrderIndex; newOrderIndex += 1
                    }
                }
            }
        }
        viewModel.objectWillChange.send()
        dismiss()
    }
}

// =========================================================================
// MARK: - VISUAL ANALYTICS (CHARTS)
// =========================================================================

struct FundamentalsTotalScoreTooltip: View {
    let ticker: String
    let score: Double
    let privacyMode: Bool
    
    var body: some View {
        VStack(alignment: .center, spacing: 4) {
            Text(ticker).font(.caption.bold())
            Text("\(score.formatted(.number.precision(.fractionLength(1)))) pts").font(.caption2).blur(radius: privacyMode ? 6 : 0)
        }
        .padding(6)
        .background(Color(NSColor.windowBackgroundColor).opacity(0.95))
        .cornerRadius(6)
        .shadow(radius: 4)
        .fixedSize() // MODIFIÉ : Assure un survol ultra compact
    }
}

struct FundamentalsTotalScoreChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let maxPossibleScore: Double
    let getTotalScore: (Position) -> Double
    @Binding var privacyMode: Bool
    var isExpanded: Bool = false
    @Binding var expandedChart: FundamentalsChartZoomType?
    
    @State private var hoveredTicker: String? = nil
    @State private var hiddenTickers: Set<String> = []
    @State private var hiddenMetrics: Set<String> = [] // Pour la moyenne

    var body: some View {
        let filteredPositions = viewModel.positions.filter { !hiddenTickers.contains($0.ticker) }
        
        VStack {
            HStack {
                if !isExpanded { Text("Quality Score Comparison").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded {
                    Button(action: { expandedChart = .totalScore }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain)
                }
            }.padding(.bottom, 4)
            
            VStack(spacing: 4) {
                Button(action: { withAnimation { if hiddenMetrics.contains("Average") { hiddenMetrics.remove("Average") } else { hiddenMetrics.insert("Average") } } }) {
                    HStack(spacing: 6) { Rectangle().fill(Color.primary.opacity(0.7)).frame(width: 12, height: 2); Text("Portfolio Average").font(.caption).foregroundColor(hiddenMetrics.contains("Average") ? .secondary : .primary) }
                }.buttonStyle(.plain).opacity(hiddenMetrics.contains("Average") ? 0.4 : 1.0)
                
                InteractiveLegendView(items: viewModel.positions.map { $0.ticker }, colorMap: { viewModel.color(for: $0) }, hiddenItems: $hiddenTickers)
            }.padding(.bottom, 8)
            
            if viewModel.fundamentalCriteria.isEmpty || filteredPositions.isEmpty {
                Spacer(); Text("No data").foregroundColor(.secondary); Spacer()
            } else {
                Chart {
                    ForEach(filteredPositions.sorted(by: { getTotalScore($0) > getTotalScore($1) })) { pos in
                        let score = getTotalScore(pos)
                        BarMark(x: .value("Ticker", pos.ticker), y: .value("Score", score))
                            .foregroundStyle(viewModel.color(for: pos.ticker).gradient).cornerRadius(4)
                        
                        // Ligne de repère grise
                        if let hTicker = hoveredTicker, pos.ticker == hTicker {
                            RuleMark(x: .value("Ticker", hTicker))
                                .foregroundStyle(Color.secondary.opacity(0.3))
                                .zIndex(-1)
                        }
                    }
                    
                    // MODIFIÉ : Ligne Average passée à la fin pour être au premier plan + zIndex(10)
                    if !hiddenMetrics.contains("Average") {
                        
                        let avgScore = filteredPositions.isEmpty ? 0 : filteredPositions.reduce(0) { $0 + getTotalScore($1) } / Double(filteredPositions.count)
                        
                        RuleMark(y: .value("Average", avgScore))
                            .foregroundStyle(Color.primary.opacity(0.7)) // Plus visible
                            .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 4]))
                            .zIndex(10) // <-- Force le placement au premier plan
                            .annotation(position: .top, alignment: .leading) {
                                Text("Avg: \(avgScore.formatted(.number.precision(.fractionLength(1))))")
                                    .font(.caption2.bold())
                                    .foregroundColor(.primary)
                                    .padding(.horizontal, 4).padding(.vertical, 2)
                                    .background(Color(NSColor.windowBackgroundColor).opacity(0.8))
                                    .cornerRadius(4)
                                    .blur(radius: privacyMode ? 6 : 0)
                            }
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
                        
                        if let hTicker = hoveredTicker, let pos = filteredPositions.first(where: { $0.ticker == hTicker }) {
                            if let xPosition = proxy.position(forX: hTicker) {
                                FundamentalsTotalScoreTooltip(ticker: hTicker, score: getTotalScore(pos), privacyMode: privacyMode)
                                    .position(x: max(40, min(geometry.size.width - 40, xPosition)), y: 35)
                            }
                        }
                    }
                }
                .chartYScale(domain: [0, max(maxPossibleScore, 1) * 1.1])
                .chartLegend(.hidden)
                .chartXSelection(value: $hoveredTicker)
            }
            HStack { Text("Compares total quality scores across portfolio positions").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }
        .padding().frame(minHeight: isExpanded ? 500 : 360, maxHeight: isExpanded ? .infinity : 360)
        .background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

struct FundamentalsScoreCompositionTooltip: View {
    let ticker: String
    let pos: Position
    let activeSections: [String]
    let getStockSectionScorePct: (Position, String) -> Double
    let solidColorForSection: (String) -> Color
    let privacyMode: Bool
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(ticker).font(.caption.bold())
            ForEach(activeSections, id: \.self) { section in
                let pct = getStockSectionScorePct(pos, section)
                HStack {
                    Circle().fill(solidColorForSection(section)).frame(width: 6, height: 6)
                    Text(section).font(.caption2)
                    Spacer(minLength: 12)
                    Text("\(pct.formatted(.number.precision(.fractionLength(1))))%").font(.caption2.bold()).blur(radius: privacyMode ? 6 : 0)
                }
            }
        }
        .padding(8).background(Color(NSColor.windowBackgroundColor).opacity(0.95)).cornerRadius(8).shadow(radius: 4)
        .fixedSize() // MODIFIÉ : Assure un survol ultra compact
    }
}

struct FundamentalsScoreCompositionChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let uniqueSections: [String]
    let solidColorForSection: (String) -> Color
    let getStockSectionScorePct: (Position, String) -> Double
    @Binding var privacyMode: Bool
    var isExpanded: Bool = false
    @Binding var expandedChart: FundamentalsChartZoomType?
    
    @State private var hoveredTicker: String? = nil
    @State private var hiddenSections: Set<String> = []

    func getPoints(pos: Position, section: String) -> Double {
        let crits = viewModel.fundamentalCriteria.filter { $0.section == section }
        var total = 0.0
        for crit in crits {
            if let val = pos.fundamentalValues?[crit.id.uuidString] {
                total += ScoreEngine.getScoreStatus(value: val, criterion: crit).points
            }
        }
        return total
    }

    var body: some View {
        let activeSections = uniqueSections.filter { !hiddenSections.contains($0) }
        
        VStack {
            HStack {
                if !isExpanded { Text("Score Composition Profile").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded { Button(action: { expandedChart = .scoreComposition }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain) }
            }.padding(.bottom, 4)
            
            InteractiveLegendView(items: uniqueSections, colorMap: solidColorForSection, hiddenItems: $hiddenSections).padding(.bottom, 8)
            
            if uniqueSections.isEmpty || viewModel.positions.isEmpty {
                Spacer(); Text("No data").foregroundColor(.secondary); Spacer()
            } else {
                Chart {
                    ForEach(viewModel.positions) { pos in
                        ForEach(activeSections, id: \.self) { section in
                            let points = getPoints(pos: pos, section: section)
                            BarMark(
                                x: .value("Ticker", pos.ticker),
                                y: .value("Points", points)
                            )
                            .foregroundStyle(solidColorForSection(section))
                        }
                    }
                    if let hTicker = hoveredTicker {
                        RuleMark(x: .value("Ticker", hTicker))
                            .foregroundStyle(Color.secondary.opacity(0.3))
                            .zIndex(-1)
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
                        
                        if let hTicker = hoveredTicker, let pos = viewModel.positions.first(where: { $0.ticker == hTicker }) {
                            if let xPosition = proxy.position(forX: hTicker) {
                                FundamentalsScoreCompositionTooltip(
                                    ticker: hTicker,
                                    pos: pos,
                                    activeSections: activeSections,
                                    getStockSectionScorePct: getStockSectionScorePct,
                                    solidColorForSection: solidColorForSection,
                                    privacyMode: privacyMode
                                )
                                .position(x: max(60, min(geometry.size.width - 60, xPosition)), y: 60)
                            }
                        }
                    }
                }
                .chartLegend(.hidden)
                .chartXSelection(value: $hoveredTicker)
            }
            HStack { Text("Shows the contribution of each fundamental section to the total score").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }.padding().frame(minHeight: isExpanded ? 500 : 360, maxHeight: isExpanded ? .infinity : 360)
        .background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

struct QualityMatrixTooltip: View {
    let ticker: String
    let score: Double
    let weight: Double
    let privacyMode: Bool
    
    var body: some View {
        VStack {
            Text(ticker).font(.caption.bold())
            Text("\(score.formatted(.number.precision(.fractionLength(1)))) pts | \(weight.formatted(.percent.precision(.fractionLength(1))))")
                .font(.caption2)
                .blur(radius: privacyMode ? 6 : 0)
        }
        .padding(6)
        .background(Color(NSColor.windowBackgroundColor).opacity(0.95))
        .cornerRadius(6)
        .shadow(radius: 4)
        .fixedSize() // MODIFIÉ : Assure un survol ultra compact
    }
}

struct FundamentalsQualityMatrixChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let maxPossibleScore: Double
    let getTotalScore: (Position) -> Double
    let colorForTicker: (String) -> Color
    @Binding var privacyMode: Bool
    var isExpanded: Bool = false
    @Binding var expandedChart: FundamentalsChartZoomType?
    
    @State private var hoveredScore: Double? = nil
    @State private var hiddenTickers: Set<String> = []
    
    var filteredPositions: [Position] { viewModel.positions.filter { !hiddenTickers.contains($0.ticker) } }
    var totalValue: Double { viewModel.positions.reduce(0) { $0 + $1.currentValueEUR } }
    
    var hoveredItem: Position? {
        guard let s = hoveredScore else { return nil }
        return filteredPositions.min(by: { abs(getTotalScore($0) - s) < abs(getTotalScore($1) - s) })
    }

    var body: some View {
        VStack {
            HStack {
                if !isExpanded { Text("Quality Matrix (Score vs Weight)").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded { Button(action: { expandedChart = .qualityMatrix }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain) }
            }.padding(.bottom, 4)
            
            InteractiveLegendView(items: viewModel.positions.map { $0.ticker }, colorMap: colorForTicker, hiddenItems: $hiddenTickers).padding(.bottom, 8)
            
            if filteredPositions.isEmpty || maxPossibleScore == 0 {
                Spacer(); Text("No data").foregroundColor(.secondary); Spacer()
            } else {
                Chart(filteredPositions) { pos in
                    let score = getTotalScore(pos)
                    let weight = totalValue > 0 ? (pos.currentValueEUR / totalValue) : 0
                    
                    PointMark(
                        x: .value("Score", score),
                        y: .value("Weight", weight)
                    )
                    .foregroundStyle(colorForTicker(pos.ticker))
                    .symbolSize(100)
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        if hoveredItem?.id == pos.id {
                            QualityMatrixTooltip(ticker: pos.ticker, score: score, weight: weight, privacyMode: privacyMode)
                        } else if isExpanded {
                            Text(pos.ticker).font(.system(size: 8)).foregroundColor(.secondary)
                        }
                    }
                }
                .chartXScale(domain: [0, maxPossibleScore * 1.05])
                .chartYAxis { AxisMarks { value in AxisGridLine(); AxisTick(); if let v = value.as(Double.self) { AxisValueLabel(v.formatted(.percent.precision(.fractionLength(0)))) } } }
                .chartXSelection(value: $hoveredScore)
                .chartLegend(.hidden)
            }
            HStack { Text("Top Right = High Weight + High Quality").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }.padding().frame(minHeight: isExpanded ? 500 : 360, maxHeight: isExpanded ? .infinity : 360)
        .background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

struct FundamentalsLineChartTooltip: View {
    let section: String
    let positions: [Position]
    let getScorePct: (Position, String) -> Double
    let colorForTicker: (String) -> Color
    let privacyMode: Bool
    
    var sortedPositions: [Position] {
        positions.sorted { getScorePct($0, section) > getScorePct($1, section) }
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(section).font(.caption.bold())
            ForEach(sortedPositions) { pos in
                let pct = getScorePct(pos, section)
                HStack {
                    Circle().fill(colorForTicker(pos.ticker)).frame(width: 6, height: 6)
                    Text(pos.ticker).font(.caption2)
                    Spacer(minLength: 12)
                    Text("\(pct.formatted(.number.precision(.fractionLength(1))))%").font(.caption2.bold()).blur(radius: privacyMode ? 6 : 0)
                }
            }
        }
        .padding(8).background(Color(NSColor.windowBackgroundColor).opacity(0.95)).cornerRadius(8).shadow(radius: 4)
        .fixedSize() // MODIFIÉ : Assure un survol ultra compact
    }
}

struct FundamentalsLineChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let uniqueSections: [String]
    let getStockSectionScorePct: (Position, String) -> Double
    let colorForTicker: (String) -> Color
    @Binding var privacyMode: Bool
    var isExpanded: Bool = false
    @Binding var expandedChart: FundamentalsChartZoomType?
    
    @State private var hoveredSection: String? = nil
    @State private var hiddenTickers: Set<String> = []
    @State private var hiddenMetrics: Set<String> = [] // Pour la moyenne
    
    var filteredPositions: [Position] {
        viewModel.positions.filter { !hiddenTickers.contains($0.ticker) }
    }

    var body: some View {
        VStack {
            HStack {
                if !isExpanded { Text("Stock Quality by Segment (%)").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded {
                    Button(action: { expandedChart = .lineChart }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain)
                }
            }.padding(.bottom, 4)
            
            VStack(spacing: 4) {
                Button(action: { withAnimation { if hiddenMetrics.contains("Average") { hiddenMetrics.remove("Average") } else { hiddenMetrics.insert("Average") } } }) {
                    HStack(spacing: 6) { Rectangle().fill(Color.primary.opacity(0.7)).frame(width: 12, height: 2); Text("Average Score").font(.caption).foregroundColor(hiddenMetrics.contains("Average") ? .secondary : .primary) }
                }.buttonStyle(.plain).opacity(hiddenMetrics.contains("Average") ? 0.4 : 1.0)
                
                InteractiveLegendView(items: viewModel.positions.map { $0.ticker }, colorMap: colorForTicker, hiddenItems: $hiddenTickers)
            }.padding(.bottom, 8)
            
            if uniqueSections.isEmpty || filteredPositions.isEmpty {
                Spacer(); Text("No data").foregroundColor(.secondary); Spacer()
            } else {
                Chart {
                    ForEach(filteredPositions) { pos in
                        ForEach(uniqueSections, id: \.self) { section in
                            let pct = getStockSectionScorePct(pos, section)
                            
                            LineMark(
                                x: .value("Section", section),
                                y: .value("Score (%)", pct),
                                series: .value("Ticker", pos.ticker)
                            )
                            .foregroundStyle(colorForTicker(pos.ticker))
                            .interpolationMethod(.linear)
                            
                            PointMark(
                                x: .value("Section", section),
                                y: .value("Score (%)", pct)
                            )
                            .foregroundStyle(colorForTicker(pos.ticker))
                        }
                    }
                    
                    // MODIFIÉ : Ligne Average au premier plan
                    if !hiddenMetrics.contains("Average") {
                        ForEach(uniqueSections, id: \.self) { section in
                            let avgScore = filteredPositions.reduce(0.0) { sum, pos in
                                sum + getStockSectionScorePct(pos, section)
                            } / Double(max(1, filteredPositions.count))
                            
                            LineMark(
                                x: .value("Section", section),
                                y: .value("Score (%)", avgScore),
                                series: .value("Ticker", "Average")
                            )
                            .foregroundStyle(Color.primary.opacity(0.7))
                            .lineStyle(StrokeStyle(lineWidth: 3, dash: [6, 4]))
                            .interpolationMethod(.linear)
                            .zIndex(10) // <-- Force le placement au premier plan
                            
                            PointMark(
                                x: .value("Section", section),
                                y: .value("Score (%)", avgScore)
                            )
                            .foregroundStyle(Color.primary.opacity(0.7))
                            .zIndex(10)
                        }
                    }
                    
                    if let hSection = hoveredSection {
                        RuleMark(x: .value("Section", hSection))
                            .foregroundStyle(Color.secondary.opacity(0.3))
                            .zIndex(-1)
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let location):
                                    if let section: String = proxy.value(atX: location.x) { hoveredSection = section }
                                case .ended:
                                    hoveredSection = nil
                                }
                            }
                        
                        if let hSection = hoveredSection {
                            if let xPosition = proxy.position(forX: hSection) {
                                FundamentalsLineChartTooltip(
                                    section: hSection,
                                    positions: filteredPositions,
                                    getScorePct: getStockSectionScorePct,
                                    colorForTicker: colorForTicker,
                                    privacyMode: privacyMode
                                )
                                .position(x: max(60, min(geometry.size.width - 60, xPosition)), y: 60)
                            }
                        }
                    }
                }
                .chartForegroundStyleScale(mapping: { (ticker: String) -> Color in
                    colorForTicker(ticker)
                })
                .chartYScale(domain: [0, 105]) // Marges pour l'infobulle
                .chartLegend(.hidden)
                .chartXSelection(value: $hoveredSection)
            }
            HStack { Text("Analyzes quality consistency across different fundamental categories").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }
        .padding().frame(minHeight: isExpanded ? 500 : 360, maxHeight: isExpanded ? .infinity : 360)
        .background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

struct FundamentalsPolarChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let uniqueSections: [String]
    let getStockSectionScorePct: (Position, String) -> Double
    let colorForSection: (String) -> Color
    @Binding var privacyMode: Bool
    var isExpanded: Bool = false
    @Binding var expandedChart: FundamentalsChartZoomType?
    
    @State private var hoveredAngle: Int? = nil
    @State private var hiddenSections: Set<String> = []

    var weightedSectionScores: [(section: String, score: Double)] {
        let totalStocksValue = viewModel.positions.reduce(0) { $0 + $1.currentValueEUR }
        guard totalStocksValue > 0 else { return [] }
        
        var results: [(String, Double)] = []
        for section in uniqueSections {
            var weightedScore = 0.0
            for pos in viewModel.positions {
                let weight = pos.currentValueEUR / totalStocksValue
                let scorePct = getStockSectionScorePct(pos, section)
                weightedScore += (scorePct * weight)
            }
            results.append((section, weightedScore))
        }
        return results
    }

    var body: some View {
        let filteredScores = weightedSectionScores.filter { !hiddenSections.contains($0.section) }
        
        VStack {
            HStack {
                if !isExpanded { Text("Weighted Portfolio Scorecard").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded {
                    Button(action: { expandedChart = .polarChart }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain)
                }
            }.padding(.bottom, 4)
            
            InteractiveLegendView(items: uniqueSections, colorMap: colorForSection, hiddenItems: $hiddenSections)
                .padding(.bottom, 8)
            
            if filteredScores.isEmpty {
                Spacer(); Text("No data").foregroundColor(.secondary); Spacer()
            } else {
                Chart(Array(filteredScores.enumerated()), id: \.element.section) { index, item in
                    SectorMark(
                        angle: .value("Angle", 1),
                        innerRadius: .ratio(0.1),
                        outerRadius: .ratio(max(item.score, 5) / 100.0),
                        angularInset: 1.0
                    )
                    .foregroundStyle(colorForSection(item.section).opacity(0.8))
                    .cornerRadius(2)
                }
                .chartAngleSelection(value: $hoveredAngle)
                .chartBackground { proxy in
                    GeometryReader { geo in
                        let center = CGPoint(x: geo.frame(in: .local).midX, y: geo.frame(in: .local).midY)
                        let radius = max (0, min(geo.size.width, geo.size.height) / 2 - 30)
                        
                        ForEach(1...5, id: \.self) { i in
                            Circle()
                                .stroke(Color.gray.opacity(0.1), lineWidth: 1)
                                .frame(width: radius * 2 * CGFloat(i)/5, height: radius * 2 * CGFloat(i)/5)
                                .position(center)
                        }
                        
                        if let angle = hoveredAngle, angle >= 0, angle < filteredScores.count {
                            let item = filteredScores[angle]
                            VStack {
                                Text(item.section).font(.caption.bold())
                                Text("Score: \(item.score.formatted(.number.precision(.fractionLength(1))))%")
                                    .font(.caption2).blur(radius: privacyMode ? 6 : 0)
                            }
                            .padding(8).background(Color(NSColor.windowBackgroundColor).opacity(0.95)).cornerRadius(8).shadow(radius: 4)
                            .position(x: center.x, y: center.y)
                        }
                    }
                }
            }
            HStack { Text("Shows the weighted average quality of the entire portfolio by section").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }
        .padding().frame(minHeight: isExpanded ? 500 : 360, maxHeight: isExpanded ? .infinity : 360)
        .background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

struct FundamentalsRadarChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let uniqueSections: [String]
    let getStockSectionScorePct: (Position, String) -> Double
    let colorForTicker: (String) -> Color
    @Binding var privacyMode: Bool
    var isExpanded: Bool = false
    @Binding var expandedChart: FundamentalsChartZoomType?
    
    @State private var hiddenTickers: Set<String> = []
    
    var filteredPositions: [Position] {
        viewModel.positions.filter { !hiddenTickers.contains($0.ticker) }
    }

    var body: some View {
        VStack {
            HStack {
                if !isExpanded { Text("Stock Radar Profiles").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded {
                    Button(action: { expandedChart = .radarChart }) {
                        Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary)
                    }.buttonStyle(.plain)
                }
            }.padding(.bottom, 4)
            
            InteractiveLegendView(items: viewModel.positions.map { $0.ticker }, colorMap: colorForTicker, hiddenItems: $hiddenTickers)
                .padding(.bottom, 8)
            
            if uniqueSections.isEmpty || filteredPositions.isEmpty {
                Spacer(); Text("No data").foregroundColor(.secondary); Spacer()
            } else {
                GeometryReader { geo in
                    let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                    let radius = max (0, min(geo.size.width, geo.size.height) / 2 - 30)
                    let dataCount = uniqueSections.count
                    
                    ZStack {
                        ForEach(1...5, id: \.self) { i in
                            RadarPolygon(dataCount: dataCount, radius: radius * CGFloat(i) / 5)
                                .stroke(Color.gray.opacity(0.2), lineWidth: 1)
                        }
                        
                        ForEach(0..<dataCount, id: \.self) { i in
                            let angle = CGFloat(i) * (2 * .pi / CGFloat(dataCount)) - .pi / 2
                            Path { p in
                                p.move(to: center)
                                p.addLine(to: CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle)))
                            }.stroke(Color.gray.opacity(0.2), lineWidth: 1)
                            
                            Text(uniqueSections[i])
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .position(x: center.x + (radius + 25) * cos(angle), y: center.y + (radius + 25) * sin(angle))
                        }
                        
                        ForEach(filteredPositions) { pos in
                            let values = uniqueSections.map { getStockSectionScorePct(pos, $0) / 100.0 }
                            RadarDataPolygon(values: values, radius: radius)
                                .fill(colorForTicker(pos.ticker).opacity(0.15))
                            RadarDataPolygon(values: values, radius: radius)
                                .stroke(colorForTicker(pos.ticker), lineWidth: 2)
                        }
                    }
                }
            }
            HStack { Text("Visualizes the shape of each stock's quality profile").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }.padding(.top, 4)
        }
        .padding().frame(minHeight: isExpanded ? 500 : 360, maxHeight: isExpanded ? .infinity : 360)
        .background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

struct RadarPolygon: Shape {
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

struct RadarDataPolygon: Shape {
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
// MARK: - FULLSCREEN ZOOM FOR FUNDAMENTALS
// =========================================================================

struct FundamentalsFullScreenChartView: View {
    @Environment(\.dismiss) var dismiss
    let zoomType: FundamentalsChartZoomType
    @ObservedObject var viewModel: PortfolioViewModel
    let maxPossibleScore: Double
    let getTotalScore: (Position) -> Double
    let colorForSection: (String) -> Color
    let solidColorForSection: (String) -> Color
    let uniqueSections: [String]
    let getStockSectionScorePct: (Position, String) -> Double
    let colorForTicker: (String) -> Color
    @Binding var privacyMode: Bool

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Text(titleForZoom).font(.title).fontWeight(.bold)
                Spacer()
                Button(action: { dismiss() }) { Image(systemName: "xmark.circle.fill").font(.title).foregroundColor(.secondary) }.buttonStyle(.plain)
            }
            
            switch zoomType {
            case .totalScore:
                FundamentalsTotalScoreChart(viewModel: viewModel, maxPossibleScore: maxPossibleScore, getTotalScore: getTotalScore, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
            case .sectionScore:
                Text("Not used")
            case .lineChart:
                FundamentalsLineChart(viewModel: viewModel, uniqueSections: uniqueSections, getStockSectionScorePct: getStockSectionScorePct, colorForTicker: colorForTicker, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
            case .polarChart:
                FundamentalsPolarChart(viewModel: viewModel, uniqueSections: uniqueSections, getStockSectionScorePct: getStockSectionScorePct, colorForSection: colorForSection, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
            case .radarChart:
                FundamentalsRadarChart(viewModel: viewModel, uniqueSections: uniqueSections, getStockSectionScorePct: getStockSectionScorePct, colorForTicker: colorForTicker, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
            case .qualityMatrix:
                FundamentalsQualityMatrixChart(viewModel: viewModel, maxPossibleScore: maxPossibleScore, getTotalScore: getTotalScore, colorForTicker: colorForTicker, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
            case .scoreComposition:
                FundamentalsScoreCompositionChart(viewModel: viewModel, uniqueSections: uniqueSections, solidColorForSection: solidColorForSection, getStockSectionScorePct: getStockSectionScorePct, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
            }
        }.padding(30).frame(minWidth: 900, minHeight: 700)
    }
    
    var titleForZoom: String {
        switch zoomType {
        case .totalScore: return "Quality Score Comparison"
        case .sectionScore: return "Strengths & Weaknesses"
        case .lineChart: return "Stock Quality by Segment (%)"
        case .polarChart: return "Weighted Portfolio Scorecard"
        case .radarChart: return "Stock Radar Profiles"
        case .qualityMatrix: return "Quality Matrix (Score vs Weight)"
        case .scoreComposition: return "Score Composition Profile"
        }
    }
}

// =========================================================================
// MARK: - PANEL UNIQUE & MODERNE : AJOUT ET ÉDITION DE CRITÈRE
// =========================================================================

struct CriterionFormSheet: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject var viewModel: PortfolioViewModel
    @Environment(\.modelContext) private var context
    let criterionToEdit: FundamentalCriterion?
    
    @State private var name: String = ""
    @State private var sectionStr: String = ""
    @State private var weight: Double = 1.0
    @State private var type: CriterionType = .percentage
    @State private var isHigherBetter: Bool = true
    @State private var premiumThreshold: Double = 15.0
    @State private var standardThreshold: Double = 8.0
    @State private var referenceLink: String = ""
    
    var isEditing: Bool { criterionToEdit != nil }
    
    var uniqueSections: [String] {
        Array(Set(viewModel.fundamentalCriteria.map { $0.section })).sorted()
    }
    
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(isEditing ? "Edit Criterion" : "Add New Criterion")
                    .font(.title2).fontWeight(.bold)
                Spacer()
                Button(action: { dismiss() }) {
                    Image(systemName: "xmark.circle.fill").font(.title2).foregroundColor(.secondary)
                }.buttonStyle(.plain)
            }
            .padding(20)
            
            Divider()
            
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 20) {
                    
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Criterion Definition").font(.headline).foregroundColor(.secondary)
                        
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Criterion Name").font(.caption).fontWeight(.bold).foregroundColor(.secondary)
                            TextField("e.g. Net Margin, Debt to Equity", text: $name)
                                .textFieldStyle(.roundedBorder)
                        }
                        
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Section Category").font(.caption).fontWeight(.bold).foregroundColor(.secondary)
                            TextField("e.g. PROFITABILITY, GROWTH", text: $sectionStr)
                                .textFieldStyle(.roundedBorder)
                                .onChange(of: sectionStr) { sectionStr = sectionStr.uppercased() }
                            
                            if !uniqueSections.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        ForEach(uniqueSections, id: \.self) { sec in
                                            Button(action: { sectionStr = sec }) {
                                                Text(sec)
                                                    .font(.caption2)
                                                    .fontWeight(.semibold)
                                                    .padding(.horizontal, 8)
                                                    .padding(.vertical, 4)
                                                    .background(sectionStr == sec ? Color.blue.opacity(0.2) : Color(NSColor.windowBackgroundColor))
                                                    .overlay(Capsule().stroke(sectionStr == sec ? Color.blue : Color.gray.opacity(0.3), lineWidth: 1))
                                                    .cornerRadius(12)
                                            }.buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.top, 4)
                                }
                            }
                        }
                        
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Reference Link (Optional)").font(.caption).fontWeight(.bold).foregroundColor(.secondary)
                            TextField("e.g. https://financecharts.com/stocks/{ticker}/metrics", text: $referenceLink)
                                .textFieldStyle(.roundedBorder)
                            Text("Use the `{ticker}` tag to inject the stock ticker automatically.").font(.caption2).foregroundColor(.blue)
                        }
                        
                        HStack(spacing: 16) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Data Type").font(.caption).fontWeight(.bold).foregroundColor(.secondary)
                                Picker("", selection: $type) {
                                    ForEach(CriterionType.allCases, id: \.self) { t in
                                        Text(t.displayName).tag(t)
                                    }
                                }
                                .labelsHidden()
                            }
                            
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Weight (Multiplier)").font(.caption).fontWeight(.bold).foregroundColor(.secondary)
                                TextField("1", value: $weight, format: .number)
                                    .textFieldStyle(.roundedBorder)
                            }
                        }
                    }
                    .padding()
                    .background(Color(NSColor.controlBackgroundColor))
                    .cornerRadius(12)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.gray.opacity(0.15), lineWidth: 1))
                    
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Scoring Rules").font(.headline).foregroundColor(.secondary)
                        
                        if type == .boolean {
                            HStack {
                                Image(systemName: "info.circle.fill").foregroundColor(.blue)
                                Text("Boolean criteria award \(Int(2 * weight)) pts for 'Yes' and 0 pts for 'No'.")
                                    .font(.subheadline)
                            }
                            .padding(.vertical, 4)
                        } else {
                            Toggle("Higher value is better? (Uncheck if lower value is better)", isOn: $isHigherBetter)
                                .font(.subheadline)
                            
                            HStack(spacing: 16) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Premium Threshold").font(.caption).fontWeight(.bold).foregroundColor(.secondary)
                                    TextField("e.g. 20", value: $premiumThreshold, format: .number)
                                        .textFieldStyle(.roundedBorder)
                                }
                                
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Standard Threshold").font(.caption).fontWeight(.bold).foregroundColor(.secondary)
                                    TextField("e.g. 10", value: $standardThreshold, format: .number)
                                        .textFieldStyle(.roundedBorder)
                                }
                            }
                            
                            let premPts = (2 * weight).formatted(.number.precision(.fractionLength(0...2)))
                            let stdPts = (1 * weight).formatted(.number.precision(.fractionLength(0...2)))
                            Text("• Premium threshold awards **\(premPts) pts**.\n• Standard threshold awards **\(stdPts) pts**.")
                                .font(.caption).foregroundColor(.blue)
                        }
                    }
                    .padding()
                    .background(Color(NSColor.controlBackgroundColor))
                    .cornerRadius(12)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.gray.opacity(0.15), lineWidth: 1))
                }
                .padding(20)
            }
            
            Divider()
            
            HStack {
                if isEditing {
                    Button(role: .destructive, action: {
                        if let crit = criterionToEdit {
                            context.delete(crit)
                            viewModel.fundamentalCriteria.removeAll { $0.id == crit.id }
                        }
                        dismiss()
                    }) {
                        Label("Delete Criterion", systemImage: "trash")
                    }
                }
                
                Spacer()
                
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                
                Button(isEditing ? "Save Changes" : "Add Criterion") {
                    if isEditing, let crit = criterionToEdit {
                        crit.name = name
                        crit.section = sectionStr.isEmpty ? "UNCATEGORIZED" : sectionStr
                        crit.weight = weight
                        crit.type = type
                        crit.isHigherBetter = isHigherBetter
                        crit.premiumThreshold = premiumThreshold
                        crit.standardThreshold = standardThreshold
                        crit.referenceLink = referenceLink
                        
                        viewModel.objectWillChange.send()
                    } else {
                        let newOrder = viewModel.fundamentalCriteria.count
                        let newCrit = FundamentalCriterion(
                            id: UUID(), name: name, section: sectionStr.isEmpty ? "UNCATEGORIZED" : sectionStr, weight: weight, type: type,
                            isHigherBetter: isHigherBetter, premiumThreshold: premiumThreshold, standardThreshold: standardThreshold, referenceLink: referenceLink, order: newOrder
                        )
                        context.insert(newCrit)
                        viewModel.fundamentalCriteria.append(newCrit)
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(name.isEmpty || sectionStr.isEmpty)
            }
            .padding(20)
        }
        .frame(minWidth: 560, idealWidth: 560, minHeight: 480, idealHeight: 600)
        .onAppear {
            if let crit = criterionToEdit {
                name = crit.name
                sectionStr = crit.section
                weight = crit.weight
                type = crit.type
                isHigherBetter = crit.isHigherBetter
                premiumThreshold = crit.premiumThreshold
                standardThreshold = crit.standardThreshold
                referenceLink = crit.referenceLink
            }
        }
    }
}

// =========================================================================
// MARK: - SHEET : ENTRER UNE VALEUR POUR UNE ACTION
// =========================================================================

// =========================================================================
// MARK: - SHEET : ENTRER UNE VALEUR POUR UNE ACTION
// =========================================================================

struct ValueEntrySheet: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject var viewModel: PortfolioViewModel
    let position: Position
    let criterion: FundamentalCriterion
    
    @State private var inputValue: Double? = nil
    @State private var boolValue: Bool = false
    
    var dynamicURL: URL? {
        if !criterion.referenceLink.isEmpty {
            let urlString = criterion.referenceLink.replacingOccurrences(of: "{ticker}", with: position.ticker)
            return URL(string: urlString)
        }
        return nil
    }
    
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Edit \(criterion.name)").font(.headline).fontWeight(.bold)
                Spacer()
                Button(action: { dismiss() }) { Image(systemName: "xmark.circle.fill").foregroundColor(.secondary) }.buttonStyle(.plain)
            }.padding()
            Divider()
            
            VStack(spacing: 20) {
                Text(position.ticker).font(.title).fontWeight(.bold).foregroundColor(.blue)
                
                if let url = dynamicURL {
                    HStack(spacing: 8) {
                        Link(destination: url) {
                            HStack {
                                Image(systemName: "safari")
                                Text("Open Data Source")
                            }
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundColor(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(Color.blue)
                            .cornerRadius(8)
                        }
                        
                        Button(action: {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(url.absoluteString, forType: .string)
                        }) {
                            Image(systemName: "doc.on.clipboard.fill")
                                .foregroundColor(.blue)
                                .padding(10)
                                .background(Color.blue.opacity(0.15))
                                .cornerRadius(8)
                        }
                        .buttonStyle(.plain)
                        .help("Copy link to clipboard")
                    }
                    .padding(.bottom, 4)
                }
                
                if criterion.type == .boolean {
                    Toggle("Is the condition met? (Yes/No)", isOn: $boolValue)
                        .toggleStyle(.switch)
                } else {
                    let unit = criterion.type == .percentage ? "%" : ""
                    HStack {
                        TextField("Enter value", value: $inputValue, format: .number)
                            .textFieldStyle(.roundedBorder)
                        if !unit.isEmpty { Text(unit).fontWeight(.bold) }
                    }
                }
                
                HStack {
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("Save") {
                        let finalValue: Double
                        if criterion.type == .boolean {
                            finalValue = boolValue ? 1.0 : 0.0
                        } else {
                            finalValue = inputValue ?? 0.0
                        }
                        
                        let critKey = criterion.id.uuidString
                        
                        // 1. Sauvegarder dans l'historique
                        let newHistory = FundamentalValueHistory(criterionId: critKey, date: Date(), value: finalValue)
                        position.fundamentalHistory.append(newHistory)
                        
                        // 2. Mettre à jour l'ancienne structure (utile pour le scoring global actuel)
                        viewModel.updateFundamentalValue(for: position.id, criterionId: criterion.id, value: finalValue)
                        
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding()
        }
        .frame(width: 350)
        .onAppear {
            if let existing = position.fundamentalValues?[criterion.id.uuidString] {
                if criterion.type == .boolean {
                    boolValue = (existing == 1.0)
                } else {
                    inputValue = existing
                }
            }
        }
    }
}

// =========================================================================
// MARK: - SHEET : HISTORIQUE D'UN CRITÈRE (SIMPLE CLIC)
// =========================================================================

// =========================================================================
// MARK: - SHEET : HISTORIQUE & AJOUT D'UN CRITÈRE (SIMPLE CLIC)
// =========================================================================

struct FundamentalHistorySheet: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject var viewModel: PortfolioViewModel
    let position: Position
    let criterion: FundamentalCriterion
    @Binding var privacyMode: Bool
    
    // États pour l'ajout d'une valeur
    @State private var showAddForm: Bool = false
    @State private var newDate: Date = Date()
    @State private var newValue: Double? = nil
    @State private var newBoolValue: Bool = false
    
    // État pour le survol du graphique
    @State private var hoveredEntry: FundamentalValueHistory? = nil
    
    var critKey: String { criterion.id.uuidString }
    
    // FIX : La génération du lien dynamique, avec nettoyage des espaces et caractères indésirables
    var dynamicURL: URL? {
        if !criterion.referenceLink.isEmpty {
            // Nettoyage des espaces et ponctuations parasites en début de chaîne
            let cleanLink = criterion.referenceLink.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,:;")))
            let urlString = cleanLink.replacingOccurrences(of: "{ticker}", with: position.ticker)
            return URL(string: urlString)
        }
        return nil
    }
    
    var history: [FundamentalValueHistory] {
        position.fundamentalHistory
            .filter { $0.criterionId == critKey }
            .sorted(by: { $0.date < $1.date })
    }
    
    var averageValue: Double {
        guard !history.isEmpty else { return 0.0 }
        let sum = history.reduce(0.0) { $0 + $1.value }
        return sum / Double(history.count)
    }
    
    // Moyenne pondérée du portefeuille pour ce critère
    var portfolioWeightedAverage: Double {
        let totalValue = viewModel.positions.reduce(0.0) { $0 + $1.currentValueEUR }
        guard totalValue > 0 else { return 0.0 }
        return viewModel.positions.reduce(0.0) { sum, pos in
            let weight = pos.currentValueEUR / totalValue
            let posHistory = pos.fundamentalHistory.filter { $0.criterionId == critKey }
            let val = posHistory.max(by: { $0.date < $1.date })?.value ?? pos.fundamentalValues?[critKey] ?? 0.0
            return sum + (val * weight)
        }
    }
    
    let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f
    }()
    
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // HEADER AVEC BOUTON ADD À GAUCHE DE LA CROIX
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(position.ticker) — \(criterion.name)").font(.title2).fontWeight(.bold)
                    Text("Historical Criterion Evolution").font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                
                // AFFICHAGE CONDITIONNEL DU LIEN ET DU BOUTON COPIE
                if let url = dynamicURL {
                    HStack(spacing: 6) {
                        Link(destination: url) {
                            Label("Data Source", systemImage: "safari")
                                .font(.subheadline)
                        }
                        .buttonStyle(.bordered)
                        
                        Button(action: {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(url.absoluteString, forType: .string)
                        }) {
                            Image(systemName: "doc.on.clipboard.fill")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.bordered)
                        .help("Copy link to clipboard")
                    }
                }
                
                Button(action: {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showAddForm.toggle()
                    }
                }) {
                    Label(showAddForm ? "Close Form" : "Add", systemImage: showAddForm ? "minus" : "plus")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                }
                .buttonStyle(.borderedProminent)
                
                Button(action: { dismiss() }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
            
            Divider()
            
            // FORMULAIRE D'AJOUT DÉPLIANT (VALEUR + DATE)
            if showAddForm {
                HStack(spacing: 16) {
                    DatePicker("Date:", selection: $newDate, displayedComponents: .date)
                        .frame(width: 170)
                    
                    if criterion.type == .boolean {
                        Toggle("Condition met (Yes/No)", isOn: $newBoolValue)
                            .toggleStyle(.switch)
                    } else {
                        HStack(spacing: 6) {
                            Text("Value:")
                            TextField("0.00", value: $newValue, format: .number)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 100)
                            if criterion.type == .percentage {
                                Text("%").fontWeight(.bold).foregroundColor(.secondary)
                            }
                        }
                    }
                    
                    Spacer()
                    
                    Button("Save Entry") {
                        addNewEntry()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(criterion.type != .boolean && newValue == nil)
                }
                .padding(12)
                .background(Color.blue.opacity(0.08))
                .cornerRadius(10)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.blue.opacity(0.25), lineWidth: 1))
            }
            
            if history.isEmpty {
                Spacer()
                Text("No historical data recorded for this criterion yet.\nClick '+ Add' in the top right to log a value.")
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                Spacer()
            } else {
                // CARTES DE RÉSUMÉ + LÉGENDE DES LIGNES
                HStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Latest Value").font(.caption).foregroundColor(.secondary)
                        Text(formatValue(history.last?.value, type: criterion.type))
                            .font(.title3).fontWeight(.bold)
                            .blur(radius: privacyMode ? 6 : 0)
                    }
                    Divider().frame(height: 30)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 4) {
                            Circle().fill(Color.blue).frame(width: 7, height: 7)
                            Text("Historical Average").font(.caption).foregroundColor(.secondary)
                        }
                        Text(formatValue(averageValue, type: criterion.type))
                            .font(.title3).fontWeight(.bold)
                            .foregroundColor(.blue)
                            .blur(radius: privacyMode ? 6 : 0)
                    }
                    if criterion.type != .boolean {
                        Divider().frame(height: 30)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 4) {
                                Circle().fill(Color.orange).frame(width: 7, height: 7)
                                Text("Portfolio Weighted Avg").font(.caption).foregroundColor(.secondary)
                            }
                            Text(formatValue(portfolioWeightedAverage, type: criterion.type))
                                .font(.title3).fontWeight(.bold)
                                .foregroundColor(.orange)
                                .blur(radius: privacyMode ? 6 : 0)
                        }
                    }
                    Divider().frame(height: 30)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Entries Logged").font(.caption).foregroundColor(.secondary)
                        Text("\(history.count)").font(.title3).fontWeight(.bold)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(NSColor.controlBackgroundColor))
                .cornerRadius(10)
                
                // GRAPHIQUE D'ÉVOLUTION AVEC SURVOL & DOUBLE MOYENNE
                historyChartSection
                
                // LISTE CHRONOLOGIQUE (STACK) AVEC BOUTON CROIX DE SUPPRESSION
                Text("Logged Values History").font(.headline).foregroundColor(.secondary)
                
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(history.reversed()) { log in
                            HStack {
                                Text(dateFormatter.string(from: log.date))
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                                
                                Spacer()
                                
                                Text(formatValue(log.value, type: criterion.type))
                                    .font(.subheadline)
                                    .fontWeight(.bold)
                                    .blur(radius: privacyMode ? 6 : 0)
                                
                                Button(action: {
                                    deleteEntry(log)
                                }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.secondary.opacity(0.7))
                                        .font(.body)
                                }
                                .buttonStyle(.plain)
                                .padding(.leading, 8)
                                .help("Delete this entry")
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(Color(NSColor.controlBackgroundColor))
                            .cornerRadius(8)
                        }
                    }
                }
            }
        }
        .padding(24)
        .frame(minWidth: 700, idealWidth: 700, minHeight: 480, idealHeight: 640)
        .onAppear {
            syncInitialLegacyValueIfNeeded()
        }
    }
    
    // Sous-vue dédiée au graphique pour garder une compilation instantanée
    @ViewBuilder
    private var historyChartSection: some View {
        Chart {
            ForEach(history) { item in
                LineMark(
                    x: .value("Date", item.date),
                    y: .value("Value", item.value)
                )
                .foregroundStyle(Color.blue)
                .lineStyle(StrokeStyle(lineWidth: 2.5))
                .interpolationMethod(.monotone)
                
                PointMark(
                    x: .value("Date", item.date),
                    y: .value("Value", item.value)
                )
                .foregroundStyle(Color.blue)
                .symbolSize(hoveredEntry?.id == item.id ? 110 : 60)
            }
            
            // Ligne 1 : Moyenne historique de l'action
            RuleMark(y: .value("Historical Avg", averageValue))
                .foregroundStyle(Color.blue.opacity(0.6))
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
            
            // Ligne 2 : Moyenne pondérée du portefeuille
            if criterion.type != .boolean {
                RuleMark(y: .value("Portfolio Avg", portfolioWeightedAverage))
                    .foregroundStyle(Color.orange.opacity(0.85))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 3]))
            }
            
            // Indicateur de survol
            if let hovered = hoveredEntry {
                RuleMark(x: .value("Hovered Date", hovered.date))
                    .foregroundStyle(Color.secondary.opacity(0.4))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .annotation(position: .top, alignment: .center, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        VStack(spacing: 2) {
                            Text(dateFormatter.string(from: hovered.date))
                                .font(.caption2)
                                .foregroundColor(.secondary)
                            Text(formatValue(hovered.value, type: criterion.type))
                                .font(.caption.bold())
                                .foregroundColor(.primary)
                                .blur(radius: privacyMode ? 6 : 0)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(NSColor.windowBackgroundColor).opacity(0.95))
                        .cornerRadius(6)
                        .shadow(radius: 3)
                    }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { _ in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            if let hoveredDate: Date = proxy.value(atX: location.x) {
                                hoveredEntry = history.min(by: {
                                    abs($0.date.timeIntervalSince(hoveredDate)) < abs($1.date.timeIntervalSince(hoveredDate))
                                })
                            }
                        case .ended:
                            hoveredEntry = nil
                        }
                    }
            }
        }
        .frame(height: 220)
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
    }
    
    // Synchronise une éventuelle valeur issue du backup JSON pour qu'elle puisse être supprimée ou complétée
    private func syncInitialLegacyValueIfNeeded() {
        let existingHistory = position.fundamentalHistory.filter { $0.criterionId == critKey }
        if existingHistory.isEmpty, let legacyVal = position.fundamentalValues?[critKey] {
            // Date fixe (et non "aujourd'hui") : la vraie date de saisie de cette ancienne valeur est inconnue
            let seeded = FundamentalValueHistory(criterionId: critKey, date: legacyFundamentalHistoryDate, value: legacyVal)
            position.fundamentalHistory.append(seeded)
        }
    }
    
    private func addNewEntry() {
        let finalValue: Double
        if criterion.type == .boolean {
            finalValue = newBoolValue ? 1.0 : 0.0
        } else {
            guard let val = newValue else { return }
            finalValue = val
        }
        
        let entry = FundamentalValueHistory(criterionId: critKey, date: newDate, value: finalValue)
        position.fundamentalHistory.append(entry)
        
        // Met à jour la valeur active du tableau avec l'entrée la plus récente chronologiquement
        let remaining = position.fundamentalHistory.filter { $0.criterionId == critKey }
        if let latest = remaining.max(by: { $0.date < $1.date }) {
            viewModel.updateFundamentalValue(for: position.id, criterionId: criterion.id, value: latest.value)
        }
        
        newValue = nil
        showAddForm = false
        viewModel.objectWillChange.send()
    }
    
    private func deleteEntry(_ entry: FundamentalValueHistory) {
        if hoveredEntry?.id == entry.id {
            hoveredEntry = nil
        }
        position.fundamentalHistory.removeAll { $0.id == entry.id }
        
        let remaining = position.fundamentalHistory.filter { $0.criterionId == critKey }
        if let latest = remaining.max(by: { $0.date < $1.date }) {
            viewModel.updateFundamentalValue(for: position.id, criterionId: criterion.id, value: latest.value)
        } else {
            position.fundamentalValues?.removeValue(forKey: critKey)
        }
        viewModel.objectWillChange.send()
    }
    
    func formatValue(_ value: Double?, type: CriterionType) -> String {
        guard let v = value else { return "-" }
        switch type {
        case .boolean: return v == 1.0 ? "Yes" : "No"
        case .percentage: return (v / 100.0).formatted(.percent.precision(.fractionLength(2)))
        case .number: return v.formatted(.number.precision(.fractionLength(2)))
        }
    }
}

struct FundamentalsDataCell: View {
    let pos: Position
    let crit: FundamentalCriterion
    @Binding var privacyMode: Bool
    let colWidthCrit: CGFloat
    let rowHeight: CGFloat
    let onCellTap: () -> Void
    let onHistoryTap: () -> Void
    
    var body: some View {
        let displayData = getDisplayData()
        
        Text(displayData.text)
            .font(.subheadline)
            .fontWeight(.semibold)
            .foregroundColor(displayData.color)
            .blur(radius: privacyMode ? 6 : 0)
            .frame(width: colWidthCrit, height: rowHeight)
            .background(Color(NSColor.controlBackgroundColor))
            .border(Color.gray.opacity(0.2), width: 0.5)
            .contentShape(Rectangle())
            .onTapGesture {
                onHistoryTap()
            }
    }
    
    private func getDisplayData() -> (value: Double?, text: String, color: Color) {
        let critKey = crit.id.uuidString
        let history = pos.fundamentalHistory.filter { $0.criterionId == critKey }
        
        var latestVal = history.max(by: { $0.date < $1.date })?.value
        if latestVal == nil {
            latestVal = pos.fundamentalValues?[critKey]
        }
        
        let statusInfo = latestVal != nil ? ScoreEngine.getScoreStatus(value: latestVal!, criterion: crit) : (0.0, .none)
        let color = statusColor(statusInfo.status)
        let text = formatValue(latestVal, type: crit.type)
        
        return (latestVal, text, color)
    }
    
    private func statusColor(_ status: ScoreEngine.ScoreStatus) -> Color {
        switch status {
        case .premium: return .green
        case .standard: return .blue
        case .failed: return .red
        case .none: return .secondary
        }
    }
    
    private func formatValue(_ value: Double?, type: CriterionType) -> String {
        guard let v = value else { return "-" }
        switch type {
        case .boolean: return v == 1.0 ? "Yes" : "No"
        case .percentage: return (v / 100.0).formatted(.percent.precision(.fractionLength(2)))
        case .number: return v.formatted(.number.precision(.fractionLength(2)))
        }
    }
}

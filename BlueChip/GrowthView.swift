import SwiftUI
import SwiftData
import Charts
import Combine

// MARK: - SPECIFIC ZOOM ENUM FOR GROWTH
enum GrowthChartZoomType: String, Identifiable {
    case cashVsStocks, capitalVsGains, gainsProvenance
    case annualReturnsCombo, investedVsValue
    case wealthWaterfall, momMultiple
    case tippingPoint, compoundingPie
    var id: String { self.rawValue }
}

struct GrowthView: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    
    @State private var showGoalSheet = false
    @State private var chartToZoom: GrowthChartZoomType? = nil
    
    var currentGoalValueForProgressBar: Double { goalValue(for: viewModel.growthGoalType) }

    func goalInfo(for type: GrowthGoalType) -> GoalTypeInfo {
        switch type {
        case .targetReturnCurrency: return GoalTypeInfo(kind: .currency, explanation: "Gain made this year, excluding new deposits: current capital − (start-of-year value + money added this year), compared with the amount you want to earn.")
        case .targetReturnPercent: return GoalTypeInfo(kind: .percent, explanation: "Your average yearly return (each year counting equally), compared with the return you aim for.")
        case .cagr: return GoalTypeInfo(kind: .percent, explanation: "Your compound annual growth rate since the start, compared with your target growth rate.")
        }
    }

    func goalValue(for type: GrowthGoalType) -> Double {
        switch type {
        case .targetReturnPercent:
            return viewModel.averageReturnPercent * 100
            
        case .targetReturnCurrency:
            let currentYear = Calendar.current.component(.year, from: Date())
            if let yearData = viewModel.growthYears.first(where: { $0.year == currentYear }) {
                let base = yearData.startWallet + yearData.invested
                return viewModel.currentTotalCapital - base
            }
            return 0.0
            
        case .cagr:
            return viewModel.cagr * 100
        }
    }
    
    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: 24) {
                
                // 1. DASHBOARD
                GrowthDashboardSection(viewModel: viewModel, privacyMode: $privacyMode)
                
                // 2. GOAL PROGRESS
                let goalSym = AppCurrency(rawValue: viewModel.preferredCurrency)?.symbol ?? "€"
                GoalProgressBar(
                    title: viewModel.growthGoalType.rawValue.replacingOccurrences(of: "€", with: goalSym),
                    currentValue: currentGoalValueForProgressBar,
                    targetValue: viewModel.growthGoalTarget,
                    privacyMode: $privacyMode,
                    currency: $viewModel.preferredCurrency,
                    isPercentage: viewModel.growthGoalType == .targetReturnPercent || viewModel.growthGoalType == .cagr
                )
                .contentShape(Rectangle())
                .goalZoom(options: GrowthGoalType.allCases, type: $viewModel.growthGoalType, target: $viewModel.growthGoalTarget, currencyCode: viewModel.preferredCurrency, valueFor: goalValue, infoFor: goalInfo, privacyMode: $privacyMode)
                
                // 3. CHARTS: COMPOSITION & GAINS
                GrowthCompositionChartsSection(viewModel: viewModel, privacyMode: $privacyMode, chartToZoom: $chartToZoom)
                
                // 4. TABLEAU DE SUIVI
                GrowthTableSection(viewModel: viewModel, privacyMode: $privacyMode)
                
                // 5. CHARTS: PERFORMANCE ANNUELLE
                GrowthPerformanceChartsSection(viewModel: viewModel, privacyMode: $privacyMode, chartToZoom: $chartToZoom)
                
                // 6. CHARTS: ADVANCED GROWTH METRICS
                GrowthAdvancedMetricsSection(viewModel: viewModel, privacyMode: $privacyMode, chartToZoom: $chartToZoom)
                
                // 7. CHARTS: FIRE & COMPOUNDING METRICS
                GrowthFIREMetricsSection(viewModel: viewModel, privacyMode: $privacyMode, chartToZoom: $chartToZoom)
            }
            .padding()
        }
        .background(Color(NSColor.windowBackgroundColor))
        .sheet(isPresented: $showGoalSheet) { EditGrowthGoalView(viewModel: viewModel) }
        .chartZoomRoute(tab: .growth, zoom: $chartToZoom)
        .sheet(item: $chartToZoom) { type in GrowthFullScreenChartView(zoomType: type, viewModel: viewModel, privacyMode: $privacyMode) }
    }
}

// =========================================================================
// MARK: - FORMULAIRE GOAL
// =========================================================================
struct EditGrowthGoalView: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject var viewModel: PortfolioViewModel
    @State private var selectedGoal: GrowthGoalType
    @State private var targetInput: Double
    
    var currencySymbol: String { AppCurrency(rawValue: viewModel.preferredCurrency)?.symbol ?? "€" }
    
    init(viewModel: PortfolioViewModel) {
        self.viewModel = viewModel
        _selectedGoal = State(initialValue: viewModel.growthGoalType)
        _targetInput = State(initialValue: viewModel.growthGoalTarget)
    }
    
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Set Annual Growth Goal").font(.title2).fontWeight(.bold)
                Spacer()
                Button(action: { dismiss() }) { Image(systemName: "xmark.circle.fill").font(.title2).foregroundColor(.secondary) }.buttonStyle(.plain)
            }.padding()
            Divider()
            
            VStack(alignment: .leading, spacing: 16) {
                GroupBox {
                    VStack(spacing: 16) {
                        HStack {
                            Text("Goal Type:")
                            Spacer()
                            Picker("", selection: $selectedGoal) {
                                ForEach(GrowthGoalType.allCases, id: \.self) { type in
                                    Text(type.rawValue.replacingOccurrences(of: "€", with: currencySymbol)).tag(type)
                                }
                            }
                            .labelsHidden().frame(width: 150)
                        }
                        Divider().opacity(0.5)
                        HStack {
                            Text("Target Amount:")
                            Spacer()
                            TextField(currencySymbol, value: $targetInput, format: .number).textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: 150)
                        }
                    }.padding(.vertical, 4)
                }
            }.padding()
            
            Spacer()
            Divider()
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save Goal") {
                    viewModel.growthGoalType = selectedGoal; viewModel.growthGoalTarget = targetInput; dismiss()
                }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }.padding()
        }.frame(width: 400, height: 280)
    }
}

// =========================================================================
// MARK: - SECTIONS DÉCOUPÉES
// =========================================================================

struct GrowthDashboardSection: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    
    var currentYear: Int { Calendar.current.component(.year, from: Date()) }
    var activeYearsCount: Int { currentYear - viewModel.dividendStartYear + 1 }
    
    var bestYearReturn: Double {
        let returns = viewModel.growthYears.filter { $0.year <= currentYear }.map { yearData -> Double in
            let effectiveEnd = (yearData.year == currentYear) ? viewModel.currentTotalCapital : yearData.endWallet
            let base = yearData.startWallet + yearData.invested
            guard base > 0 else { return 0 }
            return (effectiveEnd - base) / base
        }
        return returns.max() ?? 0
    }
    
    var bestYearNumber: Int? {
        viewModel.growthYears.filter { $0.year <= currentYear }.max(by: { yearReturn($0) < yearReturn($1) })?.year
    }
    func yearReturn(_ yearData: GrowthYear) -> Double {
        let effectiveEnd = (yearData.year == currentYear) ? viewModel.currentTotalCapital : yearData.endWallet
        let base = yearData.startWallet + yearData.invested
        return base > 0 ? (effectiveEnd - base) / base : 0
    }
    var currencySymbol: String { AppCurrency(rawValue: viewModel.preferredCurrency)?.symbol ?? "€" }

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 16) {
                let totalInvested = viewModel.manuallyInvested > 0 ? viewModel.manuallyInvested : viewModel.positionsInvestedSum
                DashboardCard(title: "Current Wallet Value", value: viewModel.currentTotalCapital.formatted(.currency(code: viewModel.preferredCurrency).precision(.fractionLength(2))), privacyMode: $privacyMode, explanation: "Everything your brokerage account is worth right now: market value of your positions plus available cash.", details: [HeaderCardDetail(label: "Stock Value", value: hzMoney(viewModel.totalValue, viewModel.preferredCurrency)), HeaderCardDetail(label: "+ Cash", value: hzMoney(viewModel.availableCash, viewModel.preferredCurrency)), HeaderCardDetail(label: "= Wallet", value: hzMoney(viewModel.currentTotalCapital, viewModel.preferredCurrency), isTotal: true)])
                DashboardCard(title: "Total Invested", value: totalInvested.formatted(.currency(code: viewModel.preferredCurrency).precision(.fractionLength(2))), privacyMode: $privacyMode, explanation: "Money you have put into the portfolio from your own pocket (your Initial Investment). If it is 0, the amount paid for your current positions is used instead.", details: [HeaderCardDetail(label: "Manual amount", value: hzMoney(viewModel.manuallyInvested, viewModel.preferredCurrency)), HeaderCardDetail(label: "Amount paid for positions", value: hzMoney(viewModel.positionsInvestedSum, viewModel.preferredCurrency)), HeaderCardDetail(label: "Used", value: hzMoney(totalInvested, viewModel.preferredCurrency), isTotal: true)], editor: HeaderCardEditor(label: "Edit Initial Investment", value: $viewModel.manuallyInvested, currencySymbol: currencySymbol))
                
                VStack(alignment: .leading, spacing: 4) {
                    let totalPct = totalInvested > 0 ? (viewModel.allTimeReturnEUR / totalInvested) : 0
                    Text("All-Time Return").font(.subheadline).foregroundColor(.secondary).lineLimit(1)
                    Text(viewModel.allTimeReturnEUR.formatted(.currency(code: viewModel.preferredCurrency).precision(.fractionLength(2)).sign(strategy: .always())))
                        .font(.title2).fontWeight(.bold)
                        .foregroundColor(viewModel.allTimeReturnEUR >= 0 ? .green : .red)
                        .blur(radius: privacyMode ? 8 : 0)
                    Text(totalPct.formatted(.percent.precision(.fractionLength(2)).sign(strategy: .always())))
                        .font(.caption).padding(.horizontal, 6).padding(.vertical, 2)
                        .background((viewModel.allTimeReturnEUR >= 0 ? Color.green : Color.red).opacity(0.1))
                        .foregroundColor(viewModel.allTimeReturnEUR >= 0 ? .green : .red)
                        .cornerRadius(4)
                        .blur(radius: privacyMode ? 8 : 0)
                }
                .padding().frame(maxWidth: .infinity, alignment: .leading).frame(height: 110)
                .background(Color(NSColor.controlBackgroundColor)).cornerRadius(10)
                .shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
                .headerCardZoom(title: "All-Time Return", value: hzMoney(viewModel.allTimeReturnEUR, viewModel.preferredCurrency, signed: true), valueColor: viewModel.allTimeReturnEUR >= 0 ? .green : .red, explanation: "Your overall gain since the beginning: wallet value minus what you invested. It includes market gains, dividends and past realized profits.", details: [HeaderCardDetail(label: "Wallet value", value: hzMoney(viewModel.currentTotalCapital, viewModel.preferredCurrency)), HeaderCardDetail(label: "− Total Invested", value: hzMoney(totalInvested, viewModel.preferredCurrency)), HeaderCardDetail(label: "= Return", value: hzMoney(viewModel.allTimeReturnEUR, viewModel.preferredCurrency, signed: true), isTotal: true), HeaderCardDetail(label: "Return %", value: hzPct(totalInvested > 0 ? viewModel.allTimeReturnEUR / totalInvested : 0, signed: true), isTotal: true)], privacyMode: $privacyMode)
                
                DashboardCard(title: "Best Year Return", value: bestYearReturn.formatted(.percent.precision(.fractionLength(2))), privacyMode: $privacyMode, explanation: "Your best calendar-year performance, excluding new deposits: (end value − (start value + money added)) ÷ (start value + money added).", details: [HeaderCardDetail(label: "Year", value: bestYearNumber.map { String($0) } ?? "-")])
            }
            HStack(spacing: 16) {
                let averageReturnEUR = viewModel.allTimeReturnEUR / Double(max(1, activeYearsCount))
                let totalInvested = viewModel.manuallyInvested > 0 ? viewModel.manuallyInvested : viewModel.positionsInvestedSum
                let sym = AppCurrency(rawValue: viewModel.preferredCurrency)?.symbol ?? "€"
                DashboardCard(title: "Avg. Return / Year (\(sym))", value: averageReturnEUR.formatted(.currency(code: viewModel.preferredCurrency).precision(.fractionLength(2)).sign(strategy: .always())), privacyMode: $privacyMode, explanation: "All-time return spread evenly over your active years. A simple average, not compounded.", details: [HeaderCardDetail(label: "All-Time Return", value: hzMoney(viewModel.allTimeReturnEUR, viewModel.preferredCurrency, signed: true)), HeaderCardDetail(label: "÷ Active years", value: "\(activeYearsCount)"), HeaderCardDetail(label: "= Per year", value: hzMoney(averageReturnEUR, viewModel.preferredCurrency, signed: true), isTotal: true)])
                DashboardCard(title: "Avg. Return / Year (%)", value: viewModel.averageReturnPercent.formatted(.percent.precision(.fractionLength(2)).sign(strategy: .always())), privacyMode: $privacyMode, explanation: "Average of your yearly percentage returns, each year counting equally. Years with no activity are ignored.", details: viewModel.growthYears.filter { $0.year <= currentYear }.sorted { $0.year < $1.year }.map { HeaderCardDetail(label: String($0.year), value: hzPct(yearReturn($0), signed: true)) })
                DashboardCard(title: "CAGR (Compound Growth)", value: viewModel.cagr.formatted(.percent.precision(.fractionLength(2))), privacyMode: $privacyMode, explanation: "The constant yearly growth rate that turns your invested amount into today's wallet value over your active years. Unlike a simple average, it accounts for compounding.", details: [HeaderCardDetail(label: "Total return", value: hzPct(totalInvested > 0 ? viewModel.allTimeReturnEUR / totalInvested : 0, signed: true)), HeaderCardDetail(label: "Over", value: "\(activeYearsCount) years"), HeaderCardDetail(label: "CAGR", value: hzPct(viewModel.cagr), isTotal: true)])
                DashboardCard(title: "Active Years Tracked", value: "\(activeYearsCount)", privacyMode: $privacyMode, explanation: "Number of calendar years since your portfolio start year (set in Settings), current year included.", details: [HeaderCardDetail(label: "Start year", value: String(viewModel.dividendStartYear)), HeaderCardDetail(label: "Current year", value: String(currentYear))])
            }
        }
    }
}

// =========================================================================
// MARK: - TABLEAU SPREADSHEET
// =========================================================================

struct GrowthTableSection: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    
    var currentYear: Int { Calendar.current.component(.year, from: Date()) }
    var displayedYears: [GrowthYear] { viewModel.growthYears.filter { $0.year <= currentYear } }
    
    var dynamicHeight: CGFloat {
        let rowHeight: CGFloat = 38
        let headerHeight: CGFloat = 46
        if displayedYears.isEmpty { return 120 }
        return CGFloat(displayedYears.count) * rowHeight + headerHeight + 20
    }
    
    func cumulativeInvest(for targetYear: Int) -> Double {
        let initialWallet = viewModel.growthYears.first?.startWallet ?? 0
        let investedSum = viewModel.growthYears.filter { $0.year <= targetYear }.reduce(0) { $0 + $1.invested }
        return initialWallet + investedSum
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Capital Growth History").font(.title2).fontWeight(.bold).foregroundColor(.secondary).padding(.bottom, 4)
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    let sym = AppCurrency(rawValue: viewModel.preferredCurrency)?.symbol ?? "€"
                    Text("Year").fontWeight(.bold).frame(width: 50, alignment: .leading)
                    Text("Start Wallet").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Invested").frame(maxWidth: .infinity, alignment: .leading)
                    Text("End Wallet").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Return \(sym)").fontWeight(.bold).frame(maxWidth: .infinity, alignment: .trailing)
                    Text("Return %").fontWeight(.bold).frame(maxWidth: .infinity, alignment: .trailing)
                    Text("TOTAL Invest").fontWeight(.bold).frame(maxWidth: .infinity, alignment: .trailing)
                }
                .font(.subheadline).foregroundColor(.secondary).padding(.horizontal, 16).padding(.vertical, 12).background(Color(NSColor.windowBackgroundColor))
                Divider()
                
                VStack(spacing: 0) {
                    ForEach(displayedYears) { yearData in
                        let isCurrent = (yearData.year == currentYear)
                        GrowthRowView(
                            yearData: yearData,
                            isCurrentYear: isCurrent,
                            liveWalletValue: viewModel.currentTotalCapital,
                            cumulativeInvest: cumulativeInvest(for: yearData.year),
                            privacyMode: privacyMode,
                            viewModel: viewModel
                        )
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        Divider()
                    }
                }
            }
            .background(Color(NSColor.controlBackgroundColor)).cornerRadius(8).overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.2), lineWidth: 1))
        }
        .frame(height: dynamicHeight).padding().background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

struct GrowthRowView: View {
    @Bindable var yearData: GrowthYear
    let isCurrentYear: Bool
    let liveWalletValue: Double
    let cumulativeInvest: Double
    let privacyMode: Bool
    @ObservedObject var viewModel: PortfolioViewModel
    
    var effectiveEndWallet: Double { isCurrentYear ? liveWalletValue : yearData.endWallet }
    var displayReturnAmount: Double { effectiveEndWallet - yearData.startWallet - yearData.invested }
    var displayReturnPercent: Double { let base = yearData.startWallet + yearData.invested; guard base > 0 else { return 0 }; return displayReturnAmount / base }
    var isBlankYear: Bool { yearData.startWallet == 0 && yearData.invested == 0 && effectiveEndWallet == 0 && !isCurrentYear }
    var isZeroReturn: Bool { abs(displayReturnAmount) < 0.001 }
    
    var body: some View {
        HStack(spacing: 8) {
            Text(String(yearData.year)).fontWeight(.bold).frame(width: 50, alignment: .leading)
            
            GrowthField(value: $yearData.startWallet, privacyMode: privacyMode, viewModel: viewModel)
            GrowthField(value: $yearData.invested, privacyMode: privacyMode, viewModel: viewModel)
            
            if isCurrentYear {
                Text(liveWalletValue.formatted(.number.precision(.fractionLength(2))))
                    .frame(maxWidth: .infinity, alignment: .leading).foregroundColor(.secondary)
                    .blur(radius: privacyMode ? 6 : 0)
                    .help("Live portfolio value")
            } else {
                GrowthField(value: $yearData.endWallet, privacyMode: privacyMode, viewModel: viewModel)
            }
            
            if isBlankYear {
                Text("-").frame(maxWidth: .infinity, alignment: .trailing).foregroundColor(.secondary)
                Text("-").frame(maxWidth: .infinity, alignment: .trailing).foregroundColor(.secondary)
            } else if isZeroReturn {
                let zeroSym = (0.0).formatted(.currency(code: viewModel.preferredCurrency))
                Text(zeroSym).fontWeight(.bold).foregroundColor(.secondary).frame(maxWidth: .infinity, alignment: .trailing).blur(radius: privacyMode ? 6 : 0)
                Text("0,00%").fontWeight(.bold).foregroundColor(.secondary).frame(maxWidth: .infinity, alignment: .trailing).blur(radius: privacyMode ? 6 : 0)
            } else {
                Text(displayReturnAmount.formatted(.currency(code: viewModel.preferredCurrency).precision(.fractionLength(2)).sign(strategy: .always())))
                    .fontWeight(.bold).foregroundColor(displayReturnAmount > 0 ? .green : .red).frame(maxWidth: .infinity, alignment: .trailing)
                    .blur(radius: privacyMode ? 6 : 0)
                
                Text(displayReturnPercent.formatted(.percent.precision(.fractionLength(2)).sign(strategy: .always())))
                    .fontWeight(.bold).padding(.horizontal, 8).padding(.vertical, 2)
                    .background((displayReturnPercent > 0 ? Color.green : Color.red).opacity(0.1))
                    .foregroundColor(displayReturnPercent > 0 ? .green : .red).cornerRadius(4)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .blur(radius: privacyMode ? 6 : 0)
            }
            
            Text(cumulativeInvest.formatted(.currency(code: viewModel.preferredCurrency).precision(.fractionLength(2))))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .foregroundColor(cumulativeInvest == 0 ? .secondary.opacity(0.5) : .primary)
                .blur(radius: privacyMode ? 6 : 0)
        }
    }
}

struct GrowthField: View {
    @Binding var value: Double
    var privacyMode: Bool
    @ObservedObject var viewModel: PortfolioViewModel
    
    @State private var textValue: String = ""
    
    var body: some View {
        TextField("0", text: $textValue)
            .textFieldStyle(.plain).frame(maxWidth: .infinity, alignment: .leading)
            .blur(radius: privacyMode ? 6 : 0)
            .onAppear { if value != 0 { textValue = value.formatted(.number.grouping(.never)) } }
            .onChange(of: textValue) { _, newValue in
                let cleanString = newValue.replacingOccurrences(of: ",", with: ".")
                if let doubleVal = Double(cleanString) { value = doubleVal } else if newValue.isEmpty { value = 0 }
                viewModel.objectWillChange.send()
            }
    }
}

// =========================================================================
// MARK: - SECTIONS DE GRAPHIQUES
// =========================================================================

struct GrowthCompositionChartsSection: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    @Binding var chartToZoom: GrowthChartZoomType?
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Portfolio Structure & Gains").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
            HStack(spacing: 16) {
                CashVsStocksChart(viewModel: viewModel, privacyMode: $privacyMode, expandedChart: $chartToZoom)
                CapitalVsGainsChart(viewModel: viewModel, privacyMode: $privacyMode, expandedChart: $chartToZoom)
                GainsProvenanceChart(viewModel: viewModel, privacyMode: $privacyMode, expandedChart: $chartToZoom)
            }
        }
    }
}

struct GrowthPerformanceChartsSection: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    @Binding var chartToZoom: GrowthChartZoomType?
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Annual Performance & Long Term Growth").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
            HStack(spacing: 24) {
                AnnualReturnsComboChart(viewModel: viewModel, privacyMode: $privacyMode, expandedChart: $chartToZoom)
                InvestedVsValueChart(viewModel: viewModel, privacyMode: $privacyMode, expandedChart: $chartToZoom)
            }
        }
    }
}

struct GrowthAdvancedMetricsSection: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    @Binding var chartToZoom: GrowthChartZoomType?
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Advanced Wealth Metrics").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
            HStack(spacing: 24) {
                WealthWaterfallChart(viewModel: viewModel, privacyMode: $privacyMode, expandedChart: $chartToZoom)
                MoICMultipleChart(viewModel: viewModel, privacyMode: $privacyMode, expandedChart: $chartToZoom)
            }
        }
    }
}

struct GrowthFIREMetricsSection: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    @Binding var chartToZoom: GrowthChartZoomType?
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Compounding & Effort Analytics").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
            HStack(spacing: 24) {
                TippingPointChart(viewModel: viewModel, privacyMode: $privacyMode, expandedChart: $chartToZoom)
                CompoundingPieChart(viewModel: viewModel, privacyMode: $privacyMode, expandedChart: $chartToZoom)
            }
        }
    }
}

// =========================================================================
// MARK: - COMPOSANTS GRAPHIQUES INDIVIDUELS
// =========================================================================

// CHART 1: Cash vs Stocks (Donut)
struct CashVsStocksChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    var isExpanded: Bool = false
    @Binding var expandedChart: GrowthChartZoomType?
    
    @State private var selectedAngleValue: Double? = nil
    @State private var hiddenItems: Set<String> = []
    
    var data: [ChartDataItem] {
        let stockValue = viewModel.positions.reduce(0) { $0 + $1.currentValueEUR }
        return [
            ChartDataItem(name: "Cash", value: viewModel.availableCash),
            ChartDataItem(name: "Stocks", value: stockValue)
        ].sorted { $0.value > $1.value }
    }
    
    var filteredData: [ChartDataItem] { data.filter { !hiddenItems.contains($0.name) } }
    func color(for name: String) -> Color { name == "Cash" ? .yellow.opacity(0.6) : .blue.opacity(0.4) }
    
    var body: some View {
        VStack {
            HStack {
                if !isExpanded { Text("Cash vs Stocks").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded { Button(action: { expandedChart = .cashVsStocks }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain) }
            }.padding(.bottom, 4)
            
            InteractiveLegendView(items: data.map { $0.name }, colorMap: color, hiddenItems: $hiddenItems).padding(.bottom, 8)
            
            if filteredData.isEmpty { Spacer(); Text("No data").foregroundColor(.secondary); Spacer() } else {
                Chart(filteredData) { item in
                    SectorMark(angle: .value("Value", item.value), innerRadius: .ratio(0.65), angularInset: 1.5)
                        .foregroundStyle(color(for: item.name))
                        .cornerRadius(4)
                }
                .chartLegend(.hidden)
                .chartAngleSelection(value: $selectedAngleValue)
                .chartBackground { proxy in
                    GeometryReader { geometry in
                        if let value = selectedAngleValue, let item = findItem(for: value) {
                            VStack {
                                Text(item.name).font(.headline)
                                Text(item.value.formatted(.currency(code: viewModel.preferredCurrency).precision(.fractionLength(2)))).font(.subheadline).foregroundColor(.secondary).blur(radius: privacyMode ? 6 : 0)
                            }.position(x: geometry.frame(in: .local).midX, y: geometry.frame(in: .local).midY)
                        }
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: selectedAngleValue)
            }
            HStack { Text("Breaks down portfolio allocation between liquidity and equities").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }
        .padding()
        .frame(minHeight: isExpanded ? 500 : 300, maxHeight: isExpanded ? .infinity : 300)
        .background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
    func findItem(for value: Double) -> ChartDataItem? { var cum = 0.0; for item in filteredData { cum += item.value; if value <= cum { return item } }; return filteredData.last }
}

// CHART 2: Source de la valeur (Capital vs Gain)
struct CapitalVsGainsChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    var isExpanded: Bool = false
    @Binding var expandedChart: GrowthChartZoomType?
    
    @State private var selectedAngleValue: Double? = nil
    @State private var hiddenItems: Set<String> = []
    
    var data: [ChartDataItem] {
        let invested = viewModel.manuallyInvested > 0 ? viewModel.manuallyInvested : viewModel.positionsInvestedSum
        let gain = max(0, viewModel.currentTotalCapital - invested)
        return [
            ChartDataItem(name: "Invested", value: invested),
            ChartDataItem(name: "Total Gain", value: gain)
        ].sorted { $0.value > $1.value }
    }
    
    var filteredData: [ChartDataItem] { data.filter { !hiddenItems.contains($0.name) } }
    func color(for name: String) -> Color { name == "Invested" ? .gray.opacity(0.3) : .green.opacity(0.6) }
    
    var body: some View {
        VStack {
            HStack {
                if !isExpanded { Text("Value Source").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded { Button(action: { expandedChart = .capitalVsGains }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain) }
            }.padding(.bottom, 4)
            
            InteractiveLegendView(items: data.map { $0.name }, colorMap: color, hiddenItems: $hiddenItems).padding(.bottom, 8)
            
            if filteredData.isEmpty { Spacer(); Text("No data").foregroundColor(.secondary); Spacer() } else {
                Chart(filteredData) { item in
                    SectorMark(angle: .value("Value", item.value), innerRadius: .ratio(0.65), angularInset: 1.5)
                        .foregroundStyle(color(for: item.name))
                        .cornerRadius(4)
                }
                .chartLegend(.hidden)
                .chartAngleSelection(value: $selectedAngleValue)
                .chartBackground { proxy in
                    GeometryReader { geometry in
                        if let value = selectedAngleValue, let item = findItem(for: value) {
                            VStack {
                                Text(item.name).font(.headline)
                                Text(item.value.formatted(.currency(code: viewModel.preferredCurrency).precision(.fractionLength(2)))).font(.subheadline).foregroundColor(.secondary).blur(radius: privacyMode ? 6 : 0)
                            }.position(x: geometry.frame(in: .local).midX, y: geometry.frame(in: .local).midY)
                        }
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: selectedAngleValue)
            }
            HStack { Text("Shows the proportion of initial deposits versus accumulated growth").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }
        .padding()
        .frame(minHeight: isExpanded ? 500 : 300, maxHeight: isExpanded ? .infinity : 300)
        .background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
    func findItem(for value: Double) -> ChartDataItem? { var cum = 0.0; for item in filteredData { cum += item.value; if value <= cum { return item } }; return filteredData.last }
}

// CHART 3: Provenance des gains (Dividendes vs Plus-Value)
struct GainsProvenanceChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    var isExpanded: Bool = false
    @Binding var expandedChart: GrowthChartZoomType?
    
    @State private var selectedAngleValue: Double? = nil
    @State private var hiddenItems: Set<String> = []
    
    var data: [ChartDataItem] {
        let invested = viewModel.manuallyInvested > 0 ? viewModel.manuallyInvested : viewModel.positionsInvestedSum
        let totalGain = max(0, viewModel.currentTotalCapital - invested)
        
        let totalDiv = viewModel.dividendYears.reduce(0) { $0 + $1.total }
        let plusValue = max(0, totalGain - totalDiv)
        
        return [
            ChartDataItem(name: "Dividends", value: totalDiv),
            ChartDataItem(name: "Capital Gain", value: plusValue)
        ].sorted { $0.value > $1.value }
    }
    
    var filteredData: [ChartDataItem] { data.filter { !hiddenItems.contains($0.name) } }
    func color(for name: String) -> Color { name == "Dividends" ? .green.opacity(0.3) : .green.opacity(0.7) }
    
    var body: some View {
        VStack {
            HStack {
                if !isExpanded { Text("Gains Source").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded { Button(action: { expandedChart = .gainsProvenance }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain) }
            }.padding(.bottom, 4)
            
            InteractiveLegendView(items: data.map { $0.name }, colorMap: color, hiddenItems: $hiddenItems).padding(.bottom, 8)
            
            if filteredData.isEmpty { Spacer(); Text("No data").foregroundColor(.secondary); Spacer() } else {
                Chart(filteredData) { item in
                    SectorMark(angle: .value("Value", item.value), innerRadius: .ratio(0.65), angularInset: 1.5)
                        .foregroundStyle(color(for: item.name))
                        .cornerRadius(4)
                }
                .chartLegend(.hidden)
                .chartAngleSelection(value: $selectedAngleValue)
                .chartBackground { proxy in
                    GeometryReader { geometry in
                        if let value = selectedAngleValue, let item = findItem(for: value) {
                            VStack {
                                Text(item.name).font(.headline)
                                Text(item.value.formatted(.currency(code: viewModel.preferredCurrency).precision(.fractionLength(2)))).font(.subheadline).foregroundColor(.secondary).blur(radius: privacyMode ? 6 : 0)
                            }.position(x: geometry.frame(in: .local).midX, y: geometry.frame(in: .local).midY)
                        }
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: selectedAngleValue)
            }
            HStack { Text("Splits total gains between passive income and capital appreciation").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }
        .padding()
        .frame(minHeight: isExpanded ? 500 : 300, maxHeight: isExpanded ? .infinity : 300)
        .background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
    func findItem(for value: Double) -> ChartDataItem? { var cum = 0.0; for item in filteredData { cum += item.value; if value <= cum { return item } }; return filteredData.last }
}

// --- SOUS-VUE POUR L'INFOBULLE DU GRAPHIQUE DES RETOURS ANNUELS ---
struct AnnualReturnsTooltip: View {
    let year: Int
    let returnEUR: Double
    let returnPercent: Double
    let showEuros: Bool
    let showPercent: Bool
    let privacyMode: Bool
    let currency: String
    
    var body: some View {
        VStack(alignment: .center, spacing: 4) {
            Text(String(year)).font(.caption.bold())
            
            if showEuros {
                Text(returnEUR.formatted(.currency(code: currency).precision(.fractionLength(2)).sign(strategy: .always())))
                    .font(.caption2)
                    .foregroundColor(returnEUR >= 0 ? .green : .red)
                    .blur(radius: privacyMode ? 6 : 0)
            }
            if showPercent {
                Text(String(format: "%+.2f%%", returnPercent))
                    .font(.caption2)
                    .foregroundColor(returnPercent >= 0 ? .green : .red)
                    .blur(radius: privacyMode ? 6 : 0)
            }
        }
        .padding(6)
        .background(Color(NSColor.windowBackgroundColor).opacity(0.95))
        .cornerRadius(6)
        .shadow(radius: 4)
        .fixedSize()
    }
}

// CHART 4: Annual Returns
struct AnnualReturnsComboChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    var isExpanded: Bool = false
    @Binding var expandedChart: GrowthChartZoomType?

    var currentYear: Int { Calendar.current.component(.year, from: Date()) }

    struct AnnualReturnItem: Identifiable {
        let id = UUID()
        let year: Int
        let returnEUR: Double
        let returnPercent: Double
    }

    var data: [AnnualReturnItem] {
        let startYear = viewModel.dividendStartYear
        return (startYear...currentYear).compactMap { year in
            guard let yearData = viewModel.growthYears.first(where: { $0.year == year }) else { return nil }
            let effectiveEnd = (year == currentYear) ? viewModel.currentTotalCapital : yearData.endWallet
            let base = yearData.startWallet + yearData.invested
            let retEUR = effectiveEnd - base
            let retPct = base > 0 ? (retEUR / base) * 100.0 : 0
            return AnnualReturnItem(year: year, returnEUR: retEUR, returnPercent: retPct)
        }
    }

    var maxAbsEUR: Double { max(data.map { abs($0.returnEUR) }.max() ?? 1, 1) }
    var maxAbsPct: Double { max(data.map { abs($0.returnPercent) }.max() ?? 1, 1) }
    func scaledPct(_ pct: Double) -> Double { (pct / maxAbsPct) * maxAbsEUR }

    @State private var hiddenSeries: Set<String> = []
    @State private var hoveredYear: String? = nil

    var yMax: Double { return maxAbsEUR * 1.25 }
    var yMin: Double {
        let minReturn = data.map { $0.returnEUR }.min() ?? 0
        return minReturn < 0 ? minReturn * 1.25 : 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if !isExpanded { Text("Annual Returns").font(.headline).foregroundColor(.secondary) }
                Spacer()
                HStack(spacing: 12) {
                    Button(action: { withAnimation { toggle("Return Value") } }) {
                        let sym = AppCurrency(rawValue: viewModel.preferredCurrency)?.symbol ?? "€"
                        HStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 2).fill(Color.blue.opacity(0.55)).frame(width: 12, height: 12)
                            Text("Return \(sym)").font(.caption).foregroundColor(hiddenSeries.contains("Return Value") ? .secondary : .primary)
                        }
                    }.buttonStyle(.plain).opacity(hiddenSeries.contains("Return Value") ? 0.4 : 1.0)

                    Button(action: { withAnimation { toggle("Return %") } }) {
                        HStack(spacing: 4) {
                            Circle().fill(Color.orange).frame(width: 8, height: 8)
                            Text("Return %").font(.caption).foregroundColor(hiddenSeries.contains("Return %") ? .secondary : .primary)
                        }
                    }.buttonStyle(.plain).opacity(hiddenSeries.contains("Return %") ? 0.4 : 1.0)
                }
                if !isExpanded { Button(action: { expandedChart = .annualReturnsCombo }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain).padding(.leading, 8) }
            }.padding(.bottom, 4)

            if data.isEmpty {
                Spacer()
                Text("Fill in the Growth table to see annual returns.").foregroundColor(.secondary).frame(maxWidth: .infinity, alignment: .center)
                Spacer()
            } else {
                Chart {
                    if !hiddenSeries.contains("Return Value") {
                        ForEach(data) { item in
                            BarMark(x: .value("Year", String(item.year)), y: .value("Return", item.returnEUR))
                                .foregroundStyle(item.returnEUR >= 0 ? Color.blue.opacity(0.55) : Color.red.opacity(0.55)).cornerRadius(4)
                        }
                    }
                    if !hiddenSeries.contains("Return %") {
                        ForEach(data) { item in
                            LineMark(x: .value("Year", String(item.year)), y: .value("Return % (scaled)", scaledPct(item.returnPercent)))
                                .foregroundStyle(Color.orange).lineStyle(StrokeStyle(lineWidth: 2))
                                .interpolationMethod(.monotone)
                            
                            PointMark(x: .value("Year", String(item.year)), y: .value("Return % (scaled)", scaledPct(item.returnPercent)))
                                .foregroundStyle(item.returnPercent >= 0 ? Color.orange : Color.red)
                        }
                    }
                    
                    if let y = hoveredYear { RuleMark(x: .value("Year", y)).foregroundStyle(Color.secondary.opacity(0.4)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3])).zIndex(-1) }
                }
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let location):
                                    if let year: String = proxy.value(atX: location.x) { hoveredYear = year }
                                case .ended:
                                    hoveredYear = nil
                                }
                            }
                        
                        if let y = hoveredYear, let yr = Int(y), let item = data.first(where: { $0.year == yr }) {
                            if let xPosition = proxy.position(forX: y) {
                                AnnualReturnsTooltip(
                                    year: item.year,
                                    returnEUR: item.returnEUR,
                                    returnPercent: item.returnPercent,
                                    showEuros: !hiddenSeries.contains("Return Value"),
                                    showPercent: !hiddenSeries.contains("Return %"),
                                    privacyMode: privacyMode,
                                    currency: viewModel.preferredCurrency
                                )
                                .position(x: max(40, min(geometry.size.width - 40, xPosition)), y: 35)
                            }
                        }
                    }
                }
                .chartXSelection(value: $hoveredYear)
                .chartYScale(domain: yMin...yMax)
                .chartYAxis { AxisMarks(position: .leading) { value in AxisGridLine(); AxisTick(); AxisValueLabel { if let v = value.as(Double.self) { Text(v.formatted(.currency(code: viewModel.preferredCurrency).precision(.fractionLength(0)))).font(.system(size: 10)) } } } }
                .chartXAxis { AxisMarks { value in AxisValueLabel { if let s = value.as(String.self) { Text(s).font(.caption) } } } }
            }
            HStack { Text("Shows year-over-year absolute and relative portfolio performance").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }
        .padding().frame(minHeight: isExpanded ? 500 : 300, maxHeight: isExpanded ? .infinity : 300).background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
    func toggle(_ key: String) { if hiddenSeries.contains(key) { hiddenSeries.remove(key) } else { hiddenSeries.insert(key) } }
}

// --- SOUS-VUE POUR L'INFOBULLE DU GRAPHIQUE INVESTED VS VALUE ---
struct InvestedVsValueTooltip: View {
    let year: String
    let pItem: InvestedVsValueChart.InvestedVsValueItem?
    let iItem: InvestedVsValueChart.InvestedVsValueItem?
    let hiddenItems: Set<String>
    let privacyMode: Bool
    let currency: String
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(year).font(.caption.bold())
            
            if !hiddenItems.contains("Portfolio Value"), let p = pItem {
                HStack(spacing: 4) {
                    Circle().fill(Color.blue).frame(width: 7, height: 7)
                    Text("Value: \(p.value.formatted(.currency(code: currency).precision(.fractionLength(0))))")
                        .font(.caption2).foregroundColor(.blue).blur(radius: privacyMode ? 6 : 0)
                }
            }
            if !hiddenItems.contains("Cumulative Invested"), let i = iItem {
                HStack(spacing: 4) {
                    Circle().fill(Color.gray).frame(width: 7, height: 7)
                    Text("Invested: \(i.value.formatted(.currency(code: currency).precision(.fractionLength(0))))")
                        .font(.caption2).foregroundColor(.secondary).blur(radius: privacyMode ? 6 : 0)
                }
            }
            if let p = pItem, let i = iItem, !hiddenItems.contains("Portfolio Value"), !hiddenItems.contains("Cumulative Invested") {
                let diff = p.value - i.value
                Text("Diff: \(diff.formatted(.currency(code: currency).precision(.fractionLength(0)).sign(strategy: .always())))")
                    .font(.caption2.bold()).foregroundColor(diff >= 0 ? .green : .red).blur(radius: privacyMode ? 6 : 0)
                    .padding(.top, 2)
            }
        }
        .padding(6)
        .background(Color(NSColor.windowBackgroundColor).opacity(0.95))
        .cornerRadius(6)
        .shadow(radius: 4)
        .fixedSize()
    }
}

// CHART 5: Invested cumulé vs Valeur
struct InvestedVsValueChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    var isExpanded: Bool = false
    @Binding var expandedChart: GrowthChartZoomType?

    var currentYear: Int { Calendar.current.component(.year, from: Date()) }

    struct InvestedVsValueItem: Identifiable { let id = UUID(); let year: Int; let category: String; let value: Double }

    var cleanData: [InvestedVsValueItem] {
        let startYear = viewModel.dividendStartYear; var items: [InvestedVsValueItem] = []; var cumInvested: Double = 0
        for year in startYear...currentYear {
            guard let yearData = viewModel.growthYears.first(where: { $0.year == year }) else { continue }
            cumInvested += yearData.invested
            let effectiveEnd = (year == currentYear) ? viewModel.currentTotalCapital : yearData.endWallet
            items.append(InvestedVsValueItem(year: year, category: "Portfolio Value", value: effectiveEnd))
            items.append(InvestedVsValueItem(year: year, category: "Cumulative Invested", value: cumInvested + (viewModel.growthYears.first?.startWallet ?? 0)))
        }
        return items
    }

    var portfolioItems: [InvestedVsValueItem] { cleanData.filter { $0.category == "Portfolio Value" } }
    var investedItems: [InvestedVsValueItem] { cleanData.filter { $0.category == "Cumulative Invested" } }

    @State private var hiddenItems: Set<String> = []; @State private var hoveredYear: String? = nil
    var hoveredPortfolio: InvestedVsValueItem? { guard let y = hoveredYear else { return nil }; return portfolioItems.first { String($0.year) == y } }
    var hoveredInvested: InvestedVsValueItem? { guard let y = hoveredYear else { return nil }; return investedItems.first { String($0.year) == y } }

    func color(for category: String) -> Color { category == "Portfolio Value" ? .blue : .gray.opacity(0.6) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if !isExpanded { Text("Invested vs Portfolio Value").font(.headline).foregroundColor(.secondary) }
                Spacer()
                InteractiveLegendView(items: ["Portfolio Value", "Cumulative Invested"], colorMap: color, hiddenItems: $hiddenItems)
                if !isExpanded { Button(action: { expandedChart = .investedVsValue }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain).padding(.leading, 8) }
            }.padding(.bottom, 4)

            if cleanData.isEmpty {
                Spacer()
                Text("Fill in the Growth table to see the evolution.").foregroundColor(.secondary).frame(maxWidth: .infinity, alignment: .center)
                Spacer()
            } else {
                Chart {
                    if !hiddenItems.contains("Portfolio Value") {
                        ForEach(portfolioItems) { item in
                            AreaMark(x: .value("Year", String(item.year)), y: .value("Value", item.value), series: .value("Series", "portfolio"))
                                .foregroundStyle(LinearGradient(colors: [Color.blue.opacity(0.35), Color.blue.opacity(0.05)], startPoint: .top, endPoint: .bottom)).interpolationMethod(.monotone)
                            LineMark(x: .value("Year", String(item.year)), y: .value("Value", item.value), series: .value("Series", "portfolio"))
                                .foregroundStyle(Color.blue).lineStyle(StrokeStyle(lineWidth: 2.5)).interpolationMethod(.monotone)
                        }
                    }
                    if !hiddenItems.contains("Cumulative Invested") {
                        ForEach(investedItems) { item in
                            LineMark(x: .value("Year", String(item.year)), y: .value("Value", item.value), series: .value("Series", "invested"))
                                .foregroundStyle(Color.gray.opacity(0.7)).lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4])).interpolationMethod(.linear)
                        }
                    }
                    if let y = hoveredYear { RuleMark(x: .value("Year", y)).foregroundStyle(Color.secondary.opacity(0.4)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3])).zIndex(-1) }
                }
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let location):
                                    if let year: String = proxy.value(atX: location.x) { hoveredYear = year }
                                case .ended:
                                    hoveredYear = nil
                                }
                            }
                        
                        if let y = hoveredYear {
                            if let xPosition = proxy.position(forX: y) {
                                InvestedVsValueTooltip(
                                    year: y,
                                    pItem: hoveredPortfolio,
                                    iItem: hoveredInvested,
                                    hiddenItems: hiddenItems,
                                    privacyMode: privacyMode,
                                    currency: viewModel.preferredCurrency
                                )
                                .position(x: max(60, min(geometry.size.width - 60, xPosition)), y: 45)
                            }
                        }
                    }
                }
                .chartXSelection(value: $hoveredYear)
                .chartYAxis { AxisMarks(position: .leading) { value in AxisGridLine(); AxisTick(); AxisValueLabel { if let v = value.as(Double.self) { Text(v.formatted(.currency(code: viewModel.preferredCurrency).precision(.fractionLength(0)))).font(.system(size: 10)) } } } }
                .chartXAxis { AxisMarks { value in AxisValueLabel { if let s = value.as(String.self) { Text(s).font(.caption) } } } }
            }
            HStack { Text("Tracks the widening gap between deposited capital and total portfolio value").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }
        .padding().frame(minHeight: isExpanded ? 500 : 300, maxHeight: isExpanded ? .infinity : 300).background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

// --- SOUS-VUE POUR L'INFOBULLE DU WATERFALL CHART ---
struct WaterfallTooltip: View {
    let item: WaterfallItem
    let privacyMode: Bool
    let currency: String
    
    var body: some View {
        VStack(alignment: .center, spacing: 4) {
            Text(item.name).font(.caption.bold())
            
            let diff = abs(item.end - item.start)
            let isNegative = item.name == "Capital Losses"
            
            Text(diff.formatted(.currency(code: currency).precision(.fractionLength(0)).sign(strategy: .always())))
                .font(.caption2)
                .foregroundColor(isNegative ? .red : (item.name == "Capital Gains" ? .green : .primary))
                .blur(radius: privacyMode ? 6 : 0)
        }
        .padding(6)
        .background(Color(NSColor.windowBackgroundColor).opacity(0.95))
        .cornerRadius(6)
        .shadow(radius: 4)
        .fixedSize()
    }
}

// --- CHART 6: WEALTH WATERFALL CHART ---
struct WaterfallItem: Identifiable { let id = UUID(); let name: String; let start: Double; let end: Double; let color: Color }

struct WealthWaterfallChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    var isExpanded: Bool = false
    @Binding var expandedChart: GrowthChartZoomType?
    
    @State private var hiddenItems: Set<String> = []
    @State private var hoveredCategory: String? = nil // NOUVEAU: Pour le survol
    
    var baseData: [WaterfallItem] {
        let currentYear = Calendar.current.component(.year, from: Date())
        let startWallet = viewModel.growthYears.first?.startWallet ?? 0.0
        let totalDeposits = viewModel.growthYears.filter { $0.year <= currentYear }.reduce(0) { $0 + $1.invested }
        let currentWallet = viewModel.currentTotalCapital
        let gains = currentWallet - (startWallet + totalDeposits)
        
        var items: [WaterfallItem] = []
        items.append(WaterfallItem(name: "Initial Capital", start: 0, end: startWallet, color: .gray.opacity(0.8)))
        items.append(WaterfallItem(name: "Net Deposits", start: startWallet, end: startWallet + totalDeposits, color: .blue.opacity(0.8)))
        
        if gains >= 0 {
            items.append(WaterfallItem(name: "Capital Gains", start: startWallet + totalDeposits, end: currentWallet, color: .green.opacity(0.8)))
        } else {
            items.append(WaterfallItem(name: "Capital Losses", start: startWallet + totalDeposits + gains, end: startWallet + totalDeposits, color: .red.opacity(0.8)))
        }
        
        items.append(WaterfallItem(name: "Current Value", start: 0, end: currentWallet, color: .purple.opacity(0.8)))
        return items
    }
    
    var filteredData: [WaterfallItem] { baseData.filter { !hiddenItems.contains($0.name) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if !isExpanded { Text("Wealth Accumulation Waterfall").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded { Button(action: { expandedChart = .wealthWaterfall }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain) }
            }.padding(.bottom, 4)
            
            InteractiveLegendView(
                items: baseData.map { $0.name },
                colorMap: { name in baseData.first(where: { $0.name == name })?.color ?? .gray },
                hiddenItems: $hiddenItems
            ).padding(.bottom, 8)
            
            if baseData.isEmpty || baseData.last?.end == 0 {
                Spacer(); Text("Fill in your initial investment to see the waterfall.").foregroundColor(.secondary).frame(maxWidth: .infinity, alignment: .center); Spacer()
            } else {
                Chart(filteredData) { item in
                    BarMark(
                        x: .value("Category", item.name),
                        yStart: .value("Start", item.start),
                        yEnd: .value("End", item.end)
                    )
                    .foregroundStyle(item.color)
                    .cornerRadius(4)
                    
                    if let hCat = hoveredCategory, item.name == hCat {
                        RuleMark(x: .value("Category", hCat))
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
                                    if let cat: String = proxy.value(atX: location.x) { hoveredCategory = cat }
                                case .ended:
                                    hoveredCategory = nil
                                }
                            }
                        
                        if let hCat = hoveredCategory, let item = filteredData.first(where: { $0.name == hCat }) {
                            if let xPosition = proxy.position(forX: hCat) {
                                WaterfallTooltip(item: item, privacyMode: privacyMode, currency: viewModel.preferredCurrency)
                                    .position(x: max(60, min(geometry.size.width - 60, xPosition)), y: 35)
                            }
                        }
                    }
                }
                .chartXSelection(value: $hoveredCategory)
                .chartYAxis { AxisMarks(position: .leading) { value in AxisGridLine(); AxisTick(); AxisValueLabel { if let v = value.as(Double.self) { Text(v.formatted(.currency(code: viewModel.preferredCurrency).notation(.compactName))) } } } }
            }
            HStack { Text("Shows the exact bridge from your initial capital to your current wealth").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }
        .padding().frame(minHeight: isExpanded ? 500 : 300, maxHeight: isExpanded ? .infinity : 300).background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

// --- SOUS-VUE POUR L'INFOBULLE DU GRAPHIQUE MOIC ---
struct MoICTooltip: View {
    let year: Int
    let multiple: Double
    let privacyMode: Bool
    
    var body: some View {
        VStack(alignment: .center, spacing: 4) {
            Text(String(year)).font(.caption.bold())
            Text("\(multiple.formatted(.number.precision(.fractionLength(2))))x")
                .font(.caption2.bold())
                .foregroundColor(multiple >= 1.0 ? .green : .red)
                .blur(radius: privacyMode ? 6 : 0)
        }
        .padding(6)
        .background(Color(NSColor.windowBackgroundColor).opacity(0.95))
        .cornerRadius(6)
        .shadow(radius: 4)
        .fixedSize()
    }
}

// --- CHART 7: MoIC (Multiple on Invested Capital) ---
struct MoICSeriesItem: Identifiable { let id = UUID(); let year: Int; let multiple: Double }

struct MoICMultipleChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    var isExpanded: Bool = false
    @Binding var expandedChart: GrowthChartZoomType?
    
    @State private var hoveredYear: String? = nil
    var currentYear: Int { Calendar.current.component(.year, from: Date()) }
    
    var yearsDomain: [String] {
        (viewModel.dividendStartYear...currentYear).map { String($0) }
    }
    
    var data: [MoICSeriesItem] {
        let startYear = viewModel.dividendStartYear
        var items: [MoICSeriesItem] = []
        var cumInvested: Double = viewModel.growthYears.first?.startWallet ?? 0
        
        for year in startYear...currentYear {
            let yearData = viewModel.growthYears.first(where: { $0.year == year })
            cumInvested += yearData?.invested ?? 0.0
            
            let effectiveEnd: Double
            if year == currentYear {
                effectiveEnd = viewModel.currentTotalCapital
            } else if let yData = yearData, yData.endWallet > 0 {
                effectiveEnd = yData.endWallet
            } else {
                effectiveEnd = cumInvested
            }
            
            let multiple = cumInvested > 0 ? (effectiveEnd / cumInvested) : 1.0
            
            items.append(MoICSeriesItem(year: year, multiple: multiple))
        }
        return items
    }
    
    var hoveredItem: MoICSeriesItem? { guard let y = hoveredYear, let yr = Int(y) else { return nil }; return data.first { $0.year == yr } }
    
    var yMax: Double {
        let maxMult = data.map { $0.multiple }.max() ?? 2.0
        return max(2.0, maxMult * 1.25)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if !isExpanded { Text("MoIC Trend (Money on Money)").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded { Button(action: { expandedChart = .momMultiple }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain) }
            }.padding(.bottom, 4)
            
            if data.isEmpty {
                Spacer(); Text("Not enough data to calculate multiple.").foregroundColor(.secondary).frame(maxWidth: .infinity, alignment: .center); Spacer()
            } else {
                Chart {
                    RuleMark(y: .value("Breakeven", 1.0))
                        .foregroundStyle(Color.gray.opacity(0.5))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5]))
                        .annotation(position: .top, alignment: .trailing) { Text("1.0x (Breakeven)").font(.caption2).foregroundColor(.gray) }
                    
                    ForEach(data) { item in
                        LineMark(x: .value("Year", String(item.year)), y: .value("Multiple", item.multiple))
                            .foregroundStyle(Color.indigo)
                            .lineStyle(StrokeStyle(lineWidth: 2.5))
                            .interpolationMethod(.monotone)
                    }
                    
                    if let y = hoveredYear { RuleMark(x: .value("Year", y)).foregroundStyle(Color.secondary.opacity(0.4)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3])).zIndex(-1) }
                }
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let location):
                                    if let year: String = proxy.value(atX: location.x) { hoveredYear = year }
                                case .ended:
                                    hoveredYear = nil
                                }
                            }
                        
                        if let y = hoveredYear, let yr = Int(y), let item = data.first(where: { $0.year == yr }) {
                            if let xPosition = proxy.position(forX: y) {
                                MoICTooltip(year: item.year, multiple: item.multiple, privacyMode: privacyMode)
                                    .position(x: max(40, min(geometry.size.width - 40, xPosition)), y: 35)
                            }
                        }
                    }
                }
                .chartXSelection(value: $hoveredYear)
                .chartXScale(domain: yearsDomain)
                .chartYScale(domain: 0...yMax)
                .chartYAxis { AxisMarks(position: .leading) { value in AxisGridLine(); AxisTick(); AxisValueLabel { if let v = value.as(Double.self) { Text("\(v.formatted(.number.precision(.fractionLength(1))))x").font(.system(size: 10)) } } } }
                .chartXAxis { AxisMarks { value in AxisValueLabel { if let s = value.as(String.self) { Text(s).font(.caption) } } } }
            }
            HStack { Text("Total Value divided by Total Invested Capital").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }
        .padding().frame(minHeight: isExpanded ? 500 : 300, maxHeight: isExpanded ? .infinity : 300).background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

// --- SOUS-VUE POUR L'INFOBULLE DU TIPPING POINT CHART ---
struct TippingPointTooltip: View {
    let year: String
    let contrib: Double
    let market: Double
    let privacyMode: Bool
    let currency: String
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(year).font(.caption.bold())
            
            HStack(spacing: 4) {
                Circle().fill(Color.gray).frame(width: 7, height: 7)
                Text("Saved: \(contrib.formatted(.currency(code: currency).precision(.fractionLength(0))))")
                    .font(.caption2).foregroundColor(.secondary).blur(radius: privacyMode ? 6 : 0)
            }
            HStack(spacing: 4) {
                Circle().fill(market >= 0 ? Color.green : Color.red).frame(width: 7, height: 7)
                Text("Market: \(market.formatted(.currency(code: currency).precision(.fractionLength(0)).sign(strategy: .always())))")
                    .font(.caption2).foregroundColor(market >= 0 ? .green : .red).blur(radius: privacyMode ? 6 : 0)
            }
        }
        .padding(6)
        .background(Color(NSColor.windowBackgroundColor).opacity(0.95))
        .cornerRadius(6)
        .shadow(radius: 4)
        .fixedSize()
    }
}

// --- CHART 8 : THE TIPPING POINT ---
struct TippingPointItem: Identifiable { let id = UUID(); let year: Int; let type: String; let value: Double }

struct TippingPointChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    var isExpanded: Bool = false
    @Binding var expandedChart: GrowthChartZoomType?
    
    @State private var hiddenItems: Set<String> = []
    @State private var hoveredYear: String? = nil
    var currentYear: Int { Calendar.current.component(.year, from: Date()) }
    
    var yearsDomain: [String] {
        (viewModel.dividendStartYear...currentYear).map { String($0) }
    }
    
    var baseData: [TippingPointItem] {
        let startYear = viewModel.dividendStartYear
        var items: [TippingPointItem] = []
        
        for year in startYear...currentYear {
            let yearData = viewModel.growthYears.first(where: { $0.year == year })
            
            let contributions = yearData?.invested ?? 0.0
            let startWallet = yearData?.startWallet ?? 0.0
            
            let effectiveEnd: Double
            if year == currentYear {
                effectiveEnd = viewModel.currentTotalCapital
            } else if let yData = yearData, yData.endWallet > 0 {
                effectiveEnd = yData.endWallet
            } else {
                effectiveEnd = startWallet + contributions
            }
            
            let marketReturn = effectiveEnd - (startWallet + contributions)
            
            items.append(TippingPointItem(year: year, type: "Contributions", value: contributions))
            items.append(TippingPointItem(year: year, type: "Market Returns", value: marketReturn))
        }
        return items
    }
    
    var filteredData: [TippingPointItem] { baseData.filter { !hiddenItems.contains($0.type) } }
    
    func color(for type: String, value: Double = 1.0) -> Color {
        if type == "Contributions" { return .gray.opacity(0.7) }
        return value >= 0 ? .green.opacity(0.8) : .red.opacity(0.8)
    }
    
    var hoveredContributions: Double? { baseData.first { String($0.year) == hoveredYear && $0.type == "Contributions" }?.value }
    var hoveredMarketReturn: Double? { baseData.first { String($0.year) == hoveredYear && $0.type == "Market Returns" }?.value }
    
    var yMax: Double {
        let maxVal = baseData.map { $0.value }.max() ?? 1000
        return maxVal > 0 ? maxVal * 1.25 : 1000
    }
    var yMin: Double {
        let minVal = baseData.map { $0.value }.min() ?? 0
        return minVal < 0 ? minVal * 1.25 : 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if !isExpanded { Text("The Tipping Point (Effort vs Market)").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded { Button(action: { expandedChart = .tippingPoint }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain) }
            }.padding(.bottom, 4)
            
            InteractiveLegendView(items: ["Contributions", "Market Returns"], colorMap: { color(for: $0) }, hiddenItems: $hiddenItems).padding(.bottom, 8)
            
            if baseData.isEmpty {
                Spacer(); Text("No data").foregroundColor(.secondary).frame(maxWidth: .infinity, alignment: .center); Spacer()
            } else {
                Chart {
                    ForEach(filteredData) { item in
                        BarMark(
                            x: .value("Year", String(item.year)),
                            y: .value("Value", item.value)
                        )
                        .foregroundStyle(color(for: item.type, value: item.value))
                        .position(by: .value("Type", item.type))
                        .cornerRadius(4)
                    }
                    if let y = hoveredYear { RuleMark(x: .value("Year", y)).foregroundStyle(Color.secondary.opacity(0.4)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3])).zIndex(-1) }
                }
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let location):
                                    if let year: String = proxy.value(atX: location.x) { hoveredYear = year }
                                case .ended:
                                    hoveredYear = nil
                                }
                            }
                        
                        if let y = hoveredYear, let contrib = hoveredContributions, let mReturn = hoveredMarketReturn {
                            if let xPosition = proxy.position(forX: y) {
                                TippingPointTooltip(
                                    year: y,
                                    contrib: contrib,
                                    market: mReturn,
                                    privacyMode: privacyMode,
                                    currency: viewModel.preferredCurrency
                                )
                                .position(x: max(60, min(geometry.size.width - 60, xPosition)), y: 45)
                            }
                        }
                    }
                }
                .chartXSelection(value: $hoveredYear)
                .chartXScale(domain: yearsDomain)
                .chartYScale(domain: yMin...yMax)
                .chartYAxis { AxisMarks(position: .leading) { value in AxisGridLine(); AxisTick(); AxisValueLabel { if let v = value.as(Double.self) { Text(v.formatted(.currency(code: viewModel.preferredCurrency).notation(.compactName))) } } } }
            }
            HStack { Text("Watch for the year your money works harder than you").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }.padding().frame(minHeight: isExpanded ? 500 : 300, maxHeight: isExpanded ? .infinity : 300).background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

// --- SOUS-VUE POUR L'INFOBULLE DU GRAPHIQUE COMPOUNDING PIE ---
struct CompoundingPieTooltip: View {
    let year: String
    let pItem: CompoundingPieItem?
    let gItem: CompoundingPieItem?
    let hiddenItems: Set<String>
    let privacyMode: Bool
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(year).font(.caption.bold())
            
            if !hiddenItems.contains("Principal"), let p = pItem {
                HStack(spacing: 4) {
                    Circle().fill(Color.blue).frame(width: 7, height: 7)
                    Text("Principal: \(p.percentage.formatted(.number.precision(.fractionLength(1))))%")
                        .font(.caption2).foregroundColor(.blue).blur(radius: privacyMode ? 6 : 0)
                }
            }
            if !hiddenItems.contains("Growth"), let g = gItem {
                HStack(spacing: 4) {
                    Circle().fill(Color.green).frame(width: 7, height: 7)
                    Text("Growth: \(g.percentage.formatted(.number.precision(.fractionLength(1))))%")
                        .font(.caption2).foregroundColor(.green).blur(radius: privacyMode ? 6 : 0)
                }
            }
        }
        .padding(6)
        .background(Color(NSColor.windowBackgroundColor).opacity(0.95))
        .cornerRadius(6)
        .shadow(radius: 4)
        .fixedSize()
    }
}

// --- CHART 9 : THE COMPOUNDING STACK (100% Stacked Bar) ---
struct CompoundingPieItem: Identifiable { let id = UUID(); let year: Int; let category: String; let percentage: Double; let absoluteValue: Double }

struct CompoundingPieChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    var isExpanded: Bool = false
    @Binding var expandedChart: GrowthChartZoomType?
    
    @State private var hiddenItems: Set<String> = []
    @State private var hoveredYear: String? = nil
    
    var currentYear: Int { Calendar.current.component(.year, from: Date()) }
    
    var yearsDomain: [String] {
        (viewModel.dividendStartYear...currentYear).map { String($0) }
    }
    
    var baseData: [CompoundingPieItem] {
        let startYear = viewModel.dividendStartYear
        var items: [CompoundingPieItem] = []
        var cumInvested: Double = viewModel.growthYears.first?.startWallet ?? 0
        
        for year in startYear...currentYear {
            guard let yearData = viewModel.growthYears.first(where: { $0.year == year }) else { continue }
            cumInvested += yearData.invested
            let effectiveEnd = (year == currentYear) ? viewModel.currentTotalCapital : yearData.endWallet
            
            if effectiveEnd > 0 {
                let gains = max(0, effectiveEnd - cumInvested)
                let totalForPct = cumInvested + gains
                
                let pctPrincipal = totalForPct > 0 ? (cumInvested / totalForPct) * 100.0 : 100.0
                let pctGains = totalForPct > 0 ? (gains / totalForPct) * 100.0 : 0.0
                
                items.append(CompoundingPieItem(year: year, category: "Principal", percentage: pctPrincipal, absoluteValue: cumInvested))
                items.append(CompoundingPieItem(year: year, category: "Growth", percentage: pctGains, absoluteValue: gains))
            }
        }
        return items
    }
    
    var filteredData: [CompoundingPieItem] { baseData.filter { !hiddenItems.contains($0.category) } }
    
    func color(for category: String) -> Color { category == "Principal" ? .blue.opacity(0.8) : .green.opacity(0.8) }
    
    var hoveredPrincipal: CompoundingPieItem? { baseData.first { String($0.year) == hoveredYear && $0.category == "Principal" } }
    var hoveredGrowth: CompoundingPieItem? { baseData.first { String($0.year) == hoveredYear && $0.category == "Growth" } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if !isExpanded { Text("The Compounding Stack (100%)").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded { Button(action: { expandedChart = .compoundingPie }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain) }
            }.padding(.bottom, 4)
            
            InteractiveLegendView(items: ["Principal", "Growth"], colorMap: color, hiddenItems: $hiddenItems).padding(.bottom, 8)
            
            if baseData.isEmpty {
                Spacer(); Text("No data").foregroundColor(.secondary).frame(maxWidth: .infinity, alignment: .center); Spacer()
            } else {
                Chart {
                    ForEach(filteredData) { item in
                        BarMark(
                            x: .value("Year", String(item.year)),
                            y: .value("Percentage", item.percentage)
                        )
                        .foregroundStyle(color(for: item.category))
                    }
                    if let y = hoveredYear { RuleMark(x: .value("Year", y)).foregroundStyle(Color.secondary.opacity(0.4)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3])).zIndex(-1) }
                }
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let location):
                                    if let year: String = proxy.value(atX: location.x) { hoveredYear = year }
                                case .ended:
                                    hoveredYear = nil
                                }
                            }
                        
                        if let y = hoveredYear {
                            if let xPosition = proxy.position(forX: y) {
                                CompoundingPieTooltip(
                                    year: y,
                                    pItem: hoveredPrincipal,
                                    gItem: hoveredGrowth,
                                    hiddenItems: hiddenItems,
                                    privacyMode: privacyMode
                                )
                                .position(x: max(60, min(geometry.size.width - 60, xPosition)), y: 45)
                            }
                        }
                    }
                }
                .chartXSelection(value: $hoveredYear)
                .chartXScale(domain: yearsDomain)
                .chartYScale(domain: 0...110) // Marge pour l'infobulle
                .chartYAxis { AxisMarks(position: .leading) { value in AxisGridLine(); AxisTick(); AxisValueLabel { if let v = value.as(Double.self) { Text("\(v.formatted(.number.precision(.fractionLength(0))))%") } } } }
            }
            HStack { Text("Shows how returns snowball and overtake your principal over time").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }.padding().frame(minHeight: isExpanded ? 500 : 300, maxHeight: isExpanded ? .infinity : 300).background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

// MARK: - FULL SCREEN ZOOM GROWTH
struct GrowthFullScreenChartView: View {
    @Environment(\.dismiss) var dismiss
    let zoomType: GrowthChartZoomType
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool

    var chartTitle: String {
        switch zoomType {
        case .cashVsStocks:       return "Cash vs Stocks"
        case .capitalVsGains:     return "Value Source"
        case .gainsProvenance:    return "Gains Source"
        case .annualReturnsCombo: return "Annual Returns"
        case .investedVsValue:    return "Invested vs Portfolio Value"
        case .wealthWaterfall:    return "Wealth Accumulation Waterfall"
        case .momMultiple:        return "MoIC Trend (Money on Money)"
        case .tippingPoint:       return "The Tipping Point"
        case .compoundingPie:     return "The Compounding Pie"
        }
    }

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Text(chartTitle).font(.title).fontWeight(.bold)
                Spacer()
                Button(action: { dismiss() }) {
                    Image(systemName: "xmark.circle.fill").font(.title).foregroundColor(.secondary)
                }.buttonStyle(.plain)
            }

            switch zoomType {
            case .cashVsStocks:       CashVsStocksChart(viewModel: viewModel, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
            case .capitalVsGains:     CapitalVsGainsChart(viewModel: viewModel, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
            case .gainsProvenance:    GainsProvenanceChart(viewModel: viewModel, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
            case .annualReturnsCombo: AnnualReturnsComboChart(viewModel: viewModel, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
            case .investedVsValue:    InvestedVsValueChart(viewModel: viewModel, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
            case .wealthWaterfall:    WealthWaterfallChart(viewModel: viewModel, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
            case .momMultiple:        MoICMultipleChart(viewModel: viewModel, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
            case .tippingPoint:       TippingPointChart(viewModel: viewModel, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
            case .compoundingPie:     CompoundingPieChart(viewModel: viewModel, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
            }

        }.padding(30).frame(minWidth: 900, minHeight: 700)
    }
}

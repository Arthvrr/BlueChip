import SwiftUI
import Charts

// MARK: - SPECIFIC ZOOM ENUM FOR PROJECTION
enum ProjectionChartZoomType: String, Identifiable {
    case capitalProjection, dividendProjection
    case cumulativeDividends, projectedYOC
    var id: String { self.rawValue }
}

// Struct de données pour chaque année projetée
struct ProjectionYearData: Identifiable {
    let id = UUID()
    let yearIndex: Int
    let calendarYear: Int
    let portfolioValue: Double
    let capitalGain: Double
    let annualDividend: Double
    let monthlyDividend: Double
    let cumulativeDividends: Double
    let projectedYOC: Double
}

struct ProjectionView: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    
    // Paramètres réglables (Base)
    @AppStorage("proj_timeHorizonYears") private var timeHorizonYears: Double = 30
    
    // Pour les Optionals (customCAGR et customDivGrowth), @AppStorage ne les gère pas directement.
    // On garde les @State pour eux, car ils ont déjà une logique de fallback intelligente (defaultCAGR).
    @State private var customCAGR: Double? = nil
    @State private var customDivGrowth: Double? = nil
    
    // NOUVEAUX Paramètres réglables (Avancés)
    @AppStorage("proj_enableMonthlyContrib") private var enableMonthlyContribution: Bool = false
    @AppStorage("proj_monthlyContribAmount") private var monthlyContributionAmount: Double = 0.0
    @AppStorage("proj_enableDRIP") private var enableDRIP: Bool = false
    @AppStorage("proj_enableInflation") private var enableInflation: Bool = false
    @AppStorage("proj_inflationRate") private var inflationRate: Double = 2.0

    
    @State private var chartToZoom: ProjectionChartZoomType? = nil
    
    // MARK: - CALCULS DES TAUX
    
    var currentYear: Int { Calendar.current.component(.year, from: Date()) }
    
    // Utilise exactement le même calcul CAGR que sur la page Growth
    var defaultCAGR: Double {
        let activeYearsCount = max(1, currentYear - viewModel.dividendStartYear + 1)
        let totalInvested = viewModel.manuallyInvested > 0 ? viewModel.manuallyInvested : viewModel.positionsInvestedSum
        let currentWallet = viewModel.currentTotalCapital
        
        let allTimeReturnEUR = currentWallet - totalInvested
        let allTimeReturnPercent = totalInvested > 0 ? (allTimeReturnEUR / totalInvested) : 0
        
        let calculated = pow(1.0 + max(allTimeReturnPercent, -0.999), 1.0 / Double(activeYearsCount)) - 1.0
        return calculated.isNaN || calculated.isInfinite ? 0.08 : calculated
    }
    
    var effectiveCAGR: Double {
        (customCAGR ?? (defaultCAGR * 100)) / 100.0
    }
    
    // Le fallback est à 0.0% pour ne pas fausser la moyenne pondérée
    var defaultWeightedDivGrowth: Double {
        var totalAnnualDiv: Double = 0
        for pos in viewModel.positions {
            totalAnnualDiv += pos.totalDividendEUR
        }
        
        guard totalAnnualDiv > 0 else { return 0.06 }
        
        var weightedSum: Double = 0
        for pos in viewModel.positions {
            let posGrowth = pos.dividendGrowth5Y
            weightedSum += (pos.totalDividendEUR * (posGrowth / 100.0))
        }
        
        return weightedSum / totalAnnualDiv
    }
    
    var effectiveDivGrowth: Double {
        (customDivGrowth ?? (defaultWeightedDivGrowth * 100)) / 100.0
    }
    
    // MARK: - ALGORITHME DE PROJECTION (MOTEUR AMÉLIORÉ)
    var projectionSeries: [ProjectionYearData] {
        let startCapital = viewModel.currentTotalCapital
        
        var startDividend: Double = 0
        for pos in viewModel.positions {
            startDividend += pos.totalDividendEUR
        }
        
        let startInvested = viewModel.manuallyInvested > 0 ? viewModel.manuallyInvested : viewModel.positionsInvestedSum
        
        // Rendement de dividende initial (utilisé pour simuler le fait que les nouveaux apports achètent des actions qui rapportent ce même rendement moyen)
        let initialYield = startCapital > 0 ? (startDividend / startCapital) : 0.0
        
        var result: [ProjectionYearData] = []
        var currentCap = startCapital
        var currentDiv = startDividend
        var cumulDiv = 0.0
        var outOfPocketInvested = startInvested
        
        for i in 0...Int(timeHorizonYears) {
            let yearNum = currentYear + i
            
            // Calcul du facteur de réduction lié à l'inflation
            let inflationDiscount = enableInflation ? pow(1.0 + (inflationRate / 100.0), Double(i)) : 1.0
            
            if i > 0 {
                // 1. Croissance de la base existante
                currentCap *= (1.0 + effectiveCAGR)
                currentDiv *= (1.0 + effectiveDivGrowth)
                
                // 2. Ajout de l'épargne mensuelle (Contributions)
                if enableMonthlyContribution {
                    let yearlyContrib = monthlyContributionAmount * 12.0
                    currentCap += yearlyContrib
                    outOfPocketInvested += yearlyContrib
                    currentDiv += yearlyContrib * initialYield // Les nouveaux apports génèrent des dividendes
                }
                
                // 3. Réinvestissement des dividendes (DRIP)
                if enableDRIP {
                    currentCap += currentDiv
                    currentDiv += currentDiv * initialYield // Les dividendes réinvestis génèrent eux-mêmes des dividendes l'année suivante
                }
            }
            
            let gain = currentCap - outOfPocketInvested
            cumulDiv += currentDiv
            
            let safeInvested = outOfPocketInvested > 0 ? outOfPocketInvested : 1.0
            
            result.append(ProjectionYearData(
                yearIndex: i,
                calendarYear: yearNum,
                portfolioValue: currentCap / inflationDiscount,
                capitalGain: gain / inflationDiscount,
                annualDividend: currentDiv / inflationDiscount,
                monthlyDividend: (currentDiv / 12.0) / inflationDiscount,
                cumulativeDividends: cumulDiv / inflationDiscount,
                projectedYOC: (currentDiv / safeInvested) * 100.0 // Le YOC n'est pas actualisé, c'est un ratio brut
            ))
        }
        return result
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: 24) {
                
                ProjectionDashboardSection(
                    viewModel: viewModel,
                    privacyMode: $privacyMode,
                    series: projectionSeries,
                    effectiveCAGR: effectiveCAGR,
                    effectiveDivGrowth: effectiveDivGrowth,
                    horizon: Int(timeHorizonYears)
                )
                
                // Nouvelle section de contrôles améliorée
                ProjectionControlsSection(
                    viewModel: viewModel,
                    timeHorizonYears: $timeHorizonYears,
                    customCAGR: $customCAGR,
                    customDivGrowth: $customDivGrowth,
                    enableMonthlyContribution: $enableMonthlyContribution,
                    monthlyContributionAmount: $monthlyContributionAmount,
                    enableDRIP: $enableDRIP,
                    enableInflation: $enableInflation,
                    inflationRate: $inflationRate,
                    defaultCAGR: defaultCAGR * 100,
                    defaultWeightedDivGrowth: defaultWeightedDivGrowth * 100
                )
                
                ProjectionChartsSection(
                    viewModel: viewModel,
                    series: projectionSeries,
                    chartToZoom: $chartToZoom,
                    privacyMode: $privacyMode
                )
                
                ProjectionAdvancedChartsSection(
                    viewModel: viewModel,
                    series: projectionSeries,
                    chartToZoom: $chartToZoom,
                    privacyMode: $privacyMode
                )
                
                ProjectionTableSection(
                    viewModel: viewModel,
                    series: projectionSeries,
                    privacyMode: $privacyMode
                )
            }
            .padding()
        }
        .rememberScroll(tab: .projection)
        .background(Color(NSColor.windowBackgroundColor))
        .chartZoomRoute(tab: .projection, zoom: $chartToZoom)
        .sheet(item: $chartToZoom) { type in
            ProjectionFullScreenChartView(
                zoomType: type,
                viewModel: viewModel,
                series: projectionSeries,
                privacyMode: $privacyMode
            )
        }
        .onAppear {
            if customCAGR == nil { customCAGR = defaultCAGR * 100 }
            if customDivGrowth == nil { customDivGrowth = defaultWeightedDivGrowth * 100 }
        }
    }
}

// =========================================================================
// MARK: - DASHBOARD SYNTHÈSE
// =========================================================================

struct ProjectionDashboardSection: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    let series: [ProjectionYearData]
    let effectiveCAGR: Double
    let effectiveDivGrowth: Double
    let horizon: Int
    
    var startCap: Double { series.first?.portfolioValue ?? 0 }
    var endCap: Double { series.last?.portfolioValue ?? 0 }
    var startDiv: Double { series.first?.annualDividend ?? 0 }
    var endDiv: Double { series.last?.annualDividend ?? 0 }

    var body: some View {
        let currency = viewModel.preferredCurrency
        let startCapStr = startCap.formatted(.currency(code: currency).precision(.fractionLength(2)))
        let endCapStr = endCap.formatted(.currency(code: currency).precision(.fractionLength(0)))
        let cagrStr = effectiveCAGR.formatted(.percent.precision(.fractionLength(2)))
        let gainStr = (endCap - startCap).formatted(.currency(code: currency).precision(.fractionLength(0)).sign(strategy: .always()))
        
        let startDivStr = startDiv.formatted(.currency(code: currency).precision(.fractionLength(2)))
        let endDivStr = endDiv.formatted(.currency(code: currency).precision(.fractionLength(0)))
        let divGrowthStr = effectiveDivGrowth.formatted(.percent.precision(.fractionLength(2)))
        let monthlyDivStr = (endDiv / 12.0).formatted(.currency(code: currency).precision(.fractionLength(0)))

        VStack(spacing: 16) {
            HStack(spacing: 16) {
                DashboardCard(title: "Current Portfolio Value", value: startCapStr, titleIcon: nil, privacyMode: $privacyMode, explanation: "Starting point of the projection: your current wallet value (stocks + cash).", details: [HeaderCardDetail(label: "Stock Value", value: hzMoney(viewModel.totalValue, currency, decimals: 2)), HeaderCardDetail(label: "+ Cash", value: hzMoney(viewModel.availableCash, currency, decimals: 2))])
                DashboardCard(title: "Projected Value (\(horizon)Y)", value: endCapStr, titleIcon: nil, privacyMode: $privacyMode, explanation: "Estimated portfolio value in \(horizon) years, growing each year at the CAGR used, plus the monthly contributions, reinvested dividends and inflation adjustment set in the controls below.", details: [HeaderCardDetail(label: "Start", value: hzMoney(startCap, currency, decimals: 2)), HeaderCardDetail(label: "Growth rate", value: hzPct(effectiveCAGR)), HeaderCardDetail(label: "Years", value: "\(horizon)"), HeaderCardDetail(label: "= Projected value", value: hzMoney(endCap, currency, decimals: 0), isTotal: true)])
                DashboardCard(title: "Portfolio CAGR Used", value: cagrStr, titleIcon: nil, privacyMode: $privacyMode, explanation: "Yearly growth rate used for the projection. By default it is your historical CAGR (see Growth page), and you can override it in the controls below.", details: [HeaderCardDetail(label: "1 today becomes in \(horizon)Y", value: hzMoney(pow(1 + effectiveCAGR, Double(horizon)), currency)), HeaderCardDetail(label: "Your current value would become", value: hzMoney(startCap * pow(1 + effectiveCAGR, Double(horizon)), currency, decimals: 0), isTotal: true)])
                DashboardCard(title: "Projected Capital Gain", value: gainStr, titleIcon: nil, privacyMode: $privacyMode, explanation: "Difference between the projected value and today's value, contributions included.", details: [HeaderCardDetail(label: "Projected value", value: hzMoney(endCap, currency, decimals: 0)), HeaderCardDetail(label: "− Current value", value: hzMoney(startCap, currency, decimals: 0)), HeaderCardDetail(label: "= Gain", value: hzMoney(endCap - startCap, currency, signed: true, decimals: 0), isTotal: true)])
            }
            HStack(spacing: 16) {
                DashboardCard(title: "Current Annual Div.", value: startDivStr, titleIcon: nil, privacyMode: $privacyMode, explanation: "Gross dividends your current positions are expected to pay over the next 12 months. It is the starting point of the dividend projection.", details: [HeaderCardDetail(label: "Per month", value: hzMoney(startDiv / 12, currency, decimals: 2)), HeaderCardDetail(label: "Current yield", value: hzPct(startCap > 0 ? startDiv / startCap : 0))])
                DashboardCard(title: "Projected Div. (\(horizon)Y)", value: endDivStr, titleIcon: nil, privacyMode: $privacyMode, explanation: "Estimated annual dividends in \(horizon) years, growing each year at the dividend growth rate (plus DRIP and contributions if enabled).", details: [HeaderCardDetail(label: "Today", value: hzMoney(startDiv, currency, decimals: 2)), HeaderCardDetail(label: "Growth rate", value: hzPct(effectiveDivGrowth)), HeaderCardDetail(label: "Cumulative dividends", value: hzMoney(series.last?.cumulativeDividends ?? 0, currency, decimals: 0)), HeaderCardDetail(label: "Yield on cost", value: hzPoints(series.last?.projectedYOC ?? 0, signed: false), isTotal: true)])
                DashboardCard(title: "Weighted 5Y Div Growth", value: divGrowthStr, titleIcon: nil, privacyMode: $privacyMode, explanation: "Average 5-year dividend growth rate of your positions, weighted by how much dividend each one pays. You can override it in the controls below.", details: viewModel.positions.filter { $0.totalDividendEUR > 0 }.sorted { $0.totalDividendEUR > $1.totalDividendEUR }.prefix(6).map { HeaderCardDetail(label: $0.ticker, value: hzPct(startDiv > 0 ? $0.totalDividendEUR / startDiv : 0, decimals: 1) + " of income") })
                DashboardCard(title: "Projected Monthly Div.", value: monthlyDivStr, titleIcon: nil, privacyMode: $privacyMode, explanation: "Projected annual dividends in \(horizon) years divided by 12: the average monthly passive income you could expect.", details: [HeaderCardDetail(label: "Projected annual", value: hzMoney(endDiv, currency, decimals: 0)), HeaderCardDetail(label: "Today per month", value: hzMoney(startDiv / 12, currency, decimals: 2))])
            }
        }
    }
}

// =========================================================================
// MARK: - CONTRÔLES & SLIDER HORIZON (AMÉLIORÉ)
// =========================================================================

struct ProjectionControlsSection: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var timeHorizonYears: Double
    @Binding var customCAGR: Double?
    @Binding var customDivGrowth: Double?
    
    // Nouveaux bindings
    @Binding var enableMonthlyContribution: Bool
    @Binding var monthlyContributionAmount: Double
    @Binding var enableDRIP: Bool
    @Binding var enableInflation: Bool
    @Binding var inflationRate: Double
    
    let defaultCAGR: Double
    let defaultWeightedDivGrowth: Double
    
    var body: some View {
        let sym = AppCurrency(rawValue: viewModel.preferredCurrency)?.symbol ?? "€"
        VStack(alignment: .leading, spacing: 16) {
            Text("Projection Parameters & Assumptions").font(.headline).foregroundColor(.secondary)
            
            // LIGNE 1 : Paramètres classiques (Horizon, CAGR, Div Growth)
            HStack(spacing: 32) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Time Horizon:").fontWeight(.semibold)
                        Text("\(Int(timeHorizonYears)) Years").font(.title3).fontWeight(.bold).foregroundColor(.blue)
                        Spacer()
                    }
                    Slider(value: $timeHorizonYears, in: 5...50, step: 1).tint(.blue)
                }
                .frame(maxWidth: .infinity)
                
                Divider().frame(height: 50)
                
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Annual Capital CAGR (%):").font(.subheadline).foregroundColor(.secondary)
                        Spacer()
                        Button("Reset") { customCAGR = defaultCAGR }.font(.caption).buttonStyle(.plain).foregroundColor(.blue)
                    }
                    HStack {
                        TextField("CAGR", value: Binding(get: { customCAGR ?? defaultCAGR }, set: { customCAGR = $0 }), format: .number)
                            .textFieldStyle(.roundedBorder).frame(width: 80)
                        Text("% / year").font(.caption).foregroundColor(.secondary)
                    }
                }
                .frame(width: 200)
                
                Divider().frame(height: 50)
                
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Dividend Growth 5Y (%):").font(.subheadline).foregroundColor(.secondary)
                        Spacer()
                        Button("Reset") { customDivGrowth = defaultWeightedDivGrowth }.font(.caption).buttonStyle(.plain).foregroundColor(.blue)
                    }
                    HStack {
                        TextField("Div Growth", value: Binding(get: { customDivGrowth ?? defaultWeightedDivGrowth }, set: { customDivGrowth = $0 }), format: .number)
                            .textFieldStyle(.roundedBorder).frame(width: 80)
                        Text("% / year").font(.caption).foregroundColor(.secondary)
                    }
                }
                .frame(width: 220)
            }
            
            Divider()
            
            // LIGNE 2 : Nouveaux leviers (Épargne, DRIP, Inflation)
            HStack(alignment: .top, spacing: 32) {
                
                // Box 1: Contributions Mensuelles
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Monthly Contributions", isOn: $enableMonthlyContribution)
                        .toggleStyle(.switch)
                        .font(.subheadline).fontWeight(.semibold)
                    
                    if enableMonthlyContribution {
                        HStack {
                            TextField("Amount", value: $monthlyContributionAmount, format: .number)
                                .textFieldStyle(.roundedBorder).frame(width: 80)
                            Text("\(sym) / month").font(.caption).foregroundColor(.secondary)
                        }
                    } else {
                        Text("Inject fresh cash every month").font(.caption).foregroundColor(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                
                Divider().frame(height: 50)
                
                // Box 2: DRIP (Réinvestissement)
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("DRIP (Reinvest Dividends)", isOn: $enableDRIP)
                        .toggleStyle(.switch)
                        .font(.subheadline).fontWeight(.semibold)
                    
                    Text("Dividends buy more shares").font(.caption).foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                
                Divider().frame(height: 50)
                
                // Box 3: Ajustement de l'Inflation
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Adjust for Inflation", isOn: $enableInflation)
                        .toggleStyle(.switch)
                        .font(.subheadline).fontWeight(.semibold)
                    
                    if enableInflation {
                        HStack {
                            TextField("Rate", value: $inflationRate, format: .number)
                                .textFieldStyle(.roundedBorder).frame(width: 60)
                            Text("% / year").font(.caption).foregroundColor(.secondary)
                        }
                    } else {
                        Text("Show real purchasing power").font(.caption).foregroundColor(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            
        }
        .padding().background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

// =========================================================================
// MARK: - SECTION DES 4 GRAPHIQUES (2x2 GRID)
// =========================================================================

struct ProjectionChartsSection: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let series: [ProjectionYearData]
    @Binding var chartToZoom: ProjectionChartZoomType?
    @Binding var privacyMode: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Long-Term Projections").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
            HStack(spacing: 24) {
                CapitalProjectionChart(viewModel: viewModel, series: series, privacyMode: $privacyMode, expandedChart: $chartToZoom)
                DividendProjectionChart(viewModel: viewModel, series: series, privacyMode: $privacyMode, expandedChart: $chartToZoom)
            }
        }
    }
}

struct ProjectionAdvancedChartsSection: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let series: [ProjectionYearData]
    @Binding var chartToZoom: ProjectionChartZoomType?
    @Binding var privacyMode: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Advanced Compounding Analytics").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
            HStack(spacing: 24) {
                CumulativeDividendsChart(viewModel: viewModel, series: series, privacyMode: $privacyMode, expandedChart: $chartToZoom)
                ProjectedYOCChart(series: series, privacyMode: $privacyMode, expandedChart: $chartToZoom)
            }
        }
    }
}

// GRAPHE 1 : Capital Growth Projection
struct CapitalProjectionChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let series: [ProjectionYearData]
    @Binding var privacyMode: Bool
    var isExpanded: Bool = false
    @Binding var expandedChart: ProjectionChartZoomType?
    
    @State private var hoveredYearIndex: Int? = nil

    var hoveredItem: ProjectionYearData? {
        guard let idx = hoveredYearIndex else { return nil }
        return series.first(where: { $0.yearIndex == idx })
    }

    var body: some View {
        let isPrivate = privacyMode
        let currency = viewModel.preferredCurrency
        
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if !isExpanded { Text("Portfolio Capital Growth").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded {
                    Button(action: { expandedChart = .capitalProjection }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain)
                }
            }.padding(.bottom, 4)
            
            if let item = hoveredItem {
                HStack(spacing: 16) {
                    Text("Year \(item.yearIndex) (\(String(item.calendarYear)))").fontWeight(.bold)
                    HStack(spacing: 4) {
                        Circle().fill(Color.blue).frame(width: 7, height: 7)
                        Text("Portfolio: \(item.portfolioValue.formatted(.currency(code: currency).precision(.fractionLength(0))))")
                            .foregroundColor(.blue).fontWeight(.semibold).blur(radius: isPrivate ? 6 : 0)
                    }
                    HStack(spacing: 4) {
                        Circle().fill(Color.green).frame(width: 7, height: 7)
                        Text("Gain: \(item.capitalGain.formatted(.currency(code: currency).precision(.fractionLength(0)).sign(strategy: .always())))")
                            .foregroundColor(item.capitalGain >= 0 ? .green : .red).fontWeight(.semibold).blur(radius: isPrivate ? 6 : 0)
                    }
                }
                .font(.caption).padding(.horizontal, 8).padding(.vertical, 4).background(Color(NSColor.windowBackgroundColor)).cornerRadius(6).transition(.opacity)
            } else {
                Text("Hover to view").font(.caption).padding(.horizontal, 8).padding(.vertical, 4).foregroundColor(.clear)
            }
            
            Chart {
                ForEach(series) { item in
                    AreaMark(
                        x: .value("Year Index", item.yearIndex),
                        y: .value("Value", item.portfolioValue)
                    )
                    .foregroundStyle(LinearGradient(colors: [.blue.opacity(0.4), .clear], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                    
                    LineMark(
                        x: .value("Year Index", item.yearIndex),
                        y: .value("Value", item.portfolioValue)
                    )
                    .foregroundStyle(Color.blue)
                    .lineStyle(StrokeStyle(lineWidth: 3))
                    .interpolationMethod(.monotone)
                }
                
                if let hIdx = hoveredYearIndex {
                    RuleMark(x: .value("Year Index", hIdx))
                        .foregroundStyle(Color.secondary.opacity(0.4))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
            }
            .chartLegend(.hidden)
            .chartXSelection(value: $hoveredYearIndex)
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine(); AxisTick()
                    if let val = value.as(Double.self) { AxisValueLabel(val.formatted(.currency(code: currency).notation(.compactName))) }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic) { value in
                    if let intVal = value.as(Int.self) { AxisValueLabel { Text("\(intVal)").font(.caption) } }
                }
            }
            
            let sym = AppCurrency(rawValue: currency)?.symbol ?? "€"
            HStack {
                HStack(spacing: 4) { RoundedRectangle(cornerRadius: 2).fill(Color.blue).frame(width: 12, height: 12); Text("Projected Capital (\(sym))").font(.caption).foregroundColor(.secondary) }
                Spacer()
                BlueChipWatermark()
            }
        }
        .padding().frame(minHeight: isExpanded ? 500 : 360, maxHeight: isExpanded ? .infinity : 360).background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

// GRAPHE 2 : Dividend Growth Projection
struct DividendProjectionChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let series: [ProjectionYearData]
    @Binding var privacyMode: Bool
    var isExpanded: Bool = false
    @Binding var expandedChart: ProjectionChartZoomType?
    
    @State private var hoveredYearIndex: Int? = nil

    var hoveredItem: ProjectionYearData? {
        guard let idx = hoveredYearIndex else { return nil }
        return series.first(where: { $0.yearIndex == idx })
    }

    var body: some View {
        let isPrivate = privacyMode
        let currency = viewModel.preferredCurrency
        
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if !isExpanded { Text("Annual Dividend Income Growth").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded {
                    Button(action: { expandedChart = .dividendProjection }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain)
                }
            }.padding(.bottom, 4)
            
            if let item = hoveredItem {
                HStack(spacing: 16) {
                    Text("Year \(item.yearIndex) (\(String(item.calendarYear)))").fontWeight(.bold)
                    HStack(spacing: 4) {
                        Circle().fill(Color.green).frame(width: 7, height: 7)
                        Text("Annual Div.: \(item.annualDividend.formatted(.currency(code: currency).precision(.fractionLength(0))))")
                            .foregroundColor(.green).fontWeight(.semibold).blur(radius: isPrivate ? 6 : 0)
                    }
                    HStack(spacing: 4) {
                        Circle().fill(Color.mint).frame(width: 7, height: 7)
                        Text("Monthly Div.: \(item.monthlyDividend.formatted(.currency(code: currency).precision(.fractionLength(0))))/mo")
                            .foregroundColor(.mint).fontWeight(.semibold).blur(radius: isPrivate ? 6 : 0)
                    }
                }
                .font(.caption).padding(.horizontal, 8).padding(.vertical, 4).background(Color(NSColor.windowBackgroundColor)).cornerRadius(6).transition(.opacity)
            } else {
                Text("Hover to view").font(.caption).padding(.horizontal, 8).padding(.vertical, 4).foregroundColor(.clear)
            }
            
            Chart {
                ForEach(series) { item in
                    BarMark(
                        x: .value("Year Index", item.yearIndex),
                        y: .value("Dividends", item.annualDividend)
                    )
                    .foregroundStyle(Color.green.opacity(0.7))
                    .cornerRadius(4)
                    
                    LineMark(
                        x: .value("Year Index", item.yearIndex),
                        y: .value("Dividends", item.annualDividend)
                    )
                    .foregroundStyle(Color.mint)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .interpolationMethod(.monotone)
                }
                
                if let hIdx = hoveredYearIndex {
                    RuleMark(x: .value("Year Index", hIdx))
                        .foregroundStyle(Color.secondary.opacity(0.4))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
            }
            .chartLegend(.hidden)
            .chartXSelection(value: $hoveredYearIndex)
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine(); AxisTick()
                    if let val = value.as(Double.self) { AxisValueLabel(val.formatted(.currency(code: currency).notation(.compactName))) }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic) { value in
                    if let intVal = value.as(Int.self) { AxisValueLabel { Text("\(intVal)").font(.caption) } }
                }
            }
            
            let sym = AppCurrency(rawValue: currency)?.symbol ?? "€"
            HStack {
                HStack(spacing: 4) { RoundedRectangle(cornerRadius: 2).fill(Color.green.opacity(0.7)).frame(width: 12, height: 12); Text("Gross Annual Dividends (\(sym))").font(.caption).foregroundColor(.secondary) }
                Spacer()
                BlueChipWatermark()
            }
        }
        .padding().frame(minHeight: isExpanded ? 500 : 360, maxHeight: isExpanded ? .infinity : 360).background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

// GRAPHE 3 : Cumulative Dividends Area
struct CumulativeDividendsChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let series: [ProjectionYearData]
    @Binding var privacyMode: Bool
    var isExpanded: Bool = false
    @Binding var expandedChart: ProjectionChartZoomType?
    
    @State private var hoveredYearIndex: Int? = nil

    var hoveredItem: ProjectionYearData? {
        guard let idx = hoveredYearIndex else { return nil }
        return series.first(where: { $0.yearIndex == idx })
    }

    var body: some View {
        let isPrivate = privacyMode
        let currency = viewModel.preferredCurrency
        
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if !isExpanded { Text("Total Cumulative Dividends Collected").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded { Button(action: { expandedChart = .cumulativeDividends }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain) }
            }.padding(.bottom, 4)
            
            if let item = hoveredItem {
                HStack(spacing: 16) {
                    Text("Year \(item.yearIndex) (\(String(item.calendarYear)))").fontWeight(.bold)
                    HStack(spacing: 4) {
                        Circle().fill(Color.purple).frame(width: 7, height: 7)
                        Text("Total Collected: \(item.cumulativeDividends.formatted(.currency(code: currency).precision(.fractionLength(0))))")
                            .foregroundColor(.purple).fontWeight(.semibold).blur(radius: isPrivate ? 6 : 0)
                    }
                }
                .font(.caption).padding(.horizontal, 8).padding(.vertical, 4).background(Color(NSColor.windowBackgroundColor)).cornerRadius(6).transition(.opacity)
            } else {
                Text("Hover to view").font(.caption).padding(.horizontal, 8).padding(.vertical, 4).foregroundColor(.clear)
            }
            
            Chart {
                ForEach(series) { item in
                    AreaMark(
                        x: .value("Year Index", item.yearIndex),
                        y: .value("Cumul", item.cumulativeDividends)
                    )
                    .foregroundStyle(LinearGradient(colors: [.purple.opacity(0.6), .purple.opacity(0.1)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                    
                    LineMark(
                        x: .value("Year Index", item.yearIndex),
                        y: .value("Cumul", item.cumulativeDividends)
                    )
                    .foregroundStyle(Color.purple)
                    .lineStyle(StrokeStyle(lineWidth: 3))
                    .interpolationMethod(.monotone)
                }
                
                if let hIdx = hoveredYearIndex {
                    RuleMark(x: .value("Year Index", hIdx))
                        .foregroundStyle(Color.secondary.opacity(0.4))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
            }
            .chartLegend(.hidden)
            .chartXSelection(value: $hoveredYearIndex)
            .chartYAxis { AxisMarks(position: .leading) { value in AxisGridLine(); AxisTick(); if let val = value.as(Double.self) { AxisValueLabel(val.formatted(.currency(code: currency).notation(.compactName))) } } }
            .chartXAxis { AxisMarks(values: .automatic) { value in if let intVal = value.as(Int.self) { AxisValueLabel { Text("\(intVal)").font(.caption) } } } }
            
            HStack { Text("The snowball effect: sum of all cash generated").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }
        .padding().frame(minHeight: isExpanded ? 500 : 360, maxHeight: isExpanded ? .infinity : 360).background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

// GRAPHE 4 : Projected YOC Line Chart
struct ProjectedYOCChart: View {
    let series: [ProjectionYearData]
    @Binding var privacyMode: Bool
    var isExpanded: Bool = false
    @Binding var expandedChart: ProjectionChartZoomType?
    
    @State private var hoveredYearIndex: Int? = nil

    var hoveredItem: ProjectionYearData? {
        guard let idx = hoveredYearIndex else { return nil }
        return series.first(where: { $0.yearIndex == idx })
    }

    var body: some View {
        let isPrivate = privacyMode
        
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if !isExpanded { Text("Projected Yield On Cost (YOC)").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded { Button(action: { expandedChart = .projectedYOC }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain) }
            }.padding(.bottom, 4)
            
            if let item = hoveredItem {
                HStack(spacing: 16) {
                    Text("Year \(item.yearIndex) (\(String(item.calendarYear)))").fontWeight(.bold)
                    HStack(spacing: 4) {
                        Circle().fill(Color.orange).frame(width: 7, height: 7)
                        Text("Projected YOC: \(item.projectedYOC.formatted(.number.precision(.fractionLength(1))))%")
                            .foregroundColor(.orange).fontWeight(.semibold).blur(radius: isPrivate ? 6 : 0)
                    }
                }
                .font(.caption).padding(.horizontal, 8).padding(.vertical, 4).background(Color(NSColor.windowBackgroundColor)).cornerRadius(6).transition(.opacity)
            } else {
                Text("Hover to view").font(.caption).padding(.horizontal, 8).padding(.vertical, 4).foregroundColor(.clear)
            }
            
            Chart {
                RuleMark(y: .value("100%", 100.0))
                    .foregroundStyle(Color.gray.opacity(0.4))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5]))
                    .annotation(position: .top, alignment: .trailing) { Text("100% YOC (Portfolio pays for itself)").font(.caption2).foregroundColor(.secondary) }
                
                ForEach(series) { item in
                    LineMark(
                        x: .value("Year Index", item.yearIndex),
                        y: .value("YOC", item.projectedYOC)
                    )
                    .foregroundStyle(Color.orange)
                    .lineStyle(StrokeStyle(lineWidth: 3))
                    .interpolationMethod(.monotone)
                }
                
                if let hIdx = hoveredYearIndex {
                    RuleMark(x: .value("Year Index", hIdx))
                        .foregroundStyle(Color.secondary.opacity(0.4))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
            }
            .chartLegend(.hidden)
            .chartXSelection(value: $hoveredYearIndex)
            .chartYAxis { AxisMarks(position: .leading) { value in AxisGridLine(); AxisTick(); if let val = value.as(Double.self) { AxisValueLabel("\(val.formatted(.number.precision(.fractionLength(0))))%") } } }
            .chartXAxis { AxisMarks(values: .automatic) { value in if let intVal = value.as(Int.self) { AxisValueLabel { Text("\(intVal)").font(.caption) } } } }
            
            HStack { Text("Dividends returned per year relative to your initial invested capital").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }
        .padding().frame(minHeight: isExpanded ? 500 : 360, maxHeight: isExpanded ? .infinity : 360).background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

// =========================================================================
// MARK: - TABLEAU DE DÉTAIL ANNEE PAR ANNEE
// =========================================================================

struct ProjectionTableSection: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let series: [ProjectionYearData]
    @Binding var privacyMode: Bool
    
    var body: some View {
        let isPrivate = privacyMode
        let currency = viewModel.preferredCurrency
        let sym = AppCurrency(rawValue: currency)?.symbol ?? "€"
        
        VStack(alignment: .leading, spacing: 8) {
            Text("Year-by-Year Projection Schedule").font(.title2).fontWeight(.bold).foregroundColor(.secondary).padding(.bottom, 4)
            
            VStack(spacing: 0) {
                // Header
                HStack(spacing: 8) {
                    Text("Year #").fontWeight(.bold).frame(width: 60, alignment: .leading)
                    Text("Calendar").fontWeight(.bold).frame(width: 80, alignment: .leading)
                    Text("Portfolio Value (\(sym))").fontWeight(.bold).frame(maxWidth: .infinity, alignment: .trailing)
                    Text("Cumulative Gain (\(sym))").fontWeight(.bold).frame(maxWidth: .infinity, alignment: .trailing)
                    Text("Annual Dividend (\(sym))").fontWeight(.bold).frame(maxWidth: .infinity, alignment: .trailing)
                    Text("Monthly Equivalent (\(sym))").fontWeight(.bold).frame(maxWidth: .infinity, alignment: .trailing)
                }
                .font(.subheadline)
                .foregroundColor(.secondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color(NSColor.windowBackgroundColor))
                
                Divider()
                
                // Rows
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(series) { item in
                            HStack(spacing: 8) {
                                Text("Yr \(item.yearIndex)").fontWeight(.semibold).frame(width: 60, alignment: .leading)
                                Text(String(item.calendarYear)).foregroundColor(.secondary).frame(width: 80, alignment: .leading)
                                
                                Text(item.portfolioValue.formatted(.currency(code: currency).precision(.fractionLength(2))))
                                    .fontWeight(.bold)
                                    .blur(radius: isPrivate ? 6 : 0)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                                
                                Text(item.capitalGain.formatted(.currency(code: currency).precision(.fractionLength(2)).sign(strategy: .always())))
                                    .foregroundColor(item.capitalGain >= 0 ? .green : .red)
                                    .blur(radius: isPrivate ? 6 : 0)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                                
                                Text(item.annualDividend.formatted(.currency(code: currency).precision(.fractionLength(2))))
                                    .fontWeight(.semibold)
                                    .foregroundColor(.green)
                                    .blur(radius: isPrivate ? 6 : 0)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                                
                                Text(item.monthlyDividend.formatted(.currency(code: currency).precision(.fractionLength(2))))
                                    .foregroundColor(.mint)
                                    .blur(radius: isPrivate ? 6 : 0)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            
                            Divider()
                        }
                    }
                }
            }
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(8)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.2), lineWidth: 1))
        }
        .frame(height: 420)
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
        .shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

// =========================================================================
// MARK: - FULL SCREEN ZOOM MODAL
// =========================================================================

struct ProjectionFullScreenChartView: View {
    @Environment(\.dismiss) var dismiss
    let zoomType: ProjectionChartZoomType
    @ObservedObject var viewModel: PortfolioViewModel
    let series: [ProjectionYearData]
    @Binding var privacyMode: Bool

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Text("Projection Analysis Detail").font(.title).fontWeight(.bold)
                Spacer()
                Button(action: { dismiss() }) {
                    Image(systemName: "xmark.circle.fill").font(.title).foregroundColor(.secondary)
                }.buttonStyle(.plain)
            }
            
            switch zoomType {
            case .capitalProjection:
                CapitalProjectionChart(viewModel: viewModel, series: series, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
            case .dividendProjection:
                DividendProjectionChart(viewModel: viewModel, series: series, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
            case .cumulativeDividends:
                CumulativeDividendsChart(viewModel: viewModel, series: series, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
            case .projectedYOC:
                ProjectedYOCChart(series: series, privacyMode: $privacyMode, isExpanded: true, expandedChart: .constant(nil))
            }
        }
        .padding(30)
        .frame(minWidth: 900, minHeight: 700)
    }
}

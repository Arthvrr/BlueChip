import SwiftUI
import Charts
import PhotosUI
import SwiftData
import Combine

enum ChartZoomType: String, Identifiable {
    case positions, countries, sectors, marketCaps, priceCompare, roiCombo, scatter, capitalStatus, heatmap, dailyRoi, currencies, correlation
    case assetClasses, assetClassPerformance, concentration, weightDistribution
    var id: Int { self.hashValue }
}

struct ModernDonutChart: View {
    let data: [ChartDataItem]
    let title: String
    let zoomType: ChartZoomType
    let palette: [Color]
    var isExpanded: Bool = false
    @Binding var expandedChart: ChartZoomType?
    @Binding var privacyMode: Bool
    
    var viewModel: PortfolioViewModel? = nil
    
    @State private var selectedAngleValue: Double? = nil
    @State private var hiddenItems: Set<String> = []
    
    var sortedData: [ChartDataItem] {
        data.sorted { a, b in
            if a.name == "Cash" || a.name == "Remaining Cash" { return false }
            if b.name == "Cash" || b.name == "Remaining Cash" { return true }
            return a.name < b.name
        }
    }
    
    var filteredData: [ChartDataItem] {
        sortedData.filter { !hiddenItems.contains($0.name) }
    }
    
    func color(for name: String) -> Color {
        if name == "Cash" || name == "Remaining Cash" {
            return Color.cashColor
        }
        if let vm = viewModel, vm.positions.contains(where: { $0.ticker == name }) {
            return vm.color(for: name)
        }
        if let idx = sortedData.firstIndex(where: { $0.name == name }) {
            return palette[idx % palette.count]
        }
        return .gray
    }

    var body: some View {
        VStack {
            HStack {
                if !isExpanded { Text(title).font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded { Button(action: { expandedChart = zoomType }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain) }
            }.padding(.bottom, 4)
            InteractiveLegendView(items: sortedData.map { $0.name }, colorMap: color, hiddenItems: $hiddenItems).padding(.bottom, 8)
            if filteredData.isEmpty { Spacer(); Text("No data").foregroundColor(.secondary); Spacer() } else {
                Chart(filteredData) { item in SectorMark(angle: .value("Value", item.value), innerRadius: .ratio(0.65), angularInset: 1.5).foregroundStyle(color(for: item.name)).cornerRadius(4) }
                    .chartLegend(.hidden).chartAngleSelection(value: $selectedAngleValue).chartBackground { proxy in
                    GeometryReader { geometry in
                        if let value = selectedAngleValue {
                            let item = findItem(for: value)
                            VStack {
                                Text(item.name).font(.headline)
                                let currency = viewModel?.preferredCurrency ?? "EUR"
                                Text(item.value.formatted(.currency(code: currency))).font(.subheadline).foregroundColor(.secondary).blur(radius: privacyMode ? 6 : 0)
                            }.position(x: geometry.frame(in: .local).midX, y: geometry.frame(in: .local).midY)
                        }
                    }
                }.animation(.easeInOut(duration: 0.2), value: selectedAngleValue)
            }
            HStack { Text("Shows the distribution of your \(title.lowercased())").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }.padding().frame(minHeight: 360, maxHeight: isExpanded ? .infinity : 360).background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
    
    func findItem(for value: Double) -> ChartDataItem {
        var cum = 0.0
        for item in filteredData {
            cum += item.value
            if value <= cum { return item }
        }
        return filteredData.last!
    }
}

struct PRUPriceChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let data: [PriceCompareItem]
    var isExpanded: Bool = false
    @Binding var expandedChart: ChartZoomType?
    @Binding var privacyMode: Bool
    
    @State private var hiddenCategories: Set<String> = []
    @State private var hiddenTickers: Set<String> = []
    @State private var hoveredTicker: String? = nil
    
    var uniqueTickers: [String] { Array(Set(data.map { $0.ticker })).sorted() }
    var filteredData: [PriceCompareItem] { data.filter { !hiddenCategories.contains($0.category) && !hiddenTickers.contains($0.ticker) } }
    
    var body: some View {
        VStack {
            HStack {
                if !isExpanded { Text("Avg Cost vs Current Price").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded { Button(action: { expandedChart = .priceCompare }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain) }
            }.padding(.bottom, 4)
            VStack(spacing: 4) {
                HStack(spacing: 16) {
                    Button(action: { withAnimation { if hiddenCategories.contains("Avg Cost") { hiddenCategories.remove("Avg Cost") } else { hiddenCategories.insert("Avg Cost") } } }) {
                        HStack(spacing: 6) { Circle().fill(Color.gray.opacity(0.4)).frame(width: 10, height: 10); Text("Avg Cost").font(.caption).foregroundColor(hiddenCategories.contains("Avg Cost") ? .secondary : .primary) }
                    }.buttonStyle(.plain).opacity(hiddenCategories.contains("Avg Cost") ? 0.4 : 1.0)
                    
                    Button(action: { withAnimation { if hiddenCategories.contains("Current") { hiddenCategories.remove("Current") } else { hiddenCategories.insert("Current") } } }) {
                        HStack(spacing: 6) { Circle().fill(Color.gray).frame(width: 10, height: 10); Text("Current Price").font(.caption).foregroundColor(hiddenCategories.contains("Current") ? .secondary : .primary) }
                    }.buttonStyle(.plain).opacity(hiddenCategories.contains("Current") ? 0.4 : 1.0)
                }
                InteractiveLegendView(items: uniqueTickers, colorMap: { viewModel.color(for: $0) }, hiddenItems: $hiddenTickers)
            }.padding(.bottom, 8)
            if filteredData.isEmpty { Spacer(); Text("No data").foregroundColor(.secondary); Spacer() } else {
                Chart(filteredData) { item in
                    BarMark(x: .value("Ticker", item.ticker), y: .value("Price", item.value)).foregroundStyle(viewModel.color(for: item.ticker).opacity(item.category == "Avg Cost" ? 0.4 : 1.0)).position(by: .value("Category", item.category)).cornerRadius(4)
                        .annotation(position: .top) {
                            if hoveredTicker == item.ticker {
                                Text(item.value.formatted(.currency(code: viewModel.preferredCurrency)))
                                    .font(.system(size: 9, weight: .bold)).foregroundColor(.secondary).blur(radius: privacyMode ? 6 : 0)
                            }
                        }
                }.chartLegend(.hidden).chartXSelection(value: $hoveredTicker)
            }
            HStack { Text("Compares average unit cost to the current market price").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }.padding().frame(minHeight: 360, maxHeight: isExpanded ? .infinity : 360).background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

// --- SOUS-VUE POUR L'INFOBULLE DU ROI COMBO CHART ---
struct ROIComboTooltip: View {
    let ticker: String
    let roiValue: Double
    let roiPercent: Double
    let showEuros: Bool
    let showPercent: Bool
    let privacyMode: Bool
    let currency: String
    
    var body: some View {
        VStack(alignment: .center, spacing: 4) {
            Text(ticker).font(.caption.bold())
            
            if showEuros {
                Text(roiValue.formatted(.currency(code: currency)))
                    .font(.caption2)
                    .foregroundColor(roiValue >= 0 ? .green : .red)
                    .blur(radius: privacyMode ? 6 : 0)
            }
            if showPercent {
                Text(roiPercent.formatted(.percent.precision(.fractionLength(1))))
                    .font(.caption2)
                    .blur(radius: privacyMode ? 6 : 0)
            }
        }
        .padding(6)
        .background(Color(NSColor.windowBackgroundColor).opacity(0.95))
        .cornerRadius(6)
        .shadow(radius: 4)
    }
}

struct ROIComboChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let positions: [Position]
    let trueROIValue: Double // Permet le calcul de la moyenne globale
    var isExpanded: Bool = false
    @Binding var expandedChart: ChartZoomType?
    @Binding var privacyMode: Bool
    
    @State private var hiddenTickers: Set<String> = []
    @State private var hiddenMetrics: Set<String> = []
    @State private var hoveredTicker: String? = nil
    
    var uniqueTickers: [String] { positions.map { $0.ticker }.sorted() }
    var filteredPositions: [Position] { positions.filter { !hiddenTickers.contains($0.ticker) } }
    
    // Marges d'espace de 25% en haut et en bas pour que l'infobulle respire
    var yMax: Double {
        let maxROI = filteredPositions.map { $0.roiValue }.max() ?? 100
        return maxROI > 0 ? maxROI * 1.25 : 100
    }
    
    var yMin: Double {
        let minROI = filteredPositions.map { $0.roiValue }.min() ?? 0
        return minROI < 0 ? minROI * 1.25 : 0
    }
    
    var body: some View {
        VStack {
            HStack {
                if !isExpanded { Text("Return on Investment (P/L)").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded { Button(action: { expandedChart = .roiCombo }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain) }
            }.padding(.bottom, 4)
            VStack(spacing: 4) {
                HStack(spacing: 16) {
                    Button(action: { withAnimation { if hiddenMetrics.contains("Euros") { hiddenMetrics.remove("Euros") } else { hiddenMetrics.insert("Euros") } } }) {
                        let sym = AppCurrency(rawValue: viewModel.preferredCurrency)?.symbol ?? "€"
                        HStack(spacing: 6) { Rectangle().fill(Color.gray.opacity(hiddenMetrics.contains("Euros") ? 0.3 : 0.6)).frame(width: 12, height: 10).cornerRadius(2); Text("P/L (\(sym))").font(.caption).foregroundColor(hiddenMetrics.contains("Euros") ? .secondary : .primary) }
                    }.buttonStyle(.plain)
                    
                    Button(action: { withAnimation { if hiddenMetrics.contains("Percent") { hiddenMetrics.remove("Percent") } else { hiddenMetrics.insert("Percent") } } }) {
                        HStack(spacing: 6) { Circle().stroke(Color.gray, lineWidth: 2).frame(width: 10, height: 10); Text("P/L (%)").font(.caption).foregroundColor(hiddenMetrics.contains("Percent") ? .secondary : .primary) }
                    }.buttonStyle(.plain).opacity(hiddenMetrics.contains("Percent") ? 0.4 : 1.0)
                    
                    Button(action: { withAnimation { if hiddenMetrics.contains("Average") { hiddenMetrics.remove("Average") } else { hiddenMetrics.insert("Average") } } }) {
                        let sym = AppCurrency(rawValue: viewModel.preferredCurrency)?.symbol ?? "€"
                        HStack(spacing: 6) { Rectangle().fill(Color.gray.opacity(0.5)).frame(width: 12, height: 2); Text("Avg (\(sym))").font(.caption).foregroundColor(hiddenMetrics.contains("Average") ? .secondary : .primary) }
                    }.buttonStyle(.plain).opacity(hiddenMetrics.contains("Average") ? 0.4 : 1.0)
                }
                InteractiveLegendView(items: uniqueTickers, colorMap: { viewModel.color(for: $0) }, hiddenItems: $hiddenTickers)
            }.padding(.bottom, 8)
            
            if filteredPositions.isEmpty { Spacer(); Text("No data").foregroundColor(.secondary); Spacer() } else {
                Chart {
                    if !hiddenMetrics.contains("Average") {
                        let avgROI = trueROIValue / Double(max(1, positions.count))
                        RuleMark(y: .value("Average P/L", avgROI))
                            .foregroundStyle(Color.gray.opacity(0.5))
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                            .annotation(position: .top, alignment: .leading) {
                                Text("Avg: \(avgROI.formatted(.currency(code: viewModel.preferredCurrency).precision(.fractionLength(0))))")
                                    .font(.caption2).foregroundColor(.gray)
                                    .blur(radius: privacyMode ? 6 : 0)
                            }
                    }
                    
                    ForEach(filteredPositions) { pos in
                        if !hiddenMetrics.contains("Euros") {
                            BarMark(x: .value("Ticker", pos.ticker), y: .value("P/L Value", pos.roiValue))
                                .foregroundStyle(pos.roiValue >= 0 ? Color.green.opacity(0.7) : Color.red.opacity(0.7))
                                .cornerRadius(4)
                        }
                        if !hiddenMetrics.contains("Percent") {
                            LineMark(x: .value("Ticker", pos.ticker), y: .value("P/L (%)", pos.roiValue))
                                .foregroundStyle(Color.primary.opacity(0.6))
                                .interpolationMethod(.monotone)
                            PointMark(x: .value("Ticker", pos.ticker), y: .value("P/L (%)", pos.roiValue))
                                .foregroundStyle(Color.primary)
                        }
                    }
                    
                    if let hTicker = hoveredTicker, filteredPositions.contains(where: { $0.ticker == hTicker }) {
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
                        
                        if let hTicker = hoveredTicker, let pos = filteredPositions.first(where: { $0.ticker == hTicker }) {
                            if let xPosition = proxy.position(forX: hTicker) {
                                ROIComboTooltip(
                                    ticker: hTicker,
                                    roiValue: pos.roiValue,
                                    roiPercent: pos.roiPercent,
                                    showEuros: !hiddenMetrics.contains("Euros"),
                                    showPercent: !hiddenMetrics.contains("Percent"),
                                    privacyMode: privacyMode,
                                    currency: viewModel.preferredCurrency
                                )
                                .position(x: max(40, min(geometry.size.width - 40, xPosition)), y: 35)
                            }
                        }
                    }
                }
                .chartLegend(.hidden)
                .chartXSelection(value: $hoveredTicker)
                .chartYScale(domain: yMin...yMax)
            }
            let sym = AppCurrency(rawValue: viewModel.preferredCurrency)?.symbol ?? "€"
            HStack { Text("Displays absolute (\(sym)) and relative (%) unrealized gains or losses").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }.padding().frame(minHeight: 360, maxHeight: isExpanded ? .infinity : 360).background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

struct ModernScatterPlotChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let data: [ScatterItem]
    var isExpanded: Bool = false
    @Binding var expandedChart: ChartZoomType?
    @Binding var privacyMode: Bool
    
    @State private var hiddenTickers: Set<String> = []
    @State private var hoveredWeight: Double? = nil
    
    var uniqueTickers: [String] { data.map { $0.ticker }.sorted() }
    var filteredData: [ScatterItem] { data.filter { !hiddenTickers.contains($0.ticker) } }
    var hoveredItem: ScatterItem? { guard let w = hoveredWeight else { return nil }; return filteredData.min(by: { abs($0.weight - w) < abs($1.weight - w) }) }
    
    var xDomain: [Double] { guard let maxW = filteredData.map({$0.weight}).max() else { return [0, 0.1] }; return [0, maxW * 1.1] }
    var yDomain: [Double] { guard let maxR = filteredData.map({$0.roi}).max() else { return [0, 0.1] }; return [0, maxR * 1.1] }
    
    var body: some View {
        VStack {
            HStack {
                if !isExpanded { Text("Portfolio Weight vs Unrealized Performance").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded { Button(action: { expandedChart = .scatter }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain) }
            }.padding(.bottom, 4)
            InteractiveLegendView(items: uniqueTickers, colorMap: { viewModel.color(for: $0) }, hiddenItems: $hiddenTickers).padding(.bottom, 8)
            if filteredData.isEmpty { Spacer(); Text("No data").foregroundColor(.secondary); Spacer() } else {
                Chart(filteredData) { item in
                    PointMark(x: .value("Weight", item.weight), y: .value("ROI", item.roi)).foregroundStyle(viewModel.color(for: item.ticker)).symbolSize(100)
                        .annotation(position: .top, alignment: .center) {
                            if hoveredItem?.id == item.id {
                                VStack {
                                    Text(item.ticker).font(.system(size: 10, weight: .bold))
                                    Text("\(item.weight.formatted(.percent.precision(.fractionLength(1)))) | \(item.roi.formatted(.percent.precision(.fractionLength(1))))")
                                        .font(.system(size: 9))
                                        .blur(radius: privacyMode ? 6 : 0)
                                }.padding(4).background(Color(NSColor.windowBackgroundColor).opacity(0.9)).cornerRadius(4)
                            }
                        }
                }.chartLegend(.hidden).chartXScale(domain: xDomain).chartYScale(domain: yDomain)
                 .chartXAxis { AxisMarks { value in AxisGridLine(); AxisTick(); if let v = value.as(Double.self) { AxisValueLabel(v.formatted(.percent.precision(.fractionLength(0)))) } } }
                 .chartYAxis { AxisMarks { value in AxisGridLine(); AxisTick(); if let v = value.as(Double.self) { AxisValueLabel(v.formatted(.percent.precision(.fractionLength(0)))) } } }
                 .chartXSelection(value: $hoveredWeight)
            }
            HStack { Text("Visualizes the relationship between position weight and performance").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }.padding().frame(minHeight: 360, maxHeight: isExpanded ? .infinity : 360).background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

struct CapitalStatusChart: View {
    let data: [ChartDataItem]
    var isExpanded: Bool = false
    @Binding var expandedChart: ChartZoomType?
    @Binding var privacyMode: Bool
    let currency: String
    
    @State private var selectedAngleValue: Double? = nil
    @State private var hiddenItems: Set<String> = []
    
    func color(for name: String) -> Color { name == "In-Profit" ? .green : .red }
    var filteredData: [ChartDataItem] { data.filter { !hiddenItems.contains($0.name) } }
    
    var body: some View {
        VStack {
            HStack {
                if !isExpanded { Text("Capital Status (Profit vs Underwater)").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded { Button(action: { expandedChart = .capitalStatus }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain) }
            }.padding(.bottom, 4)
            InteractiveLegendView(items: data.map { $0.name }, colorMap: color, hiddenItems: $hiddenItems).padding(.bottom, 8)
            if filteredData.isEmpty { Spacer(); Text("No data").foregroundColor(.secondary); Spacer() } else {
                Chart(filteredData) { item in
                    SectorMark(angle: .value("Value", item.value), innerRadius: .ratio(0.65), angularInset: 1.5).foregroundStyle(color(for: item.name)).cornerRadius(4)
                }.chartLegend(.hidden).chartAngleSelection(value: $selectedAngleValue).chartBackground { proxy in
                    GeometryReader { geometry in
                        if let value = selectedAngleValue {
                            let item = findItem(for: value)
                            VStack {
                                Text(item.name).font(.headline).foregroundColor(color(for: item.name))
                                Text(item.value.formatted(.currency(code: currency).precision(.fractionLength(0)))).font(.title3).fontWeight(.bold).blur(radius: privacyMode ? 6 : 0)
                            }.position(x: geometry.frame(in: .local).midX, y: geometry.frame(in: .local).midY)
                        } else {
                            let total = filteredData.reduce(0) { $0 + $1.value }
                            VStack {
                                Text("Invested Capital").font(.subheadline).foregroundColor(.secondary)
                                Text(total.formatted(.currency(code: currency).precision(.fractionLength(0)))).font(.title2).fontWeight(.bold).blur(radius: privacyMode ? 6 : 0)
                            }.position(x: geometry.frame(in: .local).midX, y: geometry.frame(in: .local).midY)
                        }
                    }
                }.animation(.easeInOut(duration: 0.2), value: selectedAngleValue)
            }
            HStack { Text("Breaks down total invested capital into profitable vs underwater positions").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }.padding().frame(minHeight: 360, maxHeight: isExpanded ? .infinity : 360).background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
    func findItem(for value: Double) -> ChartDataItem { var cum = 0.0; for item in filteredData { cum += item.value; if value <= cum { return item } }; return filteredData.last! }
}

struct HeatmapNodeView: View {
    let node: TreemapNode
    @Binding var hoveredTicker: String?
    @Binding var privacyMode: Bool
    let currency: String
    
    func color(for roi: Double) -> Color {
        if roi == 0 { return Color.gray.opacity(0.4) }
        let intensity = min(max(abs(roi) / 0.5, 0.3), 1.0)
        return roi > 0 ? Color.green.opacity(intensity) : Color.red.opacity(intensity)
    }
    var isHovered: Bool { hoveredTicker == node.position.ticker }
    
    var body: some View {
        ZStack {
            Rectangle().fill(color(for: node.position.roiPercent)).border(Color(NSColor.windowBackgroundColor), width: 1.5)
            VStack(spacing: 4) {
                Text(node.position.ticker).font(.system(size: node.rect.width > 45 && node.rect.height > 35 ? 14 : 8, weight: .bold)).foregroundColor(.white).lineLimit(1)
                if node.rect.width > 60 && node.rect.height > 50 { Text(node.position.roiPercent.formatted(.percent.precision(.fractionLength(1)))).font(.caption).foregroundColor(.white.opacity(0.9)).lineLimit(1).blur(radius: privacyMode ? 6 : 0) }
            }
            if isHovered {
                VStack {
                    Text(node.position.ticker).font(.caption.bold())
                    Text(node.position.currentValueEUR.formatted(.currency(code: currency))).font(.caption2).blur(radius: privacyMode ? 6 : 0)
                    Text("Daily: \(node.position.dailyROIValue.formatted(.currency(code: currency).sign(strategy: .always())))").font(.caption2).blur(radius: privacyMode ? 6 : 0)
                }.padding(6).background(Color(NSColor.windowBackgroundColor).opacity(0.95)).cornerRadius(6).shadow(radius: 4).zIndex(10)
            }
        }.frame(width: node.rect.width, height: node.rect.height).offset(x: node.rect.minX, y: node.rect.minY).scaleEffect(isHovered ? 1.02 : 1.0).zIndex(isHovered ? 1 : 0).onContinuousHover { phase in
            switch phase { case .active(_): hoveredTicker = node.position.ticker; case .ended: hoveredTicker = nil }
        }
    }
}

struct PerformanceHeatmap: View {
    let positions: [Position]
    var isExpanded: Bool = false
    @Binding var expandedChart: ChartZoomType?
    @Binding var privacyMode: Bool
    let currency: String
    
    @State private var hoveredTicker: String? = nil
    
    var totalValue: Double { positions.reduce(0) { $0 + $1.currentValueEUR } }
    var sortedPositions: [Position] { positions.sorted { $0.currentValueEUR > $1.currentValueEUR } }
    
    func layoutNodes(in rect: CGRect) -> [TreemapNode] {
        var nodes: [TreemapNode] = []; var currentRect = rect; var remainingWeight = totalValue
        for item in sortedPositions {
            guard remainingWeight > 0 else { continue }
            let fraction = item.currentValueEUR / remainingWeight
            if currentRect.width > currentRect.height {
                let w = currentRect.width * CGFloat(fraction)
                nodes.append(TreemapNode(position: item, rect: CGRect(x: currentRect.minX, y: currentRect.minY, width: w, height: currentRect.height)))
                currentRect = CGRect(x: currentRect.minX + w, y: currentRect.minY, width: currentRect.width - w, height: currentRect.height)
            } else {
                let h = currentRect.height * CGFloat(fraction)
                nodes.append(TreemapNode(position: item, rect: CGRect(x: currentRect.minX, y: currentRect.minY, width: currentRect.width, height: h)))
                currentRect = CGRect(x: currentRect.minX, y: currentRect.minY + h, width: currentRect.width, height: currentRect.height - h)
            }
            remainingWeight -= item.currentValueEUR
        }
        return nodes
    }
    
    var body: some View {
        VStack {
            HStack {
                if !isExpanded { Text("Performance Heatmap").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded { Button(action: { expandedChart = .heatmap }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain) }
            }.padding(.bottom, 8)
            if positions.isEmpty { Spacer(); Text("No data").foregroundColor(.secondary); Spacer() } else {
                GeometryReader { geo in ZStack(alignment: .topLeading) { ForEach(layoutNodes(in: CGRect(origin: .zero, size: geo.size))) { node in HeatmapNodeView(node: node, hoveredTicker: $hoveredTicker, privacyMode: $privacyMode, currency: currency) } } }
            }
            HStack { Text("Area represents position value, color intensity represents P/L (%)").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }.padding().frame(minHeight: 360, maxHeight: isExpanded ? .infinity : 360).background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

struct DailyROIChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let positions: [Position]
    var isExpanded: Bool = false
    @Binding var expandedChart: ChartZoomType?
    @Binding var privacyMode: Bool
    
    @State private var hiddenTickers: Set<String> = []
    @State private var hoveredTicker: String? = nil
    
    var uniqueTickers: [String] { positions.map { $0.ticker }.sorted() }
    var filteredPositions: [Position] { positions.filter { !hiddenTickers.contains($0.ticker) } }
    
    var yMax: Double {
        let maxVal = filteredPositions.map { $0.dailyROIValue }.max() ?? 10
        return maxVal > 0 ? maxVal * 1.25 : 10
    }
    
    var yMin: Double {
        let minVal = filteredPositions.map { $0.dailyROIValue }.min() ?? 0
        return minVal < 0 ? minVal * 1.25 : 0
    }
    
    var body: some View {
        VStack {
            HStack {
                if !isExpanded { Text("Daily P/L by Holding Period").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded { Button(action: { expandedChart = .dailyRoi }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain) }
            }.padding(.bottom, 4)
            InteractiveLegendView(items: uniqueTickers, colorMap: { viewModel.color(for: $0) }, hiddenItems: $hiddenTickers).padding(.bottom, 8)
            
            if filteredPositions.isEmpty { Spacer(); Text("No data").foregroundColor(.secondary); Spacer() } else {
                Chart {
                    ForEach(filteredPositions) { pos in
                        BarMark(x: .value("Ticker", pos.ticker), y: .value("Daily P/L", pos.dailyROIValue))
                            .foregroundStyle(pos.dailyROIValue >= 0 ? Color.green.opacity(0.7) : Color.red.opacity(0.7))
                            .cornerRadius(4)
                        
                        if let hTicker = hoveredTicker, pos.ticker == hTicker {
                            RuleMark(x: .value("Ticker", hTicker))
                                .foregroundStyle(Color.secondary.opacity(0.3))
                                .zIndex(-1)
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
                                VStack(alignment: .center, spacing: 4) {
                                    Text(hTicker).font(.caption.bold())
                                    Text(pos.dailyROIValue.formatted(.currency(code: viewModel.preferredCurrency).sign(strategy: .always())))
                                        .font(.caption2)
                                        .foregroundColor(pos.dailyROIValue >= 0 ? .green : .red)
                                        .blur(radius: privacyMode ? 6 : 0)
                                }
                                .padding(6)
                                .background(Color(NSColor.windowBackgroundColor).opacity(0.95))
                                .cornerRadius(6)
                                .shadow(radius: 4)
                                .position(x: max(40, min(geometry.size.width - 40, xPosition)), y: 35)
                            }
                        }
                    }
                }
                .chartLegend(.hidden)
                .chartYScale(domain: yMin...yMax)
            }
            HStack { Text("Daily profit or loss contribution by holding").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }
        }.padding().frame(minHeight: 360, maxHeight: isExpanded ? .infinity : 360).background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

struct CorrelationItem: Identifiable {
    let id = UUID()
    let t1: String
    let t2: String
    let correlation: Double
}

struct CorrelationMatrixChart: View {
    @ObservedObject var viewModel: PortfolioViewModel
    var isExpanded: Bool = false
    @Binding var expandedChart: ChartZoomType?
    @Binding var privacyMode: Bool
    
    @State private var hoveredItem: CorrelationItem? = nil
    
    // Corrélation réelle des rendements journaliers sur 1 an (calculée et mise en cache par le ViewModel)
    var correlationData: [CorrelationItem] { viewModel.correlationMatrix }
    
    private var tickersKey: String { Array(Set(viewModel.positions.map { $0.ticker })).sorted().joined(separator: ",") }
    
    func color(for value: Double) -> Color {
        if value >= 0 {
            return Color.green.opacity(max(0.1, value))
        } else {
            return Color.red.opacity(max(0.1, abs(value)))
        }
    }
    
    var body: some View {
        VStack {
            HStack {
                if !isExpanded { Text("Asset Correlation (1Y Daily Returns)").font(.headline).foregroundColor(.secondary) }
                Spacer()
                if !isExpanded { Button(action: { expandedChart = .correlation }) { Image(systemName: "plus.magnifyingglass").foregroundColor(.secondary) }.buttonStyle(.plain) }
            }.padding(.bottom, 8)
            
            if viewModel.positions.isEmpty {
                Spacer(); Text("No data").foregroundColor(.secondary); Spacer()
            } else if correlationData.isEmpty {
                Spacer()
                if viewModel.isLoadingCorrelations {
                    ProgressView("Loading 1Y price history...").controlSize(.small)
                } else {
                    Text("Not enough price history").foregroundColor(.secondary)
                }
                Spacer()
            } else {
                Chart(correlationData) { item in
                    RectangleMark(
                        x: .value("T1", item.t1),
                        y: .value("T2", item.t2)
                    )
                    .foregroundStyle(color(for: item.correlation))
                    .annotation(position: .overlay) {
                        if isExpanded || viewModel.positions.count <= 6 {
                            Text(item.correlation.formatted(.number.precision(.fractionLength(2))))
                                .font(.system(size: isExpanded ? 10 : 8))
                                .foregroundColor(item.correlation > 0.5 ? .white : .primary)
                                .blur(radius: privacyMode ? 6 : 0)
                        }
                    }
                }
                .chartXAxis { AxisMarks { value in AxisValueLabel(centered: true) } }
                .chartYAxis { AxisMarks { value in AxisValueLabel(centered: true) } }
            }
            HStack { Text("Dark green = High correlation | Red = Inverse correlation").font(.caption2).foregroundColor(.secondary); Spacer(); BlueChipWatermark() }.padding(.top, 4)
        }
        .task(id: tickersKey) { await viewModel.loadCorrelationsIfNeeded() }
        .padding().frame(minHeight: 360, maxHeight: isExpanded ? .infinity : 360).background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

// =========================================================================
// MARK: - FULL SCREEN ZOOM MODAL
// =========================================================================

struct FullScreenChartView: View {
    @Environment(\.dismiss) var dismiss
    let zoomType: ChartZoomType
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    
    var allocationByCurrency: [ChartDataItem] {
        var dict: [String: Double] = [:]
        for pos in viewModel.positions {
            let cur = pos.currency.isEmpty ? viewModel.preferredCurrency : pos.currency.uppercased()
            dict[cur, default: 0] += pos.currentValueEUR
        }
        if viewModel.availableCash > 0 { dict[viewModel.preferredCurrency, default: 0] += viewModel.availableCash }
        return dict.map { ChartDataItem(name: $0.key, value: $0.value) }.sorted { $0.value > $1.value }
    }
    
    var trueROIValue: Double {
        let totalInvested = viewModel.manuallyInvested > 0 ? viewModel.manuallyInvested : viewModel.positionsInvestedSum
        return viewModel.currentTotalCapital - totalInvested
    }
    
    var body: some View {
        VStack(spacing: 20) {
            HStack { Text(titleForZoom).font(.title).fontWeight(.bold); Spacer(); Button(action: { dismiss() }) { Image(systemName: "xmark.circle.fill").font(.title).foregroundColor(.secondary) }.buttonStyle(.plain) }
            switch zoomType {
            case .positions: ModernDonutChart(data: viewModel.allocationByPosition, title: "Weight by Position", zoomType: zoomType, palette: positionColors, isExpanded: true, expandedChart: .constant(nil), privacyMode: $privacyMode, viewModel: viewModel)
            case .countries: ModernDonutChart(data: viewModel.allocationByCountry, title: "Geographic Exposure", zoomType: zoomType, palette: geographicColors, isExpanded: true, expandedChart: .constant(nil), privacyMode: $privacyMode, viewModel: viewModel)
            case .sectors: ModernDonutChart(data: viewModel.allocationBySector, title: "Sector Allocation", zoomType: zoomType, palette: sectorColors, isExpanded: true, expandedChart: .constant(nil), privacyMode: $privacyMode, viewModel: viewModel)
            case .marketCaps: ModernDonutChart(data: viewModel.allocationByMarketCap, title: "Market Cap Allocation", zoomType: zoomType, palette: marketCapColors, isExpanded: true, expandedChart: .constant(nil), privacyMode: $privacyMode, viewModel: viewModel)
            case .priceCompare: PRUPriceChart(viewModel: viewModel, data: viewModel.priceComparisonData, isExpanded: true, expandedChart: .constant(nil), privacyMode: $privacyMode)
            case .roiCombo: ROIComboChart(viewModel: viewModel, positions: viewModel.positions, trueROIValue: trueROIValue, isExpanded: true, expandedChart: .constant(nil), privacyMode: $privacyMode)
            case .scatter: ModernScatterPlotChart(viewModel: viewModel, data: viewModel.scatterData, isExpanded: true, expandedChart: .constant(nil), privacyMode: $privacyMode)
            case .capitalStatus: CapitalStatusChart(data: viewModel.capitalStatusData, isExpanded: true, expandedChart: .constant(nil), privacyMode: $privacyMode, currency: viewModel.preferredCurrency)
            case .heatmap: PerformanceHeatmap(positions: viewModel.positions, isExpanded: true, expandedChart: .constant(nil), privacyMode: $privacyMode, currency: viewModel.preferredCurrency)
            case .dailyRoi: DailyROIChart(viewModel: viewModel, positions: viewModel.positions, isExpanded: true, expandedChart: .constant(nil), privacyMode: $privacyMode)
            case .currencies: ModernDonutChart(data: allocationByCurrency, title: "Currency Exposure", zoomType: zoomType, palette: [.blue, .green, .orange, .purple, .teal, .indigo, .pink], isExpanded: true, expandedChart: .constant(nil), privacyMode: $privacyMode, viewModel: viewModel)
            case .correlation: CorrelationMatrixChart(viewModel: viewModel, isExpanded: true, expandedChart: .constant(nil), privacyMode: $privacyMode)
            case .assetClasses: ModernDonutChart(data: viewModel.allocationByAssetClass, title: "Asset Classes", zoomType: zoomType, palette: assetClassColors, isExpanded: true, expandedChart: .constant(nil), privacyMode: $privacyMode, viewModel: viewModel)
            case .assetClassPerformance: AssetClassPerformanceChart(viewModel: viewModel, isExpanded: true, expandedChart: .constant(nil), privacyMode: $privacyMode)
            case .concentration: ConcentrationCurveChart(viewModel: viewModel, isExpanded: true, expandedChart: .constant(nil), privacyMode: $privacyMode)
            case .weightDistribution: WeightDistributionChart(viewModel: viewModel, isExpanded: true, expandedChart: .constant(nil), privacyMode: $privacyMode)
            }
        }.padding(30).frame(minWidth: 900, minHeight: 700)
    }
    var titleForZoom: String {
        switch zoomType {
        case .positions: return "Weight by Position"
        case .countries: return "Geographic Exposure"
        case .sectors: return "Sector Allocation"
        case .marketCaps: return "Market Cap Allocation"
        case .priceCompare: return "Avg Cost vs Current Price"
        case .roiCombo: return "Return on Investment (P/L)"
        case .scatter: return "Portfolio Weight vs Unrealized Performance"
        case .capitalStatus: return "Capital Status (Profit vs Underwater)"
        case .heatmap: return "Performance Heatmap"
        case .dailyRoi: return "Daily P/L by Holding Period"
        case .currencies: return "Currency Exposure"
        case .correlation: return "Asset Correlation (1Y Daily Returns)"
        case .assetClasses: return "Asset Classes"
        case .assetClassPerformance: return "Performance by Asset Class"
        case .concentration: return "Concentration"
        case .weightDistribution: return "Position Size Distribution"
        }
    }
}

// =========================================================================
// MARK: - MAIN COMPOSITION TAB VIEW
// =========================================================================

struct CompositionTabView: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    
    @State private var selection: Set<Position.ID> = []
    @State private var showGoalSheet = false
    
    @State private var showAddPositionSheet = false
    @State private var positionToEdit: Position? = nil
    
    @State private var chartToZoom: ChartZoomType? = nil
    
    var totalInvested: Double {
        viewModel.manuallyInvested > 0 ? viewModel.manuallyInvested : viewModel.positionsInvestedSum
    }
    
    var trueROIValue: Double {
        viewModel.currentTotalCapital - totalInvested
    }
    
    var trueROIPercent: Double {
        totalInvested > 0 ? (trueROIValue / totalInvested) : 0
    }
    
    var allocationByCurrency: [ChartDataItem] {
        var dict: [String: Double] = [:]
        for pos in viewModel.positions {
            let cur = pos.currency.isEmpty ? viewModel.preferredCurrency : pos.currency.uppercased()
            dict[cur, default: 0] += pos.currentValueEUR
        }
        if viewModel.availableCash > 0 { dict[viewModel.preferredCurrency, default: 0] += viewModel.availableCash }
        return dict.map { ChartDataItem(name: $0.key, value: $0.value) }.sorted { $0.value > $1.value }
    }
    
    var dynamicTableHeight: CGFloat {
        let rowHeight: CGFloat = 36
        let headerHeight: CGFloat = 40
        let baseHeight: CGFloat = 100
        if viewModel.positions.isEmpty { return baseHeight }
        let calculated = CGFloat(viewModel.positions.count) * rowHeight + headerHeight + 20
        return min(max(calculated, 150), 600)
    }
    
    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: 24) {
                // --- DASHBOARD ---
                VStack(spacing: 16) {
                    HStack(spacing: 16) {
                        cashCard
                        initialInvestmentCard
                        totalCapitalCard
                        stockValueCard
                    }
                    HStack(spacing: 16) {
                        unrealizedPLCard
                        positionsCard
                        annualDividendsCard
                        totalYieldCard
                    }
                }
                
                let goalSym = AppCurrency(rawValue: viewModel.preferredCurrency)?.symbol ?? "€"
                GoalProgressBar(title: viewModel.currentGoalType.rawValue.replacingOccurrences(of: "€", with: goalSym), currentValue: viewModel.currentGoalValue, targetValue: viewModel.currentGoalTarget, privacyMode: $privacyMode, currency: $viewModel.preferredCurrency)
                    .goalZoom(options: GoalType.allCases, type: $viewModel.currentGoalType, target: $viewModel.currentGoalTarget, currencyCode: viewModel.preferredCurrency, valueFor: goalValue, infoFor: goalInfo, privacyMode: $privacyMode)
                
                // --- TABLE ---
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Positions Breakdown").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
                        Spacer()
                        Text("(Double-click a position to edit)").font(.caption).foregroundColor(.secondary).italic()
                    }.padding(.bottom, 4)
                    
                    VStack(spacing: 0) {
                        Table(viewModel.positions, selection: $selection, sortOrder: $viewModel.sortOrder) {
                            TableColumn("Ticker", value: \.ticker) { position in
                                HStack {
                                    if let logoData = position.logoData, let nsImage = NSImage(data: logoData) {
                                        Image(nsImage: nsImage)
                                            .resizable()
                                            .scaledToFit()
                                            .scaleEffect(position.logoScale)
                                            .frame(width: 24, height: 24)
                                            .background(Color.white)
                                            .clipShape(Circle())
                                    } else {
                                        Circle().fill(viewModel.color(for: position.ticker).opacity(0.8))
                                            .frame(width: 24, height: 24)
                                            .overlay(Text(position.ticker.prefix(1)).font(.caption).fontWeight(.bold).foregroundColor(.white))
                                    }
                                    
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(position.ticker).font(.system(.body, design: .monospaced)).fontWeight(.bold).stockDetailLink(position.ticker)
                                        if !position.companyName.isEmpty {
                                            Text(position.companyName).font(.system(size: 9)).foregroundColor(.secondary).lineLimit(1)
                                        }
                                    }
                                }
                                .contentShape(Rectangle()).onTapGesture(count: 2) { positionToEdit = position }.contextMenu { Button(role: .destructive) { viewModel.deletePosition(id: position.id) } label: { Label("Delete", systemImage: "trash") } }
                            }
                            
                            TableColumn("Qty", value: \.quantity) { pos in Text("\(pos.quantity, specifier: "%.2f")").blur(radius: privacyMode ? 6 : 0).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).onTapGesture(count: 2) { positionToEdit = pos } }
                            TableColumn("Price", value: \.currentPrice) { pos in Text(pos.currentPrice, format: .currency(code: pos.currency)).blur(radius: privacyMode ? 6 : 0).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).onTapGesture(count: 2) { positionToEdit = pos } }
                            TableColumn("Avg Cost", value: \.averageCost) { pos in Text(pos.averageCost, format: .currency(code: pos.currency)).foregroundColor(.secondary).blur(radius: privacyMode ? 6 : 0).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).onTapGesture(count: 2) { positionToEdit = pos } }
                            TableColumn("Total Value", value: \.currentValueEUR) { pos in Text(pos.currentValueEUR, format: .currency(code: viewModel.preferredCurrency)).fontWeight(.medium).blur(radius: privacyMode ? 6 : 0).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).onTapGesture(count: 2) { positionToEdit = pos } }
                            
                            let sym = AppCurrency(rawValue: viewModel.preferredCurrency)?.symbol ?? "€"
                            TableColumn("P/L \(sym)", value: \.roiValue) { pos in Text(pos.roiValue, format: .currency(code: viewModel.preferredCurrency).sign(strategy: .always())).foregroundColor(getColor(for: pos.roiValue)).fontWeight(.medium).blur(radius: privacyMode ? 6 : 0).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).onTapGesture(count: 2) { positionToEdit = pos } }
                            TableColumn("P/L %", value: \.roiPercent) { pos in Text(pos.roiPercent, format: .percent.precision(.fractionLength(2)).sign(strategy: .always())).padding(.horizontal, 8).padding(.vertical, 2).background(getColor(for: pos.roiValue).opacity(0.1)).foregroundColor(getColor(for: pos.roiValue)).cornerRadius(4).blur(radius: privacyMode ? 6 : 0).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).onTapGesture(count: 2) { positionToEdit = pos } }
                        }
                        .tableStyle(.inset)
                    }
                    .frame(height: dynamicTableHeight)
                    .background(Color(NSColor.controlBackgroundColor))
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.2), lineWidth: 1))
                }
                .padding().background(Color(NSColor.controlBackgroundColor)).cornerRadius(12).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
                
                // --- CHARTS ---
                VStack(alignment: .leading, spacing: 12) {
                    Text("Asset Allocation Overview").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
                    HStack(spacing: 24) {
                        ModernDonutChart(data: viewModel.allocationByPosition, title: "Weight by Position", zoomType: .positions, palette: positionColors, expandedChart: $chartToZoom, privacyMode: $privacyMode, viewModel: viewModel)
                        ModernDonutChart(data: viewModel.allocationByCountry, title: "Geographic Exposure", zoomType: .countries, palette: geographicColors, expandedChart: $chartToZoom, privacyMode: $privacyMode, viewModel: viewModel)
                    }
                }
                
                VStack(alignment: .leading, spacing: 12) {
                    Text("Sector & Market Cap Breakdown").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
                    HStack(spacing: 24) {
                        ModernDonutChart(data: viewModel.allocationBySector, title: "Sector Allocation", zoomType: .sectors, palette: sectorColors, expandedChart: $chartToZoom, privacyMode: $privacyMode, viewModel: viewModel)
                        ModernDonutChart(data: viewModel.allocationByMarketCap, title: "Market Cap Allocation", zoomType: .marketCaps, palette: marketCapColors, expandedChart: $chartToZoom, privacyMode: $privacyMode, viewModel: viewModel)
                    }
                }
                
                VStack(alignment: .leading, spacing: 12) {
                    Text("Asset Classes").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
                    HStack(spacing: 24) {
                        ModernDonutChart(data: viewModel.allocationByAssetClass, title: "Asset Classes", zoomType: .assetClasses, palette: assetClassColors, expandedChart: $chartToZoom, privacyMode: $privacyMode, viewModel: viewModel)
                        AssetClassPerformanceChart(viewModel: viewModel, expandedChart: $chartToZoom, privacyMode: $privacyMode)
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Concentration").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
                    HStack(spacing: 24) {
                        ConcentrationCurveChart(viewModel: viewModel, expandedChart: $chartToZoom, privacyMode: $privacyMode)
                        WeightDistributionChart(viewModel: viewModel, expandedChart: $chartToZoom, privacyMode: $privacyMode)
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Currency Exposure & Asset Correlation").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
                    HStack(spacing: 24) {
                        ModernDonutChart(data: allocationByCurrency, title: "Currency Exposure", zoomType: .currencies, palette: [.blue, .green, .orange, .purple, .teal, .indigo, .pink], expandedChart: $chartToZoom, privacyMode: $privacyMode, viewModel: viewModel)
                        CorrelationMatrixChart(viewModel: viewModel, expandedChart: $chartToZoom, privacyMode: $privacyMode)
                    }
                }
                
                VStack(alignment: .leading, spacing: 12) {
                    Text("Valuation & Performance").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
                    HStack(spacing: 24) {
                        PRUPriceChart(viewModel: viewModel, data: viewModel.priceComparisonData, expandedChart: $chartToZoom, privacyMode: $privacyMode)
                        ROIComboChart(viewModel: viewModel, positions: viewModel.positions, trueROIValue: trueROIValue, expandedChart: $chartToZoom, privacyMode: $privacyMode)
                    }
                }
                
                VStack(alignment: .leading, spacing: 12) {
                    Text("Risk & Capital Status").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
                    HStack(spacing: 24) {
                        ModernScatterPlotChart(viewModel: viewModel, data: viewModel.scatterData, expandedChart: $chartToZoom, privacyMode: $privacyMode)
                        CapitalStatusChart(data: viewModel.capitalStatusData, expandedChart: $chartToZoom, privacyMode: $privacyMode, currency: viewModel.preferredCurrency)
                    }
                }
                
                VStack(alignment: .leading, spacing: 12) {
                    Text("Momentum & Daily Action").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
                    HStack(spacing: 24) {
                        PerformanceHeatmap(positions: viewModel.positions, expandedChart: $chartToZoom, privacyMode: $privacyMode, currency: viewModel.preferredCurrency)
                        DailyROIChart(viewModel: viewModel, positions: viewModel.positions, expandedChart: $chartToZoom, privacyMode: $privacyMode)
                    }
                }
            }.padding()
        }
        .rememberScroll(tab: .composition)
        .sheet(isPresented: $showGoalSheet) { EditGoalView(viewModel: viewModel) }
        
        .sheet(isPresented: $showAddPositionSheet) { EditPositionView(viewModel: viewModel, position: nil) }
        .sheet(item: $positionToEdit) { position in EditPositionView(viewModel: viewModel, position: position) }
        
        .chartZoomRoute(tab: .composition, zoom: $chartToZoom)
        .sheet(item: $chartToZoom) { type in FullScreenChartView(zoomType: type, viewModel: viewModel, privacyMode: $privacyMode) }
    }

    func goalValue(for type: GoalType) -> Double {
        viewModel.compositionGoalValue(for: type) // formule partagée (GoalsSummary.swift)
    }

    func goalInfo(for type: GoalType) -> GoalTypeInfo {
        switch type {
        case .totalValue: return GoalTypeInfo(kind: .currency, explanation: "Tracks your total capital (stock value + cash) against the amount you want to reach.")
        case .invested: return GoalTypeInfo(kind: .currency, explanation: "Tracks how much money you have put into the portfolio (your Initial Investment) against your contribution target.")
        }
    }

    // MARK: - Header cards (zoom on click)

    private var currencySymbol: String { AppCurrency(rawValue: viewModel.preferredCurrency)?.symbol ?? "€" }
    private func money(_ v: Double, signed: Bool = false) -> String {
        signed ? v.formatted(.currency(code: viewModel.preferredCurrency).sign(strategy: .always()))
               : v.formatted(.currency(code: viewModel.preferredCurrency))
    }
    private func pct(_ v: Double, signed: Bool = false) -> String {
        signed ? v.formatted(.percent.precision(.fractionLength(2)).sign(strategy: .always()))
               : v.formatted(.percent.precision(.fractionLength(2)))
    }

    private var cashCard: some View {
        let cash = viewModel.availableCash
        let capital = viewModel.currentTotalCapital
        return DashboardCard(title: "Cash", value: money(cash), privacyMode: $privacyMode)
            .headerCardZoom(
                title: "Cash", value: money(cash),
                explanation: "Uninvested money available in your brokerage account. It counts in your total capital and in the yield denominator, but not in Stock Value.",
                details: [
                    HeaderCardDetail(label: "Share of total capital", value: pct(capital > 0 ? cash / capital : 0))
                ],
                editor: HeaderCardEditor(label: "Edit Cash", value: $viewModel.availableCash, currencySymbol: currencySymbol),
                privacyMode: $privacyMode)
    }

    private var initialInvestmentCard: some View {
        let manual = viewModel.manuallyInvested
        let costBasis = viewModel.positionsInvestedSum
        return DashboardCard(title: "Initial Investment", value: money(manual), privacyMode: $privacyMode)
            .headerCardZoom(
                title: "Initial Investment", value: money(manual),
                explanation: "Total money you have deposited into the portfolio. It is the reference used to compute your Unrealized P/L. If left at 0, the amount you paid for your positions is used instead.",
                details: [
                    HeaderCardDetail(label: "Manual amount", value: money(manual)),
                    HeaderCardDetail(label: "Amount paid for positions", value: money(costBasis)),
                    HeaderCardDetail(label: "Used for P/L", value: money(totalInvested), isTotal: true)
                ],
                editor: HeaderCardEditor(label: "Edit Initial Investment", value: $viewModel.manuallyInvested, currencySymbol: currencySymbol),
                privacyMode: $privacyMode)
    }

    private var totalCapitalCard: some View {
        let total = viewModel.currentTotalCapital
        let lines = [
            HeaderCardDetail(label: "Stock Value", value: money(viewModel.totalValue)),
            HeaderCardDetail(label: "+ Cash", value: money(viewModel.availableCash)),
            HeaderCardDetail(label: "= Total", value: money(total), isTotal: true)
        ]
        return DashboardCard(title: "Total (Current + Cash)", value: money(total), privacyMode: $privacyMode)
            .headerCardZoom(
                title: "Total (Current + Cash)", value: money(total),
                explanation: "Everything the portfolio is worth right now: the market value of all your positions plus your available cash, converted to \(viewModel.preferredCurrency).",
                details: lines,
                privacyMode: $privacyMode)
    }

    private var stockValueCard: some View {
        let value = viewModel.totalValue
        let invested = viewModel.positionsInvestedSum
        return DashboardCard(title: "Stock Value", value: money(value), privacyMode: $privacyMode)
            .headerCardZoom(
                title: "Stock Value", value: money(value),
                explanation: "Market value of all your positions: quantity × latest Yahoo Finance price, converted to \(viewModel.preferredCurrency) at the current exchange rate.",
                details: [
                    HeaderCardDetail(label: "Amount paid for positions", value: money(invested)),
                    HeaderCardDetail(label: "Market gain", value: money(value - invested, signed: true)),
                    HeaderCardDetail(label: "Invested share of capital", value: pct(viewModel.currentTotalCapital > 0 ? value / viewModel.currentTotalCapital : 0), isTotal: true)
                ],
                privacyMode: $privacyMode)
    }

    private var unrealizedPLCard: some View {
        let color = getColor(for: trueROIValue)
        let daily = viewModel.dailyChange
        var lines = [
            HeaderCardDetail(label: "Total (Current + Cash)", value: money(viewModel.currentTotalCapital)),
            HeaderCardDetail(label: "− Initial Investment", value: money(totalInvested)),
            HeaderCardDetail(label: "= P/L", value: money(trueROIValue, signed: true), isTotal: true),
            HeaderCardDetail(label: "Return", value: pct(trueROIPercent, signed: true), isTotal: true)
        ]
        if let daily {
            lines.append(HeaderCardDetail(label: "Previous close (" + daily.since.formatted(date: .abbreviated, time: .shortened) + ")", value: money(viewModel.currentTotalCapital - daily.value)))
            lines.append(HeaderCardDetail(label: "Change today", value: money(daily.value, signed: true) + "  " + pct(daily.percent, signed: true), isTotal: true))
        }
        return VStack(alignment: .leading, spacing: 4) {
            Text("Unrealized P/L").font(.subheadline).foregroundColor(.secondary).lineLimit(1)
            Text(money(trueROIValue, signed: true)).font(.title2).fontWeight(.bold).foregroundColor(color).blur(radius: privacyMode ? 8 : 0)
            HStack(spacing: 6) {
                Text(pct(trueROIPercent, signed: true)).font(.caption).padding(.horizontal, 6).padding(.vertical, 2).background(color.opacity(0.1)).foregroundColor(color).cornerRadius(4).blur(radius: privacyMode ? 8 : 0)
                if let daily {
                    DailyChangeBadge(value: daily.value, percent: daily.percent, currency: viewModel.preferredCurrency, showValue: false, privacyMode: privacyMode)
                }
            }
        }
        .padding().frame(maxWidth: .infinity, alignment: .leading).frame(height: 110).background(Color(NSColor.controlBackgroundColor)).cornerRadius(10).shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
        .headerCardZoom(
            title: "Unrealized P/L", value: money(trueROIValue, signed: true), valueColor: color,
            explanation: "How much richer (or poorer) you are than what you put in: total capital minus your initial investment. It is \"unrealized\" because nothing has been sold yet. The daily change compares your total capital with the last value recorded at the end of the previous day.",
            details: lines,
            privacyMode: $privacyMode)
    }

    private var positionsCard: some View {
        let count = viewModel.positionCount
        let total = viewModel.totalValue
        let largest = viewModel.positions.max(by: { $0.currentValueEUR < $1.currentValueEUR })
        var lines = [HeaderCardDetail(label: "Average position size", value: money(count > 0 ? total / Double(count) : 0))]
        if let largest, total > 0 {
            lines.append(HeaderCardDetail(label: "Largest: \(largest.ticker)", value: pct(largest.currentValueEUR / total)))
        }
        return DashboardCard(title: "Positions", value: "\(count)", privacyMode: $privacyMode)
            .headerCardZoom(
                title: "Positions", value: "\(count)",
                explanation: "Number of distinct lines held in the portfolio. More lines usually means better diversification, as long as no single line dominates.",
                details: lines,
                privacyMode: $privacyMode)
    }

    private var annualDividendsCard: some View {
        let annual = viewModel.totalDividends
        return DashboardCard(title: "Annual Dividends", value: money(annual), privacyMode: $privacyMode)
            .headerCardZoom(
                title: "Annual Dividends", value: money(annual),
                explanation: "Gross dividends you can expect over the next 12 months: each position's quantity × annual dividend per share, converted to \(viewModel.preferredCurrency). Taxes are not deducted.",
                details: [
                    HeaderCardDetail(label: "Per month", value: money(annual / 12)),
                    HeaderCardDetail(label: "Per day", value: money(annual / 365))
                ],
                privacyMode: $privacyMode)
    }

    private var totalYieldCard: some View {
        let yield = viewModel.portfolioYield
        return DashboardCard(title: "Total Yield", value: pct(yield), privacyMode: $privacyMode)
            .headerCardZoom(
                title: "Total Yield", value: pct(yield),
                explanation: "Dividend yield of the whole portfolio, cash included: annual dividends divided by total capital. Holding cash lowers this figure.",
                details: [
                    HeaderCardDetail(label: "Annual Dividends", value: money(viewModel.totalDividends)),
                    HeaderCardDetail(label: "÷ Total (Current + Cash)", value: money(viewModel.currentTotalCapital)),
                    HeaderCardDetail(label: "Yield on stocks only", value: pct(viewModel.totalValue > 0 ? viewModel.totalDividends / viewModel.totalValue : 0), isTotal: true)
                ],
                privacyMode: $privacyMode)
    }

    func getColor(for value: Double) -> Color { value >= 0 ? .green : .red }
}

// =========================================================================
// MARK: - FORMULAIRE AJOUT/ÉDITION (STRUCTURÉ & FINDER IMPORT)
// =========================================================================

// Modèles locaux pour lire la réponse de Yahoo Finance
private struct YahooSearchResponse: Codable {
    let quotes: [YahooQuote]
}

private struct YahooQuote: Codable, Hashable {
    let symbol: String
    let shortname: String?
    let exchDisp: String?
    let quoteType: String?   // EQUITY, ETF, MUTUALFUND, CRYPTOCURRENCY...
    let typeDisp: String?
}

struct EditPositionView: View {
    @Environment(\.dismiss) var dismiss
    @Environment(\.modelContext) private var context // SwiftData
    @ObservedObject var viewModel: PortfolioViewModel
    
    let position: Position? // nil = Add, non-nil = Edit
    var isEditing: Bool { position != nil }
    
    @State private var ticker: String = ""
    @State private var companyName: String = ""
    @State private var investorRelationsURL: String = ""
    @State private var country: String = ""
    @State private var sector: String = ""
    @State private var marketCap: String = ""
    
    @State private var quantity: Double? = nil
    @State private var averageCost: Double? = nil
    @State private var purchaseDate: Date = Date()
    
    @State private var annualDividendNet: Double? = nil
    @State private var dividendGrowth5Y: Double? = nil
    @State private var selectedMonths: Set<Int> = []
    
    // Importation de fichier (Finder) et paramètre de Zoom
    @State private var showFileImporter = false
    @State private var logoData: Data? = nil
    @State private var logoScale: Double = 1.0 // <-- Mémorise le zoom
    
    let monthsLabel = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    // NOUVEAU : Variables pour l'auto-complétion
    @State private var suggestedTickers: [YahooQuote] = []
    @State private var searchTask: Task<Void, Never>? = nil
    // Suggestions Yahoo uniquement si le ticker était vide à l'ouverture (ajout d'une nouvelle position)
    @State private var tickerSearchEnabled: Bool = true
    // Évite de relancer la recherche quand on choisit une suggestion
    @State private var ignoreNextTickerChange: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(isEditing ? "Edit Position" : "New Position").font(.title2).fontWeight(.bold)
                Spacer()
                Button(action: { dismiss() }) { Image(systemName: "xmark.circle.fill").font(.title2).foregroundColor(.secondary) }.buttonStyle(.plain)
            }.padding()
            Divider()
            
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    
                    // SECTION LOGO & INFO
                    GroupBox("Asset Information") {
                        HStack(alignment: .top, spacing: 16) {
                            
                            // Bouton Logo (Ouvre le Finder) + Contrôles Zoom
                            VStack(spacing: 8) {
                                Button(action: { showFileImporter = true }) {
                                    if let data = logoData, let nsImage = NSImage(data: data) {
                                        Image(nsImage: nsImage)
                                            .resizable()
                                            .scaledToFit()
                                            .scaleEffect(logoScale)
                                            .frame(width: 60, height: 60)
                                            .background(Color.white)
                                            .clipShape(Circle())
                                            .overlay(Circle().stroke(Color.gray.opacity(0.3), lineWidth: 1))
                                    } else {
                                        Circle().fill(Color.gray.opacity(0.1))
                                            .frame(width: 60, height: 60)
                                            .overlay(Image(systemName: "photo").font(.title2).foregroundColor(.secondary))
                                            .overlay(Circle().stroke(Color.gray.opacity(0.3), lineWidth: 1))
                                    }
                                }
                                .buttonStyle(.plain)
                                .help("Click to select a logo from Finder")
                                
                                if logoData != nil {
                                    HStack(spacing: 4) {
                                        Image(systemName: "minus.magnifyingglass").font(.system(size: 8)).foregroundColor(.secondary)
                                        Slider(value: $logoScale, in: 0.2...3.0)
                                            .controlSize(.mini)
                                        Image(systemName: "plus.magnifyingglass").font(.system(size: 8)).foregroundColor(.secondary)
                                    }
                                    .frame(width: 70)
                                    
                                    Button("Clear") {
                                        logoData = nil
                                        logoScale = 1.0
                                    }
                                    .font(.caption2)
                                    .buttonStyle(.plain)
                                    .foregroundColor(.red)
                                }
                            }
                            .padding(.top, 4)
                            .frame(width: 80) // Fixe la largeur de la colonne Image pour aligner le texte à droite
                            
                            // Champs Texte
                            VStack(spacing: 12) {
                                HStack(alignment: .top, spacing: 12) {
                                    // Ticker avec Auto-complétion
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("Ticker").font(.caption).foregroundColor(.secondary)
                                        TextField("e.g., AAPL, IWDA.AS, BTC-EUR", text: $ticker)
                                            .textFieldStyle(.roundedBorder)
                                            .onChange(of: ticker) { newValue in
                                                let upper = newValue.uppercased()
                                                if ticker != upper { ticker = upper } // Évite la boucle
                                                
                                                searchTask?.cancel()
                                                if ignoreNextTickerChange { ignoreNextTickerChange = false; return }
                                                guard tickerSearchEnabled else { return }
                                                if upper.trimmingCharacters(in: .whitespaces).isEmpty {
                                                    suggestedTickers = []
                                                    return
                                                }
                                                
                                                searchTask = Task {
                                                    try? await Task.sleep(nanoseconds: 300_000_000) // 300ms debounce
                                                    guard !Task.isCancelled else { return }
                                                    await searchYahooFinance(query: upper)
                                                }
                                            }
                                        
                                        // Menu déroulant des suggestions
                                        if !suggestedTickers.isEmpty {
                                            VStack(spacing: 0) {
                                                ForEach(suggestedTickers, id: \.symbol) { quote in
                                                    Button(action: {
                                                        searchTask?.cancel()
                                                        if ticker != quote.symbol { ignoreNextTickerChange = true }
                                                        ticker = quote.symbol
                                                        companyName = quote.shortname ?? ""
                                                        // ETF, fonds, crypto... : le type sert de secteur et de taille par défaut,
                                                        // pour qu'ils apparaissent comme tels dans les graphiques de Composition
                                                        if let kind = yahooAssetLabel(quoteType: quote.quoteType, typeDisp: quote.typeDisp), kind != "Stock" {
                                                            if sector.isEmpty { sector = kind }
                                                            if marketCap.isEmpty { marketCap = kind }
                                                        }
                                                        suggestedTickers = []
                                                    }) {
                                                        HStack {
                                                            Text(quote.symbol).bold()
                                                            Text(quote.shortname ?? "").foregroundColor(.secondary).lineLimit(1)
                                                            Spacer()
                                                            if let kind = yahooAssetLabel(quoteType: quote.quoteType, typeDisp: quote.typeDisp) {
                                                                YahooAssetBadge(label: kind)
                                                            }
                                                            Text(quote.exchDisp ?? "").font(.caption2).foregroundColor(.secondary)
                                                        }
                                                        .padding(6)
                                                        .contentShape(Rectangle())
                                                    }
                                                    .buttonStyle(.plain)
                                                    Divider()
                                                }
                                            }
                                            .background(Color(NSColor.controlBackgroundColor))
                                            .cornerRadius(6)
                                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.gray.opacity(0.3), lineWidth: 1))
                                            .padding(.top, 2)
                                        }
                                    }
                                    
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("Name").font(.caption).foregroundColor(.secondary)
                                        TextField("e.g., Apple Inc., iShares MSCI World", text: $companyName).textFieldStyle(.roundedBorder)
                                    }
                                }
                                
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("Country").font(.caption).foregroundColor(.secondary)
                                        TextField("US, FR...", text: $country).textFieldStyle(.roundedBorder)
                                    }
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("Sector").font(.caption).foregroundColor(.secondary)
                                        TextField("Technology...", text: $sector).textFieldStyle(.roundedBorder)
                                    }
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("Market Cap").font(.caption).foregroundColor(.secondary)
                                        TextField("Mega, Large...", text: $marketCap).textFieldStyle(.roundedBorder)
                                    }
                                }
                                
                                investorRelationsField
                            }
                        }.padding(.vertical, 4)
                    }
                    
                    // SECTION INVESTISSEMENT
                    GroupBox("Investment Details") {
                        VStack(spacing: 12) {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Quantity").font(.caption).foregroundColor(.secondary)
                                    TextField("0.0", value: $quantity, format: .number).textFieldStyle(.roundedBorder)
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    let currency = position?.currency ?? "Local"
                                    Text("Average Price (\(currency))").font(.caption).foregroundColor(.secondary)
                                    TextField("0.00", value: $averageCost, format: .number).textFieldStyle(.roundedBorder)
                                }
                            }
                            HStack {
                                Text("Purchase Date").font(.caption).foregroundColor(.secondary)
                                Spacer()
                                DatePicker("", selection: $purchaseDate, displayedComponents: .date).labelsHidden()
                            }.padding(.top, 4)
                        }.padding(.vertical, 4)
                    }
                    
                    // SECTION DIVIDENDES
                    GroupBox("Dividend Data") {
                        VStack(spacing: 16) {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Dividend per Share (\(ticker.isEmpty ? "Local" : position?.currency ?? "Local"))").font(.caption).foregroundColor(.secondary)
                                    TextField("0.00", value: $annualDividendNet, format: .number).textFieldStyle(.roundedBorder)
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Div Growth per year 5Y (%)").font(.caption).foregroundColor(.secondary)
                                    TextField("0.0", value: $dividendGrowth5Y, format: .number).textFieldStyle(.roundedBorder)
                                }
                            }
                            
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Payout Months:").font(.caption).foregroundColor(.secondary)
                                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 8) {
                                    ForEach(1...12, id: \.self) { m in
                                        let isSelected = selectedMonths.contains(m)
                                        Button(action: {
                                            if isSelected { selectedMonths.remove(m) } else { selectedMonths.insert(m) }
                                        }) {
                                            Text(monthsLabel[m-1])
                                                .font(.caption)
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 6)
                                                .background(isSelected ? Color.blue : Color.gray.opacity(0.15))
                                                .foregroundColor(isSelected ? .white : .primary)
                                                .cornerRadius(6)
                                        }.buttonStyle(.plain)
                                    }
                                }
                            }
                        }.padding(.vertical, 4)
                    }

                }.padding()
            }
            
            Divider()
            HStack {
                if isEditing {
                    Button(role: .destructive) {
                        if let id = position?.id { viewModel.deletePosition(id: id) }
                        dismiss()
                    } label: { Label("Delete", systemImage: "trash") }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(isEditing ? "Save Changes" : "Add Position") { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(ticker.isEmpty)
            }.padding()
        }
        .frame(minWidth: 550, idealWidth: 550, minHeight: 480, idealHeight: 650)
        .onAppear { populate() }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.image],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                if url.startAccessingSecurityScopedResource() {
                    defer { url.stopAccessingSecurityScopedResource() }
                    if let data = try? Data(contentsOf: url) {
                        logoData = data
                    }
                }
            case .failure(let error):
                debugLog("Failed to select image: \(error.localizedDescription)")
            }
        }
    }
    
    // NOUVEAU : Fonction de recherche asynchrone Yahoo Finance
    func searchYahooFinance(query: String) async {
        guard let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://query2.finance.yahoo.com/v1/finance/search?q=\(encodedQuery)&quotesCount=8&newsCount=0") else { return }
        
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let decoded = try JSONDecoder().decode(YahooSearchResponse.self, from: data)
            
            await MainActor.run {
                // Tous les produits Yahoo : actions, ETF, fonds, crypto, indices, matières premières...
                self.suggestedTickers = Array(decoded.quotes.prefix(8))
            }
        } catch {
            debugLog("Erreur recherche Yahoo: \(error)")
        }
    }
    
    func populate() {
        guard let pos = position else { return }
        // Position existante avec un ticker : pas de suggestions Yahoo à l'ouverture
        if !pos.ticker.isEmpty { tickerSearchEnabled = false }
        ticker = pos.ticker
        companyName = pos.companyName
        investorRelationsURL = pos.investorRelationsURL ?? ""
        logoData = pos.logoData
        logoScale = pos.logoScale
        country = pos.country
        sector = pos.sector
        marketCap = pos.marketCap
        quantity = pos.quantity == 0 ? nil : pos.quantity
        averageCost = pos.averageCost == 0 ? nil : pos.averageCost
        purchaseDate = pos.purchaseDate
        annualDividendNet = pos.annualDividendNet == 0 ? nil : pos.annualDividendNet
        dividendGrowth5Y = pos.dividendGrowth5Y == 0 ? nil : pos.dividendGrowth5Y
        selectedMonths = Set(pos.dividendMonths)
    }
    
    // MARK: - Investor Relations
    
    /// URL nettoyée (ajoute https:// si absent), nil si vide
    private var normalizedIRURL: String? {
        let trimmed = investorRelationsURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return trimmed.lowercased().hasPrefix("http") ? trimmed : "https://\(trimmed)"
    }
    
    @ViewBuilder
    private var investorRelationsField: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Investor Relations Page").font(.caption).foregroundColor(.secondary)
            HStack {
                Image(systemName: "link").foregroundColor(.secondary)
                TextField("e.g., investor.apple.com", text: $investorRelationsURL).textFieldStyle(.roundedBorder)
                if let link = normalizedIRURL, let url = URL(string: link) {
                    Link(destination: url) {
                        Image(systemName: "arrow.up.right.square")
                    }
                    .help("Open investor relations page")
                }
            }
        }
    }
    
    func save() {
        let safeQty = quantity ?? 0.0
        let safeAvg = averageCost ?? 0.0
        let safeDiv = annualDividendNet ?? 0.0
        let safeGrow = dividendGrowth5Y ?? 0.0
        let cleanTicker = ticker.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        
        if isEditing, let pos = position {
            pos.ticker = cleanTicker
            pos.companyName = companyName
            pos.investorRelationsURL = normalizedIRURL
            pos.logoData = logoData
            pos.logoScale = logoScale
            pos.country = country
            pos.sector = sector
            pos.marketCap = marketCap
            pos.quantity = safeQty
            pos.averageCost = safeAvg
            pos.purchaseDate = purchaseDate
            pos.annualDividendNet = safeDiv
            pos.dividendGrowth5Y = safeGrow
            pos.dividendMonths = selectedMonths
            
            viewModel.updateDividendsViewData()
            viewModel.objectWillChange.send()
        } else {
            if let existingPos = viewModel.positions.first(where: { $0.ticker == cleanTicker }) {
                
                let totalQty = existingPos.quantity + safeQty
                if totalQty > 0 {
                    let currentTotalCost = existingPos.quantity * existingPos.averageCost
                    let newCost = safeQty * safeAvg
                    existingPos.averageCost = (currentTotalCost + newCost) / totalQty
                }
                existingPos.quantity = totalQty
                
                if !companyName.isEmpty { existingPos.companyName = companyName }
                if let ir = normalizedIRURL { existingPos.investorRelationsURL = ir }
                if logoData != nil {
                    existingPos.logoData = logoData
                    existingPos.logoScale = logoScale
                }
                if safeDiv > 0 { existingPos.annualDividendNet = safeDiv }
                
                viewModel.updateDividendsViewData()
                viewModel.objectWillChange.send()
                
            } else {
                // Par défaut à l'ajout manuel sans prix connu, on init avec usdToEurRate = 1.0 (on le rafraichira après)
                let newPos = Position(
                    id: UUID(),
                    ticker: cleanTicker,
                    quantity: safeQty,
                    averageCost: safeAvg,
                    currentPrice: 0.0,
                    currency: viewModel.preferredCurrency,
                    usdToEurRate: 1.0,
                    annualDividendNet: safeDiv,
                    country: country,
                    sector: sector,
                    marketCap: marketCap,
                    dividendMonths: selectedMonths,
                    purchaseDate: purchaseDate,
                    dividendGrowth5Y: safeGrow
                )
                newPos.companyName = companyName
                newPos.investorRelationsURL = normalizedIRURL
                newPos.logoData = logoData
                newPos.logoScale = logoScale
                
                context.insert(newPos)
                viewModel.positions.append(newPos)
                viewModel.updateDividendsViewData()
                
                // On met à jour asynchrone le prix ET le vrai taux de conversion avec la base currency
                Task {
                    let service = YahooFinanceService()
                    if let data = await service.fetchStockData(for: cleanTicker) {
                        let stockCurrency = data.currency
                        let targetCurrency = await MainActor.run { viewModel.preferredCurrency }
                        // nil si le taux est indisponible : il sera recalculé au prochain refresh
                        let conversionRate = await service.fetchExchangeRate(from: stockCurrency, to: targetCurrency)
                        
                        await MainActor.run {
                            newPos.currentPrice = data.price
                            newPos.currency = stockCurrency
                            if let rate = conversionRate { newPos.usdToEurRate = rate }
                            viewModel.updateDividendsViewData()
                            viewModel.objectWillChange.send()
                        }
                    }
                }
            }
        }
        dismiss()
    }
}

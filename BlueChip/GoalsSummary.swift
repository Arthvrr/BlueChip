import SwiftUI

// =========================================================================
// OBJECTIFS : calcul centralisé des 6 barres de progression
// (Composition, Growth, Dividends, Transactions, Benchmark, Wealth).
// Utilisé par chaque page, par la section Goals de l'Overview et par le widget Goals.
// =========================================================================

struct GoalSummary: Identifiable {
    let page: String
    let tab: AppTab
    let icon: String
    let color: Color
    let title: String
    let current: Double
    let target: Double
    let kind: GoalValueKind
    /// Plafond (frais max, ratio de dette) : rester en dessous est le but
    let isLimit: Bool
    var id: String { page }

    /// Avancement brut (peut dépasser 1)
    var ratio: Double { target > 0 ? current / target : 0 }
    var isReached: Bool { isLimit ? current <= target : current >= target }

    var kindKey: String {
        switch kind {
        case .currency: return "currency"
        case .percent: return "percent"
        case .count: return "count"
        }
    }

    func format(_ v: Double, currency: String) -> String {
        switch kind {
        case .percent: return (v / 100).formatted(.percent.precision(.fractionLength(2)))
        case .count: return Int(v.rounded()).formatted()
        case .currency: return v.formatted(.currency(code: currency).precision(.fractionLength(abs(v) >= 10_000 ? 0 : 2)))
        }
    }
}

extension PortfolioViewModel {

    // MARK: Valeurs courantes (mêmes formules que sur chaque page)

    func compositionGoalValue(for type: GoalType) -> Double {
        switch type {
        case .totalValue: return currentTotalCapital
        case .invested: return manuallyInvested
        }
    }

    func growthGoalValue(for type: GrowthGoalType) -> Double {
        switch type {
        case .targetReturnPercent:
            return averageReturnPercent * 100
        case .targetReturnCurrency:
            let currentYear = Calendar.current.component(.year, from: Date())
            if let yearData = growthYears.first(where: { $0.year == currentYear }) {
                return currentTotalCapital - (yearData.startWallet + yearData.invested)
            }
            return 0
        case .cagr:
            return cagr * 100
        }
    }

    func dividendGoalValue(for type: DividendGoalType) -> Double {
        switch type {
        case .dividendsAnnual: return totalDividends
        case .portfolioYield: return portfolioYield * 100
        case .currentYearTotal:
            let currentYear = Calendar.current.component(.year, from: Date())
            return dividendYears.first { $0.year == currentYear }?.total ?? 0
        case .allTimeTotal: return dividendYears.reduce(0) { $0 + $1.total }
        }
    }

    func transactionGoalValue(for type: TransactionGoalType) -> Double {
        switch type {
        case .count: return Double(transactions.count)
        case .totalInvested: return transactions.filter { $0.type == .buy }.reduce(0) { $0 + $1.amountEUR }
        case .totalSold: return transactions.filter { $0.type == .sell }.reduce(0) { $0 + $1.amountEUR }
        case .totalFees: return transactions.reduce(0) { $0 + $1.customFields.values.reduce(0, +) }
        }
    }

    func benchmarkGoalValue(for type: BenchmarkGoalType) -> Double {
        let currentYear = Calendar.current.component(.year, from: Date())
        let activeYears = Array(min(dividendStartYear, currentYear)...currentYear)
        let bestIndex = benchmarkIndices.max { $0.averageReturn(years: activeYears) < $1.averageReturn(years: activeYears) }

        func portfolioReturn(_ year: Int) -> Double {
            guard let yearData = growthYears.first(where: { $0.year == year }) else { return 0 }
            let effectiveEnd = year == currentYear ? currentTotalCapital : yearData.endWallet
            let base = yearData.startWallet + yearData.invested
            return base > 0 ? ((effectiveEnd - base) / base) * 100.0 : 0
        }

        switch type {
        case .averageAlpha:
            let vals = activeYears.map { portfolioReturn($0) }
            let avg = vals.isEmpty ? 0 : vals.reduce(0, +) / Double(vals.count)
            return avg - (bestIndex?.averageReturn(years: activeYears) ?? 0)
        case .currentYearAlpha:
            let p: Double = growthYears.contains(where: { $0.year == currentYear }) ? portfolioReturn(currentYear) : 0
            return p - (bestIndex?.returns[currentYear] ?? 0)
        case .positiveAlphaYears:
            return Double(activeYears.filter { portfolioReturn($0) - (bestIndex?.returns[$0] ?? 0) > 0 }.count)
        }
    }

    func wealthGoalValue(for type: WealthGoalType) -> Double {
        switch type {
        case .netWorth: return trueNetWorth
        case .totalAssets: return totalAssets
        case .passiveIncome: return fireMonthlyIncome
        case .debtAssetsRatio: return debtToAssetRatio * 100
        }
    }

    // MARK: Les 6 objectifs

    var goalSummaries: [GoalSummary] {
        let sym = AppCurrency(rawValue: preferredCurrency)?.symbol ?? "€"
        func t(_ raw: String) -> String { raw.replacingOccurrences(of: "€", with: sym) }
        return [
            GoalSummary(page: "Composition", tab: .composition, icon: "chart.pie.fill", color: .blue,
                        title: t(currentGoalType.rawValue), current: compositionGoalValue(for: currentGoalType),
                        target: currentGoalTarget, kind: .currency, isLimit: false),
            GoalSummary(page: "Growth", tab: .growth, icon: "chart.line.uptrend.xyaxis", color: .green,
                        title: t(growthGoalType.rawValue), current: growthGoalValue(for: growthGoalType),
                        target: growthGoalTarget, kind: growthGoalType == .targetReturnCurrency ? .currency : .percent, isLimit: false),
            GoalSummary(page: "Dividends", tab: .dividends, icon: "banknote", color: .mint,
                        title: t(dividendGoalType.rawValue), current: dividendGoalValue(for: dividendGoalType),
                        target: dividendGoalTarget, kind: dividendGoalType == .portfolioYield ? .percent : .currency, isLimit: false),
            GoalSummary(page: "Transactions", tab: .transactions, icon: "arrow.left.arrow.right", color: .orange,
                        title: t(transactionGoalType.rawValue), current: transactionGoalValue(for: transactionGoalType),
                        target: transactionGoalTarget, kind: transactionGoalType == .count ? .count : .currency,
                        isLimit: transactionGoalType == .totalFees),
            GoalSummary(page: "Benchmark", tab: .benchmark, icon: "flag.checkered", color: .purple,
                        title: t(benchmarkGoalType.rawValue), current: benchmarkGoalValue(for: benchmarkGoalType),
                        target: benchmarkGoalTarget, kind: benchmarkGoalType == .positiveAlphaYears ? .count : .percent, isLimit: false),
            GoalSummary(page: "Wealth", tab: .wealth, icon: "building.columns.fill", color: .teal,
                        title: t(wealthGoalType.rawValue), current: wealthGoalValue(for: wealthGoalType),
                        target: wealthGoalTarget, kind: wealthGoalType == .debtAssetsRatio ? .percent : .currency,
                        isLimit: wealthGoalType == .debtAssetsRatio)
        ]
    }
}

// MARK: - Section Goals de l'Overview

struct OverviewGoalsCard: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let privacyMode: Bool
    var onOpenTab: (AppTab) -> Void

    var body: some View {
        let goals = viewModel.goalSummaries
        let reached = goals.filter(\.isReached).count
        OverviewCard(title: "Goals", icon: "target", color: .orange) {
            Text("\(reached)/\(goals.count) reached")
                .font(.caption.bold()).foregroundStyle(.secondary)
                .blur(radius: privacyMode ? 5 : 0)
        } content: {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible())], spacing: 14) {
                ForEach(goals) { g in
                    OverviewGoalRow(goal: g, currency: viewModel.preferredCurrency, privacyMode: privacyMode) { onOpenTab(g.tab) }
                }
            }
            Text("Each goal is set on its own page: click a goal to open it and change its type or target.")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct OverviewGoalRow: View {
    let goal: GoalSummary
    let currency: String
    let privacyMode: Bool
    var action: () -> Void
    @State private var hovering = false

    private var barColor: Color {
        if goal.isLimit { return goal.isReached ? .green : .red }
        return goal.isReached ? .green : goal.color
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: goal.icon).font(.caption.bold()).foregroundStyle(goal.color)
                    Text(goal.page).font(.caption.bold()).foregroundStyle(goal.color)
                    if goal.isLimit {
                        Text("Ceiling").font(.system(size: 9, weight: .semibold))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(Color.gray.opacity(0.15)))
                    }
                    Spacer()
                    Text(goal.ratio.formatted(.percent.precision(.fractionLength(1))))
                        .font(.subheadline.bold().monospacedDigit()).foregroundStyle(barColor)
                        .blur(radius: privacyMode ? 6 : 0)
                }
                Text(goal.title).font(.subheadline).lineLimit(1)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.gray.opacity(0.15))
                        Capsule().fill(barColor.gradient)
                            .frame(width: geo.size.width * min(max(goal.ratio, 0), 1))
                    }
                }
                .frame(height: 8)
                .blur(radius: privacyMode ? 4 : 0)
                HStack {
                    Text("Current: \(goal.format(goal.current, currency: currency))")
                    Spacer()
                    Text("Target: \(goal.format(goal.target, currency: currency))")
                }
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                .blur(radius: privacyMode ? 6 : 0)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.gray.opacity(hovering ? 0.12 : 0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Open the \(goal.page) page")
    }
}

import SwiftUI
import AppKit

// =========================================================================
// THESIS : complétude, métriques, header, bandeau de données et blocs de style
// =========================================================================

// MARK: - Complétude d'une thèse

extension InvestmentJournal {
    /// Éléments attendus d'une thèse complète (le post-mortem n'est pas compté : il ne concerne que les ventes).
    var completenessItems: [(label: String, done: Bool)] {
        [
            ("Conviction status", thesisStatus != .none),
            ("Value proposition", !valueProposition.isEmpty),
            ("Revenue segmentation", !revenueSegmentation.isEmpty),
            ("Customers", !customers.isEmpty || !customerConcentration.isEmpty),
            ("Market dynamics", !targetMarket.isEmpty),
            ("Management & ownership", !leadership.isEmpty || !ownership.isEmpty),
            ("Competitors & positioning", !competitors.isEmpty || !competitivePosition.isEmpty),
            ("Sector outlook", !sectorDynamics.isEmpty),
            ("Competitive advantage (moat)", hasNetworkEffect || hasSwitchingCosts || hasIntangibles || hasCostAdvantage || hasEfficientScale),
            ("Bear case threats", !bearCaseThreats.isEmpty),
            ("Exit strategy", !exitStrategyRules.isEmpty)
        ]
    }

    var completedCount: Int { completenessItems.filter { $0.done }.count }

    /// Au moins un des 10 champs de Business Anatomy est rempli.
    var hasAnatomy: Bool {
        [valueProposition, revenueSegmentation, customers, customerConcentration, targetMarket,
         leadership, ownership, competitors, competitivePosition, sectorDynamics]
            .contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
    var completeness: Double { Double(completedCount) / Double(max(1, completenessItems.count)) }
    var lastLogDate: Date? { logEntries.map { $0.date }.max() }
}

extension EventSentiment {
    /// -2 (Strong Bearish) … +2 (Strong Bullish)
    var score: Double {
        switch self {
        case .strongBull: return 2
        case .mildBull: return 1
        case .none: return 0
        case .mildBear: return -1
        case .strongBear: return -2
        }
    }
}

/// Assemble les champs non vides (ex. Customers + Concentration), un par ligne.
func thesisJoined(_ parts: String...) -> String {
    parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
        .joined(separator: "\n")
}

func thesisCompletenessColor(_ ratio: Double) -> Color {
    ratio >= 0.8 ? .green : (ratio >= 0.4 ? .orange : .red)
}

// MARK: - Métriques d'une position (bandeau de données)

struct ThesisMetrics {
    let weight: Double
    let value: Double
    let plPercent: Double
    let qualityPct: Double?
    let fairUpside: Double?
    let logsCount: Int
    let lastLogDate: Date?
}

// MARK: - Header (8 cases)

struct ThesisDashboardSection: View {
    @ObservedObject var viewModel: PortfolioViewModel
    let positions: [Position]
    let thesisFor: (Position) -> InvestmentJournal?
    let allEntries: [JournalEntry]
    @Binding var privacyMode: Bool

    private var theses: [(pos: Position, thesis: InvestmentJournal?)] { positions.map { ($0, thesisFor($0)) } }
    private var totalValue: Double { positions.reduce(0) { $0 + $1.currentValueEUR } }

    private var writtenCount: Int { theses.filter { ($0.thesis?.completedCount ?? 0) > 0 }.count }
    private var avgCompleteness: Double {
        guard !theses.isEmpty else { return 0 }
        return theses.reduce(0) { $0 + ($1.thesis?.completeness ?? 0) } / Double(theses.count)
    }
    private func value(with status: ThesisStatus) -> Double {
        theses.filter { $0.thesis?.thesisStatus == status }.reduce(0) { $0 + $1.pos.currentValueEUR }
    }
    private var strongWeight: Double { totalValue > 0 ? value(with: .strong) / totalValue : 0 }
    private var atRisk: [(pos: Position, thesis: InvestmentJournal?)] {
        theses.filter { $0.thesis?.thesisStatus == .underReview || $0.thesis?.thesisStatus == .broken }
    }
    private var monthEntries: [JournalEntry] {
        let start = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
        return allEntries.filter { $0.date >= start }
    }
    private var recentEntries: [JournalEntry] {
        let start = Calendar.current.date(byAdding: .day, value: -90, to: Date()) ?? Date()
        return allEntries.filter { $0.date >= start }
    }
    private var avgSentiment: Double {
        guard !recentEntries.isEmpty else { return 0 }
        return recentEntries.reduce(0) { $0 + $1.sentiment.score } / Double(recentEntries.count)
    }
    private var sentimentLabel: String {
        if recentEntries.isEmpty { return "-" }
        switch avgSentiment {
        case 1.25...: return "Strong Bullish"
        case 0.4..<1.25: return "Mild Bullish"
        case -0.4..<0.4: return "Neutral"
        case -1.25 ..< -0.4: return "Mild Bearish"
        default: return "Strong Bearish"
        }
    }
    private var stalest: (pos: Position, days: Int?)? {
        let items = theses.map { item -> (Position, Int?) in
            guard let last = item.thesis?.lastLogDate else { return (item.pos, nil) }
            return (item.pos, Calendar.current.dateComponents([.day], from: last, to: Date()).day)
        }
        if let never = items.first(where: { $0.1 == nil }) { return (never.0, nil) }
        return items.max(by: { ($0.1 ?? 0) < ($1.1 ?? 0) }).map { ($0.0, $0.1) }
    }
    private var tagCounts: [(String, Int)] {
        Dictionary(grouping: allEntries, by: { $0.tag }).map { ($0.key, $0.value.count) }.sorted { $0.1 > $1.1 }
    }

    var body: some View {
        let c = viewModel.preferredCurrency
        VStack(spacing: 16) {
            HStack(spacing: 16) {
                DashboardCard(title: "Theses Written", value: "\(writtenCount) / \(positions.count)", privacyMode: $privacyMode,
                              explanation: "Positions with at least one part of their investment thesis filled in.",
                              details: theses.filter { ($0.thesis?.completedCount ?? 0) == 0 }.map { HeaderCardDetail(label: $0.pos.ticker, value: "Not started") })
                DashboardCard(title: "Avg. Completeness", value: hzPct(avgCompleteness, decimals: 0), privacyMode: $privacyMode,
                              explanation: "Average share of the 11 key thesis items filled in (status, business anatomy, moat, bear case, exit strategy).",
                              details: theses.sorted { ($0.thesis?.completeness ?? 0) < ($1.thesis?.completeness ?? 0) }.prefix(6).map { HeaderCardDetail(label: $0.pos.ticker, value: "\($0.thesis?.completedCount ?? 0) / 11") })
                DashboardCard(title: "Strong Conviction Weight", value: hzPct(strongWeight, decimals: 1), privacyMode: $privacyMode,
                              explanation: "Share of your stock value held in positions rated Strong Conviction. Ideally your biggest lines are your strongest convictions.",
                              details: ThesisStatus.allCases.map { status in HeaderCardDetail(label: status.rawValue, value: hzPct(totalValue > 0 ? value(with: status) / totalValue : 0, decimals: 1)) })
                DashboardCard(title: "Under Review / Broken", value: "\(atRisk.count)", privacyMode: $privacyMode,
                              explanation: "Positions whose thesis is weakening or broken. These deserve a decision: reinforce, trim or sell.",
                              details: atRisk.map { HeaderCardDetail(label: $0.pos.ticker, value: ($0.thesis?.thesisStatus.rawValue ?? "") + " · " + hzMoney($0.pos.currentValueEUR, c, decimals: 0)) })
            }
            HStack(spacing: 16) {
                DashboardCard(title: "Notes Logged", value: "\(allEntries.count)", privacyMode: $privacyMode,
                              explanation: "Total thesis notes recorded across all your companies (earnings, news, buys, sells…).",
                              details: tagCounts.prefix(6).map { HeaderCardDetail(label: $0.0, value: "\($0.1)") })
                DashboardCard(title: "Notes This Month", value: "\(monthEntries.count)", privacyMode: $privacyMode,
                              explanation: "Thesis notes dated in the current month. A regular rhythm keeps your theses up to date.",
                              details: [HeaderCardDetail(label: "Last 90 days", value: "\(recentEntries.count)")])
                DashboardCard(title: "Avg. Sentiment (90D)", value: sentimentLabel, privacyMode: $privacyMode,
                              explanation: "Average sentiment of your notes from the last 90 days, from Strong Bearish (−2) to Strong Bullish (+2).",
                              details: [HeaderCardDetail(label: "Score", value: avgSentiment.formatted(.number.precision(.fractionLength(2)).sign(strategy: .always()))),
                                        HeaderCardDetail(label: "Notes counted", value: "\(recentEntries.count)")])
                DashboardCard(title: "Stalest Thesis", value: stalest?.pos.ticker ?? "-", privacyMode: $privacyMode,
                              explanation: "The position whose thesis has gone the longest without a new note. Time to review it.",
                              details: [HeaderCardDetail(label: "Last note", value: stalest.map { $0.days.map { "\($0) days ago" } ?? "Never" } ?? "-")])
            }
        }
    }
}

// MARK: - Badge de complétude (cliquable)

struct ThesisCompletenessBadge: View {
    let thesis: InvestmentJournal
    @State private var showDetails = false

    var body: some View {
        let ratio = thesis.completeness
        let color = thesisCompletenessColor(ratio)
        Button { showDetails = true } label: {
            HStack(spacing: 6) {
                ZStack {
                    Circle().stroke(color.opacity(0.2), lineWidth: 3)
                    Circle().trim(from: 0, to: ratio)
                        .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 16, height: 16)
                Text("\(thesis.completedCount)/\(thesis.completenessItems.count)")
                    .font(.caption.monospacedDigit()).fontWeight(.semibold)
                    .foregroundColor(color)
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill(color.opacity(0.1)))
        }
        .buttonStyle(.plain)
        .help("Thesis completeness")
        .popover(isPresented: $showDetails, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Thesis Completeness").font(.headline)
                Text("\(thesis.completedCount) of \(thesis.completenessItems.count) key items filled in.")
                    .font(.callout).foregroundColor(.secondary)
                Divider()
                ForEach(thesis.completenessItems, id: \.label) { item in
                    HStack(spacing: 8) {
                        Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                            .foregroundColor(item.done ? .green : .secondary)
                        Text(item.label).font(.callout).foregroundColor(item.done ? .primary : .secondary)
                    }
                }
            }
            .padding(16)
            .frame(width: 280)
        }
    }
}

// MARK: - Bandeau de données

struct ThesisDataStrip: View {
    let metrics: ThesisMetrics
    let currency: String
    let privacyMode: Bool

    var body: some View {
        HStack(spacing: 10) {
            chip("Weight", hzPct(metrics.weight, decimals: 1), "chart.pie.fill", .blue)
            chip("Value", hzMoney(metrics.value, currency, decimals: 0), "banknote.fill", .indigo)
            chip("P/L", hzPct(metrics.plPercent, signed: true, decimals: 1), "arrow.up.right",
                 metrics.plPercent >= 0 ? .green : .red)
            chip("Quality", metrics.qualityPct.map { hzPct($0, decimals: 0) } ?? "-", "checkmark.seal.fill",
                 metrics.qualityPct.map { thesisCompletenessColor($0) } ?? .secondary)
            chip("Fair Upside", metrics.fairUpside.map { hzPct($0, signed: true, decimals: 1) } ?? "-", "scope",
                 (metrics.fairUpside ?? 0) >= 0 ? .teal : .orange)
            chip("Notes", "\(metrics.logsCount)" + (metrics.lastLogDate.map { " · " + $0.formatted(.relative(presentation: .named)) } ?? ""),
                 "note.text", .purple)
        }
    }

    private func chip(_ title: String, _ value: String, _ icon: String, _ color: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.caption).foregroundColor(color)
                .frame(width: 24, height: 24)
                .background(Circle().fill(color.opacity(0.12)))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption2).foregroundColor(.secondary)
                Text(value).font(.callout.monospacedDigit()).fontWeight(.semibold)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .blur(radius: privacyMode ? 6 : 0)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(NSColor.windowBackgroundColor).opacity(0.7)))
    }
}

// MARK: - Bloc de section stylé

struct ThesisSectionBlock<Content: View>: View {
    let title: String
    let icon: String
    let color: Color
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.caption).foregroundColor(color)
                    .frame(width: 22, height: 22)
                    .background(RoundedRectangle(cornerRadius: 6).fill(color.opacity(0.12)))
                Text(title.uppercased())
                    .font(.caption).fontWeight(.bold).tracking(1)
                    .foregroundColor(color)
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12).fill(color.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(color.opacity(0.12), lineWidth: 1))
    }
}

// MARK: - Logo / initiales

struct ThesisCompanyLogo: View {
    let ticker: String
    let logoData: Data?

    var body: some View {
        Group {
            if let data = logoData, let image = NSImage(data: data) {
                Image(nsImage: image).resizable().scaledToFit().padding(4)
            } else {
                Text(String(ticker.prefix(2)))
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(LinearGradient(colors: [.blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
        .frame(width: 44, height: 44)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.gray.opacity(0.15), lineWidth: 1))
    }
}

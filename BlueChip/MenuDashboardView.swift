import SwiftUI

struct MenuBarDashboardView: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Environment(\.dismiss) var dismiss
    
    @AppStorage("privacyMode") private var privacyMode: Bool = false
    
    @AppStorage("requireAuthOnStartup") private var requireAuthOnStartup: Bool = false
    @ObservedObject private var intraday = MenuIntradayStore.shared

    /// Fuseau des réglages (offset UTC ou identifiant)
    private var userTimeZone: TimeZone {
        if let offset = Int(viewModel.userTimeZoneIdentifier) { return TimeZone(secondsFromGMT: offset * 3600) ?? .current }
        return TimeZone(identifier: viewModel.userTimeZoneIdentifier) ?? .current
    }
    
    // --- VARIABLES CALCULÉES ---
    let currentMonthName: String = {
        let f = DateFormatter()
        f.dateFormat = "MMMM"
        return f.string(from: Date()).capitalized
    }()
    
    var thisMonthEvents: [CalendarEvent] {
        viewModel.calendarEvents.filter {
            Calendar.current.isDate($0.date, equalTo: Date(), toGranularity: .month)
        }.sorted { $0.date < $1.date }
    }
    
    // NOUVEAU : Application de la taxe globale pour avoir le montant NET attendu
    var taxMultiplier: Double {
        max(0.0, 1.0 - (viewModel.dividendTaxRate / 100.0))
    }
    
    var thisMonthDividends: [(ticker: String, amountEUR: Double)] {
        let currentMonthIndex = Calendar.current.component(.month, from: Date())
        var payouts: [(ticker: String, amountEUR: Double)] = []
        for pos in viewModel.positions {
            if pos.dividendMonths.contains(currentMonthIndex) {
                let grossAmountEUR = pos.totalDividendEUR / Double(max(1, pos.dividendMonths.count))
                let expectedNetAmountEUR = grossAmountEUR * taxMultiplier
                payouts.append((pos.ticker, expectedNetAmountEUR))
            }
        }
        return payouts.sorted { $0.amountEUR > $1.amountEUR }
    }
    
    var totalDividendsThisMonth: Double {
        thisMonthDividends.reduce(0) { $0 + $1.amountEUR }
    }
    
    var sortedPositions: [Position] {
        viewModel.positions.sorted { $0.ticker < $1.ticker }
    }
    
    var sortedWatchlist: [WatchlistItem] {
        viewModel.watchlistItems.sorted { $0.ticker < $1.ticker }
    }
    
    var localTimeFormatter: DateFormatter {
        let f = DateFormatter()
        if let offset = Int(viewModel.userTimeZoneIdentifier) {
            f.timeZone = TimeZone(secondsFromGMT: offset * 3600) ?? TimeZone.current
        } else {
            f.timeZone = TimeZone(identifier: viewModel.userTimeZoneIdentifier) ?? TimeZone.current
        }
        f.dateFormat = "HH:mm"
        return f
    }
    
    var isMarketOpen: Bool {
        guard let nyTimeZone = TimeZone(identifier: "America/New_York") else { return false }
        var cal = Calendar.current
        cal.timeZone = nyTimeZone
        let now = Date()
        
        if cal.isDateInWeekend(now) { return false }
        
        let currentYear = cal.component(.year, from: now)
        let holidays = USMarketHolidayHelper.getHolidays(forYear: currentYear)
        if holidays.contains(where: { cal.isDate($0.date, inSameDayAs: now) }) {
            return false
        }
        
        let hour = cal.component(.hour, from: now)
        let minute = cal.component(.minute, from: now)
        let totalMinutes = hour * 60 + minute
        
        let openMinutes = 9 * 60 + 30
        let closeMinutes = 16 * 60
        
        return totalMinutes >= openMinutes && totalMinutes < closeMinutes
    }

    // =====================================================================
    // MARK: - BODY PRINCIPAL
    // =====================================================================
    var body: some View {
        Group {
            // REMPLACE LA CONDITION ICI :
            if requireAuthOnStartup && !viewModel.isUnlocked {
                lockedDashboard
            } else {
                unlockedDashboard
            }
        }
        .animation(.easeInOut(duration: 0.2), value: viewModel.isUnlocked)
    }
    
    // =====================================================================
    // MARK: - ÉTAT VERROUILLÉ
    // =====================================================================
    @ViewBuilder
    var lockedDashboard: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 46))
                .foregroundColor(.blue)
            
            Text("BlueChip is Locked")
                .font(.headline)
            
            Text("Please unlock the main application to view your portfolio and market data.")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
            
            Button(action: openMainApp) {
                Text("Unlock BlueChip")
                    .fontWeight(.semibold)
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 8)
        }
        .frame(width: 320, height: 260)
    }
    
    // =====================================================================
    // MARK: - ÉTAT DÉVERROUILLÉ
    // =====================================================================

    private var currency: String { viewModel.preferredCurrency }

    /// Variation du jour d'une action (devise du titre) à partir de la clôture précédente Yahoo
    private func dayChange(_ ticker: String, price: Double) -> (value: Double, pct: Double)? {
        guard let prev = viewModel.previousCloseByTicker[ticker], prev > 0, price > 0 else { return nil }
        return (price - prev, price / prev - 1)
    }

    @ViewBuilder
    var unlockedDashboard: some View {
        VStack(spacing: 0) {
            menuHeader
                .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 12)

            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(spacing: 6) {
                        MenuIndicesRow(store: intraday, privacyMode: privacyMode)
                    }
                    todayAlerts
                    if !sortedPositions.isEmpty {
                        MenuSection(title: "Holdings", icon: "briefcase.fill", trailing: "\(sortedPositions.count)", blurTrailing: privacyMode) {
                            ForEach(sortedPositions) { pos in
                                MenuStockRow(ticker: pos.ticker, logoData: pos.logoData, price: pos.currentPrice,
                                             currency: pos.currency, target: pos.targetPrice,
                                             change: dayChange(pos.ticker, price: pos.currentPrice),
                                             privacyMode: privacyMode,
                                             onOpen: { openStock(pos.ticker) })
                            }
                        }
                    }
                    if !sortedWatchlist.isEmpty {
                        MenuSection(title: "Watchlist", icon: "eye.fill", trailing: "\(sortedWatchlist.count)", blurTrailing: privacyMode) {
                            ForEach(sortedWatchlist) { item in
                                MenuStockRow(ticker: item.ticker, logoData: nil, price: item.currentPrice,
                                             currency: item.currency, target: item.targetPrice > 0 ? item.targetPrice : nil,
                                             change: dayChange(item.ticker, price: item.currentPrice),
                                             privacyMode: privacyMode,
                                             onOpen: { openStock(item.ticker) })
                            }
                        }
                    }
                    dividendsSection
                    eventsSection
                }
                .padding(12)
            }
            .onChange(of: viewModel.lastPriceRefresh) { _, _ in
                Task { await intraday.refresh(viewModel: viewModel, force: true) }
            }

            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
            footer
        }
        .frame(width: 320, height: 500)
    }

    // MARK: Header

    private var menuHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Total Portfolio").font(.system(size: 10, weight: .medium)).foregroundColor(.secondary)
                Spacer()
                marketPill
                MenuIconButton(systemName: privacyMode ? "eye.slash" : "eye", help: privacyMode ? "Show Values" : "Hide Values") {
                    privacyMode.toggle()
                }
                MenuIconButton(systemName: "arrow.clockwise", help: "Refresh Market Data", spinning: viewModel.isLoading) {
                    Task { await viewModel.refreshPrices() }
                }
                .disabled(viewModel.isLoading)
            }

            Text(viewModel.currentTotalCapital.formatted(.currency(code: currency)))
                .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                .blur(radius: privacyMode ? 8 : 0)

            let roiValue = viewModel.currentTotalCapital - viewModel.manuallyInvested
            let roiPercent = viewModel.manuallyInvested > 0 ? roiValue / viewModel.manuallyInvested : 0
            HStack(spacing: 6) {
                MenuChip(text: "\(roiValue.formatted(.currency(code: currency).precision(.fractionLength(0)).sign(strategy: .always()))) (\(roiPercent.formatted(.percent.precision(.fractionLength(1)).sign(strategy: .always()))))",
                         icon: "chart.line.uptrend.xyaxis", color: roiValue >= 0 ? .green : .red)
                if let daily = viewModel.dailyChange {
                    MenuChip(text: "Today \(daily.percent.formatted(.percent.precision(.fractionLength(2)).sign(strategy: .always()))) (\(daily.value.formatted(.currency(code: currency).precision(.fractionLength(0)).sign(strategy: .always()))))",
                             icon: daily.value >= 0 ? "arrow.up.right" : "arrow.down.right", color: daily.value >= 0 ? .green : .red)
                }
            }
            .blur(radius: privacyMode ? 6 : 0)
        }
    }

    private var marketPill: some View {
        let color: Color = viewModel.isLoading ? .orange : (isMarketOpen ? .green : .red)
        return HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(viewModel.isLoading ? "Refreshing…" : (isMarketOpen ? "Market Open" : "Market Closed"))
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 7).padding(.vertical, 2)
        .background(Capsule().fill(color.opacity(0.12)))
    }

    // MARK: Alertes du jour

    @ViewBuilder
    private var todayAlerts: some View {
        let todayEvents = thisMonthEvents.filter { Calendar.current.isDateInToday($0.date) }
        if !todayEvents.isEmpty {
            VStack(spacing: 6) {
                ForEach(todayEvents) { event in
                    HStack(spacing: 10) {
                        Image(systemName: "bell.badge.fill").foregroundColor(event.type.color)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Today • \(event.ticker)").font(.system(size: 10, weight: .bold))
                            HStack(spacing: 4) {
                                Text(event.type.rawValue)
                                if event.hasTime { Text("at \(localTimeFormatter.string(from: event.date))").fontWeight(.semibold).blur(radius: privacyMode ? 4 : 0) }
                            }
                            .font(.system(size: 9)).foregroundColor(.secondary)
                        }
                        Spacer()
                    }
                    .padding(9)
                    .background(RoundedRectangle(cornerRadius: 9).fill(event.type.color.opacity(0.14)))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(event.type.color.opacity(0.3), lineWidth: 0.5))
                }
            }
        }
    }

    // MARK: Dividendes

    private var dividendsSection: some View {
        MenuSection(title: "Dividends • \(currentMonthName)", icon: "banknote.fill",
                    trailing: totalDividendsThisMonth.formatted(.currency(code: currency)), trailingColor: .green,
                    blurTrailing: privacyMode) {
            if thisMonthDividends.isEmpty {
                Text("No dividends expected this month.").font(.system(size: 10)).foregroundColor(.secondary)
                    .padding(.horizontal, 10).padding(.vertical, 8)
            } else {
                ForEach(thisMonthDividends, id: \.ticker) { div in
                    HStack {
                        Text(div.ticker).font(.system(size: 10, weight: .semibold, design: .rounded))
                        Spacer()
                        Text(div.amountEUR.formatted(.currency(code: currency)))
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundColor(.green)
                            .blur(radius: privacyMode ? 5 : 0)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                }
            }
        }
    }

    // MARK: Events

    private var eventsSection: some View {
        MenuSection(title: "Events • \(currentMonthName)", icon: "calendar", trailing: thisMonthEvents.isEmpty ? nil : "\(thisMonthEvents.count)", blurTrailing: privacyMode) {
            if thisMonthEvents.isEmpty {
                Text("No upcoming events.").font(.system(size: 10)).foregroundColor(.secondary)
                    .padding(.horizontal, 10).padding(.vertical, 8)
            } else {
                ForEach(thisMonthEvents) { event in
                    let isPast = event.date < Calendar.current.startOfDay(for: Date())
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 1.5).fill(event.type.color).frame(width: 3, height: 16)
                        Text(event.ticker).font(.system(size: 10, weight: .bold, design: .rounded))
                            .strikethrough(isPast)
                        Text(event.type.rawValue).font(.system(size: 9)).foregroundColor(.secondary).lineLimit(1)
                        Spacer()
                        Text(event.date, format: .dateTime.day().month()).font(.system(size: 9).monospacedDigit()).foregroundColor(.secondary).blur(radius: privacyMode ? 4 : 0)
                    }
                    .opacity(isPast ? 0.45 : 1)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                }
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        Button(action: openMainApp) {
            HStack(spacing: 6) {
                Image(systemName: "macwindow")
                Text("Open BlueChip").fontWeight(.semibold)
                Spacer()
                Image(systemName: "arrow.up.forward").font(.caption2.bold()).foregroundColor(.secondary)
            }
            .font(.system(size: 10))
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(10)
        .onHover { hovering in
            if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
    }

    /// Ouvre l'app complète puis la fiche Stock Detail du ticker
    private func openStock(_ ticker: String) {
        openMainApp()
        StockDetailRouter.shared.open(ticker, delay: 0.4)
    }

    private func openMainApp() {
        // Le panneau est géré par MenuBarController : il se ferme et ré-affiche la fenêtre principale
        NotificationCenter.default.post(name: MenuBarController.openMainAppNotification, object: nil)
    }
}


// =========================================================================
// MARK: - COMPOSANTS DU PANNEAU (translucides)
// =========================================================================

struct MenuSection<Content: View>: View {
    let title: String
    let icon: String
    var trailing: String? = nil
    var trailingColor: Color = .secondary
    var blurTrailing: Bool = false
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 8))
                Text(title.uppercased()).font(.system(size: 9, weight: .semibold)).tracking(0.6)
                Spacer()
                if let trailing {
                    Text(trailing).font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundColor(trailingColor)
                        .blur(radius: blurTrailing ? 5 : 0)
                }
            }
            .foregroundColor(.secondary)
            .padding(.horizontal, 4)

            VStack(spacing: 0) { content }
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.06), lineWidth: 0.5))
        }
    }
}

struct MenuStockRow: View {
    let ticker: String
    let logoData: Data?
    let price: Double
    let currency: String
    let target: Double?
    let change: (value: Double, pct: Double)?
    var privacyMode: Bool = false
    let onOpen: () -> Void

    @State private var hovering = false

    private var code: String { currency.isEmpty ? "USD" : currency }

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 10) {
                logo
                VStack(alignment: .leading, spacing: 1) {
                    Text(ticker).font(.system(size: 11, weight: .bold, design: .rounded))
                    if let t = target, t > 0 {
                        Text("Target \(stockPriceText(t, code))").font(.system(size: 9)).foregroundColor(.secondary).blur(radius: privacyMode ? 4 : 0)
                    }
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(price > 0 ? stockPriceText(price, code) : "—")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .blur(radius: privacyMode ? 5 : 0)
                    if let c = change {
                        let color: Color = c.value >= 0 ? .green : .red
                        Text("\(c.value >= 0 ? "+" : "−")\(abs(c.value).formatted(.number.precision(.fractionLength(2)))) (\(c.pct.formatted(.percent.precision(.fractionLength(2)).sign(strategy: .always()))))")
                            .font(.system(size: 9, weight: .semibold).monospacedDigit())
                            .foregroundColor(color)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(color.opacity(0.13)))
                            .blur(radius: privacyMode ? 4 : 0)
                    }
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(hovering ? 0.06 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Open \(ticker) details")
    }

    @ViewBuilder
    private var logo: some View {
        if let data = logoData, let image = NSImage(data: data) {
            Image(nsImage: image).resizable().scaledToFit().padding(2)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.white.opacity(0.9)))
                .clipShape(Circle())
        } else {
            Text(String(ticker.prefix(1)))
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .frame(width: 20, height: 20)
                .background(Circle().fill(LinearGradient(colors: [.blue.opacity(0.8), .purple.opacity(0.8)], startPoint: .topLeading, endPoint: .bottomTrailing)))
        }
    }
}

struct MenuChip: View {
    let text: String
    let icon: String
    let color: Color

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 8, weight: .bold))
            Text(text).lineLimit(1)
        }
        .font(.system(size: 9, weight: .semibold).monospacedDigit())
        .foregroundColor(color)
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(0.13)))
    }
}

struct MenuIconButton: View {
    let systemName: String
    let help: String
    var spinning: Bool = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .medium))
                .rotationEffect(.degrees(spinning ? 360 : 0))
                .animation(spinning ? .linear(duration: 1).repeatForever(autoreverses: false) : .default, value: spinning)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.primary.opacity(hovering ? 0.12 : 0.06)))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

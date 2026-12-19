import SwiftUI

// =========================================================================
// NOTIFICATIONS : types, préférences (UserDefaults) et section de réglages
// =========================================================================

enum NotificationKind: String, CaseIterable, Identifiable {
    // Marché & positions
    case positionTarget, watchlistTarget, volatility, concentration
    // Objectifs
    case goalComposition, goalGrowth, goalDividends, goalTransactions, goalBenchmark, goalWealth
    // Récapitulatifs
    case weeklyRecap, dividendOutlook, dividendsThisWeek
    // Calendrier & thèse
    case calendarEvents, exDividendTomorrow, thesisReview

    var id: String { rawValue }

    var title: String {
        switch self {
        case .positionTarget: return "Position target reached"
        case .watchlistTarget: return "Watchlist buying opportunity"
        case .volatility: return "High daily volatility"
        case .concentration: return "Position concentration"
        case .goalComposition: return "Composition goal reached"
        case .goalGrowth: return "Growth goal reached"
        case .goalDividends: return "Dividend goal reached"
        case .goalTransactions: return "Transaction goal reached / limit exceeded"
        case .goalBenchmark: return "Benchmark goal reached"
        case .goalWealth: return "Wealth goal reached / limit exceeded"
        case .weeklyRecap: return "Weekly recap"
        case .dividendOutlook: return "Monthly dividend outlook"
        case .dividendsThisWeek: return "Dividends this week"
        case .calendarEvents: return "Calendar event reminders"
        case .exDividendTomorrow: return "Ex-dividend date tomorrow"
        case .thesisReview: return "Thesis review reminder"
        }
    }

    var detail: String {
        switch self {
        case .positionTarget: return "When a holding's price falls to your target price."
        case .watchlistTarget: return "When a watchlist stock falls to your target price."
        case .volatility: return "When your portfolio moves more than the threshold today."
        case .concentration: return "When a single position exceeds the chosen share of your portfolio."
        case .goalComposition, .goalGrowth, .goalDividends, .goalBenchmark: return "When the goal bar of that page reaches 100%."
        case .goalTransactions, .goalWealth: return "When the goal is reached, or when a limit goal (fees, debt ratio) is exceeded."
        case .weeklyRecap: return "Your portfolio value and its change since the previous recap."
        case .dividendOutlook: return "Expected dividends for the current month."
        case .dividendsThisWeek: return "Dividend payments scheduled in your Calendar for the next 7 days."
        case .calendarEvents: return "A reminder for each event you add to the Calendar."
        case .exDividendTomorrow: return "The evening before an ex-dividend date in your Calendar."
        case .thesisReview: return "When a thesis Under Review has no new note for too long."
        }
    }

    var icon: String {
        switch self {
        case .positionTarget: return "target"
        case .watchlistTarget: return "eye"
        case .volatility: return "waveform.path.ecg"
        case .concentration: return "chart.pie"
        case .goalComposition, .goalGrowth, .goalDividends, .goalTransactions, .goalBenchmark, .goalWealth: return "flag.checkered"
        case .weeklyRecap: return "calendar.badge.clock"
        case .dividendOutlook, .dividendsThisWeek: return "banknote"
        case .calendarEvents: return "calendar"
        case .exDividendTomorrow: return "scissors"
        case .thesisReview: return "doc.text.magnifyingglass"
        }
    }

    /// Page ouverte quand on clique sur la notification
    var tab: AppTab {
        switch self {
        case .positionTarget, .volatility, .concentration, .goalComposition, .weeklyRecap: return .composition
        case .watchlistTarget: return .watchlist
        case .goalGrowth: return .growth
        case .goalDividends, .dividendOutlook, .dividendsThisWeek: return .dividends
        case .goalTransactions: return .transactions
        case .goalBenchmark: return .benchmark
        case .goalWealth: return .wealth
        case .calendarEvents, .exDividendTomorrow: return .calendar
        case .thesisReview: return .thesis
        }
    }

    var group: String {
        switch self {
        case .positionTarget, .watchlistTarget, .volatility, .concentration: return "Market & Positions"
        case .goalComposition, .goalGrowth, .goalDividends, .goalTransactions, .goalBenchmark, .goalWealth: return "Goals"
        case .weeklyRecap, .dividendOutlook, .dividendsThisWeek: return "Recaps"
        case .calendarEvents, .exDividendTomorrow, .thesisReview: return "Calendar & Thesis"
        }
    }

    var enabledKey: String { "notif_enabled_\(rawValue)" }
}

/// Accès centralisé aux préférences de notification (mêmes clés que les @AppStorage des réglages).
enum NotificationPrefs {
    static let hideAmountsKey = "notif_hideAmounts"
    static let volatilityThresholdKey = "notif_volatilityThreshold"      // en %
    static let concentrationThresholdKey = "notif_concentrationThreshold" // en %
    static let weeklyRecapWeekdayKey = "notif_weeklyRecapWeekday"        // 1 = Sunday … 7 = Saturday
    static let weeklyRecapHourKey = "notif_weeklyRecapHour"
    static let dividendOutlookDayKey = "notif_dividendOutlookDay"
    static let dividendOutlookHourKey = "notif_dividendOutlookHour"
    static let dividendsWeekWeekdayKey = "notif_dividendsWeekWeekday"
    static let dividendsWeekHourKey = "notif_dividendsWeekHour"
    static let calendarHourKey = "notif_calendarHour"                    // heure par défaut des événements sans heure
    static let calendarLeadDaysKey = "notif_calendarLeadDays"            // rappel X jours avant
    static let exDividendHourKey = "notif_exDividendHour"
    static let thesisReviewDaysKey = "notif_thesisReviewDays"

    private static var d: UserDefaults { .standard }
    private static func int(_ key: String, _ def: Int) -> Int { d.object(forKey: key) == nil ? def : d.integer(forKey: key) }
    private static func dbl(_ key: String, _ def: Double) -> Double { d.object(forKey: key) == nil ? def : d.double(forKey: key) }

    static func isEnabled(_ kind: NotificationKind) -> Bool {
        d.object(forKey: kind.enabledKey) == nil ? true : d.bool(forKey: kind.enabledKey)
    }
    static var hideAmounts: Bool { d.bool(forKey: hideAmountsKey) }
    static var volatilityThreshold: Double { dbl(volatilityThresholdKey, 2.0) }
    static var concentrationThreshold: Double { dbl(concentrationThresholdKey, 20.0) }
    static var weeklyRecapWeekday: Int { int(weeklyRecapWeekdayKey, 7) }
    static var weeklyRecapHour: Int { int(weeklyRecapHourKey, 9) }
    static var dividendOutlookDay: Int { int(dividendOutlookDayKey, 1) }
    static var dividendOutlookHour: Int { int(dividendOutlookHourKey, 9) }
    static var dividendsWeekWeekday: Int { int(dividendsWeekWeekdayKey, 2) }
    static var dividendsWeekHour: Int { int(dividendsWeekHourKey, 9) }
    static var calendarHour: Int { int(calendarHourKey, 9) }
    static var calendarLeadDays: Int { int(calendarLeadDaysKey, 0) }
    static var exDividendHour: Int { int(exDividendHourKey, 18) }
    static var thesisReviewDays: Int { int(thesisReviewDaysKey, 30) }

    /// Toutes les clés, pour la sauvegarde JSON
    static var allBoolKeys: [String] { NotificationKind.allCases.map { $0.enabledKey } + [hideAmountsKey] }
    static let allDoubleKeys = [volatilityThresholdKey, concentrationThresholdKey]
    static let allIntKeys = [weeklyRecapWeekdayKey, weeklyRecapHourKey, dividendOutlookDayKey, dividendOutlookHourKey,
                             dividendsWeekWeekdayKey, dividendsWeekHourKey, calendarHourKey, calendarLeadDaysKey,
                             exDividendHourKey, thesisReviewDaysKey]
}

// =========================================================================
// MARK: - SECTION DE RÉGLAGES
// =========================================================================

struct NotificationSettingsSection: View {
    @AppStorage(NotificationPrefs.hideAmountsKey) private var hideAmounts = false
    @AppStorage(NotificationPrefs.volatilityThresholdKey) private var volatilityThreshold = 2.0
    @AppStorage(NotificationPrefs.concentrationThresholdKey) private var concentrationThreshold = 20.0
    @AppStorage(NotificationPrefs.weeklyRecapWeekdayKey) private var recapWeekday = 7
    @AppStorage(NotificationPrefs.weeklyRecapHourKey) private var recapHour = 9
    @AppStorage(NotificationPrefs.dividendOutlookDayKey) private var outlookDay = 1
    @AppStorage(NotificationPrefs.dividendOutlookHourKey) private var outlookHour = 9
    @AppStorage(NotificationPrefs.dividendsWeekWeekdayKey) private var divWeekWeekday = 2
    @AppStorage(NotificationPrefs.dividendsWeekHourKey) private var divWeekHour = 9
    @AppStorage(NotificationPrefs.calendarHourKey) private var calendarHour = 9
    @AppStorage(NotificationPrefs.calendarLeadDaysKey) private var calendarLeadDays = 0
    @AppStorage(NotificationPrefs.exDividendHourKey) private var exDivHour = 18
    @AppStorage(NotificationPrefs.thesisReviewDaysKey) private var thesisReviewDays = 30

    @State private var expanded: Set<String> = []

    private let groups = ["Market & Positions", "Goals", "Recaps", "Calendar & Thesis"]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Notifications").font(.headline)

            Toggle(isOn: $hideAmounts) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hide amounts in notifications")
                    Text("Notifications won't show money values (useful on a shared screen or the lock screen).")
                        .font(.caption).foregroundColor(.secondary)
                }
            }

            ForEach(groups, id: \.self) { group in
                VStack(alignment: .leading, spacing: 8) {
                    Text(group.uppercased())
                        .font(.caption).fontWeight(.bold).tracking(1).foregroundColor(.secondary)
                        .padding(.top, 6)
                    ForEach(NotificationKind.allCases.filter { $0.group == group }) { kind in
                        NotificationKindRow(kind: kind) { options(for: kind) }
                    }
                }
            }
        }
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func options(for kind: NotificationKind) -> some View {
        switch kind {
        case .volatility:
            Stepper(value: $volatilityThreshold, in: 0.5...10, step: 0.5) {
                Text("Threshold: ±\(volatilityThreshold.formatted(.number.precision(.fractionLength(1))))% in a day")
            }
        case .concentration:
            Stepper(value: $concentrationThreshold, in: 5...60, step: 5) {
                Text("Alert above \(Int(concentrationThreshold))% of the portfolio")
            }
        case .weeklyRecap:
            HStack {
                weekdayPicker($recapWeekday)
                hourPicker($recapHour)
            }
        case .dividendOutlook:
            HStack {
                Picker("Day", selection: $outlookDay) {
                    ForEach(1...28, id: \.self) { Text("Day \($0)").tag($0) }
                }.frame(width: 130)
                hourPicker($outlookHour)
            }
        case .dividendsThisWeek:
            HStack {
                weekdayPicker($divWeekWeekday)
                hourPicker($divWeekHour)
            }
        case .calendarEvents:
            HStack {
                Picker("Remind", selection: $calendarLeadDays) {
                    Text("Same day").tag(0)
                    Text("1 day before").tag(1)
                    Text("2 days before").tag(2)
                    Text("1 week before").tag(7)
                }.frame(width: 200)
                hourPicker($calendarHour, label: "Default time")
            }
        case .exDividendTomorrow:
            hourPicker($exDivHour, label: "The day before at")
        case .thesisReview:
            Stepper(value: $thesisReviewDays, in: 7...180, step: 7) {
                Text("After \(thesisReviewDays) days without a note")
            }
        default:
            EmptyView()
        }
    }

    private func weekdayPicker(_ binding: Binding<Int>) -> some View {
        Picker("Day", selection: binding) {
            ForEach(1...7, id: \.self) { Text(Calendar.current.weekdaySymbols[$0 - 1]).tag($0) }
        }.frame(width: 170)
    }

    private func hourPicker(_ binding: Binding<Int>, label: String = "At") -> some View {
        Picker(label, selection: binding) {
            ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
        }.frame(width: 170)
    }
}

private struct NotificationKindRow<Options: View>: View {
    let kind: NotificationKind
    @ViewBuilder let options: () -> Options
    @AppStorage private var enabled: Bool

    init(kind: NotificationKind, @ViewBuilder options: @escaping () -> Options) {
        self.kind = kind
        self.options = options
        self._enabled = AppStorage(wrappedValue: true, kind.enabledKey)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: $enabled) {
                HStack(spacing: 10) {
                    Image(systemName: kind.icon)
                        .foregroundColor(.accentColor)
                        .frame(width: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(kind.title)
                        Text(kind.detail).font(.caption).foregroundColor(.secondary)
                    }
                }
            }
            if enabled {
                options()
                    .padding(.leading, 30)
                    .controlSize(.small)
            }
        }
        .padding(.vertical, 2)
    }
}

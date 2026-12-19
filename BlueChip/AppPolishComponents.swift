import SwiftUI
import AppKit

// =========================================================================
// FINITIONS : "Last updated", états vides, badge de variation du jour
// =========================================================================

/// Indicateur de fraîcheur des cours dans la barre d'outils
struct LastUpdatedLabel: View {
    let date: Date?
    let isLoading: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            HStack(spacing: 6) {
                if isLoading {
                    ProgressView().controlSize(.mini)
                    Text("Updating…")
                } else {
                    Circle().fill(color(now: context.date)).frame(width: 7, height: 7)
                    Text(label(now: context.date))
                }
            }
            .font(.caption)
            .foregroundColor(.secondary)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill(Color(NSColor.controlBackgroundColor)))
            .help(date.map { "Prices last refreshed on \($0.formatted(date: .abbreviated, time: .standard))" } ?? "Prices not refreshed yet")
        }
    }

    private func label(now: Date) -> String {
        guard let date else { return "Not updated yet" }
        if now.timeIntervalSince(date) < 60 { return "Updated just now" }
        return "Updated " + date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
    }

    private func color(now: Date) -> Color {
        guard let date else { return .gray }
        let age = now.timeIntervalSince(date)
        return age < 15 * 60 ? .green : (age < 60 * 60 ? .orange : .red)
    }
}

/// État vide affiché sur les pages qui ont besoin d'au moins une position
struct EmptyPortfolioView: View {
    let tab: AppTab

    static let tabsNeedingPositions: Set<AppTab> = [.composition, .fundamentals, .dividends, .valuation, .projection, .simulation, .exposure]

    private var icon: String {
        switch tab {
        case .dividends: return "banknote"
        case .fundamentals: return "checklist"
        case .valuation: return "scope"
        case .projection: return "chart.line.uptrend.xyaxis"
        case .simulation: return "slider.horizontal.3"
        case .exposure: return "globe.europe.africa"
        default: return "chart.pie"
        }
    }

    private var message: String {
        switch tab {
        case .dividends: return "Add a position to track the dividends it pays you, month by month."
        case .fundamentals: return "Add a position to score its fundamentals against your quality criteria."
        case .valuation: return "Add a position to compare its price with its fair value."
        case .projection: return "Add a position to project your portfolio and dividends over the years."
        case .simulation: return "Add a position to simulate trades without touching your real portfolio."
        case .exposure: return "Add a position to see where your companies make their revenue."
        default: return "Add your first position to see your allocation, performance and income here."
        }
    }

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [.blue.opacity(0.15), .purple.opacity(0.15)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 110, height: 110)
                Image(systemName: icon)
                    .font(.system(size: 44, weight: .medium))
                    .foregroundStyle(LinearGradient(colors: [.blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            Text("Your portfolio is empty")
                .font(.system(size: 26, weight: .bold, design: .rounded))
            Text(message)
                .font(.body).foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            HStack(spacing: 12) {
                Button {
                    NotificationCenter.default.post(name: NSNotification.Name("OpenAddPosition"), object: nil)
                } label: {
                    Label("Add your first position", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button {
                    NotificationCenter.default.post(name: NSNotification.Name("OpenSettings"), object: nil)
                } label: {
                    Label("Restore a backup", systemImage: "arrow.down.doc")
                }
                .controlSize(.large)

                Button {
                    NotificationCenter.default.post(name: NSNotification.Name("OpenTutorial"), object: nil)
                } label: {
                    Label("Tutorial", systemImage: "questionmark.circle")
                }
                .controlSize(.large)
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }
}

/// Petit badge "+1,2 % today" (vert/rouge) pour les cases du header et la barre des menus
struct DailyChangeBadge: View {
    let value: Double
    let percent: Double
    let currency: String
    var showValue: Bool = true
    var privacyMode: Bool = false

    var body: some View {
        let color: Color = value >= 0 ? .green : .red
        HStack(spacing: 3) {
            Image(systemName: value >= 0 ? "arrow.up.right" : "arrow.down.right").font(.caption2.weight(.bold))
            Text(percent.formatted(.percent.precision(.fractionLength(2)).sign(strategy: .always())))
            if showValue {
                Text("(" + value.formatted(.currency(code: currency).precision(.fractionLength(0)).sign(strategy: .always())) + ")")
            }
            Text("today").foregroundColor(.secondary)
        }
        .font(.caption.monospacedDigit()).fontWeight(.semibold)
        .foregroundColor(color)
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(Capsule().fill(color.opacity(0.1)))
        .blur(radius: privacyMode ? 6 : 0)
    }
}

// MARK: - Couleur "Cash" lisible en mode clair comme en mode sombre
extension Color {
    static let cashColor = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.76, green: 0.84, blue: 0.18, alpha: 1)
            : NSColor(red: 0.55, green: 0.66, blue: 0.08, alpha: 1)
    })
}

// MARK: - Logs de debug (silencieux dans la version Release distribuée)
nonisolated func debugLog(_ message: @autoclosure () -> String) {
    #if DEBUG
    print(message())
    #endif
}

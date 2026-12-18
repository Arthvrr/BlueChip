import SwiftUI

// =========================================================================
// GOAL ZOOM
// Clic sur une barre d'objectif -> popover : progression en grand, explication,
// détail, et édition du type d'objectif + de la cible.
// =========================================================================

enum GoalValueKind {
    case currency, percent, count
}

/// Décrit un type d'objectif pour le popover.
struct GoalTypeInfo {
    let kind: GoalValueKind
    let explanation: String
    /// true pour un plafond (ex : frais max, ratio de dette) : rester en dessous est le but.
    var isLimit: Bool = false
}

struct GoalZoomView<Goal: Hashable & RawRepresentable>: View where Goal.RawValue == String {
    @Environment(\.dismiss) private var dismiss
    let options: [Goal]
    @Binding var type: Goal
    @Binding var target: Double
    let currencyCode: String
    let currencySymbol: String
    let valueFor: @MainActor (Goal) -> Double
    let infoFor: @MainActor (Goal) -> GoalTypeInfo
    @Binding var privacyMode: Bool

    @State private var draftType: Goal? = nil
    @State private var draftTarget: Double = 0

    private var shownType: Goal { draftType ?? type }
    private var info: GoalTypeInfo { infoFor(shownType) }
    private var current: Double { valueFor(shownType) }
    private var progress: Double { draftTarget > 0 ? min(max(current / draftTarget, 0), 1) : 0 }
    private var rawRatio: Double { draftTarget > 0 ? current / draftTarget : 0 }
    private var isReached: Bool { info.isLimit ? current <= draftTarget : current >= draftTarget }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            progressBar
            Text(info.explanation)
                .font(.callout).foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            detailsSection
            editorSection
        }
        .padding(18)
        .frame(width: 380)
        .onAppear { draftType = type; draftTarget = target }
    }

    private func label(_ goal: Goal) -> String {
        goal.rawValue.replacingOccurrences(of: "€", with: currencySymbol)
    }

    private func format(_ v: Double, signed: Bool = false) -> String {
        switch info.kind {
        case .currency: return hzMoney(v, currencyCode, signed: signed)
        case .percent:  return hzPct(v / 100, signed: signed)
        case .count:    return (signed && v > 0 ? "+" : "") + Int(v.rounded()).formatted()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(label(shownType)) Goal").font(.subheadline).foregroundColor(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(format(current))
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundColor(isReached ? .green : .primary)
                Text("/ " + format(draftTarget))
                    .font(.title3).foregroundColor(.secondary)
            }
            .lineLimit(1).minimumScaleFactor(0.5)
            .blur(radius: privacyMode ? 10 : 0)
        }
    }

    private var progressBar: some View {
        VStack(alignment: .trailing, spacing: 4) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6).fill(Color(NSColor.windowBackgroundColor)).frame(height: 10)
                    RoundedRectangle(cornerRadius: 6)
                        .fill(LinearGradient(colors: [.blue, .purple], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(0, geo.size.width * CGFloat(progress)), height: 10)
                        .animation(.spring(), value: progress)
                }
            }
            .frame(height: 10)
            Text(hzPct(rawRatio, decimals: 1) + (info.isLimit ? " of limit used" : " reached"))
                .font(.caption).foregroundColor(.secondary)
                .blur(radius: privacyMode ? 6 : 0)
        }
    }

    private var detailsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            Text("Calculation").font(.caption).fontWeight(.semibold).foregroundColor(.secondary)
            detailRow("Current", format(current))
            detailRow(info.isLimit ? "Limit" : "Target", format(draftTarget))
            if info.isLimit {
                detailRow(isReached ? "Room left" : "Over the limit by", format(abs(draftTarget - current)), bold: true)
            } else {
                detailRow(isReached ? "Exceeded by" : "Remaining", format(abs(draftTarget - current)), bold: true)
            }
        }
    }

    private func detailRow(_ label: String, _ value: String, bold: Bool = false) -> some View {
        HStack {
            Text(label).font(.callout)
            Spacer()
            Text(value).font(.callout.monospacedDigit()).fontWeight(bold ? .bold : .regular)
                .blur(radius: privacyMode ? 6 : 0)
        }
        .padding(.top, bold ? 4 : 0)
    }

    private var unitSuffix: String {
        switch info.kind {
        case .currency: return currencySymbol
        case .percent:  return "%"
        case .count:    return ""
        }
    }

    private var editorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            Text("Edit Goal").font(.caption).fontWeight(.semibold).foregroundColor(.secondary)
            Picker("Type", selection: Binding(get: { shownType }, set: { draftType = $0 })) {
                ForEach(options, id: \.self) { Text(label($0)).tag($0) }
            }
            .pickerStyle(.menu)
            HStack {
                Text(info.isLimit ? "Limit" : "Target")
                TextField("0", value: $draftTarget, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .onSubmit(save)
                if !unitSuffix.isEmpty { Text(unitSuffix).foregroundColor(.secondary) }
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private func save() {
        type = shownType
        target = draftTarget
        dismiss()
    }
}

private struct GoalZoomModifier<Goal: Hashable & RawRepresentable>: ViewModifier where Goal.RawValue == String {
    let options: [Goal]
    @Binding var type: Goal
    @Binding var target: Double
    let currencyCode: String
    let valueFor: @MainActor (Goal) -> Double
    let infoFor: @MainActor (Goal) -> GoalTypeInfo
    @Binding var privacyMode: Bool

    @State private var isPresented = false
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.accentColor.opacity(isHovering ? 0.35 : 0), lineWidth: 1)
            )
            .onHover { isHovering = $0 }
            .onTapGesture { isPresented = true }
            .popover(isPresented: $isPresented, arrowEdge: .bottom) {
                GoalZoomView(options: options, type: $type, target: $target,
                             currencyCode: currencyCode,
                             currencySymbol: AppCurrency(rawValue: currencyCode)?.symbol ?? "€",
                             valueFor: valueFor, infoFor: infoFor, privacyMode: $privacyMode)
            }
    }
}

extension View {
    /// Rend une barre d'objectif cliquable : popover avec progression, explication et édition (type + cible).
    func goalZoom<Goal: Hashable & RawRepresentable>(options: [Goal],
                                                     type: Binding<Goal>,
                                                     target: Binding<Double>,
                                                     currencyCode: String,
                                                     valueFor: @escaping @MainActor (Goal) -> Double,
                                                     infoFor: @escaping @MainActor (Goal) -> GoalTypeInfo,
                                                     privacyMode: Binding<Bool>) -> some View where Goal.RawValue == String {
        modifier(GoalZoomModifier(options: options, type: type, target: target, currencyCode: currencyCode,
                                  valueFor: valueFor, infoFor: infoFor, privacyMode: privacyMode))
    }
}

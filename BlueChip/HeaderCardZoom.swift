import SwiftUI
import AppKit

// =========================================================================
// HEADER CARD ZOOM
// Clic sur une case du header -> popover avec la valeur en grand,
// une phrase d'explication, le détail du calcul et (optionnel) un éditeur.
// =========================================================================

struct HeaderCardDetail: Identifiable {
    let id = UUID()
    let label: String
    let value: String
    var isTotal: Bool = false
}

struct HeaderCardEditor {
    let label: String
    let value: Binding<Double>
    let currencySymbol: String
}

struct HeaderCardZoomView: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let value: String
    var valueColor: Color = .primary
    let explanation: String
    let details: [HeaderCardDetail]
    let editor: HeaderCardEditor?
    @Binding var privacyMode: Bool

    @State private var draft: Double = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            Text(explanation)
                .font(.callout)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !details.isEmpty { detailsSection }
            if let editor { editorSection(editor) }
        }
        .padding(18)
        .frame(width: 340)
        .onAppear { draft = editor?.value.wrappedValue ?? 0 }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundColor(.secondary)
            Text(value)
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundColor(valueColor)
                .lineLimit(1).minimumScaleFactor(0.5)
                .blur(radius: privacyMode ? 10 : 0)
                .textSelection(.enabled)
        }
    }

    private var detailsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            Text("Calculation").font(.caption).fontWeight(.semibold).foregroundColor(.secondary)
            ForEach(details) { line in
                HStack {
                    Text(line.label).font(.callout)
                    Spacer()
                    Text(line.value)
                        .font(.callout.monospacedDigit())
                        .fontWeight(line.isTotal ? .bold : .regular)
                        .blur(radius: privacyMode ? 6 : 0)
                }
                .padding(.top, line.isTotal ? 4 : 0)
            }
        }
    }

    private func editorSection(_ editor: HeaderCardEditor) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            Text(editor.label).font(.caption).fontWeight(.semibold).foregroundColor(.secondary)
            HStack {
                TextField(editor.currencySymbol, value: $draft, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { save(editor) }
                Text(editor.currencySymbol).foregroundColor(.secondary)
                Button("Save") { save(editor) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private func save(_ editor: HeaderCardEditor) {
        editor.value.wrappedValue = draft
        dismiss()
    }
}

private struct HeaderCardZoomModifier: ViewModifier {
    let title: String
    let value: String
    let valueColor: Color
    let explanation: String
    let details: [HeaderCardDetail]
    let editor: HeaderCardEditor?
    @Binding var privacyMode: Bool

    @State private var isPresented = false
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.accentColor.opacity(isHovering ? 0.35 : 0), lineWidth: 1)
            )
            .onHover { isHovering = $0 }
            .onTapGesture { isPresented = true }
            .popover(isPresented: $isPresented, arrowEdge: .bottom) {
                HeaderCardZoomView(title: title, value: value, valueColor: valueColor,
                                   explanation: explanation, details: details,
                                   editor: editor, privacyMode: $privacyMode)
            }
            .help(editor == nil ? "Click for details" : "Click for details or to edit")
    }
}

extension View {
    /// Rend une case du header cliquable : ouvre un popover "zoom" avec explication, calcul et édition optionnelle.
    func headerCardZoom(title: String,
                        value: String,
                        valueColor: Color = .primary,
                        explanation: String,
                        details: [HeaderCardDetail] = [],
                        editor: HeaderCardEditor? = nil,
                        privacyMode: Binding<Bool>) -> some View {
        modifier(HeaderCardZoomModifier(title: title, value: value, valueColor: valueColor,
                                        explanation: explanation, details: details,
                                        editor: editor, privacyMode: privacyMode))
    }
}

// MARK: - Formatting helpers for header-card zoom details

func hzMoney(_ v: Double, _ code: String, signed: Bool = false, decimals: Int = 2) -> String {
    let f = FloatingPointFormatStyle<Double>.Currency(code: code).precision(.fractionLength(decimals))
    return signed ? v.formatted(f.sign(strategy: .always())) : v.formatted(f)
}

/// v est une fraction (0.12 = 12 %)
func hzPct(_ v: Double, signed: Bool = false, decimals: Int = 2) -> String {
    let f = FloatingPointFormatStyle<Double>.Percent().precision(.fractionLength(decimals))
    return signed ? v.formatted(f.sign(strategy: .always())) : v.formatted(f)
}

/// v est déjà en points de pourcentage (12.0 = 12 %)
func hzPoints(_ v: Double, signed: Bool = true) -> String {
    let f = FloatingPointFormatStyle<Double>().precision(.fractionLength(2))
    return (signed ? v.formatted(f.sign(strategy: .always())) : v.formatted(f)) + "%"
}

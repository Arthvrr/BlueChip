import SwiftUI

// =========================================================================
// MARK: - TYPES D'ACTIFS YAHOO (actions, ETF, fonds, crypto...)
// =========================================================================
// Tout symbole Yahoo Finance fonctionne comme une action : seul le prix est récupéré
// (API chart), quel que soit le produit. Ces aides affichent simplement le type du produit.

/// Libellé court du type renvoyé par la recherche Yahoo (champ quoteType)
func yahooAssetLabel(quoteType: String?, typeDisp: String?) -> String? {
    switch quoteType?.uppercased() {
    case "EQUITY": return "Stock"
    case "ETF": return "ETF"
    case "MUTUALFUND": return "Fund"
    case "CRYPTOCURRENCY": return "Crypto"
    case "INDEX": return "Index"
    case "FUTURE": return "Future"
    case "CURRENCY": return "Currency"
    case "MONEYMARKET": return "Money Market"
    default:
        guard let typeDisp, !typeDisp.isEmpty else { return nil }
        return typeDisp.capitalized
    }
}

/// Pastille colorée du type d'actif dans les suggestions de recherche
struct YahooAssetBadge: View {
    let label: String

    private var color: Color {
        switch label {
        case "Stock": return .blue
        case "ETF": return .green
        case "Fund", "Money Market": return .teal
        case "Crypto": return .orange
        case "Index": return .purple
        case "Future": return .brown
        case "Currency": return .indigo
        default: return .gray
        }
    }

    var body: some View {
        Text(label)
            .font(.caption2).fontWeight(.semibold)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.14)))
            .foregroundColor(color)
    }
}

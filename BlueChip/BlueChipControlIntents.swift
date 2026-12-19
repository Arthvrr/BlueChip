import AppIntents
import Foundation
import WidgetKit

// =========================================================================
// INTENTS DES BOUTONS DU CENTRE DE CONTRÔLE (+ Raccourcis)
// ⚠️ Fichier présent à l'identique dans BlueChip/ ET BlueChipWidgets/ :
//    les intents qui ouvrent l'app doivent exister dans les deux cibles.
//    Garder les deux copies identiques.
// =========================================================================

nonisolated enum BlueChipShared {
    static let appGroup = "group.com.arthur.BlueChip"
    static let privacyKey = "privacyMode"
    /// Notifications Darwin (inter-processus) : préfixées par l'App Group pour le bac à sable
    static let privacyDarwin = "group.com.arthur.BlueChip.privacy"
    static let refreshDarwin = "group.com.arthur.BlueChip.refresh"
    static let privacyControlKind = "BlueChipPrivacyControl"

    static var privacyOn: Bool { UserDefaults(suiteName: appGroup)?.bool(forKey: privacyKey) ?? false }

    static func postDarwin(_ name: String) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(name as CFString), nil, nil, true)
    }
}

/// Mode privé : active / désactive le floutage de tous les chiffres (app + widgets)
nonisolated struct SetBlueChipPrivacyIntent: SetValueIntent {
    static let title: LocalizedStringResource = "Set BlueChip Privacy Mode"
    static let description = IntentDescription("Hide or show every number in BlueChip and its widgets.")

    @Parameter(title: "Privacy mode on")
    var value: Bool

    init() {}

    func perform() async throws -> some IntentResult {
        UserDefaults(suiteName: BlueChipShared.appGroup)?.set(value, forKey: BlueChipShared.privacyKey)
        BlueChipShared.postDarwin(BlueChipShared.privacyDarwin)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// Rafraîchit les cours : les widgets rechargent Yahoo, l'app (si ouverte) met à jour ses prix
nonisolated struct RefreshBlueChipIntent: AppIntent {
    static let title: LocalizedStringResource = "Refresh BlueChip Prices"
    static let description = IntentDescription("Reloads live prices in BlueChip and its widgets.")

    init() {}

    func perform() async throws -> some IntentResult {
        BlueChipShared.postDarwin(BlueChipShared.refreshDarwin)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

nonisolated enum BlueChipQuickAction: String, AppEnum {
    case open, addPosition, addTransaction, addTodo

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "BlueChip Action"
    static let caseDisplayRepresentations: [BlueChipQuickAction: DisplayRepresentation] = [
        .open: "Open BlueChip",
        .addPosition: "Add Position",
        .addTransaction: "Add Transaction",
        .addTodo: "Add To Do"
    ]

    /// Même notification que les menus de l'app (File > Add…)
    var notificationName: String? {
        switch self {
        case .open: return nil
        case .addPosition: return "OpenAddPosition"
        case .addTransaction: return "OpenAddTransaction"
        case .addTodo: return "OpenAddTodo"
        }
    }
}

/// Ouvre BlueChip, puis éventuellement la fenêtre d'ajout demandée
nonisolated struct OpenBlueChipActionIntent: AppIntent {
    static let title: LocalizedStringResource = "Open BlueChip"
    static let description = IntentDescription("Opens BlueChip, optionally on an Add window.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Action", default: .open)
    var action: BlueChipQuickAction

    init() {}
    init(action: BlueChipQuickAction) { self.action = action }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let name = action.notificationName else { return .result() }
        // Laisse le temps à la fenêtre principale d'apparaître si l'app vient d'être lancée
        try? await Task.sleep(for: .seconds(1))
        NotificationCenter.default.post(name: Notification.Name(name), object: nil)
        return .result()
    }
}

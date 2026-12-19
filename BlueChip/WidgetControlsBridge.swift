import AppKit
import Combine
import WidgetKit

// =========================================================================
// PONT CENTRE DE CONTRÔLE -> APP
// - Mode privé partagé : UserDefaults standard ("privacyMode", @AppStorage) <-> App Group.
//   Le bouton du Centre de contrôle écrit dans l'App Group puis prévient l'app (notification Darwin).
// - Bouton "Refresh Prices" : l'app rafraîchit ses cours si elle est ouverte.
// =========================================================================

/// Relais des notifications Darwin vers NotificationCenter (le callback C ne peut rien capturer)
nonisolated private func blueChipDarwinCallback(_ center: CFNotificationCenter?, _ observer: UnsafeMutableRawPointer?,
                                    _ name: CFNotificationName?, _ object: UnsafeRawPointer?, _ userInfo: CFDictionary?) {
    guard let raw = name?.rawValue as String? else { return }
    DispatchQueue.main.async {
        NotificationCenter.default.post(name: Notification.Name("BlueChipDarwin.\(raw)"), object: nil)
    }
}

final class WidgetControlsBridge {
    static let shared = WidgetControlsBridge()

    private var observers: [NSObjectProtocol] = []
    private weak var viewModel: PortfolioViewModel?
    private var lastPrivacy: Bool? = nil
    private let group = UserDefaults(suiteName: BlueChipShared.appGroup)

    func start(viewModel: PortfolioViewModel) {
        guard observers.isEmpty else { return }
        self.viewModel = viewModel

        // Au lancement : l'état choisi depuis le Centre de contrôle (app fermée) l'emporte
        if let shared = group?.object(forKey: BlueChipShared.privacyKey) as? Bool {
            UserDefaults.standard.set(shared, forKey: BlueChipShared.privacyKey)
        }
        mirrorPrivacyIfNeeded()

        let darwin = CFNotificationCenterGetDarwinNotifyCenter()
        for name in [BlueChipShared.privacyDarwin, BlueChipShared.refreshDarwin] {
            CFNotificationCenterAddObserver(darwin, nil, blueChipDarwinCallback, name as CFString, nil, .deliverImmediately)
        }

        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: Notification.Name("BlueChipDarwin.\(BlueChipShared.privacyDarwin)"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { WidgetControlsBridge.shared.adoptSharedPrivacy() }
        })
        observers.append(nc.addObserver(forName: Notification.Name("BlueChipDarwin.\(BlueChipShared.refreshDarwin)"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                guard let vm = WidgetControlsBridge.shared.viewModel else { return }
                Task { await vm.refreshPrices() }
            }
        })
        // Mode privé changé dans l'app (bouton œil, menu, démarrage forcé) -> App Group + Centre de contrôle
        observers.append(nc.addObserver(forName: UserDefaults.didChangeNotification, object: UserDefaults.standard, queue: .main) { _ in
            MainActor.assumeIsolated { WidgetControlsBridge.shared.mirrorPrivacyIfNeeded() }
        })
    }

    /// Le Centre de contrôle a changé le mode privé : on l'applique à l'app (@AppStorage suit)
    private func adoptSharedPrivacy() {
        let shared = UserDefaults(suiteName: BlueChipShared.appGroup)?.bool(forKey: BlueChipShared.privacyKey) ?? false
        if UserDefaults.standard.bool(forKey: BlueChipShared.privacyKey) != shared {
            UserDefaults.standard.set(shared, forKey: BlueChipShared.privacyKey)
        }
        lastPrivacy = shared
        if let vm = viewModel { WidgetBridge.shared.update(viewModel: vm) }
    }

    private func mirrorPrivacyIfNeeded() {
        let current = UserDefaults.standard.bool(forKey: BlueChipShared.privacyKey)
        guard current != lastPrivacy else { return }
        lastPrivacy = current
        group?.set(current, forKey: BlueChipShared.privacyKey)
        ControlCenter.shared.reloadControls(ofKind: BlueChipShared.privacyControlKind)
        WidgetCenter.shared.reloadAllTimelines()
    }
}

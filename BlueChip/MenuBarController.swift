import SwiftUI
import Combine
import SwiftData
import AppKit

// =========================================================================
// MARK: - APP DELEGATE (Barre des menus native, sans activer l'app)
// =========================================================================
// MenuBarExtra(.window) active toute l'app à chaque ouverture : la fenêtre principale
// revient au premier plan et une app cachée (Cmd+H) est ré-affichée.
// Ici on utilise un NSStatusItem + un NSPanel "nonactivating" : le panneau reçoit
// les clics sans activer BlueChip, la fenêtre principale ne bouge pas.

final class AppDelegate: NSObject, NSApplicationDelegate {
    
    // L'unique ViewModel partagé entre la fenêtre principale et la barre des menus
    let viewModel = PortfolioViewModel()
    
    private var menuBarController: MenuBarController?
    
    func applicationWillFinishLaunching(_ notification: Notification) {
        // Le délégué des notifications doit exister avant la fin du lancement
        // pour recevoir le clic qui a éventuellement lancé l'app.
        _ = NotificationManager.shared
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Journal de diagnostic (blocages du fil principal, changements de Space) : Help > Show Diagnostics Log
        Diagnostics.shared.start()
        menuBarController = MenuBarController(viewModel: viewModel)
        viewModel.startPeriodicNotifications()
        // Widgets : l'app partage un instantané de ses données (App Group) à chaque changement
        WidgetBridge.shared.start(viewModel: viewModel)
        // Boutons du Centre de contrôle (mode privé partagé, rafraîchissement des cours)
        WidgetControlsBridge.shared.start(viewModel: viewModel)
        // Outils d'Apple Intelligence (calendrier) : accès aux données de l'app
        AppleIntelligenceService.viewModel = viewModel
        // Portefeuilles multiples : le ViewModel est rechargé à chaque changement de portefeuille
        PortfolioStore.shared.viewModel = viewModel
    }
    
    // Retour dans l'app (Cmd+Tab...) : ré-affiche les fenêtres retirées pour le panneau
    func applicationDidBecomeActive(_ notification: Notification) {
        menuBarController?.restoreMainWindowsIfNeeded()
    }
    
    // Clic sur l'icône du Dock : on ré-affiche les fenêtres éventuellement masquées par la barre des menus
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        menuBarController?.restoreMainWindows()
        return true
    }
}

/// Contenu du panneau de la barre des menus, branché sur la base du portefeuille actif
struct MenuBarRootView: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @ObservedObject private var portfolioStore = PortfolioStore.shared

    var body: some View {
        MenuBarDashboardView(viewModel: viewModel)
            .id(portfolioStore.activeID)
            .modelContainer(portfolioStore.container)
    }
}

// =========================================================================
// MARK: - PANNEAU NON ACTIVANT
// =========================================================================

final class MenuBarPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    
    override func cancelOperation(_ sender: Any?) { // Touche Échap
        orderOut(nil)
    }
}

// =========================================================================
// MARK: - CONTRÔLEUR DE LA BARRE DES MENUS
// =========================================================================

final class MenuBarController: NSObject {
    
    static let closePanelNotification = NSNotification.Name("CloseMenuBarPanel")
    static let openMainAppNotification = NSNotification.Name("OpenMainAppFromMenuBar")
    
    private let viewModel: PortfolioViewModel
    private let statusItem: NSStatusItem
    private let panel: MenuBarPanel
    
    private var globalClickMonitor: Any?
    private var localClickMonitor: Any?
    
    // Fenêtres principales retirées de l'écran pour ouvrir le panneau alors que l'app était cachée (Cmd+H)
    private var windowsHiddenForPanel: [NSWindow] = []
    
    init(viewModel: PortfolioViewModel) {
        self.viewModel = viewModel
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.panel = MenuBarPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 480),
            styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless],
            backing: .buffered,
            defer: true
        )
        super.init()
        
        configureStatusItem()
        configurePanel()
        
        NotificationCenter.default.addObserver(self, selector: #selector(closePanelFromNotification), name: Self.closePanelNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(openMainApp), name: Self.openMainAppNotification, object: nil)
        // Changement de Space (swipe à 3 doigts, Mission Control) : on ferme le panneau et on remet
        // les fenêtres retirées, sinon le Space de BlueChip peut rester noir.
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(activeSpaceDidChange), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    }

    /// Fenêtre en plein écran ou en Split View (tuile) : sa taille couvre tout l'écran.
    private static func isTiled(_ window: NSWindow) -> Bool {
        guard let screen = window.screen else { return false }
        return window.frame.height >= screen.frame.height - 1
    }

    @objc private func activeSpaceDidChange() {
        Diagnostics.shared.log("MenuBar: space changed • panel visible: \(panel.isVisible) • hidden windows: \(windowsHiddenForPanel.count)")
        if panel.isVisible { closePanel() }
        guard !windowsHiddenForPanel.isEmpty else { return }
        // On remet les fenêtres à leur place sans activer l'app, puis on recache l'app si elle l'était.
        let windows = windowsHiddenForPanel
        windowsHiddenForPanel.removeAll()
        windows.forEach { $0.orderBack(nil) }
        // Ne jamais appeler NSApp.hide ici : si on arrive sur le Space plein écran de BlueChip,
        // cacher l'app pendant la transition laisse ce Space noir.
    }
    
    private func configureStatusItem() {
        guard let button = statusItem.button else { return }
        let image = NSImage(named: "MenuBarIcon")
        image?.isTemplate = true
        image?.size = NSSize(width: 22, height: 22) // taille d'origine (celle du MenuBarExtra)
        button.image = image
        button.toolTip = "BlueChip"
        button.target = self
        button.action = #selector(togglePanel)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }
    
    private func configurePanel() {
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        // Le panneau reste affichable quand l'app est cachée (Cmd+H), comme l'icône de la barre des menus :
        // plus besoin de démasquer l'app ni de retirer ses fenêtres (cause des écrans noirs).
        panel.canHide = false
        panel.isReleasedWhenClosed = false
        panel.isMovable = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        
        // Fond "vibrancy" façon menu macOS, avec coins arrondis
        let visualEffect = NSVisualEffectView()
        visualEffect.material = .popover
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = 10
        visualEffect.layer?.masksToBounds = true
        
        let hosting = NSHostingView(rootView:
            MenuBarRootView(viewModel: viewModel)
        )
        hosting.translatesAutoresizingMaskIntoConstraints = false
        visualEffect.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: visualEffect.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: visualEffect.bottomAnchor)
        ])
        panel.contentView = visualEffect
    }
    
    // MARK: - Ouverture / Fermeture
    
    @objc private func togglePanel() {
        panel.isVisible ? closePanel() : showPanel()
    }
    
    private func showPanel() {
        // Si la fenêtre principale n'a jamais été ouverte, on charge les données pour le panneau
        if viewModel.modelContext == nil {
            viewModel.fetchData(context: BlueChipApp.sharedModelContainer.mainContext)
        }
        
        // App cachée avec Cmd+H : le panneau (canHide = false) s'affiche seul, sans démasquer l'app.
        // On ne touche JAMAIS aux fenêtres principales (plein écran, Split View, autres Spaces) :
        // c'est ce qui provoquait l'écran noir lors des swipes à 3 doigts.

        // Courbe du jour + indices (rechargés au plus toutes les 3 minutes)
        Task { await MenuIntradayStore.shared.refresh(viewModel: viewModel) }

        Diagnostics.shared.log("MenuBar: panel shown")
        positionPanel()
        panel.orderFrontRegardless()
        panel.makeKey()
        startClickMonitors()
    }
    
    private func closePanel() {
        panel.orderOut(nil)
        stopClickMonitors()
    }
    
    @objc private func closePanelFromNotification() { closePanel() }
    
    private func positionPanel() {
        guard let button = statusItem.button, let buttonWindow = button.window else { return }
        let buttonRect = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let size = panel.contentView?.fittingSize ?? panel.frame.size
        let panelSize = NSSize(width: max(size.width, 320), height: max(size.height, 200))
        
        var x = buttonRect.midX - panelSize.width / 2
        if let screen = buttonWindow.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            x = min(max(x, visible.minX + 8), visible.maxX - panelSize.width - 8)
        }
        let y = buttonRect.minY - panelSize.height - 4
        panel.setFrame(NSRect(x: x, y: y, width: panelSize.width, height: panelSize.height), display: true)
    }
    
    // Ferme le panneau dès qu'on clique ailleurs (autre app ou fenêtre BlueChip)
    private func startClickMonitors() {
        stopClickMonitors()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.closePanel()
        }
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self else { return event }
            if event.window !== self.panel && event.window !== self.statusItem.button?.window {
                self.closePanel()
            }
            return event
        }
    }
    
    private func stopClickMonitors() {
        if let monitor = globalClickMonitor { NSEvent.removeMonitor(monitor); globalClickMonitor = nil }
        if let monitor = localClickMonitor { NSEvent.removeMonitor(monitor); localClickMonitor = nil }
    }
    
    // MARK: - Ouvrir l'app complète (bouton "Open BlueChip Full App" / "Unlock")
    
    @objc func openMainApp() {
        closePanel()
        restoreMainWindows()
        NSApp.activate(ignoringOtherApps: true)
        if !NSApp.windows.contains(where: { $0 !== panel && $0.canBecomeMain && $0.isVisible }) {
            NSApp.sendAction(#selector(NSWindowController.showWindow(_:)), to: nil, from: nil)
        }
    }
    
    /// Appelé quand l'app redevient active (Cmd+Tab, Dock...) : on remet les fenêtres retirées pour le panneau.
    func restoreMainWindowsIfNeeded() {
        guard !windowsHiddenForPanel.isEmpty, !panel.isVisible else { return }
        restoreMainWindows()
    }
    
    func restoreMainWindows() {
        windowsHiddenForPanel.forEach { $0.makeKeyAndOrderFront(nil) }
        windowsHiddenForPanel.removeAll()
    }
}

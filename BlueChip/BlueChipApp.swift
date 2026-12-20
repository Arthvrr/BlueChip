import SwiftUI
import Combine
import SwiftData
import CoreSpotlight

@main
struct BlueChipApp: App {
    
    // 1. L'UNIQUE CERVEAU 🧠 : le ViewModel est détenu par l'AppDelegate,
    // qui gère aussi la barre des menus (NSStatusItem + panneau non activant)
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private var sharedViewModel: PortfolioViewModel { appDelegate.viewModel }
    
    // Base SwiftData du portefeuille actif (chaque portefeuille a la sienne, voir PortfolioStore)
    @ObservedObject private var portfolioStore = PortfolioStore.shared
    static var sharedModelContainer: ModelContainer { PortfolioStore.shared.container }
    
    // SUPPRIMÉ : Le menuViewModel séparé qui causait la désynchronisation
    
    var body: some Scene {
        WindowGroup {
            // On passe notre unique cerveau à la vue principale
            ContentView(viewModel: sharedViewModel)
                // Changement de portefeuille : toute l'interface est reconstruite sur la nouvelle base
                .id(portfolioStore.activeID)
                .modelContainer(portfolioStore.container)
                .onAppear {
                    NotificationManager.shared.requestAuthorization()
                }
                // GESTION DU CLIC SPOTLIGHT
                .onContinueUserActivity(CSSearchableItemActionType) { userActivity in
                    if let uniqueIdentifier = userActivity.userInfo?[CSSearchableItemActivityIdentifier] as? String {
                        
                        NSApp.activate(ignoringOtherApps: true)
                        if NSApp.windows.isEmpty {
                            NSApp.sendAction(Selector(("showWindow:")), to: nil, from: nil)
                        }
                        
                        if uniqueIdentifier == "action_add_transaction" {
                            NotificationCenter.default.post(name: NSNotification.Name("OpenAddTransaction"), object: nil)
                        } else if uniqueIdentifier == "action_add_position" {
                            NotificationCenter.default.post(name: NSNotification.Name("OpenAddPosition"), object: nil)
                        } else if uniqueIdentifier == "action_add_event" {
                            NotificationCenter.default.post(name: NSNotification.Name("OpenAddEvent"), object: nil)
                        } else if uniqueIdentifier == "action_add_todo" {
                            NotificationCenter.default.post(name: NSNotification.Name("OpenAddTodo"), object: nil)
                        }
                        else if uniqueIdentifier.starts(with: "page_") {
                            NotificationCenter.default.post(name: NSNotification.Name("NavigateToSpotlightPage"), object: uniqueIdentifier)
                        }
                        else if uniqueIdentifier.starts(with: "position_") {
                            let idString = uniqueIdentifier.replacingOccurrences(of: "position_", with: "")
                            NotificationCenter.default.post(name: NSNotification.Name("OpenPositionFromSpotlight"), object: idString)
                        }
                        else if uniqueIdentifier.starts(with: "watchlist_") {
                            NotificationCenter.default.post(name: NSNotification.Name("NavigateToSpotlightPage"), object: "page_watchlist")
                            let idString = uniqueIdentifier.replacingOccurrences(of: "watchlist_", with: "")
                            NotificationCenter.default.post(name: NSNotification.Name("OpenPositionFromSpotlight"), object: idString)
                        }
                        else if uniqueIdentifier.starts(with: "event_") {
                            NotificationCenter.default.post(name: NSNotification.Name("NavigateToSpotlightPage"), object: "page_calendar")
                        }
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About BlueChip") {
                    NotificationCenter.default.post(name: NSNotification.Name("OpenAbout"), object: nil)
                }
            }
            
            CommandGroup(replacing: .appSettings) {
                Button("Preferences...") {
                    NotificationCenter.default.post(name: NSNotification.Name("OpenSettings"), object: nil)
                }
                .keyboardShortcut(",", modifiers: .command)
                
                Divider()
                
                Button("Lock Application") {
                    NotificationCenter.default.post(name: NSNotification.Name("LockApp"), object: nil)
                }
                .keyboardShortcut("l", modifiers: .command)
            }
            
            CommandGroup(replacing: .newItem) {
                Button("Add Position...") {
                    NotificationCenter.default.post(name: NSNotification.Name("OpenAddPosition"), object: nil)
                }
                .keyboardShortcut("n", modifiers: .command)
                
                Button("Add Transaction...") {
                    NotificationCenter.default.post(name: NSNotification.Name("OpenAddTransaction"), object: nil)
                }
                .keyboardShortcut("t", modifiers: .command)
                
                Button("Add Calendar Event...") {
                    NotificationCenter.default.post(name: NSNotification.Name("OpenAddEvent"), object: nil)
                }
                .keyboardShortcut("e", modifiers: .command)
                
                Button("Add Thesis Log...") {
                    NotificationCenter.default.post(name: NSNotification.Name("OpenAddThesisLog"), object: nil)
                }
                .keyboardShortcut("b", modifiers: .command)

                Button("Add To Do...") {
                    NotificationCenter.default.post(name: NSNotification.Name("OpenAddTodo"), object: nil)
                }
                .keyboardShortcut("d", modifiers: .command)
            }
            
            CommandMenu("Portfolio") {
                ForEach(portfolioStore.portfolios) { p in
                    Button(p.id == portfolioStore.activeID ? "✓ \(p.name)" : p.name) {
                        portfolioStore.switchTo(p.id)
                    }
                }
                Divider()
                Button("All Portfolios Overview") {
                    NotificationCenter.default.post(name: PortfolioSwitcherButton.openAllNotification, object: nil)
                }
                .keyboardShortcut("p", modifiers: [.command, .option])
                Button("New or Manage Portfolios...") {
                    NotificationCenter.default.post(name: PortfolioSwitcherButton.openManagerNotification, object: nil)
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            }

            CommandMenu("Tools") {
                Button("Global Search") {
                    NotificationCenter.default.post(name: NSNotification.Name("GlobalSearch"), object: nil)
                }
                .keyboardShortcut("f", modifiers: .command)
                
                Button("AI Copilot Insights") {
                    NotificationCenter.default.post(name: NSNotification.Name("OpenAICopilot"), object: nil)
                }
                .keyboardShortcut("i", modifiers: .command)
                
                Divider()
                
                Button("Refresh Prices & FX") {
                    NotificationCenter.default.post(name: NSNotification.Name("RefreshPrices"), object: nil)
                }
                .keyboardShortcut("r", modifiers: .command)
                
                Button("Toggle Privacy Mode") {
                    NotificationCenter.default.post(name: NSNotification.Name("TogglePrivacy"), object: nil)
                }
                .keyboardShortcut("k", modifiers: .command)
                
                Divider()
                
                Button("Next Tab") {
                    NotificationCenter.default.post(name: NSNotification.Name("NextTab"), object: nil)
                }
                .keyboardShortcut(.tab, modifiers: .control)
                
                Button("Previous Tab") {
                    NotificationCenter.default.post(name: NSNotification.Name("PrevTab"), object: nil)
                }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
                
                Button("Toggle Full Screen") {
                    NotificationCenter.default.post(name: NSNotification.Name("ToggleFullScreen"), object: nil)
                }
                .keyboardShortcut("f", modifiers: [.command, .control])
            }
            
            CommandGroup(replacing: .help) {
                Button("Page Tutorial") {
                    NotificationCenter.default.post(name: NSNotification.Name("OpenTutorial"), object: nil)
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])
                
                Button("Keyboard Shortcuts") {
                    NotificationCenter.default.post(name: NSNotification.Name("OpenCheatSheet"), object: nil)
                }
                .keyboardShortcut("/", modifiers: .command)

                Divider()
                Button("Show Diagnostics Log") {
                    Diagnostics.shared.revealLog()
                }
            }
        }
        
        // 4. BARRE DES MENUS : gérée par MenuBarController (voir MenuBarController.swift)
        // MenuBarExtra(.window) activait toute l'app à chaque clic sur l'icône.
    }
}

import SwiftUI
import SwiftData
import Combine
import LocalAuthentication

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @ObservedObject var viewModel: PortfolioViewModel
    
    @State private var selectedTab: AppTab = .overview
    @State private var showAddSheet = false
    @State private var showAddTodo = false
    
    @State private var showGlobalSearch = false
    @ObservedObject private var stockRouter = StockDetailRouter.shared
    
    // Variables persistantes
    @AppStorage("privacyMode") private var privacyMode = false
    @AppStorage("appTheme") private var appTheme: AppTheme = .system
    @AppStorage("forcePrivacyOnStartup") private var forcePrivacyOnStartup: Bool = false
    @AppStorage("requireAuthOnStartup") private var requireAuthOnStartup: Bool = false
        
    @State private var showAddTransaction = false
    @State private var showAddEvent = false
    @State private var showAddThesisLog = false
    @State private var showCheatSheet = false
    @State private var showAbout = false
    @State private var showTutorial = false
    
    @State private var showAICopilot = false
    
    @State private var resumeAIChat = false


    var body: some View {
        Group {
            // SI L'APP EST VERROUILLÉE
            if requireAuthOnStartup && !viewModel.isUnlocked {
                VStack(spacing: 24) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 80))
                        .foregroundColor(.blue)
                    
                    Text("BlueChip is Locked")
                        .font(.largeTitle)
                        .fontWeight(.bold)
                    
                    Text("Authentication is required to view your portfolio.")
                        .foregroundColor(.secondary)
                    
                    Button("Unlock Portfolio") {
                        authenticate()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.top, 10)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(NSColor.windowBackgroundColor))
                .onAppear { authenticate() }
            }
            // SI L'APP EST DÉVERROUILLÉE (OU SI PAS DE SÉCURITÉ)
            else {
                mainAppView
            }
        }
        .preferredColorScheme(appTheme.colorScheme)
        .onAppear {
            if forcePrivacyOnStartup { privacyMode = true }
            viewModel.initializeData(context: context)
        }
    }
    
    // ==========================================
    // LOGIQUE D'AUTHENTIFICATION (TOUCH ID)
    // ==========================================
    func authenticate() {
        let context = LAContext()
        var error: NSError?

        if context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock BlueChip to access your financial data.") { success, _ in
                DispatchQueue.main.async {
                    if success { viewModel.isUnlocked = true }
                }
            }
        } else {
            viewModel.isUnlocked = true
        }
    }
    
    // ==========================================
    // LE CORPS DE L'APPLICATION (VUE PRINCIPALE)
    // ==========================================
    var mainAppView: some View {
        VStack(spacing: 0) {
            HStack {
                Text("BlueChip - Stocks Portfolio Manager")
                    .font(.system(size: 24, weight: .black, design: .rounded))
                    .foregroundColor(.primary)
                PortfolioSwitcherButton()
                    .padding(.leading, 10)
                Spacer()
                                
                Button(action: { NotificationCenter.default.post(name: NSNotification.Name("GlobalSearch"), object: nil) }) {
                    Image(systemName: "magnifyingglass")
                        .font(.title2)
                        .foregroundColor(.secondary)
                }.buttonStyle(.plain)
                .padding(.trailing, 8)
                
                // BOUTON IA COPILOT (Cmd + I)
                Button(action: { NotificationCenter.default.post(name: NSNotification.Name("OpenAICopilot"), object: nil) }) {
                    Image("AI")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 20, height: 20) // Ajuste la taille selon tes préférences
                        .foregroundColor(.secondary) // Ça marchera grâce au "Template Image" !

                }.buttonStyle(.plain)
                .padding(.trailing, 8)
                

                // NOUVEAU BOUTON TUTORIEL
                Button(action: {
                    // Remplace par le nom exact de la notification ou de la variable d'état de ton tutoriel
                    NotificationCenter.default.post(name: NSNotification.Name("OpenTutorial"), object: nil)
                }) {
                    Image(systemName: "questionmark.circle")
                        .font(.title2)
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .padding(.trailing, 8)

                Button(action: { withAnimation { privacyMode.toggle() } }) {
                    Image(systemName: privacyMode ? "eye.slash" : "eye").font(.body)
                }
                .buttonStyle(.plain)
                .padding(.trailing, 8)

                Button(action: { viewModel.showSettings = true }) {
                    Image(systemName: "gearshape.fill")
                        .font(.title2)
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .padding(.trailing, 8) // Ajout d'un padding ici pour équilibrer l'espacement avant le bouton Refresh

                LastUpdatedLabel(date: viewModel.lastPriceRefresh, isLoading: viewModel.isLoading)
                    .padding(.trailing, 8)

                Button(action: { performRefresh() }) {
                    if viewModel.isLoading {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(viewModel.isLoading)
                .buttonStyle(.bordered)
                .padding(.trailing, 8)

                Button(action: { showAddSheet = true }) {
                    Label("Add", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)

            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 10)
            
            HStack {
                CustomTabBar(selectedTab: $selectedTab)
                Spacer()
            }
            Divider()
            
            Group {
                if viewModel.positions.isEmpty && EmptyPortfolioView.tabsNeedingPositions.contains(selectedTab) {
                    EmptyPortfolioView(tab: selectedTab)
                } else {
                switch selectedTab {
                case .overview: OverviewView(viewModel: viewModel, privacyMode: $privacyMode, onOpenTab: { tab in withAnimation { selectedTab = tab } })
                case .composition: CompositionTabView(viewModel: viewModel, privacyMode: $privacyMode)
                case .growth: GrowthView(viewModel: viewModel, privacyMode: $privacyMode)
                case .dividends: DividendsView(viewModel: viewModel, privacyMode: $privacyMode)
                case .benchmark: BenchmarkView(viewModel: viewModel, privacyMode: $privacyMode)
                case .transactions: TransactionsView(viewModel: viewModel, privacyMode: $privacyMode)
                case .projection: ProjectionView(viewModel: viewModel, privacyMode: $privacyMode)
                case .watchlist: WatchListView(viewModel: viewModel, privacyMode: $privacyMode)
                case .calendar: CalendarView(viewModel: viewModel, privacyMode: $privacyMode)
                case .simulation: SimulationView(viewModel: viewModel, privacyMode: $privacyMode)
                case .exposure: ExposureView(viewModel: viewModel, privacyMode: $privacyMode)
                case .fundamentals: FundamentalsView(viewModel: viewModel, privacyMode: $privacyMode)
                case .wealth: WealthView(viewModel: viewModel, privacyMode: $privacyMode)
                case .valuation: ValuationView(viewModel: viewModel, privacyMode: $privacyMode)
                case .thesis: ThesisView(viewModel: viewModel, privacyMode: $privacyMode)
                
                default:
                    VStack(spacing: 20) {
                        Image(systemName: "hammer.fill").font(.system(size: 50)).foregroundColor(.secondary)
                        Text("\(selectedTab.rawValue) view is under construction.").font(.title).foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                }
            }
        }
        .background(Color(NSColor.windowBackgroundColor))
        .navigationTitle("")
        // Clic sur une notification : ouverture de la page concernée
        .onReceive(NotificationCenter.default.publisher(for: NotificationManager.openTabNotification)) { note in
            if let raw = note.userInfo?["tab"] as? String, let tab = AppTab(rawValue: raw) {
                withAnimation { selectedTab = tab }
                NotificationManager.shared.pendingTab = nil
            }
        }
        // Spotlight / Siri : ouverture d'une page ("page_composition"…) ou d'une position (fiche du titre)
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("NavigateToSpotlightPage"))) { note in
            guard let id = note.object as? String else { return }
            let key = id.replacingOccurrences(of: "page_", with: "").lowercased()
            if let tab = AppTab.allCases.first(where: { $0.rawValue.lowercased() == key }) {
                withAnimation { selectedTab = tab }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("OpenPositionFromSpotlight"))) { note in
            guard let id = note.object as? String else { return }
            if let pos = viewModel.positions.first(where: { $0.id.uuidString == id }) {
                StockDetailRouter.shared.open(pos.ticker, delay: 0.3)
            } else if let w = viewModel.watchlistItems.first(where: { $0.id.uuidString == id }) {
                StockDetailRouter.shared.open(w.ticker, delay: 0.3)
            } else {
                // id = ticker directement (Siri)
                StockDetailRouter.shared.open(id, delay: 0.3)
            }
        }
        .onAppear {
            if let tab = NotificationManager.shared.pendingTab {
                selectedTab = tab
                NotificationManager.shared.pendingTab = nil
            }
        }
        
        // --- TOUTES LES MODALES (SHEETS) ---
        .sheet(isPresented: $showAddSheet) { EditPositionView(viewModel: viewModel, position: nil) }
        .sheet(isPresented: $viewModel.showSettings) { SettingsView(viewModel: viewModel) }
        
        .sheet(isPresented: $showGlobalSearch) {
            GlobalSearchView(viewModel: viewModel, selectedTab: $selectedTab)
        }
        .sheet(item: $stockRouter.selected) { item in
            StockDetailView(viewModel: viewModel, ticker: item.ticker) { tab in
                withAnimation { selectedTab = tab }
            }
        }

        
        // --- NOUVELLES MODALES (SHEETS) ---
        .sheet(isPresented: $showAddTransaction) {
            AddEditTransactionView(viewModel: viewModel, transaction: nil)
        }
        .sheet(isPresented: $showAddEvent) {
            AddEditEventSheet(viewModel: viewModel, event: nil, initialDate: Date())
        }
        // NOUVELLE MODALE POUR LE LOG GLOBAL
        .sheet(isPresented: $showAddThesisLog) {
            let posTickers = viewModel.positions.map { $0.ticker }
            let watchTickers = viewModel.watchlistItems.map { $0.ticker }
            let allTickers = Array(Set(posTickers + watchTickers)).sorted()
            
            AddLogEntrySheet(availableTickers: allTickers, isPresented: $showAddThesisLog)
        }

        .sheet(isPresented: $showCheatSheet) { CheatSheetView() }
        .sheet(isPresented: $showAbout) { AboutBlueChipView() }
        .sheet(isPresented: $showTutorial) { TutorialView(viewModel: viewModel, currentTab: selectedTab) }
        
        .sheet(isPresented: $showAICopilot) {
            AICopilotView(viewModel: viewModel, currentTab: selectedTab, resumeChat: resumeAIChat)
        }


        
        // --- NOUVEAUX ÉCOUTEURS ---
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("OpenAddTransaction"))) { _ in showAddTransaction = true }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("OpenAddEvent"))) { _ in showAddEvent = true }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("OpenAddThesisLog"))) { _ in showAddThesisLog = true }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("OpenCheatSheet"))) { _ in showCheatSheet = true }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("OpenAbout"))) { _ in showAbout = true }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("OpenTutorial"))) { _ in showTutorial = true }

        
        // --- ÉCOUTEURS DE NOTIFICATIONS POUR LES RACCOURCIS CLAVIER ---
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("OpenSettings"))) { _ in viewModel.showSettings = true }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("OpenAddPosition"))) { _ in showAddSheet = true }
        .onReceive(NotificationCenter.default.publisher(for: TodoStore.openEditorNotification)) { _ in showAddTodo = true }
        .onChange(of: privacyMode) { _, _ in WidgetBridge.shared.update(viewModel: viewModel) }
        .sheet(isPresented: $showAddTodo) { TodoEditorView() }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("TogglePrivacy"))) { _ in withAnimation { privacyMode.toggle() } }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("RefreshPrices"))) { _ in performRefresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("NextTab"))) { _ in cycleToNextTab() }
        
        // Nouveaux écouteurs
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("PrevTab"))) { _ in cycleToPreviousTab() }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("GlobalSearch"))) { _ in showGlobalSearch = true }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("LockApp"))) { _ in lockApp() }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("ToggleFullScreen"))) { _ in
            if let window = NSApplication.shared.keyWindow ?? NSApplication.shared.windows.first { window.toggleFullScreen(nil)}}
        
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("OpenAICopilot"))) { _ in
            // L'application vérifie silencieusement s'il y a une sauvegarde pour la page actuelle
            // Si oui, ça reprend. Si non, ça lance une nouvelle analyse !
            resumeAIChat = ChatHistoryManager.shared.hasHistory(for: selectedTab.rawValue)
            showAICopilot = true
        }
    }
    
    // ==========================================
    // MÉTHODES UTILITAIRES POUR LES RACCOURCIS
    // ==========================================
    
    private func performRefresh() {
        // refreshPrices() met déjà à jour les cours ET les taux de change (toutes devises -> devise préférée)
        Task { await viewModel.refreshPrices() }
    }
    
    private func lockApp() {
        // Force l'activation de la sécurité et verrouille immédiatement
        requireAuthOnStartup = true
        viewModel.isUnlocked = false
    }
    
    private func cycleToNextTab() {
        let allTabs = AppTab.allCases
        if let currentIndex = allTabs.firstIndex(of: selectedTab) {
            let nextIndex = (currentIndex + 1) % allTabs.count
            withAnimation { selectedTab = allTabs[nextIndex] }
        }
    }
    
    private func cycleToPreviousTab() {
        let allTabs = AppTab.allCases
        if let currentIndex = allTabs.firstIndex(of: selectedTab) {
            // L'astuce mathématique pour reculer dans un tableau sans faire d'erreur "Index Out Of Bounds"
            let prevIndex = (currentIndex - 1 + allTabs.count) % allTabs.count
            withAnimation { selectedTab = allTabs[prevIndex] }
        }
    }
}

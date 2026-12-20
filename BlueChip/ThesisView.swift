import SwiftUI
import SwiftData

// =========================================================================
// TAGS ET SECTIONS POUR LES FILTRES
// =========================================================================
let thesisTags = [
    "Quarterly Earnings", "Annual Report", "Buy", "Sell",
    "Macro Event", "Dividend Raise", "Dividend Reduction",
    "Stock-Split", "Reverse-Split", "News", "Other"
]

let thesisSections = [
    "Business Anatomy",
    "Competitive Advantage",
    "Bear Case Threats",
    "Exit Strategy",
    "Post-Mortem"
]

// =========================================================================
// VUE PRINCIPALE DE LA THESIS
// =========================================================================
struct ThesisView: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Position.ticker) private var positions: [Position]
    @Query(sort: \WatchlistItem.ticker) private var watchlistItems: [WatchlistItem]
    @Query private var thesisList: [InvestmentJournal]
    
    @AppStorage("valuation_marginOfSafety") private var marginOfSafety: Double = 10.0
    @State private var editingTicker: String? = nil
    @State private var readingLogEntry: GlobalJournalEntry? = nil
    @State private var showAddLogSheet: Bool = false
    
    // Filtres
    @State private var searchText = ""
    @State private var selectedLogTag = "All Events"
    @State private var selectedSection = "All Sections"
    
    // Grille 2 par 2 pour les logs
    let logColumns = [
        GridItem(.flexible(), spacing: 20),
        GridItem(.flexible(), spacing: 20)
    ]
    
    // Toutes les entités combinées pour le Picker du Add Log
    var allTrackedTickers: [String] {
        let posTickers = positions.map { $0.ticker }
        let watchTickers = watchlistItems.map { $0.ticker }
        return Array(Set(posTickers + watchTickers)).sorted()
    }
    
    // 1. Filtrage des Logs
    var filteredLogs: [GlobalJournalEntry] {
        var allEntries: [GlobalJournalEntry] = []
        for thesis in thesisList {
            for entry in thesis.logEntries {
                allEntries.append(GlobalJournalEntry(ticker: thesis.ticker, entry: entry))
            }
        }
        
        let sorted = allEntries.sorted(by: { $0.entry.date > $1.entry.date })
        
        return sorted.filter { log in
            let matchesTag = (selectedLogTag == "All Events" || log.entry.tag == selectedLogTag)
            let matchesSearch = searchText.isEmpty ||
                                log.ticker.localizedCaseInsensitiveContains(searchText) ||
                                log.entry.content.localizedCaseInsensitiveContains(searchText)
            return matchesTag && matchesSearch
        }
    }
    
    // 2. Filtrage des Positions
    var filteredPositions: [Position] {
        let sorted = positions.sorted { $0.ticker < $1.ticker }
        if searchText.isEmpty && selectedSection == "All Sections" { return sorted }
        
        return sorted.filter { pos in
            let thesis = thesisList.first(where: { $0.ticker == pos.ticker }) ?? InvestmentJournal(ticker: pos.ticker)
            
            // Logique de filtrage par section
            var sectionMatches = false
            switch selectedSection {
            case "All Sections":
                sectionMatches = true
            case "Business Anatomy":
                sectionMatches = thesis.hasAnatomy
            case "Competitive Advantage":
                 sectionMatches = thesis.hasNetworkEffect || thesis.hasSwitchingCosts || thesis.hasIntangibles || thesis.hasCostAdvantage || thesis.hasEfficientScale
            case "Bear Case Threats":
                sectionMatches = !thesis.bearCaseThreats.isEmpty
            case "Exit Strategy":
                sectionMatches = !thesis.exitStrategyRules.isEmpty
            case "Post-Mortem":
                sectionMatches = !thesis.postMortem.isEmpty
            default:
                sectionMatches = true
            }

            if !sectionMatches { return false }
            if searchText.isEmpty { return true }
            
            // Match direct sur le ticker ou le nom
            if pos.ticker.localizedCaseInsensitiveContains(searchText) || pos.companyName.localizedCaseInsensitiveContains(searchText) {
                return true
            }
            
            // Scan approfondi dans la thèse
            let allThesisText = [
                thesis.valueProposition, thesis.revenueSegmentation, thesis.customers,
                thesis.customerConcentration, thesis.targetMarket, thesis.leadership, thesis.ownership,
                thesis.competitors, thesis.competitivePosition, thesis.sectorDynamics,
                thesis.networkEffectNotes, thesis.switchingCostsNotes, thesis.intangiblesNotes,
                thesis.costAdvantageNotes, thesis.efficientScaleNotes,
                thesis.bearCaseThreats.joined(separator: " "),
                thesis.exitStrategyRules.joined(separator: " "),
                thesis.postMortem
            ].joined(separator: " ")
            
            return allThesisText.localizedCaseInsensitiveContains(searchText)
        }
    }

    func thesis(for pos: Position) -> InvestmentJournal? {
        thesisList.first(where: { $0.ticker == pos.ticker })
    }

    func metrics(for pos: Position, thesis: InvestmentJournal) -> ThesisMetrics {
        let total = positions.reduce(0) { $0 + $1.currentValueEUR }
        let criteria = viewModel.fundamentalCriteria
        let maxScore = criteria.reduce(0) { $0 + $1.weight * 2.0 }
        var quality: Double? = nil
        if let values = pos.fundamentalValues, !values.isEmpty, maxScore > 0 {
            let score = criteria.reduce(0.0) { sum, crit in
                guard let v = values[crit.id.uuidString] else { return sum }
                return sum + ScoreEngine.getScoreStatus(value: v, criterion: crit).points
            }
            quality = score / maxScore
        }
        let hasFairPrice = pos.valGuruFocusPrice > 0 || pos.valTipRanksPrice > 0
        return ThesisMetrics(
            weight: total > 0 ? pos.currentValueEUR / total : 0,
            value: pos.currentValueEUR,
            plPercent: pos.roiPercent,
            qualityPct: quality,
            fairUpside: hasFairPrice ? pos.fairPriceUpside(marginOfSafety: marginOfSafety) : nil,
            logsCount: thesis.logEntries.count,
            lastLogDate: thesis.lastLogDate
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {

                // HEADER : 8 CASES
                ThesisDashboardSection(
                    viewModel: viewModel,
                    positions: positions,
                    thesisFor: { thesis(for: $0) },
                    allEntries: thesisList.flatMap { $0.logEntries },
                    privacyMode: $privacyMode
                )
                .padding(.horizontal, 20)
                .padding(.top, 20)
                
                // BARRE DE RECHERCHE, FILTRES ET BOUTON ADD LOG
                HStack(spacing: 16) {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                        TextField("Search ticker, content...", text: $searchText)
                            .textFieldStyle(.plain)
                            .font(.body)
                        if !searchText.isEmpty {
                            Button(action: { searchText = "" }) {
                                Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                            }.buttonStyle(.plain)
                        }
                    }
                    .padding(12)
                    .background(Color(NSColor.controlBackgroundColor))
                    .cornerRadius(10)
                    .shadow(color: .black.opacity(0.05), radius: 2)
                    
                    Picker("", selection: $selectedLogTag) {
                        Text("All Events").tag("All Events")
                        Divider()
                        ForEach(thesisTags, id: \.self) { tag in
                            Text(tag).tag(tag)
                        }
                    }
                    .frame(width: 150)
                    .padding(10)
                    .background(Color(NSColor.controlBackgroundColor))
                    .cornerRadius(10)
                    .shadow(color: .black.opacity(0.05), radius: 2)

                    Picker("", selection: $selectedSection) {
                        Text("All Sections").tag("All Sections")
                        Divider()
                        ForEach(thesisSections, id: \.self) { section in
                            Text(section).tag(section)
                        }
                    }
                    .frame(width: 180)
                    .padding(10)
                    .background(Color(NSColor.controlBackgroundColor))
                    .cornerRadius(10)
                    .shadow(color: .black.opacity(0.05), radius: 2)
                    
                    Spacer()
                    
                    // NOUVEAU BOUTON ADD LOG
                    Button(action: { showAddLogSheet = true }) {
                        Label("Add Thesis Note", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 20)
                
                // 1. LE FIL D'ACTUALITÉ GLOBAL
                if !filteredLogs.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("Thesis Notes Tracker").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
                            Spacer()
                        }.padding(.bottom, 4)
                        
                        LazyVGrid(columns: logColumns, spacing: 20) {
                            ForEach(filteredLogs) { globalEntry in
                                GlobalLogCard(globalEntry: globalEntry)
                                    .onTapGesture {
                                        readingLogEntry = globalEntry
                                    }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                }
                
                // 2. STACK DES ENTREPRISES
                VStack(spacing: 24) {
                    HStack {
                        Text("Positions Core Convictions").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
                        Spacer()
                        Text("(Double-click a card or use the pencil to edit)").font(.caption).foregroundColor(.secondary).italic()
                    }.padding(.bottom, 4)

                    if filteredPositions.isEmpty {
                        VStack(spacing: 20) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 50))
                                .foregroundColor(.secondary.opacity(0.5))
                            Text("No thesis or logs match your search criteria.")
                                .font(.headline)
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 50)
                    } else {
                        ForEach(filteredPositions, id: \.ticker) { position in
                            let thesis = thesisList.first(where: { $0.ticker == position.ticker }) ?? InvestmentJournal(ticker: position.ticker)
                            
                            CompanyThesisCard(thesis: thesis, companyName: position.companyName, privacyMode: privacyMode, selectedSection: selectedSection,
                                              logoData: position.logoData,
                                              metrics: metrics(for: position, thesis: thesis),
                                              currency: viewModel.preferredCurrency,
                                              onEdit: { editingTicker = position.ticker })
                                .onTapGesture(count: 2) {
                                    editingTicker = position.ticker
                                }
                        }
                    }
                }
                .padding(.horizontal, 20)
                
                Spacer(minLength: 50)
            }
            .padding(.vertical, 20)
        }
        .rememberScroll(tab: .thesis)
        .background(Color(NSColor.windowBackgroundColor))
        
        .sheet(item: $readingLogEntry) { entry in
            LogEntryReaderSheet(globalEntry: entry, editingTicker: $editingTicker, readingLogEntry: $readingLogEntry)
        }
        .sheet(item: $editingTicker) { ticker in
            EditThesisSheet(ticker: ticker)
        }
        .sheet(isPresented: $showAddLogSheet) {
            AddLogEntrySheet(availableTickers: allTrackedTickers, isPresented: $showAddLogSheet)
        }
    }
}

// =========================================================================
// SHEET D'AJOUT RAPIDE DE LOG
// =========================================================================
struct AddLogEntrySheet: View {
    let availableTickers: [String]
    @Binding var isPresented: Bool
    
    @Environment(\.modelContext) private var modelContext
    @Query private var thesisList: [InvestmentJournal]
    
    @State private var selectedTicker: String
    @State private var date: Date = Date()
    @State private var tag: String = "Quarterly Earnings"
    @State private var sentiment: EventSentiment = .none
    @State private var content: String = ""
    
    init(availableTickers: [String], isPresented: Binding<Bool>) {
        self.availableTickers = availableTickers
        self._isPresented = isPresented
        _selectedTicker = State(initialValue: availableTickers.first ?? "")
    }
    
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Add Thesis Log").font(.title2).fontWeight(.bold)
                Spacer()
                Button(action: { isPresented = false }) { Image(systemName: "xmark.circle.fill").font(.title2).foregroundColor(.secondary) }.buttonStyle(.plain)
            }.padding()
            
            Divider()
            
            VStack(alignment: .leading, spacing: 16) {
                if availableTickers.isEmpty {
                    Text("No positions or watchlist items found. Add a stock first.")
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding()
                } else {
                    GroupBox {
                        VStack(spacing: 12) {
                            HStack {
                                Text("Company:")
                                Spacer()
                                Picker("", selection: $selectedTicker) {
                                    ForEach(availableTickers, id: \.self) { t in Text(t).tag(t) }
                                }
                                // Suppression du .frame(width: 200)
                            }
                            
                            HStack {
                                Text("Date:")
                                Spacer()
                                DatePicker("", selection: $date, displayedComponents: .date)
                                    .labelsHidden()
                            }
                            
                            HStack {
                                Text("Event Tag:")
                                Spacer()
                                Picker("", selection: $tag) {
                                    ForEach(thesisTags, id: \.self) { t in Text(t).tag(t) }
                                }
                                // Suppression du .frame(width: 200)
                            }
                            
                            HStack {
                                Text("Sentiment:")
                                Spacer()
                                Picker("", selection: $sentiment) {
                                    ForEach(EventSentiment.allCases, id: \.self) { s in Text(s.rawValue).tag(s) }
                                }
                                // Suppression du .frame(width: 200)
                            }
                        }
                    }
                    
                    GroupBox {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Content").fontWeight(.semibold)
                            // Agrandissement significatif de la zone de texte
                            TextEditor(text: $content)
                                .font(.body) // Assure une police lisible
                                .frame(maxHeight: .infinity) // Prend tout l'espace restant
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.2)))
                        }
                    }
                }
            }
            .padding()
            
            Spacer()
            Divider()
            
            HStack {
                Button("Cancel") { isPresented = false }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save Log") {
                    saveLog()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(selectedTicker.isEmpty || content.trimmingCharacters(in: .whitespaces).isEmpty)
            }.padding()
        }
        // Agrandissement de la modale en largeur et en hauteur
        .frame(minWidth: 600, idealWidth: 600, minHeight: 480, idealHeight: 700)
    }
    
    private func saveLog() {
        let thesis = thesisList.first(where: { $0.ticker == selectedTicker }) ?? {
            let newThesis = InvestmentJournal(ticker: selectedTicker)
            modelContext.insert(newThesis)
            return newThesis
        }()
        
        let newEntry = JournalEntry(date: date, tag: tag, content: content)
        newEntry.sentiment = sentiment
        thesis.logEntries.append(newEntry)
        
        try? modelContext.save()
        isPresented = false
    }
}

// =========================================================================
// CARTE D'AFFICHAGE DE LA THESE (PLEINE LARGEUR)
// =========================================================================
struct CompanyThesisCard: View {
    let thesis: InvestmentJournal
    let companyName: String
    var privacyMode: Bool
    var selectedSection: String = "All Sections"
    var logoData: Data? = nil
    var metrics: ThesisMetrics? = nil
    var currency: String = "EUR"
    var onEdit: (() -> Void)? = nil

    @State private var isHovering = false
    
    var showAnatomy: Bool {
        (selectedSection == "All Sections" || selectedSection == "Business Anatomy") && thesis.hasAnatomy
    }

    var showMoat: Bool {
         (selectedSection == "All Sections" || selectedSection == "Competitive Advantage") &&
         (thesis.hasNetworkEffect || thesis.hasSwitchingCosts || thesis.hasIntangibles || thesis.hasCostAdvantage || thesis.hasEfficientScale)
    }

    var showThreats: Bool {
        (selectedSection == "All Sections" || selectedSection == "Bear Case Threats") &&
        !thesis.bearCaseThreats.isEmpty
    }

    var showExit: Bool {
        (selectedSection == "All Sections" || selectedSection == "Exit Strategy") &&
        !thesis.exitStrategyRules.isEmpty
    }
    
    var showPostMortem: Bool {
        (selectedSection == "All Sections" || selectedSection == "Post-Mortem") &&
        !thesis.postMortem.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            cardHeader

            if let metrics {
                ThesisDataStrip(metrics: metrics, currency: currency, privacyMode: privacyMode)
            }

            if showAnatomy {
                ThesisSectionBlock(title: "Business Anatomy", icon: "building.2.fill", color: .blue) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 20, alignment: .top), GridItem(.flexible(), spacing: 20, alignment: .top)], alignment: .leading, spacing: 4) {
                        ReadOnlyField(title: "Value Proposition", text: thesis.valueProposition)
                        ReadOnlyField(title: "Revenue Segmentation", text: thesis.revenueSegmentation)
                        ReadOnlyField(title: "Customers & Concentration", text: thesisJoined(thesis.customers, thesis.customerConcentration))
                        ReadOnlyField(title: "Market Dynamics", text: thesis.targetMarket)
                        ReadOnlyField(title: "Management & Ownership", text: thesisJoined(thesis.leadership, thesis.ownership))
                        ReadOnlyField(title: "Competitors & Positioning", text: thesisJoined(thesis.competitors, thesis.competitivePosition))
                        ReadOnlyField(title: "Is the sector dynamic and future-oriented?", text: thesis.sectorDynamics)
                    }
                }
            }

            if showMoat {
                ThesisSectionBlock(title: "Competitive Advantage", icon: "shield.lefthalf.filled", color: .teal) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
                        if thesis.hasNetworkEffect { ReadOnlyMoat(title: "Network Effect", notes: thesis.networkEffectNotes) }
                        if thesis.hasSwitchingCosts { ReadOnlyMoat(title: "Switching Costs", notes: thesis.switchingCostsNotes) }
                        if thesis.hasIntangibles { ReadOnlyMoat(title: "Intangibles", notes: thesis.intangiblesNotes) }
                        if thesis.hasCostAdvantage { ReadOnlyMoat(title: "Cost Advantage", notes: thesis.costAdvantageNotes) }
                        if thesis.hasEfficientScale { ReadOnlyMoat(title: "Efficient Scale", notes: thesis.efficientScaleNotes) }
                    }
                }
            }

            if showThreats || showExit {
                HStack(alignment: .top, spacing: 16) {
                    if showThreats {
                        ThesisSectionBlock(title: "Bear Case Threats", icon: "exclamationmark.triangle.fill", color: .orange) {
                            bulletList(thesis.bearCaseThreats, notes: thesis.bearCaseNotes, color: .orange)
                        }
                    }
                    if showExit {
                        ThesisSectionBlock(title: "Exit Strategy", icon: "door.left.hand.open", color: .red) {
                            bulletList(thesis.exitStrategyRules, notes: thesis.exitStrategyNotes, color: .red)
                        }
                    }
                }
            }

            if showPostMortem {
                ThesisSectionBlock(title: "Post-Mortem (Lessons Learned)", icon: "lightbulb.fill", color: .purple) {
                    Text(thesis.postMortem).font(.callout).italic().lineSpacing(3)
                }
            }

            if !showAnatomy && !showMoat && !showThreats && !showExit && !showPostMortem {
                VStack(spacing: 8) {
                    Image(systemName: "doc.text.magnifyingglass").font(.system(size: 28)).foregroundColor(.secondary.opacity(0.5))
                    Text("No thesis yet. Click the pencil to start analyzing this company.")
                        .font(.callout).foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(NSColor.controlBackgroundColor)))
        .overlay(alignment: .leading) {
            if thesis.thesisStatus != .none {
                UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 16)
                    .fill(thesis.thesisStatus.color)
                    .frame(width: 5)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.gray.opacity(isHovering ? 0.3 : 0.12), lineWidth: 1))
        .shadow(color: Color.black.opacity(isHovering ? 0.08 : 0.04), radius: isHovering ? 8 : 4, x: 0, y: 2)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovering)
    }

    private var cardHeader: some View {
        HStack(spacing: 14) {
            ThesisCompanyLogo(ticker: thesis.ticker, logoData: logoData)
            VStack(alignment: .leading, spacing: 2) {
                Text(thesis.ticker).font(.system(size: 20, weight: .bold, design: .rounded)).stockDetailLink(thesis.ticker)
                if !companyName.isEmpty {
                    Text(companyName).font(.callout).foregroundColor(.secondary)
                }
            }
            if thesis.thesisStatus != .none {
                Text(thesis.thesisStatus.rawValue)
                    .font(.caption).fontWeight(.semibold)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(thesis.thesisStatus.color.opacity(0.15)))
                    .foregroundColor(thesis.thesisStatus.color)
            }
            Spacer()
            ThesisCompletenessBadge(thesis: thesis)
            if let onEdit {
                Button(action: onEdit) {
                    Image(systemName: "pencil")
                        .font(.callout.weight(.semibold))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color.accentColor.opacity(0.12)))
                        .foregroundColor(.accentColor)
                }
                .buttonStyle(.plain)
                .help("Edit thesis")
            }
        }
    }

    private func bulletList(_ items: [String], notes: [String: String], color: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(items, id: \.self) { item in
                HStack(alignment: .top, spacing: 8) {
                    Circle().fill(color).frame(width: 6, height: 6).padding(.top, 6)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item).font(.callout).fontWeight(.semibold)
                        if let note = notes[item], !note.isEmpty {
                            Text(note).font(.caption).foregroundColor(.secondary)
                        }
                    }
                }
            }
        }
    }
}

// =========================================================================
// MODALE ZOOM POUR LE LOG (ET ÉDITION)
// =========================================================================
struct LogEntryReaderSheet: View {
    let globalEntry: GlobalJournalEntry
    @Environment(\.dismiss) var dismiss
    @Environment(\.modelContext) private var modelContext // Requis pour sauvegarder
    @Query private var thesisList: [InvestmentJournal]
    
    @Binding var editingTicker: String?
    @Binding var readingLogEntry: GlobalJournalEntry?
    
    // États pour le mode édition
    @State private var isEditing: Bool = false
    @State private var editTag: String = ""
    @State private var editSentiment: EventSentiment = .none
    @State private var editContent: String = ""
    
    init(globalEntry: GlobalJournalEntry, editingTicker: Binding<String?>, readingLogEntry: Binding<GlobalJournalEntry?>) {
        self.globalEntry = globalEntry
        self._editingTicker = editingTicker
        self._readingLogEntry = readingLogEntry
        
        // On initialise la requête pour trouver la bonne thèse
        let ticker = globalEntry.ticker
        let predicate = #Predicate<InvestmentJournal> { $0.ticker == ticker }
        _thesisList = Query(filter: predicate)
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("\(globalEntry.ticker) - Log Event Detail").font(.title2).fontWeight(.bold)
                Spacer()
                
                if isEditing {
                    // Mode Édition : Boutons Save et Cancel
                    Button("Cancel") {
                        isEditing = false
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 10)
                    
                    Button("Save") {
                        saveEdits()
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.trailing, 10)
                    .disabled(editContent.trimmingCharacters(in: .whitespaces).isEmpty)
                } else {
                    // Mode Lecture : Bouton Edit classique
                    Button(action: {
                        startEditing()
                    }) {
                        HStack {
                            Image(systemName: "pencil")
                            Text("Edit")
                        }
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Color(NSColor.controlBackgroundColor))
                        .cornerRadius(6)
                        .shadow(radius: 1)
                        .font(.subheadline)
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 10)
                }
                
                Button(action: { dismiss() }) { Image(systemName: "xmark.circle.fill").font(.title2).foregroundColor(.secondary) }.buttonStyle(.plain)
            }
            
            Divider()
            
            HStack {
                if isEditing {
                    Picker("", selection: $editTag) {
                        ForEach(thesisTags, id: \.self) { tag in
                            Text(tag).tag(tag)
                        }
                    }
                    .frame(width: 150)
                    
                    Picker("Sentiment:", selection: $editSentiment) {
                        ForEach(EventSentiment.allCases, id: \.self) { s in
                            Text(s.rawValue).tag(s)
                        }
                    }
                    .frame(width: 180)
                    .padding(.leading, 8)
                } else {
                    Text(globalEntry.entry.tag)
                        .font(.headline).fontWeight(.bold)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Color.blue.opacity(0.1)).foregroundColor(.blue).cornerRadius(8)
                    
                    if globalEntry.entry.sentiment != .none {
                        HStack {
                            Circle().fill(globalEntry.entry.sentiment.color).frame(width: 10, height: 10)
                            Text(globalEntry.entry.sentiment.rawValue).font(.subheadline).foregroundColor(globalEntry.entry.sentiment.color)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(globalEntry.entry.sentiment.color.opacity(0.1)).cornerRadius(8)
                        .padding(.leading, 8)
                    }
                }
                
                Spacer()
                Text(globalEntry.entry.date, style: .date)
                    .font(.subheadline).foregroundColor(.secondary)
            }
            .padding(.vertical, 10)
            
            if isEditing {
                TextEditor(text: $editContent)
                    .font(.body)
                    .lineSpacing(6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.2)))
            } else {
                ScrollView {
                    Text(globalEntry.entry.content)
                        .font(.body)
                        .lineSpacing(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(30)
        // 1) Agrandissement de la fenêtre (de 600x500 à 800x700)
        .frame(minWidth: 800, idealWidth: 800, minHeight: 480, idealHeight: 700)
    }
    
    private func startEditing() {
        // Pré-remplir les champs d'édition avec les données actuelles
        editTag = globalEntry.entry.tag
        editSentiment = globalEntry.entry.sentiment
        editContent = globalEntry.entry.content
        isEditing = true
    }
    
    private func saveEdits() {
        guard let thesis = thesisList.first else { return }
        
        // Trouver l'entrée exacte dans la thèse (car `globalEntry.entry` est une copie struct)
        if let index = thesis.logEntries.firstIndex(where: { $0.id == globalEntry.entry.id }) {
            // Mettre à jour l'entrée existante
            thesis.logEntries[index].tag = editTag
            thesis.logEntries[index].sentiment = editSentiment
            thesis.logEntries[index].content = editContent
            
            try? modelContext.save()
        }
        isEditing = false
        dismiss() // Optionnel : Fermer la modale après sauvegarde
    }
}

// =========================================================================
// MODALE D'ÉDITION DE LA THÈSE
// =========================================================================
struct EditThesisSheet: View {
    let ticker: String
    @Environment(\.dismiss) var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var thesisList: [InvestmentJournal]
    // Brouillon gardé entre deux rendus. Avant, une thèse vide était recréée à chaque rendu
    // et c'est cette copie vide qui était insérée au Save : la saisie était perdue.
    @State private var draft: InvestmentJournal

    init(ticker: String) {
        self.ticker = ticker
        let predicate = #Predicate<InvestmentJournal> { $0.ticker == ticker }
        _thesisList = Query(filter: predicate)
        _draft = State(initialValue: InvestmentJournal(ticker: ticker))
    }

    var thesis: InvestmentJournal { thesisList.first ?? draft }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Edit \(ticker) Thesis").font(.title).fontWeight(.bold)
                    Text("Business anatomy, moat, risks and exit rules in one place.")
                        .font(.callout).foregroundColor(.secondary)
                }
                Spacer()
                ThesisCompletenessBadge(thesis: thesis)
                Button(action: { dismiss() }) {
                    Image(systemName: "xmark.circle.fill").font(.title2).foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 28).padding(.vertical, 20)

            Divider()

            ThesisEditorForm(thesis: thesis)

            Divider()

            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).controlSize(.large)
                Spacer()
                Button("Save Thesis") { save() }
                    .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 28).padding(.vertical, 16)
        }
        .frame(width: 1000, height: 850)
        .background(Color(NSColor.windowBackgroundColor))
    }

    private func save() {
        if thesisList.isEmpty { modelContext.insert(draft) }
        try? modelContext.save()
        dismiss()
    }
}

// =========================================================================
// SOUS-COMPOSANTS UTILITAIRES
// =========================================================================
extension String: Identifiable {
    public var id: String { self }
}

struct GlobalJournalEntry: Identifiable {
    var id: UUID { entry.id }
    let ticker: String
    let entry: JournalEntry
}

struct GlobalLogCard: View {
    let globalEntry: GlobalJournalEntry
    @State private var isHovering = false

    private var sentimentColor: Color {
        globalEntry.entry.sentiment == .none ? .gray : globalEntry.entry.sentiment.color
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(globalEntry.ticker).font(.system(size: 16, weight: .bold, design: .rounded))
                Text(globalEntry.entry.tag)
                    .font(.caption).fontWeight(.semibold)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(Color.blue.opacity(0.1))).foregroundColor(.blue)
                Spacer()
                Text(globalEntry.entry.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption).foregroundColor(.secondary)
            }

            Text(globalEntry.entry.content)
                .font(.callout).foregroundColor(.primary.opacity(0.85))
                .lineLimit(3).multilineTextAlignment(.leading)

            if globalEntry.entry.sentiment != .none {
                HStack(spacing: 6) {
                    Circle().fill(sentimentColor).frame(width: 7, height: 7)
                    Text(globalEntry.entry.sentiment.rawValue).font(.caption2).fontWeight(.medium).foregroundColor(sentimentColor)
                }
            }
        }
        .padding(16)
        .padding(.leading, 4)
        .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(NSColor.controlBackgroundColor)))
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: 14, bottomLeadingRadius: 14)
                .fill(sentimentColor.opacity(0.8))
                .frame(width: 4)
        }
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.gray.opacity(isHovering ? 0.3 : 0.12), lineWidth: 1))
        .shadow(color: Color.black.opacity(isHovering ? 0.08 : 0.04), radius: isHovering ? 6 : 3, x: 0, y: 1)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovering)
    }
}

struct ReadOnlyField: View {
    let title: String; let text: String
    var body: some View {
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.callout).fontWeight(.bold).foregroundColor(.secondary)
                Text(text).font(.callout).lineSpacing(4)
            }
            .padding(.bottom, 8)
        }
    }
}

struct ReadOnlyMoat: View {
    let title: String; let notes: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill").foregroundColor(.teal).font(.callout)
                Text(title).font(.callout).fontWeight(.bold)
            }
            if !notes.isEmpty {
                Text(notes).font(.caption).foregroundColor(.secondary).lineSpacing(2)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(NSColor.controlBackgroundColor)))
    }
}

// =========================================================================
// LE FORMULAIRE D'ÉDITION COMPLET
// =========================================================================
struct ThesisEditorForm: View {
    @Bindable var thesis: InvestmentJournal

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {

                ThesisFormSection(title: "Conviction Status", subtitle: "How confident are you in this investment today?",
                                  icon: "gauge.with.needle.fill", color: .indigo) {
                    Picker("Conviction Status", selection: $thesis.thesisStatus) {
                        ForEach(ThesisStatus.allCases, id: \.self) { status in
                            Text(status.rawValue).tag(status)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                ThesisFormSection(title: "1. Business Anatomy", subtitle: "What the company does, for whom, and against whom.",
                                  icon: "building.2.fill", color: .blue) {
                    Grid(alignment: .topLeading, horizontalSpacing: 18, verticalSpacing: 18) {
                        GridRow {
                            ThesisTextArea(title: "What does the company do?", text: $thesis.valueProposition)
                            ThesisTextArea(title: "What does it sell?", text: $thesis.revenueSegmentation)
                        }
                        GridRow {
                            ThesisTextArea(title: "Who are its customers?", text: $thesis.customers)
                            ThesisTextArea(title: "Customer Concentration (Diversified/Concentrated?)", text: $thesis.customerConcentration)
                        }
                        GridRow {
                            ThesisTextArea(title: "What is its market? Is it growing?", text: $thesis.targetMarket)
                            ThesisTextArea(title: "Is the sector dynamic and future-oriented?", text: $thesis.sectorDynamics)
                        }
                        GridRow {
                            ThesisTextArea(title: "Who is the Management? Are they competent?", text: $thesis.leadership)
                            ThesisTextArea(title: "Who owns the capital?", text: $thesis.ownership)
                        }
                        GridRow {
                            ThesisTextArea(title: "Who are its competitors?", text: $thesis.competitors)
                            ThesisTextArea(title: "Positioning vs. Competitors", text: $thesis.competitivePosition)
                        }
                    }
                }

                ThesisFormSection(title: "2. Competitive Advantage (The Moat)", subtitle: "Turn on each advantage that applies and explain why.",
                                  icon: "shield.lefthalf.filled", color: .teal) {
                    VStack(spacing: 10) {
                        moatSection(title: "Network Effect", isToggled: $thesis.hasNetworkEffect, notes: $thesis.networkEffectNotes, description: "Increased value with more users (e.g., Meta, Visa).")
                        moatSection(title: "Switching Costs", isToggled: $thesis.hasSwitchingCosts, notes: $thesis.switchingCostsNotes, description: "High cost or effort to change providers (e.g., Apple, ASML).")
                        moatSection(title: "Intangibles", isToggled: $thesis.hasIntangibles, notes: $thesis.intangiblesNotes, description: "Brand, patents, licenses, proprietary data (e.g., LVMH, Disney).")
                        moatSection(title: "Cost Advantage", isToggled: $thesis.hasCostAdvantage, notes: $thesis.costAdvantageNotes, description: "Lower costs than competitors (e.g., Costco, Amazon).")
                        moatSection(title: "Efficient Scale", isToggled: $thesis.hasEfficientScale, notes: $thesis.efficientScaleNotes, description: "Market size limits viable competitors (e.g., Union Pacific).")
                    }
                }

                ThesisFormSection(title: "3. Bear Case Threats", subtitle: "What could break the thesis?",
                                  icon: "exclamationmark.triangle.fill", color: .orange) {
                    DynamicListSection(items: $thesis.bearCaseThreats, notesDict: $thesis.bearCaseNotes, placeholder: "Add a threat...")
                }

                ThesisFormSection(title: "4. Exit Strategy", subtitle: "Rules you commit to before emotions kick in.",
                                  icon: "door.right.hand.open", color: .red) {
                    DynamicListSection(items: $thesis.exitStrategyRules, notesDict: $thesis.exitStrategyNotes, placeholder: "I will sell if...")
                }

                // POST-MORTEM
                if thesis.logEntries.contains(where: { $0.tag == "Sell" }) {
                    ThesisFormSection(title: "Post-Mortem (Lessons Learned)", subtitle: "You logged a 'Sell' event. What did you learn from this investment?",
                                      icon: "brain.head.profile", color: .purple) {
                        ThesisTextArea(placeholder: "Lessons learned...", text: $thesis.postMortem, height: 140)
                    }
                }

                ThesisFormSection(title: "Thesis History Logs", subtitle: "Events you logged for this company.",
                                  icon: "list.bullet.rectangle.portrait", color: .gray) {
                    if thesis.logEntries.isEmpty {
                        Text("No log entries yet. Use Add Thesis Log on the Thesis page.")
                            .font(.callout).foregroundColor(.secondary)
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(thesis.logEntries.sorted(by: { $0.date > $1.date }), id: \.id) { entry in
                                LogEntryRow(entry: entry, thesis: thesis)
                            }
                        }
                    }
                }
            }
            .padding(28)
        }
    }

    @ViewBuilder
    private func moatSection(title: String, isToggled: Binding<Bool>, notes: Binding<String>, description: String) -> some View {
        let on = isToggled.wrappedValue
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(description).font(.callout).foregroundColor(.secondary)
                }
                Spacer()
                Toggle(title, isOn: isToggled.animation(.easeInOut(duration: 0.2)))
                    .toggleStyle(.switch)
                    .labelsHidden()
            }
            if on {
                ThesisTextArea(placeholder: "Explain why \(title) applies...", text: notes, height: 90)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(on ? Color.teal.opacity(0.06) : Color.primary.opacity(0.025)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(on ? Color.teal.opacity(0.35) : Color.primary.opacity(0.08), lineWidth: 1))
    }
}

// Carte de section du formulaire (même langage visuel que les cartes de la page Thesis).
struct ThesisFormSection<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    let icon: String
    let color: Color
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold)).foregroundColor(color)
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 8).fill(color.opacity(0.12)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title3).fontWeight(.semibold)
                    if let subtitle {
                        Text(subtitle).font(.callout).foregroundColor(.secondary)
                    }
                }
            }
            content()
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(NSColor.controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }
}

// Zone de texte multi-ligne, haute et lisible, avec placeholder et contour au focus.
struct ThesisTextArea: View {
    var title: String? = nil
    var placeholder: String = "Enter details..."
    @Binding var text: String
    var height: CGFloat = 110

    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title)
                    .font(.subheadline).fontWeight(.semibold)
                    .foregroundColor(.primary.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
            TextEditor(text: $text)
                .font(.body)
                .lineSpacing(3)
                .scrollContentBackground(.hidden)
                .focused($focused)
                .padding(.horizontal, 6).padding(.vertical, 8)
                .frame(height: height)
                .background(alignment: .topLeading) {
                    if text.isEmpty {
                        Text(placeholder)
                            .font(.body).foregroundColor(.secondary.opacity(0.7))
                            .padding(.horizontal, 11).padding(.vertical, 8)
                            .allowsHitTesting(false)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 10).fill(Color(NSColor.textBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 10)
                    .stroke(focused ? Color.accentColor.opacity(0.8) : Color.primary.opacity(0.12), lineWidth: focused ? 2 : 1))
                .animation(.easeOut(duration: 0.12), value: focused)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

// =========================================================================
// DynamicListSection & Log Creators
// =========================================================================

struct DynamicListSection: View {
    @Binding var items: [String]
    @Binding var notesDict: [String: String]
    let placeholder: String
    
    @State private var newItem: String = ""
    @State private var expandedItems: Set<String> = []
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(items, id: \.self) { item in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Button(action: {
                            if expandedItems.contains(item) { expandedItems.remove(item) } else { expandedItems.insert(item) }
                        }) {
                            Image(systemName: expandedItems.contains(item) ? "chevron.down" : "chevron.right")
                                .foregroundColor(.secondary)
                                .frame(width: 20)
                        }.buttonStyle(.plain)
                        
                        Text(item).font(.body).fontWeight(.medium)
                        Spacer()
                        Button(action: { remove(item: item) }) {
                            Image(systemName: "trash").foregroundColor(.red.opacity(0.7))
                        }.buttonStyle(.plain)
                    }
                    if expandedItems.contains(item) {
                        ThesisTextArea(placeholder: "Details...",
                                       text: Binding(get: { notesDict[item] ?? "" }, set: { notesDict[item] = $0 }),
                                       height: 80)
                            .padding(.leading, 28)
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.025)))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.08), lineWidth: 1))
            }
            
            HStack {
                TextField(placeholder, text: $newItem)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(NSColor.textBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.12), lineWidth: 1))
                Button("Add") { add() }
                .disabled(newItem.trimmingCharacters(in: .whitespaces).isEmpty)
                .buttonStyle(.bordered)
            }
        }
    }
    
    private func add() {
        let trimmed = newItem.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !items.contains(trimmed) else { return }
        items.append(trimmed)
        notesDict[trimmed] = ""
        expandedItems.insert(trimmed)
        newItem = ""
    }
    
    private func remove(item: String) {
        items.removeAll { $0 == item }
        notesDict.removeValue(forKey: item)
        expandedItems.remove(item)
    }
}

struct LogEntryRow: View {
    let entry: JournalEntry
    let thesis: InvestmentJournal
    @Environment(\.modelContext) private var modelContext
    let dateFormatter: DateFormatter = { let f = DateFormatter(); f.dateStyle = .medium; return f }()
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(dateFormatter.string(from: entry.date)).font(.caption).foregroundColor(.secondary)
                
                Text(entry.tag)
                    .font(.caption).fontWeight(.bold)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Color.blue.opacity(0.1)).foregroundColor(.blue).cornerRadius(4)
                
                if entry.sentiment != .none {
                    Circle().fill(entry.sentiment.color).frame(width: 8, height: 8)
                }
                
                Spacer()
                
                Button(action: { delete() }) { Image(systemName: "trash").foregroundColor(.red.opacity(0.7)) }.buttonStyle(.plain)
            }
            Text(entry.content).font(.body)
        }
        .padding()
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(10)
    }
    
    private func delete() {
        if let index = thesis.logEntries.firstIndex(where: { $0.id == entry.id }) {
            thesis.logEntries.remove(at: index)
            try? modelContext.save()
        }
    }
}

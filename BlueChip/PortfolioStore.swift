import SwiftUI
import Combine
import SwiftData
import AppKit

// =========================================================================
// MARK: - PORTEFEUILLES MULTIPLES
// =========================================================================
// Chaque portefeuille a sa propre base SwiftData (un fichier .store par portefeuille).
// Le schéma ne change pas : on change seulement de conteneur. Le portefeuille d'origine
// ("default") garde la base historique de l'app, donc aucune donnée n'est déplacée.

struct PortfolioInfo: Codable, Identifiable, Hashable {
    let id: String          // "default" pour la base d'origine, sinon un UUID
    var name: String
    var createdAt: Date
}

@MainActor
final class PortfolioStore: ObservableObject {
    static let shared = PortfolioStore()

    nonisolated static let defaultID = "default"
    private static let listKey = "portfolios_v1"
    private static let defaultDeletedKey = "defaultPortfolioDeleted"
    nonisolated private static let activeKey = "activePortfolioID"

    static let schema = Schema([
        AppSettings.self,
        Position.self,
        DividendYear.self,
        CalendarEvent.self,
        BenchmarkIndex.self,
        Transaction.self,
        GrowthYear.self,
        FundamentalCriterion.self,
        WealthAsset.self,
        WealthLiability.self,
        WatchlistItem.self,
        InvestmentJournal.self,
        JournalEntry.self
    ])

    @Published private(set) var portfolios: [PortfolioInfo]
    @Published private(set) var activeID: String
    @Published private(set) var container: ModelContainer

    /// Le ViewModel unique de l'app, rechargé à chaque changement de portefeuille (branché par l'AppDelegate)
    weak var viewModel: PortfolioViewModel?

    private var containers: [String: ModelContainer] = [:]

    /// Suffixe des clés UserDefaults propres à un portefeuille (vide pour le portefeuille d'origine)
    nonisolated static var keySuffix: String {
        let id = UserDefaults.standard.string(forKey: activeKey) ?? defaultID
        return id == defaultID ? "" : "_\(id)"
    }

    var activePortfolio: PortfolioInfo? { portfolios.first { $0.id == activeID } }
    var activeName: String { activePortfolio?.name ?? "Main Portfolio" }

    private init() {
        var list: [PortfolioInfo] = []
        if let data = UserDefaults.standard.data(forKey: Self.listKey),
           let decoded = try? JSONDecoder().decode([PortfolioInfo].self, from: data) {
            list = decoded
        }
        // Le portefeuille d'origine est recréé (vide) seulement s'il n'a pas été supprimé, ou s'il n'en reste aucun
        let defaultDeleted = UserDefaults.standard.bool(forKey: Self.defaultDeletedKey)
        if list.isEmpty || (!defaultDeleted && !list.contains(where: { $0.id == Self.defaultID })) {
            list.insert(PortfolioInfo(id: Self.defaultID, name: "Main Portfolio", createdAt: Date()), at: 0)
            UserDefaults.standard.set(false, forKey: Self.defaultDeletedKey)
        }
        var active = UserDefaults.standard.string(forKey: Self.activeKey) ?? list[0].id
        if !list.contains(where: { $0.id == active }) { active = list[0].id }

        var opened: ModelContainer? = try? Self.makeContainer(id: active)
        if opened == nil {
            // Base du portefeuille illisible : on ouvre le premier portefeuille lisible
            for p in list where p.id != active {
                if let c = try? Self.makeContainer(id: p.id) { active = p.id; opened = c; break }
            }
        }
        guard let initial = opened else { fatalError("Could not create ModelContainer") }

        portfolios = list
        activeID = active
        container = initial
        containers[active] = initial
        UserDefaults.standard.set(active, forKey: Self.activeKey)
        persist()
    }

    // MARK: Conteneurs

    private static var storesDirectory: URL {
        let dir = URL.applicationSupportDirectory.appending(path: "BlueChip Portfolios", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func storeURL(for id: String) -> URL {
        storesDirectory.appending(path: "\(id).store")
    }

    private static func makeContainer(id: String) throws -> ModelContainer {
        let configuration: ModelConfiguration
        if id == defaultID {
            // Base historique de l'app (emplacement par défaut de SwiftData)
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        } else {
            configuration = ModelConfiguration("portfolio-\(id)", schema: schema, url: storeURL(for: id))
        }
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    /// Base d'un portefeuille (ouverte si besoin), utilisée aussi par la vue All Portfolios
    func container(for id: String) -> ModelContainer? { containerFor(id) }

    private func containerFor(_ id: String) -> ModelContainer? {
        if let c = containers[id] { return c }
        guard let c = try? Self.makeContainer(id: id) else { return nil }
        containers[id] = c
        return c
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(portfolios) {
            UserDefaults.standard.set(data, forKey: Self.listKey)
        }
    }

    // MARK: Actions

    func switchTo(_ id: String) {
        guard id != activeID, portfolios.contains(where: { $0.id == id }),
              let newContainer = containerFor(id) else { return }
        try? container.mainContext.save()
        // La clé active est écrite avant le rechargement : les clés UserDefaults du ViewModel en dépendent
        UserDefaults.standard.set(id, forKey: Self.activeKey)
        viewModel?.reloadForPortfolioSwitch(context: newContainer.mainContext)
        PageMemory.shared.reset()
        activeID = id
        container = newContainer
    }

    /// Crée un portefeuille vide. La configuration du portefeuille actuel est reprise
    /// (devise, fiscalité, fuseau, colonnes de frais, critères fondamentaux). Les indices de Benchmark partent vides.
    @discardableResult
    func create(name: String) -> String? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        let id = UUID().uuidString
        guard let newContainer = containerFor(id) else { return nil }

        let ctx = newContainer.mainContext
        let vm = viewModel
        let settings = AppSettings(preferredCurrency: vm?.preferredCurrency ?? "EUR")
        settings.dividendTaxRate = vm?.dividendTaxRate
        settings.userTimeZoneIdentifier = vm?.userTimeZoneIdentifier
        settings.transactionCustomColumns = vm?.transactionCustomColumns
        ctx.insert(settings)
        for c in vm?.fundamentalCriteria ?? [] {
            ctx.insert(FundamentalCriterion(id: c.id, name: c.name, section: c.section, weight: c.weight, type: c.type,
                                            isHigherBetter: c.isHigherBetter, premiumThreshold: c.premiumThreshold,
                                            standardThreshold: c.standardThreshold, referenceLink: c.referenceLink, order: c.order))
        }
        try? ctx.save()

        portfolios.append(PortfolioInfo(id: id, name: clean, createdAt: Date()))
        persist()
        return id
    }

    func rename(_ id: String, to name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let i = portfolios.firstIndex(where: { $0.id == id }) else { return }
        portfolios[i].name = clean
        persist()
    }

    /// On peut supprimer n'importe quel portefeuille tant qu'il en reste au moins un autre
    func canDelete(_ id: String) -> Bool { portfolios.count > 1 && portfolios.contains { $0.id == id } }

    /// Supprime un portefeuille. S'il est actif, on bascule d'abord sur un autre. Ses fichiers vont à la Corbeille.
    func delete(_ id: String) {
        guard canDelete(id) else { return }
        if id == activeID, let other = portfolios.first(where: { $0.id != id }) {
            switchTo(other.id)
            guard activeID != id else { return }
        }
        containers[id] = nil
        portfolios.removeAll { $0.id == id }
        persist()
        if id == Self.defaultID { UserDefaults.standard.set(true, forKey: Self.defaultDeletedKey) }

        let base = id == Self.defaultID
            ? ModelConfiguration(schema: Self.schema, isStoredInMemoryOnly: false).url
            : Self.storeURL(for: id)
        for suffix in ["", "-shm", "-wal"] {
            let url = URL(fileURLWithPath: base.path + suffix)
            if FileManager.default.fileExists(atPath: url.path) {
                try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
            }
        }
        let keySuffix = id == Self.defaultID ? "" : "_\(id)"
        for key in ["daily_baseline_snapshot", "daily_latest_snapshot", "notifiedAlerts"] {
            UserDefaults.standard.removeObject(forKey: key + keySuffix)
        }
    }
}

// =========================================================================
// MARK: - SÉLECTEUR DE PORTEFEUILLE (en-tête de la fenêtre)
// =========================================================================

struct PortfolioSwitcherButton: View {
    @ObservedObject private var store = PortfolioStore.shared
    @State private var showList = false
    @State private var showManager = false
    @State private var showAll = false

    static let openManagerNotification = Notification.Name("OpenPortfolioManager")
    static let openAllNotification = Notification.Name("OpenAllPortfolios")

    var body: some View {
        Button { showList.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: "briefcase.fill").font(.caption)
                Text(store.activeName).font(.callout).fontWeight(.semibold).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(Color.accentColor.opacity(0.12)))
            .foregroundColor(.accentColor)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Switch portfolio")
        .popover(isPresented: $showList, arrowEdge: .bottom) {
            PortfolioListPopover(onManage: { showList = false; showManager = true },
                                 onShowAll: { showList = false; showAll = true })
        }
        .sheet(isPresented: $showManager) { ManagePortfoliosSheet() }
        .sheet(isPresented: $showAll) { AllPortfoliosView() }
        .onReceive(NotificationCenter.default.publisher(for: Self.openManagerNotification)) { _ in showManager = true }
        .onReceive(NotificationCenter.default.publisher(for: Self.openAllNotification)) { _ in showAll = true }
    }
}

private struct PortfolioListPopover: View {
    @ObservedObject private var store = PortfolioStore.shared
    let onManage: () -> Void
    let onShowAll: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if store.portfolios.count > 1 {
                PortfolioRow(name: "All Portfolios", icon: "square.grid.2x2.fill", isActive: false, action: onShowAll)
                Divider().padding(.vertical, 4)
            }
            Text("PORTFOLIOS")
                .font(.caption2).fontWeight(.bold).tracking(1).foregroundColor(.secondary)
                .padding(.horizontal, 10).padding(.bottom, 4)
            ForEach(store.portfolios) { p in
                PortfolioRow(name: p.name, isActive: p.id == store.activeID) { store.switchTo(p.id) }
            }
            Divider().padding(.vertical, 4)
            PortfolioRow(name: "New or Manage Portfolios...", icon: "slider.horizontal.3", isActive: false, action: onManage)
        }
        .padding(8)
        .frame(width: 260)
    }
}

private struct PortfolioRow: View {
    let name: String
    var icon: String? = nil
    let isActive: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon ?? (isActive ? "checkmark.circle.fill" : "circle"))
                    .foregroundColor(isActive ? .accentColor : .secondary)
                    .frame(width: 16)
                Text(name).fontWeight(isActive ? .semibold : .regular).lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 6).fill(hovering ? Color.primary.opacity(0.07) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// =========================================================================
// MARK: - GESTION DES PORTEFEUILLES
// =========================================================================

struct ManagePortfoliosSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = PortfolioStore.shared
    @State private var newName = ""
    @State private var pendingDelete: PortfolioInfo? = nil

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Portfolios").font(.title2).fontWeight(.bold)
                    Text("Each portfolio has its own positions, transactions, dividends, watchlist and theses.")
                        .font(.callout).foregroundColor(.secondary)
                }
                Spacer()
                Button(action: { dismiss() }) {
                    Image(systemName: "xmark.circle.fill").font(.title2).foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(20)

            Divider()

            ScrollView {
                VStack(spacing: 10) {
                    ForEach(store.portfolios) { p in
                        ManagedPortfolioRow(info: p, onDelete: { pendingDelete = p })
                    }
                }
                .padding(20)
            }

            Divider()

            HStack(spacing: 10) {
                TextField("New portfolio name (e.g., PEA, Crypto)", text: $newName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(createPortfolio)
                Button("Create & Open", action: createPortfolio)
                    .buttonStyle(.borderedProminent)
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(20)
        }
        .frame(width: 560, height: 480)
        .sheet(item: $pendingDelete) { p in
            DeletePortfolioSheet(info: p) {
                pendingDelete = nil
                store.delete(p.id)
            }
        }
    }

    private func createPortfolio() {
        guard let id = store.create(name: newName) else { return }
        newName = ""
        dismiss()
        store.switchTo(id)
    }
}

private struct ManagedPortfolioRow: View {
    let info: PortfolioInfo
    let onDelete: () -> Void
    @ObservedObject private var store = PortfolioStore.shared
    @State private var name: String = ""

    private var isActive: Bool { info.id == store.activeID }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "briefcase.fill")
                .foregroundColor(isActive ? .accentColor : .secondary)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 7).fill((isActive ? Color.accentColor : Color.secondary).opacity(0.12)))
            TextField("Name", text: $name)
                .textFieldStyle(.plain)
                .font(.body.weight(.medium))
                .onSubmit { store.rename(info.id, to: name) }
            Spacer()
            if isActive {
                Text("Active")
                    .font(.caption).fontWeight(.semibold)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                    .foregroundColor(.accentColor)
            } else {
                Button("Open") { store.switchTo(info.id) }.controlSize(.small)
            }
            if store.canDelete(info.id) {
                Button(action: onDelete) { Image(systemName: "trash").foregroundColor(.red.opacity(0.8)) }
                    .buttonStyle(.plain)
                    .help("Delete portfolio")
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(NSColor.controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(isActive ? Color.accentColor.opacity(0.4) : Color.primary.opacity(0.08), lineWidth: 1))
        .onAppear { name = info.name }
        .onChange(of: name) { _, newValue in store.rename(info.id, to: newValue) }
    }
}

// =========================================================================
// MARK: - SUPPRESSION (confirmation en tapant le nom, comme sur GitHub)
// =========================================================================

private struct DeletePortfolioSheet: View {
    let info: PortfolioInfo
    let onConfirm: () -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = PortfolioStore.shared
    @State private var typedName = ""

    private var matches: Bool { typedName == info.name }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title2).foregroundColor(.red)
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.red.opacity(0.12)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Delete \(info.name)").font(.title3).fontWeight(.bold)
                    Text("This cannot be undone from BlueChip.").font(.callout).foregroundColor(.secondary)
                }
            }

            Text("All positions, transactions, dividends, watchlist items and theses of this portfolio will be deleted. The database files are moved to the Trash.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)

            if info.id == store.activeID {
                Label("This is the open portfolio. BlueChip will switch to another one first.", systemImage: "arrow.triangle.swap")
                    .font(.callout).foregroundColor(.orange)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("To confirm, type \"\(info.name)\" below:")
                    .font(.callout)
                TextField(info.name, text: $typedName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { if matches { onConfirm() } }
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(role: .destructive) { onConfirm() } label: {
                    Text("Delete this portfolio")
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(!matches)
            }
        }
        .padding(24)
        .frame(width: 460)
    }
}

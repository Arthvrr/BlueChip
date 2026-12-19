import SwiftUI
import Combine
import UserNotifications

// =========================================================================
// TO DO PERSONNELLE (façon Rappels) : saisie par l'utilisateur, date + heure optionnelles,
// notification à l'échéance. Stockée en JSON dans UserDefaults (pas de changement du schéma SwiftData).
// =========================================================================

struct UserTodo: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var notes: String = ""
    var dueDate: Date? = nil
    var hasTime: Bool = false
    var isDone: Bool = false
    var createdAt = Date()
    var completedAt: Date? = nil

    /// Moment de la notification (9:00 si aucune heure n'est indiquée)
    var fireDate: Date? {
        guard let due = dueDate else { return nil }
        return hasTime ? due : Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: due)
    }

    var isOverdue: Bool {
        guard !isDone, let due = dueDate else { return false }
        return hasTime ? due < Date() : Calendar.current.startOfDay(for: due) < Calendar.current.startOfDay(for: Date())
    }
}

final class TodoStore: ObservableObject {
    static let shared = TodoStore()
    static let openEditorNotification = NSNotification.Name("OpenAddTodo")

    private let key = "user_todos_v1"
    @Published private(set) var todos: [UserTodo] = []

    private init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([UserTodo].self, from: data) {
            todos = decoded
        }
    }

    /// À faire : en retard / datées d'abord (par échéance), puis sans date (les plus récentes en bas)
    var open: [UserTodo] {
        todos.filter { !$0.isDone }.sorted { a, b in
            switch (a.dueDate, b.dueDate) {
            case let (x?, y?): return x < y
            case (.some, .none): return true
            case (.none, .some): return false
            default: return a.createdAt < b.createdAt
            }
        }
    }
    var completed: [UserTodo] { todos.filter { $0.isDone }.sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) } }

    func upsert(_ todo: UserTodo) {
        if let i = todos.firstIndex(where: { $0.id == todo.id }) { todos[i] = todo } else { todos.append(todo) }
        persist()
        schedule(todo)
    }

    func toggle(_ todo: UserTodo) {
        var t = todo
        t.isDone.toggle()
        t.completedAt = t.isDone ? Date() : nil
        upsert(t)
    }

    func delete(_ todo: UserTodo) {
        cancel(todo)
        todos.removeAll { $0.id == todo.id }
        persist()
    }

    func clearCompleted() {
        completed.forEach(cancel)
        todos.removeAll { $0.isDone }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(todos) { UserDefaults.standard.set(data, forKey: key) }
    }

    private func notificationID(_ todo: UserTodo) -> String { "todo-\(todo.id.uuidString)" }

    private func cancel(_ todo: UserTodo) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [notificationID(todo)])
    }

    private func schedule(_ todo: UserTodo) {
        cancel(todo)
        guard !todo.isDone, let fire = todo.fireDate, fire > Date() else { return }
        let content = UNMutableNotificationContent()
        content.title = "To Do"
        content.body = todo.title
        if !todo.notes.isEmpty { content.subtitle = todo.notes }
        content.sound = .default
        content.userInfo = ["tab": AppTab.overview.rawValue]
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        let request = UNNotificationRequest(identifier: notificationID(todo), content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
        UNUserNotificationCenter.current().add(request)
    }
}

// MARK: - Texte de l'échéance

func todoDueText(_ todo: UserTodo) -> String? {
    guard let due = todo.dueDate else { return nil }
    let cal = Calendar.current
    let day: String
    if cal.isDateInToday(due) { day = "Today" }
    else if cal.isDateInTomorrow(due) { day = "Tomorrow" }
    else if cal.isDateInYesterday(due) { day = "Yesterday" }
    else { day = due.formatted(.dateTime.day().month(.abbreviated).year(cal.isDate(due, equalTo: Date(), toGranularity: .year) ? .omitted : .defaultDigits)) }
    return todo.hasTime ? "\(day), \(due.formatted(date: .omitted, time: .shortened))" : day
}

// MARK: - Éditeur (ajout / modification)

struct TodoEditorView: View {
    @Environment(\.dismiss) private var dismiss
    let existing: UserTodo?

    @State private var title = ""
    @State private var notes = ""
    @State private var hasDate = false
    @State private var hasTime = false
    @State private var date = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date().addingTimeInterval(86_400)) ?? Date()

    init(todo: UserTodo? = nil) {
        existing = todo
        if let t = todo {
            _title = State(initialValue: t.title)
            _notes = State(initialValue: t.notes)
            _hasDate = State(initialValue: t.dueDate != nil)
            _hasTime = State(initialValue: t.hasTime)
            if let d = t.dueDate { _date = State(initialValue: d) }
        }
    }

    private var canSave: Bool { !title.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label(existing == nil ? "New To Do" : "Edit To Do", systemImage: "checklist").font(.title3.bold())
                Spacer()
            }
            TextField("Title", text: $title).textFieldStyle(.roundedBorder).font(.body)
            TextField("Notes (optional)", text: $notes, axis: .vertical).lineLimit(2...5).textFieldStyle(.roundedBorder)
            Divider()
            Toggle(isOn: $hasDate.animation()) { Label("Date", systemImage: "calendar") }
            if hasDate {
                DatePicker("Day", selection: $date, displayedComponents: .date).datePickerStyle(.field)
                Toggle(isOn: $hasTime.animation()) { Label("Time", systemImage: "clock") }
                if hasTime {
                    DatePicker("Time", selection: $date, displayedComponents: .hourAndMinute).datePickerStyle(.field)
                }
                Text(hasTime ? "You will get a notification at this time." : "You will get a notification at 9:00 that day.")
                    .font(.caption).foregroundColor(.secondary)
            }
            Spacer(minLength: 0)
            HStack {
                if let existing {
                    Button(role: .destructive) { TodoStore.shared.delete(existing); dismiss() } label: { Text("Delete") }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).disabled(!canSave)
            }
        }
        .padding(22)
        .frame(width: 420)
    }

    private func save() {
        var t = existing ?? UserTodo(title: "")
        t.title = title.trimmingCharacters(in: .whitespaces)
        t.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        t.dueDate = hasDate ? (hasTime ? date : Calendar.current.startOfDay(for: date)) : nil
        t.hasTime = hasDate && hasTime
        if hasDate { NotificationManager.shared.requestAuthorization() }
        TodoStore.shared.upsert(t)
        dismiss()
    }
}

// MARK: - Carte "To Do" de l'Overview

struct OverviewTodoCard: View {
    let privacyMode: Bool
    @ObservedObject private var store = TodoStore.shared

    @State private var quickTitle = ""
    @State private var editing: UserTodo? = nil
    @State private var showAll = false
    @State private var showCompleted = false

    private let visibleCount = 7

    var body: some View {
        let open = store.open
        let completed = store.completed
        OverviewCard(title: "To Do", icon: "checklist", color: .orange) {
            HStack(spacing: 8) {
                if !open.isEmpty {
                    Text("\(open.count)").font(.caption.bold()).padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Capsule().fill(Color.orange.opacity(0.15))).foregroundColor(.orange)
                        .blur(radius: privacyMode ? 4 : 0)
                }
                Button { NotificationCenter.default.post(name: TodoStore.openEditorNotification, object: nil) } label: {
                    Image(systemName: "plus.circle.fill").font(.title3).foregroundColor(.orange)
                }
                .buttonStyle(.plain).help("New To Do (⌘D)")
            }
        } content: {
            // Ajout rapide
            HStack(spacing: 8) {
                Image(systemName: "plus").foregroundColor(.secondary)
                TextField("Add a to-do and press Return", text: $quickTitle)
                    .textFieldStyle(.plain)
                    .onSubmit {
                        let t = quickTitle.trimmingCharacters(in: .whitespaces)
                        guard !t.isEmpty else { return }
                        store.upsert(UserTodo(title: t))
                        quickTitle = ""
                    }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.gray.opacity(0.08)))

            if open.isEmpty {
                Label("All clear, nothing to do.", systemImage: "checkmark.seal.fill")
                    .foregroundColor(.green).font(.callout).padding(.vertical, 4)
            } else {
                VStack(spacing: 4) {
                    ForEach(showAll ? open : Array(open.prefix(visibleCount))) { todo in row(todo) }
                }
                if open.count > visibleCount {
                    Button(showAll ? "Show less" : "Show \(open.count - visibleCount) more") { withAnimation { showAll.toggle() } }
                        .buttonStyle(.link).font(.caption)
                }
            }

            if !completed.isEmpty {
                HStack {
                    Button { withAnimation { showCompleted.toggle() } } label: {
                        Label("Completed (\(completed.count))", systemImage: showCompleted ? "chevron.down" : "chevron.right")
                            .font(.caption.bold()).foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    if showCompleted {
                        Button("Clear") { store.clearCompleted() }.buttonStyle(.link).font(.caption)
                    }
                }
                if showCompleted {
                    VStack(spacing: 4) { ForEach(completed.prefix(10)) { todo in row(todo) } }
                }
            }
        }
        .sheet(item: $editing) { todo in TodoEditorView(todo: todo) }
    }

    private func row(_ todo: UserTodo) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button { withAnimation { store.toggle(todo) } } label: {
                Image(systemName: todo.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundColor(todo.isDone ? .orange : .secondary)
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 2) {
                Text(todo.title).font(.callout.weight(.medium))
                    .strikethrough(todo.isDone).foregroundColor(todo.isDone ? .secondary : .primary)
                    .lineLimit(2)
                if !todo.notes.isEmpty {
                    Text(todo.notes).font(.caption).foregroundColor(.secondary).lineLimit(1)
                }
                if let due = todoDueText(todo) {
                    Label(due, systemImage: todo.hasTime ? "bell" : "calendar")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(todo.isOverdue ? .red : .secondary)
                        .blur(radius: privacyMode ? 4 : 0)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6).padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(todo.isOverdue ? Color.red.opacity(0.06) : Color.gray.opacity(0.04)))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { editing = todo }
        .contextMenu {
            Button("Edit…") { editing = todo }
            Button(todo.isDone ? "Mark as not done" : "Mark as done") { store.toggle(todo) }
            Divider()
            Button("Delete", role: .destructive) { store.delete(todo) }
        }
        .help("Double-click to edit")
    }
}

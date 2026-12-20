import SwiftUI
import UniformTypeIdentifiers // NOUVEAU : Requis pour l'export .ical
import SwiftData // <-- NOUVEAU
import Combine

// =========================================================================
// MARK: - US MARKET HOLIDAY CALCULATOR
// =========================================================================

struct MarketHoliday: Identifiable {
    let id = UUID()
    let name: String
    let date: Date
}

struct USMarketHolidayHelper {
    
    static func adjustForWeekend(_ date: Date) -> Date {
        let cal = Calendar.current
        let weekday = cal.component(.weekday, from: date)
        if weekday == 7 { // Samedi
            return cal.date(byAdding: .day, value: -1, to: date) ?? date
        } else if weekday == 1 { // Dimanche
            return cal.date(byAdding: .day, value: 1, to: date) ?? date
        }
        return date
    }
    
    static func calculateEaster(year: Int) -> Date? {
        let a = year % 19
        let b = year / 100
        let c = year % 100
        let d = b / 4
        let e = b % 4
        let f = (b + 8) / 25
        let g = (b - f + 1) / 3
        let h = (19 * a + b - d - g + 15) % 30
        let i = c / 4
        let k = c % 4
        let l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let month = (h + l - 7 * m + 114) / 31
        let day = ((h + l - 7 * m + 114) % 31) + 1
        
        var comps = DateComponents()
        comps.year = year; comps.month = month; comps.day = day
        return Calendar.current.date(from: comps)
    }
    
    static func nthWeekday(nth: Int, weekday: Int, month: Int, year: Int) -> Date? {
        var comps = DateComponents()
        comps.year = year; comps.month = month; comps.weekday = weekday; comps.weekdayOrdinal = nth
        return Calendar.current.date(from: comps)
    }
    
    static func lastWeekday(weekday: Int, month: Int, year: Int) -> Date? {
        let cal = Calendar.current
        var comps = DateComponents()
        comps.year = year; comps.month = month + 1; comps.day = 0
        guard let lastDay = cal.date(from: comps) else { return nil }
        var current = lastDay
        while cal.component(.weekday, from: current) != weekday {
            current = cal.date(byAdding: .day, value: -1, to: current)!
        }
        return current
    }
    
    static func getHolidays(forYear year: Int) -> [MarketHoliday] {
        var holidays: [MarketHoliday] = []
        let cal = Calendar.current
        
        func addFixed(_ name: String, month: Int, day: Int) {
            var comps = DateComponents(year: year, month: month, day: day)
            if let rawDate = cal.date(from: comps) {
                let adjDate = adjustForWeekend(rawDate)
                holidays.append(MarketHoliday(name: name, date: adjDate))
            }
        }
        
        addFixed("New Year's Day", month: 1, day: 1)
        if let mlk = nthWeekday(nth: 3, weekday: 2, month: 1, year: year) { holidays.append(MarketHoliday(name: "Martin Luther King Jr. Day", date: mlk)) }
        if let pres = nthWeekday(nth: 3, weekday: 2, month: 2, year: year) { holidays.append(MarketHoliday(name: "Presidents' Day", date: pres)) }
        if let easter = calculateEaster(year: year), let gf = cal.date(byAdding: .day, value: -2, to: easter) { holidays.append(MarketHoliday(name: "Good Friday", date: gf)) }
        if let mem = lastWeekday(weekday: 2, month: 5, year: year) { holidays.append(MarketHoliday(name: "Memorial Day", date: mem)) }
        addFixed("Juneteenth National Independence Day", month: 6, day: 19)
        addFixed("Independence Day", month: 7, day: 4)
        if let labor = nthWeekday(nth: 1, weekday: 2, month: 9, year: year) { holidays.append(MarketHoliday(name: "Labor Day", date: labor)) }
        if let thanksgiving = nthWeekday(nth: 4, weekday: 5, month: 11, year: year) { holidays.append(MarketHoliday(name: "Thanksgiving Day", date: thanksgiving)) }
        addFixed("Christmas Day", month: 12, day: 25)
        
        return holidays
    }
}

// =========================================================================
// MARK: - MAIN CALENDAR VIEW
// =========================================================================

struct CalendarView: View {
    @ObservedObject var viewModel: PortfolioViewModel
    @Binding var privacyMode: Bool
    @Environment(\.modelContext) private var context // <-- NOUVEAU
    
    @State private var selectedDate: Date = Date()
    @State private var showAddEventSheet: Bool = false
    @State private var editingEvent: CalendarEvent? = nil
    @State private var detailEvent: CalendarEvent? = nil
    
    // Filtres
    @State private var searchText: String = ""
    @State private var selectedTypeFilter: CalendarEventType? = nil
    @State private var selectedTickerFilter: String = ""
    
    var months: [Date] {
        let calendar = Calendar.current
        let today = Date()
        guard let currentMonthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: today)) else { return [] }
        return (0..<12).compactMap { calendar.date(byAdding: .month, value: $0, to: currentMonthStart) }
    }
    
    var marketHolidays: [MarketHoliday] {
        let currentYear = Calendar.current.component(.year, from: Date())
        return USMarketHolidayHelper.getHolidays(forYear: currentYear) + USMarketHolidayHelper.getHolidays(forYear: currentYear + 1)
    }
    
    var availableTickers: [String] {
        let pTickers = viewModel.positions.map { $0.ticker }
        let wTickers = viewModel.watchlistItems.map { $0.ticker }
        // Ajout de "MARKET" pour les événements macro générés
        return Array(Set(pTickers + wTickers + ["MARKET"])).sorted()
    }
    
    // NOUVEAU : Moteur de génération des événements automatiques (Macro + Anniversaires)
    var allVirtualEvents: [CalendarEvent] {
        var events = viewModel.calendarEvents
        let currentYear = Calendar.current.component(.year, from: Date())
        let yearsToScan = [currentYear - 1, currentYear, currentYear + 1]
        
        // 1. GÉNÉRATION DES 4 SORCIÈRES (Quadruple Witching)
        for year in yearsToScan {
            for month in [3, 6, 9, 12] {
                // Le 3e Vendredi (weekday = 6)
                if let witchingDate = USMarketHolidayHelper.nthWeekday(nth: 3, weekday: 6, month: month, year: year) {
                    events.append(CalendarEvent(id: UUID(), date: witchingDate, type: .macro, ticker: "MARKET", note: "Quadruple Witching Day (Options & Futures Expiration)"))
                }
            }
        }
        
        // 2. GÉNÉRATION DES ANNIVERSAIRES D'ACHAT
        for pos in viewModel.positions {
            let pDate: Date? = pos.purchaseDate
            if let purchaseDate = pDate {
                let purchaseYear = Calendar.current.component(.year, from: purchaseDate)
                
                for targetYear in yearsToScan {
                    let yearsHeld = targetYear - purchaseYear
                    if yearsHeld > 0 {
                        var comps = Calendar.current.dateComponents([.month, .day], from: purchaseDate)
                        comps.year = targetYear
                        if let annivDate = Calendar.current.date(from: comps) {
                            events.append(CalendarEvent(id: UUID(), date: annivDate, type: .anniversary, ticker: pos.ticker, note: "Holding for \(yearsHeld) Year(s)! 🎉"))
                        }
                    }
                }
            }
        }
        
        return events
    }
    
    var filteredEvents: [CalendarEvent] {
        allVirtualEvents.filter { event in
            let matchesSearch = searchText.isEmpty ||
                event.ticker.localizedCaseInsensitiveContains(searchText) ||
                event.note.localizedCaseInsensitiveContains(searchText) ||
                event.type.rawValue.localizedCaseInsensitiveContains(searchText)
            
            let matchesType = selectedTypeFilter == nil || event.type == selectedTypeFilter
            let matchesTicker = selectedTickerFilter.isEmpty || event.ticker == selectedTickerFilter
            
            return matchesSearch && matchesType && matchesTicker
        }
    }
    
    var upcomingEvents: [CalendarEvent] {
        let startOfToday = Calendar.current.startOfDay(for: Date())
        return filteredEvents
            .filter { Calendar.current.startOfDay(for: $0.date) >= startOfToday }
            .sorted { $0.date < $1.date }
            .prefix(5)
            .map { $0 }
    }
    
    // Fonction qui détermine si un événement est virtuel (pour bloquer l'édition)
    func isVirtualEvent(_ event: CalendarEvent) -> Bool {
        return !viewModel.calendarEvents.contains(where: { $0.id == event.id })
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(spacing: 24) {
                
                // HEADER
                HStack {
                    //Text("Investor Calendar").font(.title).fontWeight(.bold)
                    Spacer()
                    
                    // NOUVEAU : Bouton Export iCal
                    Button(action: exportToICal) {
                        Label("Export .ical", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.bordered)
                    
                    Button(action: {
                        selectedDate = Date()
                        showAddEventSheet = true
                    }) {
                        Label("Add Event", systemImage: "calendar.badge.plus")
                    }
                    .buttonStyle(.borderedProminent)
                }
                
                CalendarFiltersSection(
                    searchText: $searchText,
                    selectedTypeFilter: $selectedTypeFilter,
                    selectedTickerFilter: $selectedTickerFilter,
                    availableTickers: availableTickers
                )
                
                UpcomingEventsSummarySection(
                    events: upcomingEvents,
                    isVirtual: isVirtualEvent,
                    onDetail: { event in detailEvent = event },
                    onEdit: { event in editingEvent = event },
                    onDelete: { id in
                        if let evtToDelete = viewModel.calendarEvents.first(where: { $0.id == id }) {
                            context.delete(evtToDelete)
                            viewModel.calendarEvents.removeAll { $0.id == id }
                            // Annulation si supprimé depuis l'accueil
                            NotificationManager.shared.cancelScheduledNotification(identifier: id.uuidString)
                        }
                    }
                )
                
                VStack(spacing: 32) {
                    ForEach(months, id: \.self) { monthDate in
                        FullWidthMonthView(
                            month: monthDate,
                            events: filteredEvents,
                            marketHolidays: marketHolidays,
                            selectedDate: $selectedDate,
                            isVirtual: isVirtualEvent,
                            onAddEvent: { date in
                                selectedDate = date
                                showAddEventSheet = true
                            },
                            onDetailEvent: { event in
                                detailEvent = event
                            },
                            onEditEvent: { event in
                                editingEvent = event
                            }
                        )
                    }
                }
                
                BlueChipWatermark()
            }
            .padding()
        }
        .rememberScroll(tab: .calendar)
        .sheet(isPresented: $showAddEventSheet) {
            AddEditEventSheet(viewModel: viewModel, event: nil, initialDate: selectedDate)
        }
        .sheet(item: $editingEvent) { event in
            AddEditEventSheet(viewModel: viewModel, event: event, initialDate: event.date)
        }
        .sheet(item: $detailEvent) { event in
            EventDetailSheet(viewModel: viewModel, event: event, isVirtual: isVirtualEvent(event), onEdit: {
                detailEvent = nil
                editingEvent = event
            })
        }
    }
    
    // NOUVEAU : Fonction d'exportation de tous les événements au format .ics standard
    func exportToICal() {
        var icalString = """
        BEGIN:VCALENDAR
        VERSION:2.0
        PRODID:-//BlueChip//Portfolio Calendar//EN
        CALSCALE:GREGORIAN
        
        """
        
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        df.timeZone = TimeZone(secondsFromGMT: 0)
        
        for event in allVirtualEvents {
            let startStr = df.string(from: event.date)
            // Événement d'une heure par défaut pour la comptabilité iCal
            let endStr = df.string(from: event.date.addingTimeInterval(3600))
            let summary = "[\(event.type.rawValue)] \(event.ticker) - \(event.note)".replacingOccurrences(of: "\n", with: " ")
            
            icalString += """
            BEGIN:VEVENT
            DTSTAMP:\(startStr)
            DTSTART:\(startStr)
            DTEND:\(endStr)
            SUMMARY:\(summary)
            END:VEVENT
            
            """
        }
        
        icalString += "END:VCALENDAR"
        
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "ics")!]
        panel.nameFieldStringValue = "BlueChip_Calendar.ics"
        
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try icalString.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                debugLog("Failed to export iCal file: \(error)")
            }
        }
    }
}

// =========================================================================
// MARK: - SECTION BARRE DE RECHERCHE & FILTRES
// =========================================================================

struct CalendarFiltersSection: View {
    @Binding var searchText: String
    @Binding var selectedTypeFilter: CalendarEventType?
    @Binding var selectedTickerFilter: String
    let availableTickers: [String]
    
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 16) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                    TextField("Search ticker, note, event type…", text: $searchText)
                        .textFieldStyle(.plain)
                    if !searchText.isEmpty {
                        Button(action: { searchText = "" }) {
                            Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                        }.buttonStyle(.plain)
                    }
                }
                .padding(8)
                .background(Color(NSColor.windowBackgroundColor))
                .cornerRadius(8)
                
                Picker("Stock:", selection: $selectedTickerFilter) {
                    Text("All Stocks").tag("")
                    ForEach(availableTickers, id: \.self) { t in
                        Text(t).tag(t)
                    }
                }
                .frame(width: 180)
            }
            
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button(action: { selectedTypeFilter = nil }) {
                        Text("All Types")
                            .font(.caption)
                            .fontWeight(selectedTypeFilter == nil ? .bold : .medium)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(selectedTypeFilter == nil ? Color.blue : Color(NSColor.windowBackgroundColor))
                            .foregroundColor(selectedTypeFilter == nil ? .white : .primary)
                            .cornerRadius(12)
                    }
                    .buttonStyle(.plain)
                    
                    ForEach(CalendarEventType.allCases, id: \.self) { type in
                        let isSelected = selectedTypeFilter == type
                        Button(action: {
                            selectedTypeFilter = isSelected ? nil : type
                        }) {
                            HStack(spacing: 4) {
                                Circle().fill(type.color).frame(width: 6, height: 6)
                                Text(type.rawValue).font(.caption).fontWeight(isSelected ? .bold : .medium)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(isSelected ? type.color.opacity(0.25) : Color(NSColor.windowBackgroundColor))
                            .overlay(Capsule().stroke(isSelected ? type.color : Color.clear, lineWidth: 1))
                            .foregroundColor(isSelected ? type.color : .primary)
                            .cornerRadius(12)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
        .shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

// =========================================================================
// MARK: - RÉSUMÉ DES 5 PROCHAINS ÉVÉNEMENTS
// =========================================================================

struct UpcomingEventsSummarySection: View {
    let events: [CalendarEvent]
    let isVirtual: (CalendarEvent) -> Bool
    let onDetail: (CalendarEvent) -> Void
    let onEdit: (CalendarEvent) -> Void
    let onDelete: (UUID) -> Void
    
    let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "bell.fill").foregroundColor(.blue)
                Text("Next Upcoming Events").font(.title2).fontWeight(.bold).foregroundColor(.secondary)
            }
            
            if events.isEmpty {
                HStack {
                    Text("- No upcoming events scheduled.").foregroundColor(.secondary).italic()
                    Spacer()
                }
                .padding(.vertical, 8)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(events) { event in
                        let isToday = Calendar.current.isDateInToday(event.date)
                        let virtual = isVirtual(event)
                        
                        HStack(spacing: 12) {
                            Text("•")
                                .font(.title3)
                                .fontWeight(.bold)
                                .foregroundColor(event.type.color)
                            
                            if isToday {
                                Text("TODAY")
                                    .font(.caption2)
                                    .fontWeight(.bold)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.red)
                                    .foregroundColor(.white)
                                    .cornerRadius(4)
                            }
                            
                            Text(dateFormatter.string(from: event.date))
                                .font(.subheadline)
                                .fontWeight(.semibold)
                                .foregroundColor(isToday ? .red : .secondary)
                                .frame(width: 100, alignment: .leading)
                            
                            HStack(spacing: 6) {
                                Text(event.ticker).stockDetailLink(event.ticker)
                                    .font(.subheadline)
                                    .fontWeight(.bold)
                                
                                Text("—")
                                    .foregroundColor(.secondary)
                                
                                Text(event.type.rawValue)
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                    .foregroundColor(event.type.color)
                            }
                            
                            if !event.note.isEmpty {
                                Text("(\(event.note))")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            
                            Spacer()
                            
                            if virtual {
                                Text("(Generated Automatically)").font(.caption2).foregroundColor(.secondary.opacity(0.6))
                            } else {
                                Text("(Click 1x detail / 2x edit)").font(.caption2).foregroundColor(.secondary.opacity(0.6))
                                HStack(spacing: 8) {
                                    Button(action: { onDelete(event.id) }) {
                                        Image(systemName: "trash").font(.caption).foregroundColor(.red.opacity(0.7))
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            if !virtual { onEdit(event) }
                        }
                        .onTapGesture(count: 1) {
                            onDetail(event)
                        }
                        
                        if event.id != events.last?.id {
                            Divider()
                        }
                    }
                }
            }
        }
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
        .shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

// =========================================================================
// MARK: - VUE D'UN MOIS PLEINE LARGEUR
// =========================================================================

struct FullWidthMonthView: View {
    let month: Date
    let events: [CalendarEvent]
    let marketHolidays: [MarketHoliday]
    @Binding var selectedDate: Date
    let isVirtual: (CalendarEvent) -> Bool
    let onAddEvent: (Date) -> Void
    let onDetailEvent: (CalendarEvent) -> Void
    let onEditEvent: (CalendarEvent) -> Void
    
    let daysOfWeek = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    
    var monthYearTitle: String {
        let f = DateFormatter()
        f.dateFormat = "MMMM yyyy"
        return f.string(from: month).capitalized
    }
    
    var daysInMonth: [Date?] {
        let calendar = Calendar.current
        guard let monthInterval = calendar.range(of: .day, in: .month, for: month),
              let monthFirstWeek = calendar.dateInterval(of: .month, for: month) else { return [] }
        
        let firstDayOfMonth = monthFirstWeek.start
        var firstWeekday = calendar.component(.weekday, from: firstDayOfMonth) - 2
        if firstWeekday < 0 { firstWeekday += 7 }
        
        var days: [Date?] = Array(repeating: nil, count: firstWeekday)
        
        for dayOffset in 0..<monthInterval.count {
            if let date = calendar.date(byAdding: .day, value: dayOffset, to: firstDayOfMonth) {
                days.append(date)
            }
        }
        
        while days.count % 7 != 0 {
            days.append(nil)
        }
        
        return days
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(monthYearTitle)
                    .font(.title2)
                    .fontWeight(.bold)
                    .foregroundColor(.blue)
                Spacer()
            }
            .padding(.horizontal, 4)
            
            HStack(spacing: 0) {
                ForEach(daysOfWeek, id: \.self) { day in
                    Text(day)
                        .font(.subheadline)
                        .fontWeight(.bold)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 8)
            .background(Color(NSColor.windowBackgroundColor))
            .cornerRadius(8)
            
            let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(0..<daysInMonth.count, id: \.self) { index in
                    if let date = daysInMonth[index] {
                        let dayEvents = events.filter { Calendar.current.isDate($0.date, inSameDayAs: date) }
                        let holiday = marketHolidays.first { Calendar.current.isDate($0.date, inSameDayAs: date) }
                        
                        FullWidthDayCellView(
                            date: date,
                            events: dayEvents,
                            holiday: holiday,
                            isSelected: Calendar.current.isDate(date, inSameDayAs: selectedDate),
                            isVirtual: isVirtual,
                            onTapDay: {
                                selectedDate = date
                                onAddEvent(date)
                            },
                            onDetailEvent: onDetailEvent,
                            onEditEvent: onEditEvent
                        )
                    } else {
                        Color.clear
                            .frame(height: 90)
                    }
                }
            }
        }
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
        .shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

// CELLULE D'UN JOUR PLEINE LARGEUR
struct FullWidthDayCellView: View {
    let date: Date
    let events: [CalendarEvent]
    let holiday: MarketHoliday?
    let isSelected: Bool
    let isVirtual: (CalendarEvent) -> Bool
    let onTapDay: () -> Void
    let onDetailEvent: (CalendarEvent) -> Void
    let onEditEvent: (CalendarEvent) -> Void
    
    var isToday: Bool { Calendar.current.isDateInToday(date) }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("\(Calendar.current.component(.day, from: date))")
                    .font(.system(size: 13, weight: isToday || isSelected ? .bold : .semibold))
                    .foregroundColor(isToday ? .white : (isSelected ? .blue : .primary))
                    .frame(width: 22, height: 22)
                    .background(isToday ? Color.blue : (isSelected ? Color.blue.opacity(0.2) : Color.clear))
                    .clipShape(Circle())
                
                if isToday {
                    Text("TODAY")
                        .font(.system(size: 8, weight: .bold))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.red)
                        .foregroundColor(.white)
                        .cornerRadius(3)
                }
                
                Spacer()
                
                Button(action: onTapDay) {
                    Image(systemName: "plus")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .opacity(0.6)
            }
            .padding(.horizontal, 4)
            .padding(.top, 4)
            
            if let hol = holiday {
                HStack(spacing: 2) {
                    Text("🔒 Market Closed")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.red)
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(Color.red.opacity(0.12))
                .cornerRadius(4)
                .help(hol.name)
            }
            
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 3) {
                    ForEach(events) { event in
                        let virtual = isVirtual(event)
                        HStack(spacing: 4) {
                            Circle().fill(event.type.color).frame(width: 5, height: 5)
                            Text(event.ticker)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.primary)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(event.type.color.opacity(0.18))
                        .cornerRadius(4)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            if !virtual { onEditEvent(event) }
                        }
                        .onTapGesture(count: 1) {
                            onDetailEvent(event)
                        }
                    }
                }
            }
        }
        .frame(height: 90)
        .frame(maxWidth: .infinity)
        .background(holiday != nil ? Color.red.opacity(0.03) : Color(NSColor.windowBackgroundColor).opacity(isSelected ? 0.9 : 0.4))
        .cornerRadius(8)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(isToday ? Color.blue.opacity(0.6) : (isSelected ? Color.blue.opacity(0.3) : Color.gray.opacity(0.15)), lineWidth: 1))
    }
}

struct EventDetailSheet: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject var viewModel: PortfolioViewModel
    let event: CalendarEvent
    let isVirtual: Bool
    let onEdit: () -> Void
    
    var dateString: String {
        let f = DateFormatter()
        f.dateStyle = .full
        f.timeStyle = .none
        return f.string(from: event.date)
    }
    
    // Calcul natif ultra-précis qui respecte les changements d'heure d'été/hiver (DST)
    var localTimeConverted: String {
        guard event.hasTime else { return "" }
        
        let usFormatter = DateFormatter()
        usFormatter.timeZone = TimeZone(identifier: "America/New_York")
        usFormatter.dateFormat = "h:mm a"
        
        let localFormatter = DateFormatter()
        localFormatter.timeZone = TimeZone.current // L'appareil gère le DST automatiquement
        localFormatter.dateFormat = "h:mm a"
        
        let localStr = localFormatter.string(from: event.date)
        let usStr = usFormatter.string(from: event.date)
        
        return "(\(usStr) ET = \(localStr) Local)"
    }

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Circle().fill(event.type.color).frame(width: 12, height: 12)
                Text(event.type.rawValue).font(.title2).fontWeight(.bold).foregroundColor(event.type.color)
                Spacer()
                Button(action: { dismiss() }) { Image(systemName: "xmark.circle.fill").font(.title2).foregroundColor(.secondary) }.buttonStyle(.plain)
            }
            Divider()
            
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Stock Ticker:").fontWeight(.semibold).foregroundColor(.secondary).frame(width: 120, alignment: .leading)
                    Text(event.ticker).font(.title3).fontWeight(.bold)
                }
                
                HStack {
                    Text("Scheduled Date:").fontWeight(.semibold).foregroundColor(.secondary).frame(width: 120, alignment: .leading)
                    Text(dateString).font(.subheadline)
                    Text(localTimeConverted).font(.caption).foregroundColor(.blue).fontWeight(.bold)
                }
                
                if !event.urlLink.isEmpty, let url = URL(string: event.urlLink) {
                    HStack {
                        Text("Webcast / Info:").fontWeight(.semibold).foregroundColor(.secondary).frame(width: 120, alignment: .leading)
                        Link(destination: url) {
                            Label("Open Link", systemImage: "link").font(.caption).fontWeight(.bold)
                        }
                    }
                }
                
                // --- SECTION EARNINGS & DELTAS ---
                if event.type.isResults && (event.estRevenue != nil || event.estEPS != nil) {
                    GroupBox("Earnings Estimates vs Actuals") {
                        VStack(spacing: 12) {
                            if event.estRevenue != nil || event.actRevenue != nil {
                                deltaRow(title: "Revenue", est: event.estRevenue, act: event.actRevenue, isCurrency: true)
                            }
                            if event.estEPS != nil || event.actEPS != nil {
                                deltaRow(title: "EPS", est: event.estEPS, act: event.actEPS, isCurrency: true)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                
                // --- SECTION DIVIDENDES ---
                if event.type.rawValue.lowercased().contains("dividend") {
                    if let pos = viewModel.positions.first(where: { $0.ticker == event.ticker }) {
                        let paymentsPerYear = max(1.0, Double(pos.dividendMonths.count))
                        let singlePaymentPerShareUSD = pos.annualDividendNet / paymentsPerYear
                        let totalGrossUSD = singlePaymentPerShareUSD * pos.quantity
                        let singlePaymentGrossEUR = totalGrossUSD * pos.conversionRate
                        let singlePaymentNetEUR = singlePaymentGrossEUR * 0.85
                        let currencyCode = viewModel.preferredCurrency
                        
                        GroupBox("Estimated Dividend Payout") {
                            VStack(spacing: 12) {
                                HStack {
                                    Text("Portfolio Holdings:").font(.caption).foregroundColor(.secondary)
                                    Spacer()
                                    Text("\(pos.quantity.formatted()) shares").font(.caption).fontWeight(.medium)
                                }
                                Divider()
                                HStack {
                                    Text("Estimated Gross:")
                                    Spacer()
                                    Text(singlePaymentGrossEUR.formatted(.currency(code: currencyCode)))
                                }
                                HStack {
                                    Text("Estimated Net (85%):").fontWeight(.bold)
                                    Spacer()
                                    Text(singlePaymentNetEUR.formatted(.currency(code: currencyCode))).fontWeight(.bold).foregroundColor(.green)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
                
                if !event.note.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Notes / Details:").fontWeight(.semibold).foregroundColor(.secondary)
                        Text(event.note)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(NSColor.windowBackgroundColor))
                            .cornerRadius(8)
                    }
                }
            }
            
            Divider()
            
            HStack {
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                
                if !isVirtual {
                    Button(action: onEdit) {
                        Label("Edit Event", systemImage: "pencil")
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Text("System Event").font(.caption).foregroundColor(.secondary)
                }
            }
        }
        .padding(24)
        .frame(width: 480)
    }
    
    @ViewBuilder
    func deltaRow(title: String, est: Double?, act: Double?, isCurrency: Bool) -> some View {
        HStack {
            Text(title).fontWeight(.semibold).frame(width: 70, alignment: .leading)
            
            VStack(alignment: .trailing) {
                Text("Est.").font(.caption2).foregroundColor(.secondary)
                if let e = est {
                    Text(isCurrency ? e.formatted(.currency(code: "USD").notation(.compactName).precision(.fractionLength(2))) : e.formatted(.number.precision(.fractionLength(2))))
                } else { Text("-") }
            }.frame(maxWidth: .infinity, alignment: .trailing)
            
            VStack(alignment: .trailing) {
                Text("Act.").font(.caption2).foregroundColor(.secondary)
                if let a = act {
                    Text(isCurrency ? a.formatted(.currency(code: "USD").notation(.compactName).precision(.fractionLength(2))) : a.formatted(.number.precision(.fractionLength(2)))).fontWeight(.bold)
                } else { Text("-").fontWeight(.bold) }
            }.frame(maxWidth: .infinity, alignment: .trailing)
            
            VStack(alignment: .trailing) {
                Text("Delta").font(.caption2).foregroundColor(.secondary)
                if let e = est, let a = act, e != 0 {
                    let diff = a - e
                    let pct = (diff / abs(e))
                    Text(pct.formatted(.percent.precision(.fractionLength(2)).sign(strategy: .always())))
                        .font(.caption).fontWeight(.bold)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background((diff >= 0 ? Color.green : Color.red).opacity(0.15))
                        .foregroundColor(diff >= 0 ? .green : .red)
                        .cornerRadius(4)
                } else { Text("-") }
            }.frame(width: 70, alignment: .trailing)
        }
    }
}

// =========================================================================
// MARK: - FORMULAIRE D'AJOUT / ÉDITION (PRO, GRILLE ALIGNÉE)
// =========================================================================

struct AddEditEventSheet: View {
    @Environment(\.dismiss) var dismiss
    @Environment(\.modelContext) private var context
    @ObservedObject var viewModel: PortfolioViewModel
    let event: CalendarEvent?
    let initialDate: Date
    
    @State private var date: Date
    @State private var type: CalendarEventType = .earnings
    @State private var ticker: String = ""
    @State private var note: String = ""
    
    @State private var hasTime: Bool = false
    @State private var urlLink: String = ""
    @State private var autoFilledIRLink: String? = nil
    @State private var estRevenue: Double? = nil
    @State private var actRevenue: Double? = nil
    @State private var estEPS: Double? = nil
    @State private var actEPS: Double? = nil
    
    init(viewModel: PortfolioViewModel, event: CalendarEvent?, initialDate: Date) {
        self.viewModel = viewModel
        self.event = event
        self.initialDate = initialDate
        
        _date = State(initialValue: event?.date ?? initialDate)
        if let ev = event {
            _type = State(initialValue: ev.type)
            _ticker = State(initialValue: ev.ticker)
            _note = State(initialValue: ev.note)
            
            _hasTime = State(initialValue: ev.hasTime)
            _urlLink = State(initialValue: ev.urlLink)
            _estRevenue = State(initialValue: ev.estRevenue)
            _actRevenue = State(initialValue: ev.actRevenue)
            _estEPS = State(initialValue: ev.estEPS)
            _actEPS = State(initialValue: ev.actEPS)
        }
    }
    
    var isEditing: Bool { event != nil }
    
    var isFutureEvent: Bool {
        date > Date()
    }
    
    // Heure affichée comme heure de New York
    var usEasternTimeEquivalent: String {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "h:mm a 'ET'"
        return f.string(from: date)
    }
    
    // Heure affichée en heure locale
    var localTimeConverted: String {
        let f = DateFormatter()
        f.timeZone = TimeZone.current
        f.dateFormat = "h:mm a"
        return f.string(from: date)
    }
    
    func bindingForOptional(value: Binding<Double?>) -> Binding<String> {
        Binding<String>(
            get: {
                if let v = value.wrappedValue {
                    return v.truncatingRemainder(dividingBy: 1) == 0 ? String(format: "%.0f", v) : String(v)
                }
                return ""
            },
            set: {
                let cleanString = $0.replacingOccurrences(of: ",", with: ".")
                if let v = Double(cleanString) {
                    value.wrappedValue = v
                } else {
                    value.wrappedValue = nil
                }
            }
        )
    }
    
    var availableTickers: [String] {
        let pTickers = viewModel.positions.map { $0.ticker }
        let wTickers = viewModel.watchlistItems.map { $0.ticker }
        return Array(Set(pTickers + wTickers)).sorted()
    }
    
    private var isEarningsType: Bool { type.isResults }
    
    /// Pour un event "Quarterly Earnings", reprend le lien Investor Relations enregistré sur la position du ticker.
    /// Ne remplace jamais un lien saisi à la main ; un lien pré-rempli suit le changement de ticker.
    private func loadIRLink(for selectedTicker: String) {
        guard isEarningsType else { return }
        let canOverwrite = urlLink.isEmpty || urlLink == autoFilledIRLink
        guard canOverwrite else { return }
        
        if !selectedTicker.isEmpty,
           let pos = viewModel.positions.first(where: { $0.ticker == selectedTicker }),
           let existingURL = pos.investorRelationsURL, !existingURL.isEmpty {
            urlLink = existingURL
            autoFilledIRLink = existingURL
        } else if !urlLink.isEmpty && urlLink == autoFilledIRLink {
            // Le nouveau ticker n'a pas de lien : on retire celui pré-rempli pour l'ancien ticker
            urlLink = ""
            autoFilledIRLink = nil
        }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // HEADER
            HStack {
                Text(isEditing ? "Edit Event" : "New Event").font(.title2).fontWeight(.bold)
                Spacer()
                Button(action: { dismiss() }) { Image(systemName: "xmark.circle.fill").font(.title2).foregroundColor(.secondary) }.buttonStyle(.plain)
            }.padding()
            Divider()
            
            // CONTENU SCROLLABLE PROPRE
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    
                    // --- SECTION 1 : EVENT CONFIGURATION ---
                    GroupBox("Event Configuration") {
                        VStack(spacing: 16) {
                            HStack(spacing: 20) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Date & US Market Time (ET)").font(.caption).foregroundColor(.secondary)
                                    HStack {
                                        // Le sélecteur enregistre la date en heure de New York
                                        DatePicker("", selection: $date, displayedComponents: hasTime ? [.date, .hourAndMinute] : .date)
                                            .environment(\.timeZone, TimeZone(identifier: "America/New_York")!)
                                            .labelsHidden()
                                        Toggle("Precise Time", isOn: $hasTime).toggleStyle(.switch).labelsHidden().padding(.leading, 4)
                                    }
                                }
                                
                                if hasTime {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("Your Local Time").font(.caption).foregroundColor(.secondary)
                                        HStack {
                                            Image(systemName: "clock.fill").foregroundColor(.blue)
                                            Text(localTimeConverted).fontWeight(.bold).foregroundColor(.blue)
                                        }
                                        .padding(.horizontal, 10).padding(.vertical, 4)
                                        .background(Color.blue.opacity(0.1)).cornerRadius(6)
                                    }.padding(.top, 2)
                                }
                                Spacer()
                            }
                            
                            HStack(spacing: 20) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Event Type").font(.caption).foregroundColor(.secondary)
                                    Picker("", selection: $type) {
                                        ForEach(CalendarEventType.allCases, id: \.self) { t in Text(t.rawValue).tag(t) }
                                    }
                                    .onChange(of: type) { _, _ in loadIRLink(for: ticker) }
                                    .onAppear { if !isEditing { loadIRLink(for: ticker) } }
                                    .labelsHidden().frame(width: 180)
                                }
                                
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Related Stock Ticker").font(.caption).foregroundColor(.secondary)
                                    HStack {
                                        TextField("e.g., AAPL", text: $ticker)
                                            .textFieldStyle(.roundedBorder)
                                            .onChange(of: ticker) { _, newValue in
                                                let uppercased = newValue.uppercased()
                                                ticker = uppercased
                                                loadIRLink(for: uppercased)
                                            }
                                            .frame(width: 100)
                                        
                                        Picker("", selection: $ticker) {
                                            Text("Saved...").tag("")
                                            ForEach(availableTickers, id: \.self) { t in Text(t).tag(t) }
                                        }
                                        .onChange(of: ticker) { _, newValue in
                                            loadIRLink(for: newValue)
                                        }
                                        .labelsHidden().frame(width: 100)
                                    }
                                }
                                Spacer()
                            }
                        }.padding(.vertical, 8)
                    }
                    
                    // --- SECTION 2 : EARNINGS DATA ---
                    if type.isResults {
                        GroupBox("Earnings Data & Webcast") {
                            VStack(alignment: .leading, spacing: 16) {
                                
                                HStack {
                                    Image(systemName: "link").foregroundColor(.secondary)
                                    TextField("Investor Relations URL (Optional)", text: $urlLink).textFieldStyle(.roundedBorder)
                                    if let url = URL(string: urlLink), url.scheme != nil {
                                        Link(destination: url) { Image(systemName: "arrow.up.right.square") }
                                            .help("Open investor relations page")
                                    }
                                }
                                if let auto = autoFilledIRLink, auto == urlLink {
                                    Text("Loaded from \(ticker)'s position").font(.caption2).foregroundColor(.secondary)
                                }
                                
                                Divider()
                                
                                // REVENUE ROW
                                HStack(alignment: .top, spacing: 16) {
                                    Text("Revenue").frame(width: 70, alignment: .leading).font(.headline).padding(.top, 24)
                                    
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("Estimated").font(.caption).foregroundColor(.secondary)
                                        TextField("", text: bindingForOptional(value: $estRevenue), prompt: Text("Expected")).textFieldStyle(.roundedBorder)
                                    }.frame(maxWidth: .infinity)
                                    
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack {
                                            Text("Actual").font(.caption).foregroundColor(.secondary)
                                            if isFutureEvent { Image(systemName: "lock.fill").font(.caption2).foregroundColor(.orange) }
                                        }
                                        TextField("", text: bindingForOptional(value: $actRevenue), prompt: Text(isFutureEvent ? "Locked" : "Actual"))
                                            .textFieldStyle(.roundedBorder).disabled(isFutureEvent)
                                    }.frame(maxWidth: .infinity)
                                    
                                    VStack(alignment: .trailing, spacing: 6) {
                                        Text("Delta").font(.caption).foregroundColor(.secondary)
                                        if let e = estRevenue, let a = actRevenue, e != 0 {
                                            let diff = a - e
                                            let pct = diff / abs(e)
                                            Text(pct.formatted(.percent.precision(.fractionLength(2)).sign(strategy: .always())))
                                                .font(.subheadline).bold().padding(.vertical, 2).padding(.horizontal, 6)
                                                .background((diff >= 0 ? Color.green : Color.red).opacity(0.15))
                                                .foregroundColor(diff >= 0 ? .green : .red).cornerRadius(4)
                                        } else {
                                            Text("-").font(.subheadline).foregroundColor(.secondary).padding(.vertical, 2)
                                        }
                                    }.frame(width: 70, alignment: .trailing)
                                }
                                
                                // EPS ROW
                                HStack(alignment: .top, spacing: 16) {
                                    Text("EPS").frame(width: 70, alignment: .leading).font(.headline).padding(.top, 24)
                                    
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("Estimated").font(.caption).foregroundColor(.secondary)
                                        TextField("", text: bindingForOptional(value: $estEPS), prompt: Text("Expected")).textFieldStyle(.roundedBorder)
                                    }.frame(maxWidth: .infinity)
                                    
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack {
                                            Text("Actual").font(.caption).foregroundColor(.secondary)
                                            if isFutureEvent { Image(systemName: "lock.fill").font(.caption2).foregroundColor(.orange) }
                                        }
                                        TextField("", text: bindingForOptional(value: $actEPS), prompt: Text(isFutureEvent ? "Locked" : "Actual"))
                                            .textFieldStyle(.roundedBorder).disabled(isFutureEvent)
                                    }.frame(maxWidth: .infinity)
                                    
                                    VStack(alignment: .trailing, spacing: 6) {
                                        Text("Delta").font(.caption).foregroundColor(.secondary)
                                        if let e = estEPS, let a = actEPS, e != 0 {
                                            let diff = a - e
                                            let pct = diff / abs(e)
                                            Text(pct.formatted(.percent.precision(.fractionLength(2)).sign(strategy: .always())))
                                                .font(.subheadline).bold().padding(.vertical, 2).padding(.horizontal, 6)
                                                .background((diff >= 0 ? Color.green : Color.red).opacity(0.15))
                                                .foregroundColor(diff >= 0 ? .green : .red).cornerRadius(4)
                                        } else {
                                            Text("-").font(.subheadline).foregroundColor(.secondary).padding(.vertical, 2)
                                        }
                                    }.frame(width: 70, alignment: .trailing)
                                }
                                
                            }.padding(.vertical, 8)
                        }
                    }
                    
                    // --- SECTION 3 : DIVIDEND DATA ---
                    if type.rawValue.lowercased().contains("dividend") && !ticker.isEmpty {
                        if let pos = viewModel.positions.first(where: { $0.ticker == ticker }) {
                            let paymentsPerYear = max(1.0, Double(pos.dividendMonths.count))
                            let singlePaymentPerShareUSD = pos.annualDividendNet / paymentsPerYear
                            let totalGrossUSD = singlePaymentPerShareUSD * pos.quantity
                            let singlePaymentGrossEUR = totalGrossUSD * pos.conversionRate
                            let singlePaymentNetEUR = singlePaymentGrossEUR * 0.85
                            
                            GroupBox("Estimated Dividend Payout") {
                                VStack(alignment: .leading, spacing: 12) {
                                    HStack {
                                        Text("Holdings:").font(.subheadline).foregroundColor(.secondary)
                                        Spacer()
                                        Text("\(pos.quantity.formatted()) shares").font(.subheadline).fontWeight(.medium)
                                    }
                                    HStack {
                                        Text("Dividend per share (\(pos.currency.isEmpty ? "EUR" : pos.currency)):").font(.subheadline).foregroundColor(.secondary)
                                        Spacer()
                                        Text(singlePaymentPerShareUSD.formatted(.currency(code: pos.currency.isEmpty ? "EUR" : pos.currency))).font(.subheadline).fontWeight(.medium)
                                    }
                                    Divider()
                                    HStack {
                                        Text("Estimated Gross:").font(.headline)
                                        Spacer()
                                        Text(singlePaymentGrossEUR.formatted(.currency(code: viewModel.preferredCurrency))).font(.headline)
                                    }
                                    HStack {
                                        Text("Estimated Net (85%):").font(.title3).fontWeight(.bold)
                                        Spacer()
                                        Text(singlePaymentNetEUR.formatted(.currency(code: viewModel.preferredCurrency))).font(.title3).fontWeight(.bold).foregroundColor(.green)
                                    }
                                }
                                .padding(.vertical, 8)
                            }
                        }
                    }
                    
                    // --- SECTION 4 : NOTES ---
                    GroupBox("Additional Notes (Optional)") {
                        TextField("E.g. Expecting new guidance...", text: $note).textFieldStyle(.plain).padding(.vertical, 6)
                    }
                    
                }.padding(20)
            }
            
            Divider()
            
            // FOOTER BUTTONS
            HStack {
                if isEditing {
                    Button(role: .destructive) {
                        delete()
                    } label: { Label("Delete", systemImage: "trash") }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(ticker.isEmpty)
            }.padding()
        }
        .frame(minWidth: 550, idealWidth: 550, minHeight: 480, idealHeight: 780)
    }
    
    func save() {
        let safeTicker = ticker.uppercased()
        let targetEvent: CalendarEvent
        
        if isEditing, let evt = event {
            evt.date = date; evt.type = type; evt.ticker = safeTicker; evt.note = note
            evt.hasTime = hasTime; evt.urlLink = urlLink; evt.estRevenue = estRevenue; evt.estEPS = estEPS
            if isFutureEvent { evt.actRevenue = nil; evt.actEPS = nil } else { evt.actRevenue = actRevenue; evt.actEPS = actEPS }
            
            if type.isResults && !urlLink.isEmpty {
                if let idx = viewModel.positions.firstIndex(where: { $0.ticker == safeTicker }) { viewModel.positions[idx].investorRelationsURL = urlLink }
            }
            targetEvent = evt
            viewModel.objectWillChange.send()
        } else {
            let newEvent = CalendarEvent(id: UUID(), date: date, type: type, ticker: safeTicker, note: note)
            newEvent.hasTime = hasTime; newEvent.urlLink = urlLink; newEvent.estRevenue = estRevenue; newEvent.estEPS = estEPS
            if !isFutureEvent { newEvent.actRevenue = actRevenue; newEvent.actEPS = actEPS }
            
            if type.isResults && !urlLink.isEmpty {
                if let idx = viewModel.positions.firstIndex(where: { $0.ticker == safeTicker }) { viewModel.positions[idx].investorRelationsURL = urlLink }
            }
            context.insert(newEvent)
            viewModel.calendarEvents.append(newEvent)
            targetEvent = newEvent
        }
        
        // =======================================================
        // PROGRAMMATION DE LA NOTIFICATION (LOGIQUE PERSONNALISÉE)
        // =======================================================
        var notificationDate = targetEvent.date
        
        // Si l'événement n'a pas d'heure précise, on utilise l'heure par défaut des réglages (09:00 par défaut)
        if !targetEvent.hasTime {
            var comps = Calendar.current.dateComponents([.year, .month, .day], from: targetEvent.date)
            comps.hour = NotificationPrefs.calendarHour
            comps.minute = 0
            if let defaultTime = Calendar.current.date(from: comps) {
                notificationDate = defaultTime
            }
        }
        // Rappel X jours avant (réglage "Remind")
        let leadDays = NotificationPrefs.calendarLeadDays
        if leadDays > 0, let earlier = Calendar.current.date(byAdding: .day, value: -leadDays, to: notificationDate) {
            notificationDate = earlier
        }
        NotificationManager.shared.cancelScheduledNotification(identifier: targetEvent.id.uuidString)
        
        // PRÉPARATION DU MESSAGE SPÉCIFIQUE
        var notifTitle = "📅 BlueChip Event: \(targetEvent.ticker)"
        let whenText = leadDays == 0 ? "" : (leadDays == 1 ? " tomorrow" : " in \(leadDays) days")
        var notifBody = "\(targetEvent.type.rawValue) scheduled for \(targetEvent.ticker)\(whenText)."
        var notifRedacted: String? = nil
        
        // Si c'est un dividende, on calcule les valeurs estimées !
        if targetEvent.type.rawValue.lowercased().contains("dividend"),
           let pos = viewModel.positions.first(where: { $0.ticker == safeTicker }) {
            
            let paymentsPerYear = max(1.0, Double(pos.dividendMonths.count))
            let singlePaymentPerShareUSD = pos.annualDividendNet / paymentsPerYear
            let totalGrossUSD = singlePaymentPerShareUSD * pos.quantity
            let singlePaymentGrossEUR = totalGrossUSD * pos.conversionRate
            let singlePaymentNetEUR = singlePaymentGrossEUR * max(0.0, 1.0 - (viewModel.dividendTaxRate / 100.0))
            
            let sym = AppCurrency(rawValue: viewModel.preferredCurrency)?.symbol ?? "€"
            
            notifTitle = "💸 Dividend Payout: \(targetEvent.ticker)"
            notifBody = "Expected\(whenText): \(sym)\(String(format: "%.2f", singlePaymentNetEUR)) Net (\(sym)\(String(format: "%.2f", singlePaymentGrossEUR)) Gross)."
            notifRedacted = "\(targetEvent.ticker) dividend payment\(whenText)."
        }
        
        let now = Date()
        
        if notificationDate > now {
            // Le moment est dans le futur : on programme la notification normalement
            NotificationManager.shared.scheduleCalendarNotification(
                for: notificationDate,
                title: notifTitle,
                body: notifBody,
                redactedBody: notifRedacted,
                identifier: targetEvent.id.uuidString
            )
        } else if leadDays == 0, Calendar.current.isDateInToday(targetEvent.date) {
            // Le moment est passé (ex: il est 11h et la notif était pour 9h),
            // MAIS on est toujours le bon jour. On l'affiche tout de suite !
            NotificationManager.shared.sendImmediateNotification(
                kind: .calendarEvents,
                title: notifTitle,
                subtitle: "Today",
                body: notifBody,
                redactedBody: notifRedacted
            )
        }
        
        dismiss()
    }
    
    func delete() {
        if let eventId = event?.id, let evtToDelete = viewModel.calendarEvents.first(where: { $0.id == eventId }) {
            context.delete(evtToDelete)
            viewModel.calendarEvents.removeAll { $0.id == eventId }
            
            // --- NOUVEAU : ANNULATION DE LA NOTIFICATION ---
            NotificationManager.shared.cancelScheduledNotification(identifier: eventId.uuidString)
        }
        dismiss()
    }
}

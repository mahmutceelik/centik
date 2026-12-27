import AppKit
import Combine
import EventKit
import SwiftUI

/// Apple Takvim + (Mac'e eklenmiş) Google Takvim + Apple Anımsatıcılar, EventKit ile.
/// İzin yalnızca kullanıcı "İzin ver"e bastığında istenir.
@MainActor
final class AgendaStore: ObservableObject {
    struct Event: Identifiable, Equatable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let allDay: Bool
        let color: Color
        let calendar: String
    }

    struct Reminder: Identifiable, Equatable {
        let id: String
        let title: String
        let due: Date?
        let color: Color
        let list: String
    }

    enum Access { case unknown, granted, denied }

    let store = EKEventStore()
    @Published private(set) var calendarAccess: Access = .unknown
    @Published private(set) var reminderAccess: Access = .unknown
    @Published var events: [Event] = []
    @Published var reminders: [Reminder] = []
    @Published private(set) var hasGoogleAccount = false
    /// İşaretlenip kaybolmayı bekleyen anımsatıcılar
    @Published var completing: Set<String> = []

    private var googleBag: AnyCancellable?
    private var lastGoogleFetch: Date?

    /// Apple Takvim + doğrudan Google Takvim etkinlikleri (aynı başlık ve saattekiler birleştirilir)
    var allEvents: [Event] {
        let g = demoLocked ? [] : GoogleCalendar.shared.events
        var seen = Set(events.map { "\($0.title)|\($0.start.timeIntervalSince1970)" })
        let extra = g.filter { $0.end > Date() && seen.insert("\($0.title)|\($0.start.timeIntervalSince1970)").inserted }
        let cal = Calendar.current
        return (events + extra)
            .sorted { ($0.allDay ? 0 : 1, $0.start) < ($1.allDay ? 0 : 1, $1.start) }
            .sorted { cal.startOfDay(for: $0.start) < cal.startOfDay(for: $1.start) }
    }

    var googleConnected: Bool { GoogleCalendar.shared.connected }

    func refreshGoogleIfNeeded() {
        guard GoogleCalendar.shared.connected else { return }
        if let l = lastGoogleFetch, Date().timeIntervalSince(l) < 300 { return }
        lastGoogleFetch = Date()
        Task { await GoogleCalendar.shared.refresh() }
    }

    init() {
        googleBag = GoogleCalendar.shared.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async { self?.objectWillChange.send() }
        }
        refreshStatus()
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        reload()
    }

    private static func access(_ s: EKAuthorizationStatus) -> Access {
        switch s {
        case .fullAccess, .authorized: return .granted
        case .notDetermined: return .unknown
        default: return .denied
        }
    }

    private var demoLocked = false

    func refreshStatus() {
        guard !demoLocked else { return }
        calendarAccess = Self.access(EKEventStore.authorizationStatus(for: .event))
        reminderAccess = Self.access(EKEventStore.authorizationStatus(for: .reminder))
    }

    func requestCalendar() {
        Task {
            _ = try? await store.requestFullAccessToEvents()
            refreshStatus(); reload()
        }
    }

    func requestReminders() {
        Task {
            _ = try? await store.requestFullAccessToReminders()
            refreshStatus(); reload()
        }
    }

    func reload() {
        guard !demoLocked else { return }
        if calendarAccess == .granted { loadEvents() }
        if reminderAccess == .granted { loadReminders() }
    }

    private func loadEvents() {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        let end = cal.date(byAdding: .day, value: 2, to: start)!
        let now = Date()
        let found = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
        events = found
            .filter { $0.endDate > now }
            .sorted { ($0.isAllDay ? 0 : 1, $0.startDate) < ($1.isAllDay ? 0 : 1, $1.startDate) }
            .sorted { cal.startOfDay(for: $0.startDate) < cal.startOfDay(for: $1.startDate) }
            .map { Event(id: $0.calendarItemIdentifier + "\($0.startDate.timeIntervalSince1970)",
                         title: $0.title ?? L("(Başlıksız)", "(Untitled)"), start: $0.startDate, end: $0.endDate,
                         allDay: $0.isAllDay, color: Color(cgColor: $0.calendar.cgColor), calendar: $0.calendar.title) }
        hasGoogleAccount = store.sources.contains {
            let t = $0.title.lowercased()
            return t.contains("google") || t.contains("gmail")
        }
    }

    private func loadReminders() {
        let pred = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        store.fetchReminders(matching: pred) { [weak self] items in
            let mapped: [Reminder] = (items ?? []).map { r in
                Reminder(id: r.calendarItemIdentifier, title: r.title ?? L("(Başlıksız)", "(Untitled)"),
                         due: r.dueDateComponents?.date, color: Color(cgColor: r.calendar.cgColor),
                         list: r.calendar.title)
            }
            .sorted {
                switch ($0.due, $1.due) {
                case let (a?, b?): return a < b
                case (_?, nil): return true
                case (nil, _?): return false
                default: return $0.title < $1.title
                }
            }
            DispatchQueue.main.async { self?.reminders = Array(mapped.prefix(30)) }
        }
    }

    func complete(_ r: Reminder) {
        withAnimation(.easeOut(duration: 0.2)) { _ = completing.insert(r.id) }
        if demoLocked {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                withAnimation { self?.reminders.removeAll { $0.id == r.id } }
                self?.completing.remove(r.id)
            }
            return
        }
        guard let item = store.calendarItem(withIdentifier: r.id) as? EKReminder else { return }
        item.isCompleted = true
        try? store.save(item, commit: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            withAnimation { self?.reminders.removeAll { $0.id == r.id } }
            self?.completing.remove(r.id)
        }
    }

    static func openPrivacy(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }

    /// Ekran görüntüsü modu için
    func setDemo(events: [Event], reminders: [Reminder]) {
        demoLocked = true
        calendarAccess = .granted; reminderAccess = .granted; hasGoogleAccount = true
        self.events = events; self.reminders = reminders
    }
}

// MARK: - Ortak

private let tr = Lang.locale

private struct PermissionCard: View {
    let icon: String
    let title: String
    let detail: String
    let denied: Bool
    let onGrant: () -> Void
    let onSettings: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 28)).foregroundStyle(.white.opacity(0.6))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(denied ? L("İzin daha önce reddedilmiş. Sistem Ayarları > Gizlilik'ten açabilirsin.", "Access was declined earlier. You can allow it in System Settings > Privacy.") : detail)
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button(denied ? L("Ayarları Aç", "Open Settings") : L("İzin Ver", "Allow")) { denied ? onSettings() : onGrant() }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(Capsule().fill(Color.white.opacity(0.16)))
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))
        .frame(maxHeight: .infinity)
    }
}

/// Snapshot'ta ScrollView çizilemediği için isteğe bağlı kaydırma
private struct MaybeScroll<Content: View>: View {
    let scrolls: Bool
    @ViewBuilder let content: Content
    var body: some View {
        if scrolls { ScrollView(showsIndicators: false) { content } } else { content; Spacer(minLength: 0) }
    }
}

// MARK: - Takvim

struct CalendarWidget: View {
    @ObservedObject var agenda: AgendaStore
    var scrolls = true

    var body: some View {
        switch agenda.calendarAccess == .granted || agenda.googleConnected ? .granted : agenda.calendarAccess {
        case .granted: list
        case .unknown, .denied:
            PermissionCard(icon: "calendar.badge.plus", title: L("Takvimini burada gör", "See your calendar here"),
                           detail: L("Apple Takvim ve Mac'ine eklediğin Google Takvim etkinliklerin listelenir. Veriler Mac'inden çıkmaz.", "Lists events from Apple Calendar and any Google Calendar added to your Mac. Nothing leaves your Mac."),
                           denied: agenda.calendarAccess == .denied,
                           onGrant: agenda.requestCalendar,
                           onSettings: { AgendaStore.openPrivacy("Privacy_Calendars") })
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 6) {
            if agenda.allEvents.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "calendar").font(.system(size: 24)).foregroundStyle(.white.opacity(0.4))
                    Text(L("Bugün ve yarın etkinlik yok 🎉", "Nothing on today or tomorrow 🎉")).font(.system(size: 13, weight: .medium))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                MaybeScroll(scrolls: scrolls) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(groups, id: \.0) { label, items in
                            Text(label).font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.45))
                                .padding(.top, 2)
                            ForEach(items) { row($0) }
                        }
                    }
                }
            }
            if !agenda.hasGoogleAccount && !agenda.googleConnected {
                Button {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension")!)
                } label: {
                    Label(L("Google Takvim'i eklemek için Mac'ine Google hesabını bağla", "Add your Google account to this Mac to see Google Calendar"), systemImage: "plus.circle")
                        .font(.system(size: 10, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.5))
            }
        }
    }

    private var groups: [(String, [AgendaStore.Event])] {
        let cal = Calendar.current
        let today = agenda.allEvents.filter { cal.isDateInToday($0.start) || ($0.start < Date() && !cal.isDateInTomorrow($0.start)) }
        let tomorrow = agenda.allEvents.filter { cal.isDateInTomorrow($0.start) }
        return [(L("BUGÜN", "TODAY"), today), (L("YARIN", "TOMORROW"), tomorrow)].filter { !$0.1.isEmpty }
    }

    private func row(_ e: AgendaStore.Event) -> some View {
        let ongoing = e.start <= Date() && e.end > Date()
        return Button { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app")) } label: {
            HStack(spacing: 10) {
                Capsule().fill(e.color).frame(width: 3, height: 16)
                Text(e.allDay ? L("Tüm gün", "All day") : e.start.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(tr)))
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .frame(width: 52, alignment: .leading)
                Text(e.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Text(e.calendar).font(.system(size: 10)).foregroundStyle(.white.opacity(0.4)).lineLimit(1)
                Spacer()
                if ongoing {
                    Text(L("Şimdi", "Now")).font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(e.color.opacity(0.35)))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Anımsatıcılar

struct RemindersWidget: View {
    @ObservedObject var agenda: AgendaStore
    var scrolls = true

    var body: some View {
        switch agenda.reminderAccess {
        case .granted: list
        case .unknown, .denied:
            PermissionCard(icon: "checklist", title: L("Yapılacaklarını burada gör", "See your to-dos here"),
                           detail: L("Apple Anımsatıcılar'daki tamamlanmamış işlerin listelenir, tek tıkla işaretleyebilirsin.", "Lists your open items from Apple Reminders; tick them off with one click."),
                           denied: agenda.reminderAccess == .denied,
                           onGrant: agenda.requestReminders,
                           onSettings: { AgendaStore.openPrivacy("Privacy_Reminders") })
        }
    }

    private var list: some View {
        Group {
            if agenda.reminders.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "checkmark.circle").font(.system(size: 24)).foregroundStyle(.white.opacity(0.4))
                    Text(L("Hepsi tamam! Yapılacak iş yok ✨", "All done! Nothing left to do ✨")).font(.system(size: 13, weight: .medium))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                MaybeScroll(scrolls: scrolls) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                        ForEach(agenda.reminders) { row($0) }
                    }
                }
            }
        }
    }

    private func row(_ r: AgendaStore.Reminder) -> some View {
        let done = agenda.completing.contains(r.id)
        let overdue = (r.due ?? .distantFuture) < Date()
        return HStack(spacing: 9) {
            Button { agenda.complete(r) } label: {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16))
                    .foregroundStyle(done ? r.color : .white.opacity(0.5))
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 1) {
                Text(r.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    .strikethrough(done).opacity(done ? 0.5 : 1)
                HStack(spacing: 4) {
                    Circle().fill(r.color).frame(width: 5, height: 5)
                    Text(dueText(r) ?? r.list).font(.system(size: 10))
                        .foregroundStyle(overdue ? .red.opacity(0.9) : .white.opacity(0.45))
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func dueText(_ r: AgendaStore.Reminder) -> String? {
        guard let d = r.due else { return nil }
        let cal = Calendar.current
        let time = d.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(tr))
        if cal.isDateInToday(d) { return L("Bugün \(time)", "Today \(time)") }
        if cal.isDateInTomorrow(d) { return L("Yarın \(time)", "Tomorrow \(time)") }
        if cal.isDateInYesterday(d) { return L("Dün", "Yesterday") }
        return d.formatted(.dateTime.day().month(.abbreviated).locale(tr))
    }
}

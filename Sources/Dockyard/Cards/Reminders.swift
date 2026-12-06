// Reminders due today or overdue (EventKit). Tick them off in the mini window.
// macOS asks for Reminders access the first time.
import AppKit
import EventKit
import SwiftUI

@MainActor
final class RemindersStore: ObservableObject {
    struct Item: Identifiable {
        let id: String
        let title: String
        let due: Date?
        let color: Color
        var overdue: Bool { (due ?? .distantFuture) < Calendar.current.startOfDay(for: Date()) }
    }

    @Published var items: [Item] = []
    @Published var error: String?
    private let store = EKEventStore()
    private var lastFetch = Date.distantPast
    private var asked = false
    private var observer: NSObjectProtocol?

    func tick() {
        if Date().timeIntervalSince(lastFetch) >= 60 { refresh() }
    }

    func refresh() {
        guard !Demo.isOn else { return }
        lastFetch = Date()
        let status = EKEventStore.authorizationStatus(for: .reminder)
        if status == .notDetermined, !asked {
            asked = true
            Task {
                _ = try? await store.requestFullAccessToReminders()
                refresh()
            }
            return
        }
        guard status == .fullAccess else { error = "Allow Reminders access"; items = []; return }
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.refresh()
                    if let m = self?.shownMonth { self?.loadMonth(m) }
                }
            }
        }
        let end = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: end, calendars: nil)
        store.fetchReminders(matching: predicate) { [weak self] reminders in
            let items = (reminders ?? []).compactMap(Self.item)
            .sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
            Task { @MainActor in
                self?.items = items
                self?.error = nil
            }
        }
    }

    /// Incomplete reminders due in the month being shown in the mini window, by day.
    @Published var byDay: [Date: [Item]] = [:]
    private var shownMonth: Date?

    func loadMonth(_ month: Date) {
        shownMonth = month
        guard !Demo.isOn else { return }
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess,
              let range = Calendar.current.dateInterval(of: .month, for: month) else { byDay = [:]; return }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: range.start, ending: range.end, calendars: nil)
        store.fetchReminders(matching: predicate) { [weak self] reminders in
            var out: [Date: [Item]] = [:]
            for r in reminders ?? [] {
                guard let item = Self.item(r), let due = item.due else { continue }
                out[Calendar.current.startOfDay(for: due), default: []].append(item)
            }
            Task { @MainActor in
                guard let self, self.shownMonth == month else { return }
                self.byDay = out.mapValues { $0.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) } }
            }
        }
    }

    nonisolated private static func item(_ r: EKReminder) -> Item? {
        Item(id: r.calendarItemIdentifier, title: r.title ?? "",
             due: r.dueDateComponents.flatMap { $0.date ?? Calendar.current.date(from: $0) },
             color: Color(nsColor: r.calendar?.color ?? .systemOrange))
    }

    func complete(_ item: Item) {
        guard let r = store.calendarItem(withIdentifier: item.id) as? EKReminder else { return }
        r.isCompleted = true
        try? store.save(r, commit: true)
        items.removeAll { $0.id == item.id }
        for key in byDay.keys { byDay[key]?.removeAll { $0.id == item.id } }
    }
}

/// The mini window: a month calendar with a dot on days that have reminders, and the
/// reminders for the chosen day below it (today includes anything overdue).
struct RemindersDetail: View {
    @ObservedObject var r: RemindersStore
    @State private var month = Calendar.current.dateInterval(of: .month, for: Date())!.start
    @State private var selected = Calendar.current.startOfDay(for: Date())

    var body: some View {
        let cal = Calendar.current
        let isToday = cal.isDateInToday(selected)
        let list = isToday ? r.items : (r.byDay[selected] ?? [])
        DetailCard(title: Date().formatted(.dateTime.weekday(.wide).month(.wide).day()),
                   action: ("Open Reminders", { Apps.open("com.apple.reminders") })) {
            MonthView(month: $month, selected: $selected, marks: r.byDay.compactMapValues { $0.first?.color })
                .frame(width: 236)
            Divider().opacity(0.5)
            Text(isToday ? "Today" : selected.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            if let e = r.error {
                Text(e == "Allow Reminders access" ? "Allow Reminders access in System Settings → Privacy & Security → Reminders." : e)
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            } else if list.isEmpty {
                Label(isToday ? "Nothing due today" : "Nothing due", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 12)).foregroundStyle(isToday ? .green : .secondary)
            }
            ForEach(list.prefix(6)) { item in
                HStack(spacing: 10) {
                    Button { r.complete(item) } label: {
                        Image(systemName: "circle").font(.system(size: 15)).foregroundStyle(item.color)
                    }
                    .buttonStyle(.plain)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).font(.system(size: 13)).lineLimit(1)
                        if let due = item.due {
                            Text(item.overdue ? "Overdue · \(due.formatted(date: .abbreviated, time: .omitted))"
                                              : due.formatted(date: .omitted, time: .shortened))
                                .font(.system(size: 10)).foregroundStyle(item.overdue ? .red : .secondary)
                        }
                    }
                }
            }
            if list.count > 6 {
                Text("+\(list.count - 6) more").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .onAppear { r.loadMonth(month) }
        .onChange(of: month) { _, m in r.loadMonth(m) }
    }
}

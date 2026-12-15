// Open reminders with a due date (EventKit), shown a day at a time. Tick them off in the widget.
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
        /// Due at a time, not just on a day.
        var timed = true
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
                    if Stores.shared.active { self?.refresh() }
                }
            }
        }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        store.fetchReminders(matching: predicate) { [weak self] reminders in
            let items = (reminders ?? []).compactMap(Self.item).filter { $0.due != nil }
            .sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
            Task { @MainActor in
                self?.items = items
                self?.error = nil
            }
        }
    }

    nonisolated private static func item(_ r: EKReminder) -> Item? {
        Item(id: r.calendarItemIdentifier, title: r.title ?? "",
             due: r.dueDateComponents.flatMap { $0.date ?? Calendar.current.date(from: $0) },
             color: Color(nsColor: r.calendar?.color ?? .systemOrange), timed: r.dueDateComponents?.hour != nil)
    }

    /// What's due on a day. Today's also has everything overdue.
    func due(on date: Date, isToday: Bool) -> [Item] {
        guard let day = Calendar.current.dateInterval(of: .day, for: date) else { return [] }
        return items.filter { $0.due.map { $0 < day.end && (isToday || $0 >= day.start) } ?? false }
    }

    func complete(_ item: Item) {
        guard let r = store.calendarItem(withIdentifier: item.id) as? EKReminder else { return }
        r.isCompleted = true
        try? store.save(r, commit: true)
        items.removeAll { $0.id == item.id }
    }
}

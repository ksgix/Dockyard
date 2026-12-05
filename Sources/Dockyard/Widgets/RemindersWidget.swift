import SwiftUI
import EventKit

@MainActor
final class RemindersStore: ObservableObject {
    static let shared = RemindersStore()

    struct Item: Identifiable {
        let id: String
        let title: String
        let due: Date?
        let list: String
        let priority: Int
    }

    @Published var items: [Item] = []
    @Published var authorized: Bool?

    private let store = EKEventStore()
    private var started = false

    var dueToday: [Item] {
        let end = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))!
        return items.filter { ($0.due ?? .distantFuture) < end }
    }

    func start() {
        guard !started else { return }
        started = true
        store.requestFullAccessToReminders { [weak self] granted, _ in
            Task { @MainActor in
                self?.authorized = granted
                if granted { self?.fetch() }
            }
        }
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.fetch() }
        }
    }

    func fetch() {
        let pred = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        store.fetchReminders(matching: pred) { [weak self] reminders in
            let mapped: [Item] = (reminders ?? []).map { r in
                Item(id: r.calendarItemIdentifier,
                     title: r.title ?? "",
                     due: r.dueDateComponents.flatMap { Calendar.current.date(from: $0) },
                     list: r.calendar?.title ?? "",
                     priority: r.priority)
            }
            let sorted = mapped.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
            Task { @MainActor in self?.items = sorted }
        }
    }

    func complete(_ item: Item) {
        guard let r = store.calendarItem(withIdentifier: item.id) as? EKReminder else { return }
        r.isCompleted = true
        try? store.save(r, commit: true)
        items.removeAll { $0.id == item.id }
    }

    func add(_ title: String) {
        let r = EKReminder(eventStore: store)
        r.title = title
        r.calendar = store.defaultCalendarForNewReminders()
        r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        try? store.save(r, commit: true)
        fetch()
    }
}

struct RemindersWidget: View {
    @ObservedObject private var r = RemindersStore.shared

    var body: some View {
        WidgetTile(title: "Reminders", popoverWidth: 330) {
            HStack(spacing: 4) {
                Image(systemName: "checklist").font(.system(size: 18, weight: .medium)).foregroundStyle(.orange)
                if r.authorized == true {
                    Text("\(r.dueToday.count)").font(.system(size: 14, weight: .semibold)).monospacedDigit()
                }
            }
        } detail: {
            RemindersDetail()
        }
        .onAppear { r.start() }
    }
}

private struct RemindersDetail: View {
    @ObservedObject private var r = RemindersStore.shared

    var body: some View {
        if r.authorized == false {
            Text("Dockyard needs access to Reminders.").foregroundStyle(.secondary)
            Button("Open Privacy Settings") {
                Links.open("x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders")
            }
        } else {
            AddField(placeholder: "New reminder for today…") { r.add($0) }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if r.items.isEmpty {
                        Text("All done 🎉").foregroundStyle(.secondary)
                    }
                    ForEach(r.items.prefix(25)) { item in
                        TaskRow(title: item.title, subtitle: item.list, due: item.due,
                                priority: item.priority == 1 ? 5 : item.priority == 5 ? 3 : 0) { r.complete(item) }
                    }
                }
            }
            .frame(maxHeight: 360)
            Button("Open Reminders") { Links.openApp("com.apple.reminders") }.buttonStyle(.link)
        }
    }
}

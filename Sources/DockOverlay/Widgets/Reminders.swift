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
                Task { @MainActor in self?.refresh() }
            }
        }
        let end = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: end, calendars: nil)
        store.fetchReminders(matching: predicate) { [weak self] reminders in
            let items = (reminders ?? []).map { r in
                Item(id: r.calendarItemIdentifier, title: r.title ?? "",
                     due: r.dueDateComponents?.date ?? r.dueDateComponents.flatMap { Calendar.current.date(from: $0) },
                     color: Color(nsColor: r.calendar?.color ?? .systemOrange))
            }
            .sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
            Task { @MainActor in
                self?.items = items
                self?.error = nil
            }
        }
    }

    func complete(_ item: Item) {
        guard let r = store.calendarItem(withIdentifier: item.id) as? EKReminder else { return }
        r.isCompleted = true
        try? store.save(r, commit: true)
        items.removeAll { $0.id == item.id }
    }
}

struct RemindersWidget: View {
    @ObservedObject var r: RemindersStore
    let s: CGFloat
    var body: some View {
        WidgetCard(s: s, padding: 8 * s) {
            HStack(spacing: 7 * s) {
                ZStack {
                    Circle().fill(r.items.contains(where: \.overdue) ? Color.red : .orange)
                    Text("\(r.items.count)").font(.system(size: 13 * s, weight: .bold, design: .rounded)).foregroundStyle(.white)
                }
                .frame(width: 24 * s, height: 24 * s)
                VStack(alignment: .leading, spacing: 1 * s) {
                    Marquee(text: r.error ?? r.items.first?.title ?? "All done",
                            font: .system(size: 11 * s, weight: .semibold), color: .white).id(r.items.first?.id ?? r.error ?? "")
                    Text(r.items.count > 1 ? "+\(r.items.count - 1) more today" : "Reminders")
                        .font(.system(size: 8.5 * s, weight: .medium)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
            }
        }
    }
}

struct RemindersDetail: View {
    @ObservedObject var r: RemindersStore
    var body: some View {
        DetailCard(title: "Reminders · Today", action: ("Open Reminders", { Apps.open("com.apple.reminders") })) {
            if let e = r.error {
                Text(e == "Allow Reminders access" ? "Allow Reminders access in System Settings → Privacy & Security → Reminders." : e)
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            } else if r.items.isEmpty {
                Label("Nothing due today", systemImage: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(.green)
            }
            ForEach(r.items.prefix(8)) { item in
                HStack(spacing: 10) {
                    Button { r.complete(item) } label: {
                        Image(systemName: "circle").font(.system(size: 16)).foregroundStyle(item.color)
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
            if r.items.count > 8 {
                Text("+\(r.items.count - 8) more").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
    }
}

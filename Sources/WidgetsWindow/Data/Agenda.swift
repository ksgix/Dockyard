// The next events in your calendars (EventKit). macOS asks for access the first time a widget
// needs it.
import AppKit
import EventKit
import SwiftUI

@MainActor
final class Agenda: ObservableObject, Source {
    struct Event: Identifiable, Equatable {
        let id: String, title: String
        let start: Date, end: Date
        let allDay: Bool
        let color: Color
        var place = ""
        /// A video call, found in the event.
        var call: URL?
        func now(_ d: Date) -> Bool { !allDay && start <= d && end > d }
    }

    /// From today on, for two weeks.
    @Published private(set) var events: [Event] = []
    @Published private(set) var problem: Problem?
    @Published private(set) var loaded = false
    let sample: Bool
    private lazy var store = EKEventStore()
    private var asked = false
    private var last = Date.distantPast
    private var observer: NSObjectProtocol?

    init(sample: Bool) {
        self.sample = sample
        if sample { fill() }
    }

    func second() { if !sample, Date().timeIntervalSince(last) >= 120 { reload() } }

    func reload() {
        guard !sample else { return }
        last = Date()
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: break
        case .notDetermined:
            guard !asked else { return }
            asked = true
            Task { _ = try? await store.requestFullAccessToEvents(); reload() }
            return
        default:
            problem = Problem(text: "Widgets Window may not see your calendar.", link: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars", button: "Allow it")
            return
        }
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if Stores.shared.active { self?.reload() } }
            }
        }
        let from = Calendar.current.startOfDay(for: Date())
        let found = store.events(matching: store.predicateForEvents(withStart: from, end: from.addingTimeInterval(14 * 86400), calendars: nil))
        events = found.filter { e in e.status != .canceled && !(e.attendees ?? []).contains { $0.isCurrentUser && $0.participantStatus == .declined } }
            .sorted { $0.startDate < $1.startDate }
            .map { e in
                Event(id: (e.eventIdentifier ?? e.title ?? "") + "\(e.startDate.timeIntervalSince1970)", title: e.title ?? "Untitled", start: e.startDate, end: e.endDate, allDay: e.isAllDay,
                      color: Color(nsColor: e.calendar.color), place: e.location?.components(separatedBy: "\n").first ?? "", call: Self.call(e))
            }
        problem = nil
        loaded = true
    }

    private static func call(_ e: EKEvent) -> URL? {
        let text = [e.url?.absoluteString, e.location, e.notes].compactMap { $0 }.joined(separator: " ")
        guard let r = text.range(of: #"https://[^\s<>"]*(zoom\.us/j|meet\.google\.com|teams\.microsoft\.com|teams\.live\.com|webex\.com|facetime\.apple\.com)[^\s<>"]*"#, options: .regularExpression) else { return nil }
        return URL(string: String(text[r]))
    }

    /// What's on now or comes next.
    func next(_ now: Date = Date()) -> Event? { events.first { !$0.allDay && $0.end > now } }

    private func fill() {
        let day = Calendar.current.startOfDay(for: Date()), now = Date()
        func at(_ d: Double, _ h: Double) -> Date { day.addingTimeInterval((d * 24 + h) * 3600) }
        let soon = now.addingTimeInterval(25 * 60)
        events = [Event(id: "0", title: "Anna's birthday", start: at(0, 0), end: at(1, 0), allDay: true, color: .pink),
                  Event(id: "1", title: "Design review", start: soon, end: soon.addingTimeInterval(2700), allDay: false, color: .blue, place: "Studio 2", call: URL(string: "https://meet.google.com/demo")),
                  Event(id: "2", title: "Lunch with Tom", start: soon.addingTimeInterval(2.5 * 3600), end: soon.addingTimeInterval(3.5 * 3600), allDay: false, color: .orange, place: "Harbour Café"),
                  Event(id: "3", title: "Swim", start: at(1, 7.5), end: at(1, 8.5), allDay: false, color: .green), Event(id: "4", title: "Dentist", start: at(1, 15), end: at(1, 16), allDay: false, color: .red),
                  Event(id: "5", title: "Train to Porto", start: at(2, 9.25), end: at(2, 12.25), allDay: false, color: .purple)].sorted { $0.start < $1.start }
        loaded = true
    }
}

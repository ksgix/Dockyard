// The widgets you read and tick off: tasks, reminders, habits, GitHub, screen time.
import SwiftUI

// MARK: - TickTick tasks

struct TasksTile<Store: TaskStore>: View {
    @ObservedObject var tasks: Store
    var from = TaskApp.ticktick
    var problem: Problem?
    @Environment(\.sample) private var sample
    @Environment(\.unit) private var u

    var body: some View {
        VStack(alignment: .leading, spacing: 14 * u) {
            HStack(alignment: .firstTextBaseline) {
                TileTitle(text: from.heading, help: "Open \(from.name)") { from.open() }
                Spacer()
                if tasks.loaded, !tasks.items.isEmpty {
                    Text("\(tasks.items.count) left").font(.system(size: 13 * u)).monospacedDigit().foregroundStyle(.quiet)
                }
            }
            if let p = problem {
                TileNote(text: p.text, button: p.button ?? p.account.map { "Connect \($0.title)" }) {
                    if let a = p.app { Apps.open(a) } else if let l = p.link { Apps.open(url: l) } else { SettingsWindowController.shared.show(tab: .accounts, service: p.account) }
                }
                Spacer()
            } else if from == .ticktick, !Demo.isOn, !sample, !TickTickAuth.shared.hasToken {
                TileNote(text: "Connect TickTick to see your tasks here.", button: "Connect TickTick", action: openAccounts)
                Spacer()
            } else if !tasks.loaded {
                Text("Getting your tasks").font(.system(size: 14 * u)).foregroundStyle(.quiet)
                Spacer()
            } else {
                if tasks.items.isEmpty {
                    Text(from.byDay ? "Nothing left for today." : "Nothing left.").font(.system(size: 14 * u)).foregroundStyle(.quiet)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2 * u) {
                            ForEach(tasks.items) { task in
                                TaskRow(tasks: tasks, task: task, from: from).transition(.opacity.combined(with: .move(edge: .leading)))
                            }
                        }
                    }
                    .scrollIndicators(.never)
                }
                if let gone = tasks.deleted {
                    HStack(spacing: 8 * u) {
                        Text("Deleted “\(gone.title)”").lineLimit(1).foregroundStyle(.quiet)
                        Button("Undo") { tasks.undoDelete() }.buttonStyle(.plain).fontWeight(.semibold)
                    }
                    .font(.system(size: 13 * u))
                    .transition(.opacity)
                }
                if let e = tasks.saveError { Text(e).font(.system(size: 13 * u)).foregroundStyle(.orange).transition(.opacity) }
                if from.adds { AddTaskField(tasks: tasks) }
            }
        }
        .foregroundStyle(.white)
        .padding(22 * u)
        .glass()
    }
}

/// One task: the circle completes it; on hover a trash icon deletes it (with Undo).
private struct TaskRow<Store: TaskStore>: View {
    @ObservedObject var tasks: Store
    let task: TickTickTask
    let from: TaskApp
    @State private var hover = false
    @Environment(\.unit) private var u
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        HStack(spacing: 11 * u) {
            if from.completes {
                CheckCircle(color: taskColor(task.priority), help: "Complete") { tasks.complete(task) }
            } else {
                Image(systemName: task.projectId == "pull" ? "arrow.triangle.pull" : "smallcircle.filled.circle").font(.system(size: 15 * u)).foregroundStyle(task.projectId == "pull" ? Palette.violet : Palette.green).frame(width: 24 * u)
            }
            Text(task.title).font(.system(size: 15 * u)).lineLimit(1)
                .contentShape(Rectangle()).onTapGesture { if let l = task.link { Apps.open(url: l) } }
            Spacer(minLength: 8 * u)
            if hover, from.deletes {
                Button { tasks.delete(task) } label: {
                    Image(systemName: "trash").font(.system(size: 13 * u)).foregroundStyle(.quiet).frame(width: 24 * u, height: 24 * u).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Delete").accessibilityLabel("Delete")
            } else if let when {
                Text(when).font(.system(size: 13 * u)).monospacedDigit()
                    .foregroundStyle(task.overdue ? Color(red: 1, green: 0.5, blue: 0.45) : .quiet)
            }
        }
        // The row under the pointer steps forward.
        .padding(.leading, hover && !calm ? 9 * u : 0)
        .padding(.trailing, hover && !calm ? 5 * u : 0)
        .frame(height: 36 * u)
        .background(RoundedRectangle(cornerRadius: 10 * u, style: .continuous).fill(.white.opacity(hover ? 0.1 : 0)))
        .contentShape(Rectangle())
        .onHover { inside in withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) { hover = inside } }
    }

    /// The day it was due, a time, or "Today"; nothing for an undated task.
    private var when: String? {
        guard let due = task.due else { return nil }
        if task.overdue { return due.formatted(.dateTime.day().month(.abbreviated)) }
        guard Calendar.current.isDateInToday(due) else { return due.formatted(.dateTime.weekday(.abbreviated).day()) }
        return task.allDay ? "Today" : due.formatted(date: .omitted, time: .shortened)
    }
}

/// TickTick's priority colours: high red, medium orange, low blue, none grey.
private func taskColor(_ priority: Int) -> Color {
    switch priority {
    case 5...: Color(red: 1, green: 0.4, blue: 0.36)
    case 3..<5: .orange
    case 1..<3: Color(red: 0.4, green: 0.66, blue: 1)
    default: .white.opacity(0.55)
    }
}

/// A circle that shows a tick under the pointer.
private struct CheckCircle: View {
    let color: Color
    let help: String
    let action: () -> Void
    @State private var hover = false
    @Environment(\.unit) private var u

    var body: some View {
        Button(action: action) {
            Image(systemName: hover ? "checkmark.circle" : "circle").font(.system(size: 18 * u)).foregroundStyle(color)
                .frame(width: 24 * u, height: 24 * u).contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Adds an undated task to the Inbox, with flags for TickTick's high, medium and low
/// importance. Return adds and keeps the field for the next one; Esc leaves it.
private struct AddTaskField<Store: TaskStore>: View {
    @ObservedObject var tasks: Store
    @State private var text = ""
    /// TickTick's 5 high, 3 medium, 1 low, or 0 none.
    @State private var priority = 0
    @FocusState private var focused: Bool
    @Environment(\.unit) private var u

    var body: some View {
        HStack(spacing: 8 * u) {
            TextField("Add a task", text: $text, prompt: Text("Add a task").foregroundStyle(.white.opacity(0.55)))
                .textFieldStyle(.plain)
                .font(.system(size: 15 * u))
                .focused($focused)
                .onSubmit(add)
                .onExitCommand {
                    if text.isEmpty, !focused { Board.shared.close() } else { text = ""; priority = 0; focused = false }
                }
            if focused || !text.isEmpty {
                ForEach([(5, "High"), (3, "Medium"), (1, "Low")], id: \.0) { level, name in
                    Button {
                        priority = priority == level ? 0 : level
                        focused = true
                    } label: {
                        Image(systemName: priority == level ? "flag.fill" : "flag")
                            .font(.system(size: 13 * u))
                            .foregroundStyle(taskColor(level))
                            .opacity(priority == 0 || priority == level ? 1 : 0.45)
                            .frame(width: 22 * u, height: 24 * u).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("\(name) importance").accessibilityLabel("\(name) importance")
                }
            }
        }
        .padding(.horizontal, 14 * u)
        .frame(height: 42 * u)
        .background(RoundedRectangle(cornerRadius: 12 * u, style: .continuous).fill(.white.opacity(focused ? 0.16 : 0.09)))
        // The text field itself is only as tall as its text: the rest of the box counts too.
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
    }

    private func add() {
        let title = text, level = priority
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        text = ""
        priority = 0
        focused = true
        tasks.add(title, priority: level) { back in
            if text.isEmpty { text = back; priority = level }
        }
    }
}

// MARK: - Calendar and reminders

/// A calendar page: today's date, and what's due.
struct RemindersTile: View {
    @ObservedObject var r: RemindersStore
    static let paper = Color(red: 0.955, green: 0.96, blue: 0.97)

    var body: some View {
        PageStack { day, today in DayPage(r: r, day: day, today: today).equatable() }
            .environment(\.colorScheme, .light)
    }
}

/// One day of the calendar, counted from today, with what's due then.
private struct DayPage: View, Equatable {
    @ObservedObject var r: RemindersStore
    let day: Int
    let today: () -> Void
    @Environment(\.unit) private var u
    private let ink = Color(red: 0.1, green: 0.11, blue: 0.14)
    private let red = Color(red: 0.86, green: 0.16, blue: 0.14)

    /// The corners follow the pointer; the page itself only changes with its day.
    nonisolated static func == (a: DayPage, b: DayPage) -> Bool { a.day == b.day }

    var body: some View {
        let date = PageStack<DayPage>.date(day)
        let items = r.due(on: date, isToday: day == 0)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Text(date.formatted(.dateTime.day())).font(.numeral(104 * u, .semibold)).frame(height: 78 * u)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: today)
                    .help(day == 0 ? "" : "Back to today")
                Spacer()
                VStack(alignment: .trailing, spacing: 2 * u) {
                    Button { Apps.open("com.apple.reminders") } label: {
                        Text(date.formatted(.dateTime.month(.wide))).font(.system(size: 17 * u, weight: .semibold)).foregroundStyle(red)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help("Open Reminders")
                    if day != 0 {
                        Text(abs(day) == 1 ? (day == 1 ? "Tomorrow" : "Yesterday") : date.formatted(.dateTime.weekday(.wide)))
                            .font(.system(size: 13 * u)).foregroundStyle(ink.opacity(0.65))
                    }
                }
            }
            .padding(.bottom, 16 * u)
            if r.error != nil {
                TileNote(text: "Widgets Window needs access to your reminders.", button: "Open System Settings") {
                    Apps.open(url: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders")
                }
            } else if items.isEmpty {
                Text(day == 0 ? "No reminders due today." : day < 0 ? "Nothing left from this day." : "No reminders due this day.").font(.system(size: 14 * u)).opacity(0.65)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(items) { item in
                            HStack(spacing: 8 * u) {
                                CheckCircle(color: item.color, help: "Complete") {
                                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { r.complete(item) }
                                }
                                Text(item.title).font(.system(size: 14 * u, weight: .medium)).lineLimit(1)
                                Spacer(minLength: 6 * u)
                                if let due = item.due {
                                    // Today's page also has the overdue ones, with their day.
                                    let late = day == 0 && item.overdue
                                    if late || item.timed {
                                        Text(late ? due.formatted(.dateTime.day().month(.abbreviated)) : due.formatted(date: .omitted, time: .shortened))
                                            .font(.system(size: 12 * u)).monospacedDigit().foregroundStyle(late ? red : ink.opacity(0.65))
                                    }
                                }
                            }
                            .frame(height: 34 * u)
                        }
                    }
                }
                .scrollIndicators(.never)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(ink)
        .padding(22 * u)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RemindersTile.paper)
    }
}

// MARK: - TickTick habits

/// The last seven days of each habit. Click a square to check in that day, or undo it.
struct HabitsTile: View {
    @ObservedObject var h: Habits
    /// The square under the pointer: it grows, and its neighbours a little.
    @State private var at: HabitCell?
    @Environment(\.unit) private var u

    var body: some View {
        let week = Habits.lastDays(7)
        VStack(alignment: .leading, spacing: 8 * u) {
            HStack(spacing: 8 * u) {
                TileTitle(text: "Habits", help: "Open TickTick") { Apps.open("com.TickTick.task.mac") }
                if let e = h.saveError {
                    Text(e).font(.system(size: 12 * u)).foregroundStyle(.orange).lineLimit(1)
                } else if h.streak > 1 {
                    Text("\(h.streak) days in a row").font(.system(size: 13 * u)).foregroundStyle(.quiet)
                }
                Spacer()
                if !h.habits.isEmpty {
                    ForEach(Array(week.enumerated()), id: \.element) { column, day in
                        Text(day.formatted(.dateTime.weekday(.narrow))).font(.system(size: 12 * u, weight: .semibold))
                            .foregroundStyle(Calendar.current.isDateInToday(day) || at?.column == column ? .white : .white.opacity(0.5))
                            .frame(width: 22 * u)
                    }
                }
            }
            .padding(.trailing, 4 * u)   // room for the last square to grow
            if h.error == "Connect TickTick" {
                TileNote(text: "Connect TickTick to check in your habits here.", button: "Connect TickTick", action: openAccounts)
            } else if h.habits.isEmpty {
                Text(h.error ?? "No habits yet. Add one in TickTick.").font(.system(size: 14 * u)).foregroundStyle(.quiet)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        // Five fit if they sit a little closer; more scroll.
                        ForEach(Array(h.habits.enumerated()), id: \.element.id) { row, habit in
                            HabitRow(h: h, habit: habit, week: week, height: h.habits.count > 4 ? 26 : 31, row: row, at: $at)
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 22 * u)
        .padding(.top, 18 * u)
        .padding(.bottom, 10 * u)
        .glass()
    }
}

private struct HabitCell: Equatable { var row: Int, column: Int }

private struct HabitRow: View {
    @ObservedObject var h: Habits
    let habit: Habits.Habit
    let week: [Date]
    let height: CGFloat
    let row: Int
    @Binding var at: HabitCell?
    @Environment(\.unit) private var u
    @Environment(\.accessibilityReduceMotion) private var calm

    private func size(_ column: Int) -> CGFloat {
        guard let at, !calm else { return 1 }
        return 1 + 0.28 * max(0, 1 - hypot(CGFloat(at.row - row), CGFloat(at.column - column)) / 2)
    }

    var body: some View {
        HStack(spacing: 8 * u) {
            Text(habit.name).font(.system(size: 15 * u)).lineLimit(1)
            if habit.goal > 1, !habit.done {
                Text("\(habit.value.formatted()) of \(habit.goal.formatted())").font(.system(size: 12 * u)).monospacedDigit().foregroundStyle(.quiet)
            }
            Spacer(minLength: 8 * u)
            ForEach(Array(week.enumerated()), id: \.element) { column, day in
                let done = h.isDone(habit, on: day)
                let today = Calendar.current.isDateInToday(day)
                Button { h.toggle(habit, on: day) } label: {
                    RoundedRectangle(cornerRadius: 6 * u, style: .continuous)
                        .fill(done ? habit.color : .white.opacity(0.1))
                        .overlay(RoundedRectangle(cornerRadius: 6 * u, style: .continuous).strokeBorder(.white.opacity(today && !done ? 0.6 : 0), lineWidth: 1.5 * u))
                        .frame(width: 22 * u, height: (height - 6) * u)
                        .opacity(h.pending.contains("\(habit.id)@\(Habits.stamp(day))") ? 0.5 : 1)
                        .contentShape(Rectangle().inset(by: -3 * u))
                }
                .buttonStyle(PressScale())
                .scaleEffect(size(column))
                .onHover { inside in
                    let me = HabitCell(row: row, column: column)
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.65)) {
                        if inside { at = me } else if at == me { at = nil }
                    }
                }
                .help("\(day.formatted(.dateTime.weekday(.wide).day().month())): \(done ? "done, click to undo" : "click to check in")")
                .accessibilityLabel("\(habit.name), \(day.formatted(.dateTime.weekday(.wide))), \(done ? "done" : "not done")")
            }
        }
        .padding(.trailing, 4 * u)
        .frame(height: height * u)
    }
}

// MARK: - GitHub

struct GitHubTile: View {
    @ObservedObject var gh: GitHub
    /// The day under the pointer.
    @State private var picked: GitHub.Day?
    @Environment(\.unit) private var u

    var body: some View {
        VStack(alignment: .leading, spacing: 12 * u) {
            HStack(alignment: .firstTextBaseline) {
                TileTitle(text: "GitHub", help: "Open GitHub") {
                    Apps.open(url: (gh.notifications ?? 0) > 0 ? "https://github.com/notifications" : "https://github.com/\(gh.login)")
                }
                Spacer()
                if !gh.days.isEmpty {
                    Text(detail).font(.system(size: 13 * u)).monospacedDigit().foregroundStyle(.quiet).lineLimit(1)
                }
            }
            if !gh.days.isEmpty {
                Heatmap(days: gh.days, picked: $picked)
            } else if gh.error == "Add your GitHub username" {
                TileNote(text: "Add your username to see your contributions.", button: "Add username", action: openAccounts)
            } else {
                Text(gh.error ?? "Getting your contributions").font(.system(size: 14 * u)).foregroundStyle(.quiet)
            }
        }
        .foregroundStyle(.white)
        .padding(20 * u)
        .glass()
    }

    private static func parse(_ date: String) -> Date? {
        let p = date.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) : nil
    }

    private var detail: String {
        if let picked, let day = Self.parse(picked.date) { return "\(picked.count) on \(day.formatted(.dateTime.day().month(.abbreviated)))" }
        if let n = gh.notifications, n > 0 { return "\(gh.today) today, \(n) unread" }
        return "\(gh.today) today"
    }
}

// MARK: - Screen time

struct ScreenTimeTile: View {
    @ObservedObject var st: ScreenTime
    @ObservedObject private var store = ConfigStore.shared
    @Environment(\.unit) private var u

    var body: some View {
        let goal = max(0.25, store.config.screenTimeGoalHours)
        let total = Double(st.total) / 3600
        let top = st.top.prefix(3)
        VStack(alignment: .leading, spacing: 0) {
            Text(st.total.durationText).font(.numeral(52 * u)).frame(height: 40 * u)
            Text(total > goal ? "over your \(goal.formatted()) h goal" : "of \(goal.formatted()) h today")
                .font(.system(size: 13 * u)).foregroundStyle(total > goal ? .orange : .quiet).padding(.top, 8 * u)
                .help("How long this Mac's screen was on and unlocked. Apple's Screen Time can also add your other devices.")
            Spacer(minLength: 8 * u)
            VStack(alignment: .leading, spacing: 6 * u) {
                ForEach(top, id: \.id) { UsageRow(id: $0.id, seconds: $0.seconds, most: top.first?.seconds ?? 1) }
            }
        }
        .foregroundStyle(.white)
        .padding(20 * u)
        .glass()
    }
}

/// An app's share. Under the pointer the bars make room for the times.
private struct UsageRow: View {
    let id: String
    let seconds: Int
    let most: Int
    @Environment(\.hover) private var hover
    @Environment(\.unit) private var u

    var body: some View {
        HStack(spacing: 8 * u) {
            if let icon = Apps.icon(id) { Image(nsImage: icon).resizable().frame(width: 20 * u, height: 20 * u) }
            // Bars compare the apps with each other.
            GeometryReader { g in
                Capsule().fill(.white.opacity(0.55))
                    .frame(width: max(4 * u, g.size.width * CGFloat(seconds) / CGFloat(max(1, most))), height: 5 * u)
                    .frame(maxHeight: .infinity)
            }
            if hover.over {
                Text(seconds.durationText).font(.system(size: 12 * u, weight: .medium)).monospacedDigit().fixedSize()
                    .transition(hover.calm ? .opacity : .opacity.combined(with: .offset(x: 14 * u)))
            }
        }
        .frame(height: 20 * u)
        .help("\(Apps.name(id)): \(seconds.durationText)")
    }
}

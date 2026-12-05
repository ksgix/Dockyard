import SwiftUI
import AppKit
import UserNotifications

// MARK: - Clock & calendar

struct ClockWidget: View {
    var body: some View {
        WidgetTile(title: "Calendar", popoverWidth: 280) {
            TimelineView(.everyMinute) { ctx in
                VStack(spacing: 0) {
                    Text(ctx.date, format: .dateTime.hour().minute())
                        .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                    Text(ctx.date, format: .dateTime.weekday(.abbreviated).day())
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
        } detail: {
            MonthView()
            Button("Open Calendar") { Links.openApp("com.apple.iCal") }.buttonStyle(.link)
        }
    }
}

private struct MonthView: View {
    @State private var month = Calendar.current.dateInterval(of: .month, for: Date())!.start

    var body: some View {
        let cal = Calendar.current
        let days = cal.range(of: .day, in: .month, for: month)!.count
        let leading = (cal.component(.weekday, from: month) - cal.firstWeekday + 7) % 7
        let symbols = Array(cal.veryShortWeekdaySymbols[(cal.firstWeekday - 1)...] + cal.veryShortWeekdaySymbols[..<(cal.firstWeekday - 1)])
        let cells: [Int?] = Array(repeating: nil, count: leading) + (1...days).map { Optional($0) }

        VStack(spacing: 8) {
            HStack {
                Text(month, format: .dateTime.month(.wide).year()).font(.headline)
                Spacer()
                Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                Button { month = cal.dateInterval(of: .month, for: Date())!.start } label: { Image(systemName: "circle.fill").font(.system(size: 6)) }
                Button { shift(1) } label: { Image(systemName: "chevron.right") }
            }
            .buttonStyle(.borderless)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 4) {
                ForEach(symbols.indices, id: \.self) { Text(symbols[$0]).font(.caption2).foregroundStyle(.secondary) }
                ForEach(cells.indices, id: \.self) { i in
                    if let d = cells[i] {
                        let date = cal.date(byAdding: .day, value: d - 1, to: month)!
                        let today = cal.isDateInToday(date)
                        Text("\(d)")
                            .font(.callout).monospacedDigit()
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(today ? Color.red : .clear))
                            .foregroundStyle(today ? .white : .primary)
                    } else {
                        Color.clear.frame(width: 26, height: 26)
                    }
                }
            }
        }
    }

    private func shift(_ n: Int) {
        month = Calendar.current.date(byAdding: .month, value: n, to: month)!
    }
}

// MARK: - Focus timer (pomodoro)

@MainActor
final class PomodoroStore: ObservableObject {
    static let shared = PomodoroStore()
    enum Mode: String { case focus = "Focus", rest = "Break" }

    @Published var mode: Mode = .focus
    @Published var remaining: TimeInterval = 25 * 60
    @Published var running = false
    @Published var completedToday = 0

    private var endDate: Date?
    private var timer: Timer?

    var total: TimeInterval {
        let c = ConfigStore.shared.config
        return TimeInterval((mode == .focus ? c.pomodoroMinutes : c.breakMinutes) * 60)
    }

    func toggle() {
        if running { pause() } else { startTimer() }
    }

    func startTimer() {
        if remaining <= 0 { remaining = total }
        endDate = Date().addingTimeInterval(remaining)
        running = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func pause() {
        running = false
        timer?.invalidate()
    }

    func reset(_ m: Mode? = nil) {
        pause()
        if let m { mode = m }
        remaining = total
    }

    private func tick() {
        guard let endDate else { return }
        remaining = max(0, endDate.timeIntervalSinceNow)
        if remaining <= 0 { finish() }
    }

    private func finish() {
        pause()
        if mode == .focus { completedToday += 1 }
        let content = UNMutableNotificationContent()
        content.title = mode == .focus ? "Focus session done" : "Break's over"
        content.body = mode == .focus ? "Time for a \(ConfigStore.shared.config.breakMinutes)-minute break." : "Ready for the next focus session?"
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        NSSound(named: "Glass")?.play()
        reset(mode == .focus ? .rest : .focus)
    }
}

struct PomodoroWidget: View {
    @ObservedObject private var p = PomodoroStore.shared

    var body: some View {
        WidgetTile(title: "Focus Timer", popoverWidth: 260) {
            HStack(spacing: 5) {
                ZStack {
                    Circle().stroke(Color.primary.opacity(0.15), lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: 1 - p.remaining / max(1, p.total))
                        .stroke(p.mode == .focus ? Color.red : .green, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 20, height: 20)
                Text(Fmt.clock(p.remaining)).font(.system(size: 13, weight: .semibold)).monospacedDigit()
            }
        } detail: {
            VStack(spacing: 12) {
                Picker("", selection: Binding(get: { p.mode }, set: { p.reset($0) })) {
                    Text("Focus").tag(PomodoroStore.Mode.focus)
                    Text("Break").tag(PomodoroStore.Mode.rest)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(Fmt.clock(p.remaining)).font(.system(size: 44, weight: .semibold, design: .rounded)).monospacedDigit()
                HStack {
                    Button(p.running ? "Pause" : "Start") { p.toggle() }.keyboardShortcut(.defaultAction)
                    Button("Reset") { p.reset() }
                }
                Text("\(p.completedToday) focus sessions today").font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
        }
        .onAppear { if !p.running { p.remaining = p.total } }
    }
}

// MARK: - Quick note

struct NotesWidget: View {
    @AppStorage("quickNote") private var note = ""

    var body: some View {
        WidgetTile(title: "Quick Note", popoverWidth: 320) {
            Image(systemName: "note.text").font(.system(size: 19)).foregroundStyle(.yellow)
        } detail: {
            TextEditor(text: $note)
                .font(.body)
                .frame(height: 220)
                .scrollContentBackground(.hidden)
                .background(Color.yellow.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Text("\(note.count) characters").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(note, forType: .string)
                }
                Button("Clear") { note = "" }
            }
        }
    }
}

// MARK: - Clipboard history

@MainActor
final class ClipboardStore: ObservableObject {
    static let shared = ClipboardStore()
    @Published var history: [String] = []
    private var lastChange = NSPasteboard.general.changeCount
    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func poll() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChange else { return }
        lastChange = pb.changeCount
        // Skip items password managers mark as secret.
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        if pb.types?.contains(concealed) == true { return }
        guard let s = pb.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        history.removeAll { $0 == s }
        history.insert(s, at: 0)
        if history.count > 30 { history.removeLast() }
    }

    func copy(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
        lastChange = NSPasteboard.general.changeCount
        history.removeAll { $0 == s }
        history.insert(s, at: 0)
    }
}

struct ClipboardWidget: View {
    @ObservedObject private var c = ClipboardStore.shared

    var body: some View {
        WidgetTile(title: "Clipboard", popoverWidth: 340) {
            Image(systemName: "doc.on.clipboard").font(.system(size: 18))
        } detail: {
            if c.history.isEmpty {
                Text("Copy something — it'll show up here. History is kept in memory only.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(c.history, id: \.self) { s in
                            Button { c.copy(s) } label: {
                                Text(s.trimmingCharacters(in: .whitespacesAndNewlines))
                                    .lineLimit(2)
                                    .font(.callout)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(6)
                                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 360)
                Button("Clear History") { c.history = [] }.buttonStyle(.link)
            }
        }
        .onAppear { c.start() }
        .onDisappear { c.stop() }
    }
}

// MARK: - Downloads stack

@MainActor
final class DownloadsStore: ObservableObject {
    static let shared = DownloadsStore()
    struct File: Identifiable { let url: URL; let date: Date; var id: URL { url } }

    let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    @Published var files: [File] = []

    func refresh() {
        let keys: [URLResourceKey] = [.addedToDirectoryDateKey, .contentModificationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        files = urls.map { u in
            let v = try? u.resourceValues(forKeys: Set(keys))
            return File(url: u, date: v?.addedToDirectoryDate ?? v?.contentModificationDate ?? .distantPast)
        }
        .sorted { $0.date > $1.date }
        .prefix(15)
        .map { $0 }
    }
}

struct DownloadsWidget: View {
    @ObservedObject private var d = DownloadsStore.shared
    @ObservedObject private var store = ConfigStore.shared

    var body: some View {
        WidgetTile(title: "Downloads", popoverWidth: 320) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: d.folder.path))
                .resizable()
                .frame(width: store.config.iconSize * 0.8, height: store.config.iconSize * 0.8)
        } detail: {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(d.files) { f in
                    HStack(spacing: 8) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: f.url.path)).resizable().frame(width: 24, height: 24)
                        Text(f.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(Fmt.relative.localizedString(for: f.date, relativeTo: Date()))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                    .onTapGesture { NSWorkspace.shared.open(f.url) }
                    .onDrag { NSItemProvider(contentsOf: f.url) ?? NSItemProvider() }
                    .contextMenu {
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([f.url]) }
                        Button("Move to Trash") {
                            try? FileManager.default.trashItem(at: f.url, resultingItemURL: nil)
                            d.refresh()
                        }
                        .disabled(Sandbox.isOn)
                    }
                }
            }
            Button("Open Downloads Folder") { NSWorkspace.shared.open(d.folder) }.buttonStyle(.link)
        }
        .onAppear { d.refresh() }
        .onHover { if $0 { d.refresh() } }
    }
}

// MARK: - Trash

struct TrashWidget: View {
    @ObservedObject private var store = ConfigStore.shared
    @State private var targeted = false

    var body: some View {
        let size = store.config.iconSize
        WidgetTile(title: "Trash", action: openTrash) {
            Image(nsImage: NSImage(named: NSImage.trashEmptyName) ?? NSImage())
                .resizable()
                .frame(width: size * 0.85, height: size * 0.85)
                .scaleEffect(targeted ? 1.15 : 1)
                .animation(.spring(response: 0.25), value: targeted)
        }
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            guard !Sandbox.isOn else { return false }
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
                }
            }
            return true
        }
        .contextMenu {
            Button("Open Trash") { openTrash() }
            Button("Empty Trash…") { emptyTrash() }.disabled(Sandbox.isOn)
        }
    }

    private func openTrash() {
        let trash = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
        NSWorkspace.shared.open(trash)
    }

    private func emptyTrash() {
        let alert = NSAlert()
        alert.messageText = "Empty the Trash?"
        alert.informativeText = "Items in the Trash will be deleted permanently. This can't be undone."
        alert.addButton(withTitle: "Empty Trash")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            Task { _ = await AppleScript.runInBackground("tell application \"Finder\" to empty trash") }
        }
    }
}

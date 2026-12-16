// Open TickTick tasks (overdue, today's and undated ones), shown in the tasks widget. Uses the same Open API
// token as the habits; it already allows reading and writing tasks.
import Foundation
import SwiftUI

/// What the tasks widget needs from any app.
@MainActor
protocol TaskStore: ObservableObject {
    var items: [TickTickTask] { get }
    var loaded: Bool { get }
    var saveError: String? { get }
    var deleted: TickTickTask? { get }
    func complete(_ task: TickTickTask)
    func add(_ title: String, priority: Int, onFail: @escaping (String) -> Void)
    func delete(_ task: TickTickTask)
    func undoDelete()
}

@MainActor
final class TickTickTasks: ObservableObject, TaskStore {
    @Published private(set) var items: [TickTickTask] = []
    /// Shown for a few seconds under the list when completing a task fails.
    @Published var saveError: String?
    @Published private(set) var loaded = false
    private var lastFetch = Date.distantPast
    private var failures = 0
    /// Tasks completed here, kept hidden until TickTick confirms or refuses.
    private var completing: Set<String> = []
    /// The task just deleted here. TickTick is told after 4 s, so Undo can bring it back.
    @Published private(set) var deleted: TickTickTask?
    private var deleteWork: DispatchWorkItem?
    /// Deleted tasks, kept hidden until TickTick confirms or refuses.
    private var deleting: Set<String> = []
    private let base = "https://api.ticktick.com/open/v1"

    func tick(maxAge: Double = 5 * 60) {
        if Date().timeIntervalSince(lastFetch) >= maxAge { refresh() }
    }

    func refresh() {
        guard !Demo.isOn else { return }
        lastFetch = Date()
        guard let token = Keychain.get(.ticktick) else { items = []; return }
        Task {
            // Every open task, dated or not (up to 200); the parser drops those for later days.
            var req = URLRequest(url: URL(string: base + "/task/filter")!)
            req.httpMethod = "POST"
            req.timeoutInterval = 15
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["status": [0]])
            do {
                let (data, response) = try await URLSession.shared.data(for: req)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                let list = try await Task.detached(priority: .userInitiated) { TickTickTaskList.parse(try JSONSerialization.jsonObject(with: data), now: Date()) }.value
                failures = 0
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    items = list.filter { !completing.contains($0.id) && !deleting.contains($0.id) }
                }
                loaded = true
            } catch {
                // Keep what we had and try again soon, as the habits do.
                failures += 1
                lastFetch = Date().addingTimeInterval(-5 * 60 + min(30, 4 * Double(failures)))
            }
        }
    }

    /// Completes a task in TickTick. The row goes at once, and comes back if TickTick refuses.
    func complete(_ task: TickTickTask) {
        // A just-added row has no real id until TickTick answers.
        guard !task.id.hasPrefix("new-"), let token = Keychain.get(.ticktick), !completing.contains(task.id) else { return }
        completing.insert(task.id)
        let index = items.firstIndex(of: task)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { items.removeAll { $0.id == task.id } }
        Task {
            var req = URLRequest(url: URL(string: base + "/project/\(task.projectId)/task/\(task.id)/complete")!)
            req.httpMethod = "POST"
            req.timeoutInterval = 15
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let status = ((try? await URLSession.shared.data(for: req))?.1 as? HTTPURLResponse)?.statusCode ?? 0
            completing.remove(task.id)
            if (200..<300).contains(status) {
                lastFetch = Date().addingTimeInterval(-5 * 60 + 20)   // re-read soon, not on every click
            } else {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    items.insert(task, at: min(index ?? 0, items.count))
                }
                flash(status == 0 ? "TickTick offline: not completed" : "TickTick refused (\(status))")
            }
        }
    }

    /// Adds an undated task to the Inbox, with TickTick's importance (1 low, 3 medium, 5 high,
    /// 0 none). Its row shows at once; if TickTick can't be reached or refuses, the row goes
    /// and `onFail` gets the text back so it isn't lost.
    func add(_ title: String, priority: Int = 0, onFail: @escaping (String) -> Void) {
        guard let body = TickTickTaskList.newTaskBody(title: title, priority: priority, tasks: items),
              let clean = body["title"] as? String, let project = body["projectId"] as? String else { return }
        // First among the undated tasks with no priority, as TickTick puts new ones at the top.
        let temp = TickTickTask(id: "new-\(UUID().uuidString)", projectId: project, title: clean, due: nil,
                                priority: body["priority"] as? Int ?? 0, order: (items.map(\.order).min() ?? 0) - 1)
        place(temp)
        guard !Demo.isOn else { return }
        guard let token = Keychain.get(.ticktick) else { unplace(temp); onFail(clean); return }
        Task {
            var req = URLRequest(url: URL(string: base + "/task")!)
            req.httpMethod = "POST"
            req.timeoutInterval = 15
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            let result = try? await URLSession.shared.data(for: req)
            let status = (result?.1 as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(status) {
                // The reply is the new task; swap in its real id so it can be completed.
                let created = result.flatMap { try? JSONSerialization.jsonObject(with: $0.0) }
                    .map { TickTickTaskList.parse([$0], now: Date()) }?.first
                unplace(temp)
                if let created { place(created) } else { place(temp) }
                lastFetch = Date().addingTimeInterval(-5 * 60 + 20)   // re-read soon
            } else {
                unplace(temp)
                onFail(clean)
                flash(status == 0 ? "TickTick offline: not added" : "TickTick refused (\(status)): not added")
            }
        }
    }

    /// Deletes a task: the row goes at once, and TickTick is told 4 s later unless you press
    /// Undo. Deleting another task first sends the earlier one straight away.
    func delete(_ task: TickTickTask) {
        guard !task.id.hasPrefix("new-") else { return }   // no real id yet
        commitDelete()
        deleting.insert(task.id)
        unplace(task)
        withAnimation(.easeOut(duration: 0.2)) { deleted = task }
        let work = DispatchWorkItem { [weak self] in Task { @MainActor in self?.commitDelete() } }
        deleteWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }

    func undoDelete() {
        guard let task = deleted else { return }
        deleteWork?.cancel()
        deleteWork = nil
        withAnimation(.easeOut(duration: 0.2)) { deleted = nil }
        deleting.remove(task.id)
        place(task)
    }

    private func commitDelete() {
        deleteWork?.cancel()
        deleteWork = nil
        guard let task = deleted else { return }
        withAnimation(.easeOut(duration: 0.2)) { deleted = nil }
        if Demo.isOn { deleting.remove(task.id); return }
        guard let token = Keychain.get(.ticktick) else { deleting.remove(task.id); place(task); return }
        Task {
            var req = URLRequest(url: URL(string: base + "/project/\(task.projectId)/task/\(task.id)")!)
            req.httpMethod = "DELETE"
            req.timeoutInterval = 15
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let status = ((try? await URLSession.shared.data(for: req))?.1 as? HTTPURLResponse)?.statusCode ?? 0
            deleting.remove(task.id)
            if (200..<300).contains(status) {
                lastFetch = Date().addingTimeInterval(-5 * 60 + 20)   // re-read soon
            } else {
                place(task)
                flash(status == 0 ? "TickTick offline: not deleted" : "TickTick refused (\(status)): not deleted")
            }
        }
    }

    private func place(_ task: TickTickTask) {
        guard !items.contains(where: { $0.id == task.id }) else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            items = TickTickTaskList.sorted(items + [task], now: Date())
        }
    }

    private func unplace(_ task: TickTickTask) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { items.removeAll { $0.id == task.id } }
    }

    /// Made-up tasks for `--demo`.
    func loadDemo(_ tasks: [TickTickTask]) {
        items = tasks
        loaded = true
    }

    private func flash(_ message: String) {
        saveError = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            if self?.saveError == message { self?.saveError = nil }
        }
    }
}

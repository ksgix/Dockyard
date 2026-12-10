// Open TickTick tasks (overdue, today's and undated ones), shown in the TickTick card. Uses the same Open API
// token as the habits; it already allows reading and writing tasks.
import Foundation
import SwiftUI

@MainActor
final class TickTickTasks: ObservableObject {
    @Published private(set) var items: [TickTickTask] = []
    /// Shown for a few seconds under the list when completing a task fails.
    @Published var saveError: String?
    @Published private(set) var loaded = false
    private var lastFetch = Date.distantPast
    private var failures = 0
    /// Tasks completed here, kept hidden until TickTick confirms or refuses.
    private var completing: Set<String> = []
    private let base = "https://api.ticktick.com/open/v1"

    func tick() {
        if Date().timeIntervalSince(lastFetch) >= 5 * 60 { refresh() }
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
                let list = TickTickTaskList.parse(try JSONSerialization.jsonObject(with: data), now: Date())
                failures = 0
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    items = list.filter { !completing.contains($0.id) }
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
        guard let token = Keychain.get(.ticktick), !completing.contains(task.id) else { return }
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

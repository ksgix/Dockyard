// Changing what's on the board: the same edits for the window itself and for Settings, with undo.
import SwiftUI

@MainActor
final class LayoutEditor: ObservableObject {
    static let shared = LayoutEditor()

    /// The widget whose options are open.
    @Published var selected: String?
    /// Said for a moment when something can't be done.
    @Published private(set) var note: String?
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    /// While a nice layout is being worked out.
    @Published private(set) var arranging = false
    private var nice: (page: String, shown: [String: GridRect], all: [[String: GridRect]], at: Int)?
    private var past: [[BoardPage]] = [], future: [[BoardPage]] = []
    private var typing: (id: String, option: String, at: Date)?
    private var store: ConfigStore { .shared }

    var pages: [BoardPage] { store.config.pages }
    var page: Int { store.config.page }
    var items: [BoardItem] { store.items }
    func item(_ id: String?) -> BoardItem? { id.flatMap { id in pages.lazy.flatMap(\.items).first { $0.id == id } } }

    // MARK: Edits

    func put(_ id: String, at: GridRect) {
        guard let next = BoardGrid.put(id, at: at, in: items) else { say("There's no room for that here."); return }
        change { $0[self.page].items = BoardGrid.trimmed(next) }
    }

    /// False when the page is full.
    @discardableResult
    func add(_ kind: String, options: [String: String] = [:]) -> Bool {
        guard let spec = Catalog.spec(kind) else { return false }
        // At its usual size, or as small as it goes if that's all there's room for.
        guard let at = BoardGrid.room(w: spec.size.w, h: spec.size.h, in: items) ?? BoardGrid.room(w: spec.least.w, h: spec.least.h, in: items) else {
            say("This page is full. Remove a widget, or add a page.")
            return false
        }
        let item = BoardItem(kind: kind, at: at, options: options)
        change { $0[self.page].items.append(item) }
        selected = item.id
        return true
    }

    func remove(_ id: String) {
        if selected == id { selected = nil }
        change { for p in $0.indices { $0[p].items = BoardGrid.trimmed($0[p].items.filter { $0.id != id }) } }
    }

    func duplicate(_ id: String) {
        guard let old = item(id) else { return }
        guard let at = BoardGrid.room(w: old.at.w, h: old.at.h, in: items) else { say("There's no room for another one."); return }
        let new = BoardItem(kind: old.kind, at: at, options: old.options)
        change { $0[self.page].items.append(new) }
        selected = new.id
    }

    func set(_ id: String, _ option: String, to value: String?) {
        // Typing a word is one edit, not one for each letter.
        let goesOn = typing.map { $0.id == id && $0.option == option && Date().timeIntervalSince($0.at) < 2 } ?? false
        typing = (id, option, Date())
        change(remember: !goesOn) { pages in
            for p in pages.indices { for i in pages[p].items.indices where pages[p].items[i].id == id { pages[p].items[i].options[option] = value } }
        }
    }

    func move(_ id: String, toPage to: Int) {
        guard let old = item(id), pages.indices.contains(to) else { return }
        guard let at = BoardGrid.room(w: old.at.w, h: old.at.h, in: pages[to].items) else { say("That page is full."); return }
        selected = nil
        change { pages in
            for p in pages.indices { pages[p].items = BoardGrid.trimmed(pages[p].items.filter { $0.id != id }) }
            var new = old
            new.at = at
            pages[to].items.append(new)
        }
    }

    // MARK: Pages

    func addPage() {
        guard pages.count < 9 else { say("Nine pages is the most."); return }
        change { $0.append(BoardPage()) }
        go(pages.count - 1)
    }

    func removePage(_ i: Int) {
        guard pages.count > 1, pages.indices.contains(i) else { return }
        selected = nil
        change { $0.remove(at: i) }
    }

    func rename(_ i: Int, _ name: String) { if pages.indices.contains(i) { store.config.pages[i].name = name } }

    func go(_ i: Int) {
        guard pages.indices.contains(i), i != page else { return }
        selected = nil
        store.config.page = i
    }

    func title(_ i: Int) -> String { pages.indices.contains(i) && !pages[i].name.isEmpty ? pages[i].name : "Page \(i + 1)" }

    /// The widgets and places the app comes with, on this page.
    func reset() {
        selected = nil
        change { $0[self.page].items = BoardGrid.fromList(BoardEntry.kinds).map { var i = $0; i.id = UUID().uuidString; return i } }
    }

    // MARK: Nice layout

    /// Puts the page in order. Pressed again, it shows another way, made from the same first layout.
    func arrange() {
        guard !arranging else { return }
        let now = items, id = pages[page].id
        guard now.count > 1 else { say("Add a few widgets first, then this puts them in order."); return }
        if let n = nice, n.page == id, n.shown == Self.places(now) { take((n.at + 1) % n.all.count, of: n.all); return }
        let finder = NiceLayout(now, screen: NSScreen.main?.frame.size ?? CGSize(width: 1512, height: 982))
        arranging = true
        Task {
            // Not here: it takes a moment, and the widgets shouldn't stop for it.
            let found = await Task.detached(priority: .userInitiated) { (all: finder.find(), now: finder.now) }.value
            arranging = false
            // Something was changed meanwhile.
            guard pages[page].id == id, Self.places(items) == Self.places(now) else { return }
            guard let best = found.all.first else { say("These widgets don't fit any better."); return }
            let all = found.all.map(\.places)
            if found.now <= best.cost + 0.01 {
                let mine = Self.places(now), others = all.filter { $0 != mine }
                nice = (id, mine, [mine] + others, 0)
                say(others.isEmpty ? "This is as nice as it gets." : "This is already a nice layout. Click again to see another.", beep: false)
            } else { take(0, of: all) }
        }
    }

    private func take(_ i: Int, of all: [[String: GridRect]]) {
        selected = nil
        change { pages in
            for n in pages[self.page].items.indices { if let r = all[i][pages[self.page].items[n].id] { pages[self.page].items[n].at = r } }
        }
        nice = (pages[page].id, Self.places(items), all, i)
        say(all.count > 1 ? "Layout \(i + 1) of \(all.count). Click again for another, or ⌘Z to go back." : "⌘Z goes back.", beep: false)
    }

    private static func places(_ items: [BoardItem]) -> [String: GridRect] { Dictionary(items.map { ($0.id, $0.at) }) { a, _ in a } }

    // MARK: Undo

    private func change(remember: Bool = true, _ edit: (inout [BoardPage]) -> Void) {
        var pages = store.config.pages
        edit(&pages)
        guard pages != store.config.pages else { return }
        if remember {
            past.append(store.config.pages)
            if past.count > 60 { past.removeFirst() }
            future = []
        }
        apply(pages)
    }

    func undo() {
        guard let pages = past.popLast() else { return }
        future.append(store.config.pages)
        show(pages)
    }
    func redo() {
        guard let pages = future.popLast() else { return }
        past.append(store.config.pages)
        show(pages)
    }

    private func show(_ pages: [BoardPage]) {
        typing = nil
        apply(pages)
        if item(selected) == nil { selected = nil }
    }

    private func apply(_ pages: [BoardPage]) {
        var c = store.config
        c.pages = pages
        c.page = min(c.page, pages.count - 1)
        withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) { store.config = c }
        canUndo = !past.isEmpty
        canRedo = !future.isEmpty
    }

    private func say(_ text: String, beep: Bool = true) {
        if beep { NSSound.beep() }
        withAnimation { note = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in if self?.note == text { withAnimation { self?.note = nil } } }
    }
}

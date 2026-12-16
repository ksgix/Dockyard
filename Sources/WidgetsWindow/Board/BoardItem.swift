// What's on the board: widgets with a place and size on a grid, on one or more pages. And the
// rules for putting them down: nothing overlaps, and a widget that's in the way moves aside.
import Foundation

struct GridRect: Codable, Equatable, Hashable {
    var x: Int, y: Int, w: Int, h: Int

    var right: Int { x + w }
    var bottom: Int { y + h }

    func overlaps(_ o: GridRect) -> Bool { x < o.right && o.x < right && y < o.bottom && o.y < bottom }
    func distance(_ o: GridRect) -> Int {
        let dx = (2 * x + w) - (2 * o.x + o.w), dy = (2 * y + h) - (2 * o.y + o.h)
        return dx * dx + dy * dy
    }
}

struct BoardItem: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    /// A `WidgetSpec`'s id, or "studio:" and a design's id.
    var kind: String
    var at: GridRect
    /// Only what was changed. Anything else has its usual value (see `WidgetOption`).
    var options: [String: String] = [:]
}

struct BoardPage: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var name = ""
    var items: [BoardItem] = []
}

enum BoardGrid {
    /// As far as a page can grow. Everything on it gets smaller to fit the screen.
    static let columns = 22, rows = 13

    static func bounds(_ items: [BoardItem]) -> (w: Int, h: Int) {
        (items.map(\.at.right).max() ?? 0, items.map(\.at.bottom).max() ?? 0)
    }

    /// Moves everything to the top left corner, without empty columns or rows before it.
    static func trimmed(_ items: [BoardItem]) -> [BoardItem] {
        let x = items.map(\.at.x).min() ?? 0, y = items.map(\.at.y).min() ?? 0
        guard x != 0 || y != 0 else { return items }
        return items.map { var i = $0; i.at.x -= x; i.at.y -= y; return i }
    }

    static func isFree(_ r: GridRect, _ taken: [GridRect]) -> Bool {
        r.x >= 0 && r.y >= 0 && r.right <= columns && r.bottom <= rows && !taken.contains { $0.overlaps(r) }
    }

    /// Puts an item at a place. Two widgets of one size swap. Otherwise the ones it lands on go to
    /// the nearest free place. Nil when they don't all fit.
    static func put(_ id: String, at wanted: GridRect, in items: [BoardItem]) -> [BoardItem]? {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
        var r = wanted
        r.w = min(r.w, columns); r.h = min(r.h, rows)
        r.x = max(0, min(columns - r.w, r.x)); r.y = max(0, min(rows - r.h, r.y))
        var out = items
        let from = items[index].at
        out[index].at = r
        let hit = out.indices.filter { $0 != index && out[$0].at.overlaps(r) }
        guard !hit.isEmpty else { return out }
        if hit.count == 1, out[hit[0]].at.w == r.w, out[hit[0]].at.h == r.h, from.w == r.w, from.h == r.h {
            out[hit[0]].at = from
            let others = out.indices.filter { $0 != hit[0] }.map { out[$0].at }
            if isFree(from, others) { return out }
            out[hit[0]].at = items[hit[0]].at
        }
        var taken = out.indices.filter { !hit.contains($0) }.map { out[$0].at }
        let size = bounds(items)
        // The largest first: they're the hardest to place.
        for i in hit.sorted(by: { out[$0].at.w * out[$0].at.h > out[$1].at.w * out[$1].at.h }) {
            guard let spot = nearest(to: items[i].at, taken, size) else { return nil }
            out[i].at = spot
            taken.append(spot)
        }
        return out
    }

    /// The free place closest to where it was. Growing the page counts as further away.
    private static func nearest(to r: GridRect, _ taken: [GridRect], _ size: (w: Int, h: Int)) -> GridRect? {
        var best: GridRect?, cost = Int.max
        for y in 0...max(0, rows - r.h) {
            for x in 0...max(0, columns - r.w) {
                let spot = GridRect(x: x, y: y, w: r.w, h: r.h)
                let grows = max(0, spot.right - size.w) + max(0, spot.bottom - size.h)
                let c = spot.distance(r) + grows * grows * 30 + grows * 40
                if c < cost, isFree(spot, taken) { best = spot; cost = c }
            }
        }
        return best
    }

    /// Where a new widget goes: the first gap it fits in, or else wherever the page stays
    /// closest to the shape of a screen.
    static func room(w: Int, h: Int, in items: [BoardItem]) -> GridRect? {
        let taken = items.map(\.at), size = bounds(items)
        var best: GridRect?, cost = Double.infinity
        for y in 0...max(0, rows - h) {
            for x in 0...max(0, columns - w) {
                let spot = GridRect(x: x, y: y, w: w, h: h)
                let wide = max(size.w, spot.right), high = max(size.h, spot.bottom)
                // The same comparison as `BoardLayout.scale`: which side gets tight first.
                let c = max(Double(wide) / 14, Double(high) / 8) * 1000 + Double(y) * 2 + Double(x) * 0.5
                if c < cost, isFree(spot, taken) { best = spot; cost = c }
            }
        }
        return best
    }

    /// Adds items one by one where there's room. What doesn't fit is left out.
    static func pack(_ new: [(kind: String, w: Int, h: Int)], into items: [BoardItem] = []) -> [BoardItem] {
        new.reduce(into: items) { all, n in
            if let at = room(w: n.w, h: n.h, in: all) { all.append(BoardItem(kind: n.kind, at: at)) }
        }
    }

    // MARK: From before there were places

    /// The list of widgets that versions up to 1.0 kept, put exactly where they put it: each in the
    /// first free spot, on 12 or 14 columns, whichever leaves fewer holes.
    static func fromList(_ kinds: [String]) -> [BoardItem] {
        let tries = [12, 14].map { columns in firstFree(kinds, columns: columns) }
        return tries[1].holes < tries[0].holes ? tries[1].items : tries[0].items
    }

    static let listed: [(kind: String, w: Int, h: Int)] = [
        ("weather", 5, 4), ("clock", 3, 3), ("music", 4, 3), ("polar", 2, 8), ("tasks", 4, 5), ("reminders", 3, 3),
        ("habits", 5, 2), ("github", 3, 2), ("screentime", 2, 2), ("battery", 3, 2), ("claude", 4, 1),
    ]

    private static func firstFree(_ kinds: [String], columns: Int) -> (items: [BoardItem], holes: Int) {
        var items: [BoardItem] = []
        for kind in kinds {
            guard let s = listed.first(where: { $0.kind == kind }), !items.contains(where: { $0.kind == kind }) else { continue }
            // Claude's limits sit under the tasks, which made room for them.
            let h = kind == "tasks" && kinds.contains("claude") ? s.h - 1 : s.h
            var spot = 0
            while true {
                let r = GridRect(x: spot % columns, y: spot / columns, w: s.w, h: h)
                if r.right <= columns, !items.contains(where: { $0.at.overlaps(r) }) {
                    items.append(BoardItem(id: kind, kind: kind == "polar" ? "health" : kind, at: r))
                    break
                }
                spot += 1
            }
        }
        let size = bounds(items)
        return (items, size.w * size.h - items.reduce(0) { $0 + $1.at.w * $1.at.h })
    }
}

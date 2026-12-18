// "Nice layout": finds an arrangement of a page's widgets that fills a screen-shaped rectangle
// without holes. It's a puzzle whose pieces may change a little: each widget can be a cell or two
// larger or smaller, within its own limits, and would rather keep its size and stay near its place.
import Foundation

struct NiceLayout {
    /// A widget as the puzzle sees it.
    struct Piece {
        var id: String, at: GridRect
        var least: WidgetSpec.Size, most: WidgetSpec.Size
        /// The size it's drawn for, when it grows and shrinks as a whole.
        var shape: WidgetSpec.Size?
        /// A clock: never wider than high.
        var round = false
    }
    struct Result { var places: [String: GridRect], cost: Double, holes: Int }

    private struct Form { let w: Int, h: Int, cost: Double }
    private let pieces: [Piece], forms: [[Form]], area: Double, old: (w: Int, h: Int)
    /// How large the page is drawn at a size in cells.
    private let scale: (Int, Int) -> Double
    private static let hole = 1.6, beam = 110

    init(_ pieces: [Piece], screen: CGSize) {
        self.pieces = pieces
        forms = pieces.map(Self.forms)
        area = Double(pieces.reduce(0) { $0 + $1.at.w * $1.at.h })
        old = (max(1, pieces.map(\.at.right).max() ?? 1), max(1, pieces.map(\.at.bottom).max() ?? 1))
        scale = { w, h in Double(min(1.35, screen.width * 0.92 / BoardLayout.length(w), screen.height * 0.84 / BoardLayout.length(h))) }
    }

    /// The sizes a widget may take, and how much each is unlike the one it has.
    private static func forms(_ p: Piece) -> [Form] {
        let now = p.at
        func stretched(_ w: Int, _ h: Int) -> Double { p.shape.map { abs(log(Double(w * $0.h) / Double(h * $0.w))) } ?? 0 }
        var all: [Form] = []
        for w in max(1, min(now.w, p.least.w), now.w - 2)...min(BoardGrid.columns, max(now.w, min(p.most.w, now.w + 2))) {
            for h in max(1, min(now.h, p.least.h), now.h - 2)...min(BoardGrid.rows, max(now.h, min(p.most.h, now.h + 2))) {
                if p.round, w != h, (w, h) != (now.w, now.h) { continue }
                let dw = log(Double(w) / Double(now.w)), dh = log(Double(h) / Double(now.h))
                // Smaller is worse than larger, and out of shape worse still.
                let c = 2 * (abs(dw) + abs(dh)) + 1.2 * (max(0, -dw) + max(0, -dh)) + 1.5 * max(0, stretched(w, h) - stretched(now.w, now.h))
                if c < 4.5 { all.append(Form(w: w, h: h, cost: c)) }
            }
        }
        return all.sorted { $0.cost < $1.cost }
    }

    // MARK: Finding

    /// The best arrangements, each clearly unlike the ones before it.
    func find(_ count: Int = 6) -> [Result] {
        guard pieces.count > 1, pieces.count <= 256 else { return [] }
        let sizes = pages()
        var found = [[Result]](repeating: [], count: sizes.count)
        found.withUnsafeMutableBufferPointer { out in
            let p = UncheckedBox(out)
            DispatchQueue.concurrentPerform(iterations: sizes.count) { i in p.value[i] = fill(sizes[i].w, sizes[i].h) }
        }
        var best: [Result] = []
        for r in found.joined().sorted(by: { $0.cost < $1.cost }) {
            guard best.allSatisfy({ b in r.places.lazy.filter { b.places[$0.key] != $0.value }.count * 5 >= pieces.count * 2 }) else { continue }
            best.append(r)
            if best.count == count { break }
        }
        // A much worse one isn't worth a click.
        return best.filter { $0.cost <= best[0].cost + 2 + 0.5 * Double(pieces.count) }
    }

    /// What the page costs as it is now, by the same measure. Holes count within its own outline.
    var now: Double { judge(Dictionary(uniqueKeysWithValues: pieces.map { ($0.id, $0.at) }), old.w, old.h).cost }

    private func pages() -> [(w: Int, h: Int, guess: Double)] {
        let n = Double(pieces.count), least = forms.reduce(0) { $0 + ($1.map { $0.w * $0.h }.min() ?? 0) }
        let widest = forms.map { $0.map(\.w).min() ?? 1 }.max() ?? 1, highest = forms.map { $0.map(\.h).min() ?? 1 }.max() ?? 1
        var all: [(w: Int, h: Int, guess: Double)] = []
        for w in widest...BoardGrid.columns {
            for h in highest...BoardGrid.rows where w * h >= least {
                let r = Double(w * h) / area
                if r > 0.8, r < 1.35 || w * h < Int(area) + 6 { all.append((w, h, 1.3 * n * abs(log(r)) + small(w, h))) }
            }
        }
        return Array(all.sorted { $0.guess < $1.guess }.prefix(12))
    }

    /// For a page of another shape than the screen, on which everything is drawn smaller.
    private func small(_ w: Int, _ h: Int) -> Double {
        // Next to a page of the same size that fits the screen exactly.
        let cells = Double(w * h), ideal = (1...BoardGrid.rows).map { r in scale(max(1, Int((cells / Double(r)).rounded(.up))), r) }.max() ?? 1
        return 3.2 * Double(pieces.count) * max(0, log(ideal / scale(w, h)))
    }

    private struct Node { var columns: SIMD32<UInt16>, left: SIMD4<UInt64>, parent: Int32, piece: Int16, form: Int16, x: Int8, y: Int8, cost: Double, free: Int, wanted: Double, count: Int }
    private struct Step { var guess: Double, parent: Int32, piece: Int16, form: Int16, x: Int8, y: Int8, cost: Double }

    /// Fills a page from the left, always at the topmost free cell of the first column that has one,
    /// and goes on with the most promising few at each step.
    private func fill(_ width: Int, _ height: Int) -> [Result] {
        let full = UInt16((1 << height) - 1), n = pieces.count
        var start = Node(columns: .init(repeating: 0), left: .zero, parent: -1, piece: -1, form: 0, x: 0, y: 0, cost: 0, free: width * height, wanted: area, count: n)
        for i in 0..<n { start.left[i >> 6] |= 1 << UInt64(i & 63) }
        var nodes = [start], front = [0], done: [(node: Int, cost: Double)] = []
        // Where each was, as a part of the page.
        let was = pieces.map { (x: (Double($0.at.x) + Double($0.at.w) / 2) / Double(old.w), y: (Double($0.at.y) + Double($0.at.h) / 2) / Double(old.h)) }
        let sizes = pieces.map { Double($0.at.w * $0.at.h) }

        while !front.isEmpty {
            var steps: [Step] = [], limit = Double.infinity
            func offer(_ s: Step) {
                guard s.guess < limit else { return }
                steps.append(s)
                if steps.count >= Self.beam * 12 {
                    steps.sort { $0.guess < $1.guess }
                    steps.removeLast(steps.count - Self.beam * 3)
                    limit = steps[steps.count - 1].guess
                }
            }
            /// What's still to come costs: the rest has to grow or shrink to fill what's free.
            func ahead(_ free: Int, _ wanted: Double, _ count: Int) -> Double {
                if count == 0 { return Double(free) * Self.hole }
                return free <= 0 ? 1000 : 1.3 * Double(count) * abs(log(Double(free) / wanted))
            }
            for f in front {
                let node = nodes[f]
                var x = 0
                while x < width, node.columns[x] == full { x += 1 }
                guard x < width else { continue }
                let y = (~node.columns[x]).trailingZeroBitCount
                // How far down the column is free.
                let above = node.columns[x] >> UInt16(y), run = min(height - y, above == 0 ? 16 : above.trailingZeroBitCount)
                for word in 0..<4 {
                    var bits = node.left[word]
                    while bits != 0 {
                        let p = word << 6 + bits.trailingZeroBitCount
                        bits &= bits - 1
                        for (k, form) in forms[p].enumerated() where form.h <= run && x + form.w <= width {
                            let mask = UInt16((1 << form.h) - 1) << UInt16(y)
                            var fits = true
                            if form.w > 1 { for c in x + 1..<x + form.w where node.columns[c] & mask != 0 { fits = false; break } }
                            guard fits else { continue }
                            let dx = (Double(x) + Double(form.w) / 2) / Double(width) - was[p].x, dy = (Double(y) + Double(form.h) / 2) / Double(height) - was[p].y
                            var cost = node.cost + form.cost + 0.9 * (dx * dx * 2.2 + dy * dy).squareRoot()
                            // A sliver under it that's hard to fill.
                            if run - form.h == 1 { cost += 0.15 }
                            offer(Step(guess: cost + ahead(node.free - form.w * form.h, node.wanted - sizes[p], node.count - 1), parent: Int32(f), piece: Int16(p), form: Int16(k), x: Int8(x), y: Int8(y), cost: cost))
                        }
                    }
                }
                let cost = node.cost + Self.hole
                offer(Step(guess: cost + ahead(node.free - 1, node.wanted, node.count), parent: Int32(f), piece: -1, form: 0, x: Int8(x), y: Int8(y), cost: cost))
            }
            steps.sort { $0.guess < $1.guess }
            front = []
            var seen: Set<Key> = []
            for s in steps {
                var node = nodes[Int(s.parent)]
                node.parent = s.parent; node.piece = s.piece; node.form = s.form; node.x = s.x; node.y = s.y; node.cost = s.cost
                let x = Int(s.x), y = Int(s.y)
                if s.piece < 0 { node.columns[x] |= 1 << UInt16(y); node.free -= 1 } else {
                    let p = Int(s.piece), form = forms[p][Int(s.form)], mask = UInt16((1 << form.h) - 1) << UInt16(y)
                    for c in x..<x + form.w { node.columns[c] |= mask }
                    node.left[p >> 6] &= ~(1 << UInt64(p & 63))
                    node.free -= form.w * form.h; node.wanted -= sizes[p]; node.count -= 1
                }
                guard seen.insert(Key(columns: node.columns, left: node.left)).inserted else { continue }
                nodes.append(node)
                if node.count == 0 { done.append((nodes.count - 1, s.guess)) } else { front.append(nodes.count - 1) }
                if front.count == Self.beam { break }
            }
        }
        return done.sorted { $0.cost < $1.cost }.prefix(40).map { d in
            var places: [String: GridRect] = [:], i = d.node
            while i > 0 {
                let s = nodes[i]
                if s.piece >= 0 { let f = forms[Int(s.piece)][Int(s.form)]; places[pieces[Int(s.piece)].id] = GridRect(x: Int(s.x), y: Int(s.y), w: f.w, h: f.h) }
                i = Int(s.parent)
            }
            return judge(places, width, height)
        }
    }

    private struct Key: Hashable { let columns: SIMD32<UInt16>, left: SIMD4<UInt64> }

    // MARK: Judging

    /// The whole arrangement: changed sizes and places, holes, the page's shape, and how many of its
    /// lines run on from one widget to the next.
    private func judge(_ places: [String: GridRect], _ width: Int, _ height: Int) -> Result {
        var cost = small(width, height), used = 0
        var cells = [Int](repeating: -1, count: width * height)
        for (i, p) in pieces.enumerated() {
            guard let r = places[p.id] else { return Result(places: places, cost: .infinity, holes: 0) }
            used += r.w * r.h
            for x in r.x..<r.right { for y in r.y..<r.bottom { cells[y * width + x] = i } }
            cost += forms[i].first { $0.w == r.w && $0.h == r.h }?.cost ?? 0
            let dx = (Double(r.x) + Double(r.w) / 2) / Double(width) - (Double(p.at.x) + Double(p.at.w) / 2) / Double(old.w)
            let dy = (Double(r.y) + Double(r.h) / 2) / Double(height) - (Double(p.at.y) + Double(p.at.h) / 2) / Double(old.h)
            cost += 0.9 * (dx * dx * 2.2 + dy * dy).squareRoot()
        }
        // Where four widgets meet in one point.
        var meets = 0
        if width > 1, height > 1 {
            for x in 1..<width {
                for y in 1..<height {
                    let a = cells[(y - 1) * width + x - 1], b = cells[(y - 1) * width + x], c = cells[y * width + x - 1], d = cells[y * width + x]
                    if a >= 0, b >= 0, c >= 0, d >= 0, a != b, c != d, a != c, b != d { meets += 1 }
                }
            }
        }
        let holes = width * height - used
        return Result(places: places, cost: cost + Self.hole * Double(holes) - 0.6 * Double(meets), holes: holes)
    }
}

private struct UncheckedBox<T>: @unchecked Sendable { let value: T; init(_ v: T) { value = v } }

extension NiceLayout {
    @MainActor init(_ items: [BoardItem], screen: CGSize) {
        self.init(items.map { i in
            guard let s = i.spec else { return Piece(id: i.id, at: i.at, least: (i.at.w, i.at.h), most: (i.at.w, i.at.h)) }
            return Piece(id: i.id, at: i.at, least: s.least, most: s.most, shape: s.scales ? s.size : nil, round: s.shape == .circle)
        }, screen: screen)
    }
}

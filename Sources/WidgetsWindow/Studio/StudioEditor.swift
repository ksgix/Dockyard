// What the studio window works on: the design that's open, what's selected, and undo.
import AppKit
import SwiftUI

@MainActor
final class StudioEditor: ObservableObject {
    @Published private(set) var design: Design?
    @Published var selected: Set<String> = []
    /// How large the canvas shows the design.
    @Published var zoom = 1.6
    @Published var snaps = true
    /// Clicks go to the widget instead of selecting layers.
    @Published var trying = false
    /// Lines to show while something snaps, in the design's own points.
    @Published var guides: (x: [Double], y: [Double]) = ([], [])
    /// Changes of its settings while trying it out.
    @Published var tried: [String: String] = [:]
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    private var past: [Design] = [], future: [Design] = []
    private var last: (what: String, at: Date)?

    static let pasteType = NSPasteboard.PasteboardType("app.dockyard.layers")

    var layers: [Layer] { design?.layers ?? [] }
    var picked: [Layer] { layers.filter { selected.contains($0.id) } }
    var one: Layer? { selected.count == 1 ? picked.first : nil }

    func open(_ d: Design?) {
        design = d
        selected = []; past = []; future = []; tried = [:]; trying = false
        flags()
    }

    // MARK: Changes

    /// `as`: changes with the same name within a moment are one step for undo.
    func change(as what: String? = nil, _ edit: (inout Design) -> Void) {
        guard var d = design else { return }
        edit(&d)
        guard d != design, let old = design else { return }
        let goesOn = what != nil && last?.what == what && Date().timeIntervalSince(last!.at) < 1.2
        if !goesOn { past.append(old); if past.count > 200 { past.removeFirst() } }
        last = what.map { ($0, Date()) }
        future = []
        design = d
        Designs.shared.save(d)
        flags()
    }

    /// Every selected layer that isn't locked.
    func edit(as what: String? = nil, _ edit: (inout Layer) -> Void) {
        change(as: what) { d in for i in d.layers.indices where selected.contains(d.layers[i].id) && !d.layers[i].locked { edit(&d.layers[i]); d.layers[i].tidy() } }
    }

    func edit(_ id: String, _ edit: (inout Layer) -> Void) { change { d in if let i = d.layers.firstIndex(where: { $0.id == id }) { edit(&d.layers[i]) } } }

    func undo() { if let now = design, let d = past.popLast() { future.append(now); show(d) } }
    func redo() { if let now = design, let d = future.popLast() { past.append(now); show(d) } }
    private func show(_ d: Design) {
        design = d
        last = nil
        selected = selected.filter { id in d.layers.contains { $0.id == id } }
        Designs.shared.save(d)
        flags()
    }
    private func flags() { canUndo = !past.isEmpty; canRedo = !future.isEmpty }

    // MARK: Layers

    func add(_ kind: Layer.Kind) {
        guard let d = design else { return }
        var l = Layer(kind)
        switch kind {
        case .text: l.text = "{time|j:mm}"; l.size = 40; l.face = "compressed"; l.w = 140; l.h = 48
        case .symbol: l.text = "star.fill"; l.w = 44; l.h = 44; l.fill = .color("#FFD24A")
        case .shape: l.w = 90; l.h = 90; l.corner = 18; l.fill = .linear("#6C9DFF", "#A98BFF")
        case .image: l.w = 100; l.h = 100; l.corner = 16
        case .bar: l.w = 160; l.h = 10; l.value = "battery.level"; l.fill = .color("#5FD38A")
        case .ring: l.w = 90; l.h = 90; l.line = 10; l.value = "battery.level"; l.fill = .color("#5FD38A")
        case .graph: l.w = 180; l.h = 60; l.value = "cpu.past"; l.fill = .color("#4FC3D9")
        case .columns: l.w = 180; l.h = 60; l.line = 5; l.value = "cpu.past"; l.fill = .color("#4FC3D9")
        case .slider: l.w = 180; l.h = 28
        case .clock: l.w = 130; l.h = 130; l.fill = Paint(a: "#FFFFFF", b: "#FF6B5E"); l.track = .color("#FFFFFF", 0.4)
        case .month: l.w = 190; l.h = 160; l.fill = Paint(a: "#FFFFFF", b: "#FF6B5E")
        case .list: l.w = 220; l.h = 110; l.size = 14; l.value = "event"; l.weight = "regular"
        case .liquid: l.w = 110; l.h = 110; l.shape = "ellipse"; l.value = "battery.level"; l.fill = .color("#5FD38A")
        case .glow: l.x = 0; l.y = 0; l.w = d.size.width; l.h = d.size.height; l.corner = 26; l.fill = Paint(a: "#6C9DFF", b: "#F28BC4"); l.track = .color("#A98BFF")
        case .particles: l.x = 0; l.y = 0; l.w = d.size.width; l.h = d.size.height; l.text = "snow"
        }
        if kind != .glow, kind != .particles {
            l.w = min(l.w, d.size.width); l.h = min(l.h, d.size.height)
            l.x = ((d.size.width - l.w) / 2).rounded(); l.y = ((d.size.height - l.h) / 2).rounded()
        }
        change { $0.layers.append(l) }
        selected = [l.id]
    }

    func delete() {
        let gone = Set(picked.filter { !$0.locked }.map(\.id))
        change { $0.layers.removeAll { gone.contains($0.id) } }
        selected.subtract(gone)
    }

    private func insert(_ new: [Layer], by: Double) {
        guard !new.isEmpty else { return }
        let copies = new.map { l in var c = l; c.id = UUID().uuidString; c.x += by; c.y += by; c.tidy(); return c }
        change { $0.layers.append(contentsOf: copies) }
        selected = Set(copies.map(\.id))
    }
    func duplicate() { insert(picked, by: 12) }
    func selectAll() { selected = Set(layers.filter { !$0.locked && !$0.hidden }.map(\.id)) }

    func copy() {
        guard !picked.isEmpty, let d = design else { return }
        // As a design, so reading it back is as careful as opening a file.
        var part = Design(w: d.w, h: d.h)
        part.layers = picked
        NSPasteboard.general.clearContents()
        if let data = part.data { NSPasteboard.general.setData(data, forType: Self.pasteType) }
    }
    func paste() {
        let p = NSPasteboard.general
        if let data = p.data(forType: Self.pasteType), let part = Design.read(data) { insert(part.layers, by: 12) }
        else if let image = NSImage(pasteboard: p), let text = Self.text(of: image) {
            var l = Layer(.image)
            l.text = text; l.w = 120; l.h = 120 * image.size.height / max(1, image.size.width); l.corner = 12
            insert([l], by: 0)
        } else if let s = p.string(forType: .string), !s.isEmpty {
            var l = Layer(.text)
            l.text = String(s.prefix(2000)); l.w = 200; l.h = 60; l.lines = 4
            insert([l], by: 0)
        }
    }

    /// A picture inside the design's own file, at most 1,000 points wide.
    static func text(of image: NSImage) -> String? {
        guard image.size.width > 0, image.size.height > 0 else { return nil }
        let k = min(1, 1000 / max(image.size.width, image.size.height))
        let size = CGSize(width: max(1, image.size.width * k), height: max(1, image.size.height * k))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: CGRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:]).map { "data:image/png;base64," + $0.base64EncodedString() }
    }

    /// 1 is one step up, towards you. Large numbers: all the way.
    func reorder(_ by: Int) {
        change { d in
            let move = d.layers.filter { selected.contains($0.id) }
            guard !move.isEmpty, let first = d.layers.firstIndex(where: { selected.contains($0.id) }) else { return }
            d.layers.removeAll { selected.contains($0.id) }
            d.layers.insert(contentsOf: move, at: min(d.layers.count, max(0, first + by)))
        }
    }

    // MARK: Places

    static func box(_ l: [Layer]) -> CGRect { l.dropFirst().reduce(l.first?.rect ?? .zero) { $0.union($1.rect) } }

    /// left, centre, right, top, middle, bottom: of the selection, or of the widget when it's one layer.
    func align(_ side: String) {
        guard let d = design, !picked.isEmpty else { return }
        let to = picked.count > 1 ? Self.box(picked) : CGRect(origin: .zero, size: d.size)
        edit { l in
            switch side {
            case "left": l.x = to.minX
            case "centre": l.x = to.midX - l.w / 2
            case "right": l.x = to.maxX - l.w
            case "top": l.y = to.minY
            case "middle": l.y = to.midY - l.h / 2
            default: l.y = to.maxY - l.h
            }
        }
    }

    /// The same space between all of them.
    func distribute(across: Bool) {
        let s = picked.sorted { across ? $0.x < $1.x : $0.y < $1.y }
        guard s.count > 2, let a = s.first, let z = s.last else { return }
        let room = across ? z.x - a.x - a.w : z.y - a.y - a.h, inside = s.dropFirst().dropLast().reduce(0) { $0 + (across ? $1.w : $1.h) }
        let gap = (room - inside) / Double(s.count - 1)
        var at = (across ? a.x + a.w : a.y + a.h) + gap, places: [String: Double] = [:]
        for l in s.dropFirst().dropLast() { places[l.id] = at; at += (across ? l.w : l.h) + gap }
        edit { l in if let p = places[l.id] { if across { l.x = p } else { l.y = p } } }
    }

    /// Moves a box to line up with the widget's edges and middle, and with other layers.
    func snap(_ box: CGRect, edges: (left: Bool, right: Bool, top: Bool, bottom: Bool), without ids: Set<String>) -> CGSize {
        guard snaps, let d = design else { guides = ([], []); return .zero }
        let w = Double(d.size.width), h = Double(d.size.height)
        var xs: [Double] = [0, 20, w / 2, w - 20, w], ys: [Double] = [0, 20, h / 2, h - 20, h]
        for l in d.layers where !ids.contains(l.id) && !l.hidden { xs += [l.x, l.x + l.w / 2, l.x + l.w]; ys += [l.y, l.y + l.h / 2, l.y + l.h] }
        let near = 6 / zoom
        func best(_ mine: [Double], _ lines: [Double]) -> Double? {
            var b: Double?
            for m in mine { for l in lines where abs(l - m) < near && abs(l - m) < abs(b ?? .infinity) { b = l - m } }
            return b
        }
        var mx: [Double] = [], my: [Double] = []
        if edges.left { mx.append(Double(box.minX)) }
        if edges.right { mx.append(Double(box.maxX)) }
        if edges.left, edges.right { mx.append(Double(box.midX)) }
        if edges.top { my.append(Double(box.minY)) }
        if edges.bottom { my.append(Double(box.maxY)) }
        if edges.top, edges.bottom { my.append(Double(box.midY)) }
        func hit(_ mine: [Double], _ lines: [Double], _ by: Double?) -> [Double] {
            guard let by else { return [] }
            return Array(Set(lines.filter { l in mine.contains { abs($0 + by - l) < 0.01 } }))
        }
        let dx = best(mx, xs), dy = best(my, ys)
        guides = (hit(mx, xs, dx), hit(my, ys, dy))
        return CGSize(width: dx ?? 0, height: dy ?? 0)
    }

    func nudge(_ dx: Double, _ dy: Double) { edit(as: "nudge") { $0.x += dx; $0.y += dy } }
}

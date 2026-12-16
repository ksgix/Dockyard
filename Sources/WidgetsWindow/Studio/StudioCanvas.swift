// The studio's canvas: the design itself, with handles to move, resize and turn its layers.
import SwiftUI

struct StudioCanvas: View {
    @ObservedObject var editor: StudioEditor
    let design: Design
    /// What was there when a drag began.
    @State private var before: [String: Layer]?
    @State private var lasso: CGRect?
    @State private var world = DesignWorld(now: Date(), stores: .sample)

    private var z: Double { editor.zoom }

    var body: some View {
        let size = design.size
        GeometryReader { room in
        ScrollView([.horizontal, .vertical]) {
            ZStack(alignment: .topLeading) {
                face
                if !editor.trying { tools(size) }
            }
            .frame(width: size.width * z, height: size.height * z, alignment: .topLeading)
            .padding(70)
            .frame(minWidth: room.size.width, minHeight: room.size.height)
        }
        .defaultScrollAnchor(.center)
        }
        .background(LinearGradient(colors: [Color(red: 0.16, green: 0.2, blue: 0.33), Color(red: 0.36, green: 0.27, blue: 0.38)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .environment(\.colorScheme, .dark)
    }

    private var face: some View {
        DesignClock(design: design) { now in
            let my = Dictionary(design.settings.map { ($0.name, editor.tried[$0.name] ?? $0.usual) }, uniquingKeysWith: { a, _ in a })
            let w = DesignWorld(now: now, stores: .shared, my: my, runs: CommandRunner.of(design).answers)
            DesignFace(design: design, world: w, editing: !editor.trying) { l in
                StudioActions.run(l.tap, design: design, stores: .shared, look: w.look) { editor.tried[$0] = $1 }
            }
        }
        .environment(\.unit, z)
        .id(editor.trying)
        .allowsHitTesting(editor.trying)
    }

    private func tools(_ size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            // Empty space: select by dragging a box, or nothing by clicking.
            Color.white.opacity(0.001).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 3).onChanged { g in
                    let r = CGRect(x: min(g.startLocation.x, g.location.x), y: min(g.startLocation.y, g.location.y), width: abs(g.translation.width), height: abs(g.translation.height))
                    lasso = r
                    let d = r.applying(CGAffineTransform(scaleX: 1 / z, y: 1 / z))
                    editor.selected = Set(design.layers.filter { !$0.locked && !$0.hidden && $0.rect.intersects(d) && !$0.rect.contains(d) }.map(\.id))
                }.onEnded { _ in lasso = nil })
                .onTapGesture { editor.selected = [] }
            ForEach(design.layers) { l in
                if !l.hidden, !l.locked { hit(l) }
            }
            ForEach(editor.picked) { l in
                Rectangle().strokeBorder(Color.accentColor, lineWidth: 1.5).rotationEffect(.degrees(l.turn)).frame(width: l.w * z, height: l.h * z).offset(x: l.x * z, y: l.y * z).allowsHitTesting(false)
            }
            if let l = editor.one, !l.locked { handles(l) }
            ForEach(editor.guides.x, id: \.self) { Rectangle().fill(Color.pink).frame(width: 1, height: size.height * z).offset(x: $0 * z).allowsHitTesting(false) }
            ForEach(editor.guides.y, id: \.self) { Rectangle().fill(Color.pink).frame(width: size.width * z, height: 1).offset(y: $0 * z).allowsHitTesting(false) }
            if let r = lasso { Rectangle().fill(Color.accentColor.opacity(0.15)).strokeBorder(Color.accentColor, lineWidth: 1).frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY).allowsHitTesting(false) }
        }
    }

    private func hit(_ l: Layer) -> some View {
        Color.white.opacity(0.001).contentShape(Rectangle())
            .rotationEffect(.degrees(l.turn)).frame(width: max(8, l.w * z), height: max(8, l.h * z))
            .onTapGesture { pick(l.id, adding: NSEvent.modifierFlags.contains(.shift)) }
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global).onChanged { g in
                if before == nil {
                    if !editor.selected.contains(l.id) { pick(l.id, adding: NSEvent.modifierFlags.contains(.shift)) }
                    if NSEvent.modifierFlags.contains(.option) { editor.duplicate() }
                    start()
                }
                guard let before else { return }
                var by = CGSize(width: g.translation.width / z, height: g.translation.height / z)
                if NSEvent.modifierFlags.contains(.shift) { if abs(by.width) > abs(by.height) { by.height = 0 } else { by.width = 0 } }
                let box = StudioEditor.box(Array(before.values)).offsetBy(dx: by.width, dy: by.height)
                let s = NSEvent.modifierFlags.contains(.command) ? .zero : editor.snap(box, edges: (true, true, true, true), without: Set(before.keys))
                editor.edit(as: "drag") { l in
                    guard let b = before[l.id] else { return }
                    l.x = ((b.x + by.width + s.width) * 2).rounded() / 2; l.y = ((b.y + by.height + s.height) * 2).rounded() / 2
                }
            }.onEnded { _ in end() })
            .contextMenu { StudioLayerMenu(editor: editor, layer: l) }
            .offset(x: l.x * z, y: l.y * z)
    }

    private func pick(_ id: String, adding: Bool) {
        if adding { if editor.selected.remove(id) == nil { editor.selected.insert(id) } } else { editor.selected = [id] }
    }
    private func start() { before = Dictionary(uniqueKeysWithValues: editor.picked.filter { !$0.locked }.map { ($0.id, $0) }) }
    private func end() { before = nil; editor.guides = ([], []) }

    // MARK: Handles

    private func handles(_ l: Layer) -> some View {
        ZStack {
            ForEach(0..<8, id: \.self) { i in
                let side = [(-1, -1), (0, -1), (1, -1), (1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0)][i]
                RoundedRectangle(cornerRadius: 2).fill(.white).strokeBorder(Color.accentColor, lineWidth: 1.5).frame(width: 9, height: 9)
                    .padding(5).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { resize(l.id, side.0, side.1, $0.translation) }.onEnded { _ in end() })
                    .offset(x: Double(side.0) * l.w * z / 2, y: Double(side.1) * l.h * z / 2)
            }
            Circle().fill(Color.accentColor).frame(width: 11, height: 11).padding(5).contentShape(Circle())
                .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("layer")).onChanged { g in
                    let dx = g.location.x - l.w * z / 2, dy = g.location.y - l.h * z / 2
                    var a = atan2(dx, -dy) * 180 / .pi
                    // Straight angles are easy to hit; with Shift, every 15 degrees.
                    let step = NSEvent.modifierFlags.contains(.shift) ? 15.0 : 45.0, near = (a / step).rounded() * step
                    if step == 15 || abs(a - near) < 3 { a = near }
                    editor.edit(as: "turn") { $0.turn = a.rounded() }
                })
                .offset(y: -l.h * z / 2 - 24).help("Turn")
        }
        .frame(width: l.w * z, height: l.h * z)
        .rotationEffect(.degrees(l.turn))
        .frame(width: l.w * z, height: l.h * z)
        .coordinateSpace(name: "layer")
        .offset(x: l.x * z, y: l.y * z)
    }

    private func resize(_ id: String, _ sx: Int, _ sy: Int, _ t: CGSize) {
        if before == nil { start() }
        guard let b = before?[id] else { return }
        // Along the layer's own sides when it's turned.
        let a = -b.turn * .pi / 180, dx = (t.width * cos(a) - t.height * sin(a)) / z, dy = (t.width * sin(a) + t.height * cos(a)) / z
        var r = b.rect
        if sx > 0 { r.size.width = max(4, b.w + dx) } else if sx < 0 { let w = max(4, b.w - dx); r.origin.x = b.x + b.w - w; r.size.width = w }
        if sy > 0 { r.size.height = max(4, b.h + dy) } else if sy < 0 { let h = max(4, b.h - dy); r.origin.y = b.y + b.h - h; r.size.height = h }
        if b.turn == 0, !NSEvent.modifierFlags.contains(.command) {
            let s = editor.snap(r, edges: (sx < 0, sx > 0, sy < 0, sy > 0), without: [id])
            if sx > 0 { r.size.width = max(4, r.width + s.width) } else if sx < 0 { r.origin.x += s.width; r.size.width = max(4, r.width - s.width) }
            if sy > 0 { r.size.height = max(4, r.height + s.height) } else if sy < 0 { r.origin.y += s.height; r.size.height = max(4, r.height - s.height) }
        }
        if NSEvent.modifierFlags.contains(.shift), sx != 0, sy != 0, b.h > 0 {
            let h = r.width * b.h / b.w
            if sy < 0 { r.origin.y = r.maxY - h }
            r.size.height = h
        }
        if b.turn != 0 {
            // Turned around its middle, the opposite side would wander off: keep it in place.
            let k = b.turn * .pi / 180, mx = r.midX - b.rect.midX, my = r.midY - b.rect.midY
            r.origin.x += mx * cos(k) - my * sin(k) - mx; r.origin.y += mx * sin(k) + my * cos(k) - my
        }
        editor.edit(as: "resize") { if $0.id == id { $0.rect = r } }
    }
}

struct StudioLayerMenu: View {
    @ObservedObject var editor: StudioEditor
    let layer: Layer

    var body: some View {
        Button("Duplicate") { only(); editor.duplicate() }
        Button("Copy") { only(); editor.copy() }
        Divider()
        Button("Bring to front") { only(); editor.reorder(9999) }
        Button("Bring forward") { only(); editor.reorder(1) }
        Button("Send backward") { only(); editor.reorder(-1) }
        Button("Send to back") { only(); editor.reorder(-9999) }
        Divider()
        Button(layer.hidden ? "Show" : "Hide") { editor.edit(layer.id) { $0.hidden.toggle() } }
        Button(layer.locked ? "Unlock" : "Lock") { editor.edit(layer.id) { $0.locked.toggle() } }
        Button("Delete", role: .destructive) { only(); editor.delete() }
    }
    private func only() { if !editor.selected.contains(layer.id) { editor.selected = [layer.id] } }
}

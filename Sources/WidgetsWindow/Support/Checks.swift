#if DEBUG
// `WidgetsWindow --sandbox --demo --check`: tries the parts that need no screen, and prints what's wrong.
import AppKit

@MainActor
enum Checks {
    private static var count = 0, wrong = 0
    private static func ok(_ what: String, _ yes: Bool) { count += 1; if !yes { wrong += 1; print("WRONG: \(what)") } }

    static func run() {
        Battery.shared.start()
        formulas()
        studio()
        files()
        print("checked \(count), wrong \(wrong)")
        exit(wrong == 0 ? 0 : 1)
    }

    /// Every name in the studio's menu and every template reads without trouble and finds something.
    private static func formulas() {
        let w = DesignWorld(now: Date(), stores: .sample)
        for n in StudioData.groups.flatMap(\.names) {
            let t = Template(n.write)
            ok("\(n.write): \(t.trouble ?? "")", t.trouble == nil)
            if n.id != "battery.left" { ok("\(n.id) is empty", w.look(n.id) != .none) }
        }
        for d in Templates.all {
            ok("\(d.name) has an id", !d.id.isEmpty)
            for l in d.layers {
                if l.kind == .text || l.kind == .symbol { ok("\(d.name) \(l.text): \(Template(l.text).trouble ?? "")", Template(l.text).trouble == nil) }
                for f in [l.value, l.showIf] + l.rules.map(\.when) where !f.isEmpty && l.kind != .list { ok("\(d.name) \(f)", (try? Formula.read(f)) != nil) }
                if l.kind == .symbol { let s = Template(l.text).text(w.look); ok("\(d.name) symbol \(s)", NSImage(systemSymbolName: s, accessibilityDescription: nil) != nil) }
            }
        }
    }

    private static func studio() {
        let e = StudioEditor()
        e.open(Design(w: 4, h: 2))
        for k in Layer.Kind.allCases { e.add(k) }
        ok("adds every kind", e.layers.count == Layer.Kind.allCases.count)
        ok("selects the new one", e.one?.kind == Layer.Kind.allCases.last)
        for _ in Layer.Kind.allCases { e.undo() }
        ok("undoes all", e.layers.isEmpty && !e.canUndo && e.canRedo)
        for _ in Layer.Kind.allCases { e.redo() }
        ok("redoes all", e.layers.count == Layer.Kind.allCases.count && !e.canRedo)

        e.open(Design(w: 4, h: 2))
        e.add(.shape); e.edit { $0.x = 10; $0.y = 10; $0.w = 50; $0.h = 50 }
        let a = e.one!.id
        for i in 0..<20 { e.edit(as: "drag") { $0.x = 10 + Double(i) } }
        e.undo()
        ok("one drag is one step", e.layers.first { $0.id == a }?.x == 10)
        e.redo()
        e.add(.shape); e.edit { $0.x = 100; $0.y = 60; $0.w = 30; $0.h = 30 }
        let b = e.one!.id
        e.add(.shape); e.edit { $0.x = 300; $0.y = 100; $0.w = 40; $0.h = 40 }
        e.selectAll()
        e.align("top")
        ok("aligns to the top", Set(e.layers.map(\.y)) == [10])
        e.edit { if $0.id == a { $0.x = 0 } }
        e.distribute(across: true)
        let s = e.layers.sorted { $0.x < $1.x }
        ok("same space between", abs((s[1].x - s[0].x - s[0].w) - (s[2].x - s[1].x - s[1].w)) < 0.01)
        e.selected = [b]
        e.align("centre")
        ok("centres in the widget", abs(e.one!.x + 15 - e.design!.size.width / 2) < 0.01)
        e.reorder(9999); ok("to the front", e.layers.last?.id == b)
        e.reorder(-9999); ok("to the back", e.layers.first?.id == b)
        e.edit(b) { $0.locked = true }
        e.nudge(5, 5); e.delete()
        ok("a locked one stays", e.layers.contains { $0.id == b })
        e.edit(b) { $0.locked = false }
        e.duplicate()
        ok("duplicates", e.layers.count == 4 && e.one?.id != b)
        e.delete()
        ok("deletes", e.layers.count == 3 && e.selected.isEmpty)
        let snapped = e.snap(CGRect(x: 3, y: 200, width: 20, height: 20), edges: (true, true, true, true), without: Set(e.layers.map(\.id)))
        ok("snaps to the edge", snapped.width == -3)
        ok("shows the line", e.guides.x.sorted() == [0, 20])
        e.snaps = false
        ok("doesn't snap when off", e.snap(CGRect(x: 3, y: 3, width: 20, height: 20), edges: (true, true, true, true), without: []) == .zero)
        let picture = NSImage(size: NSSize(width: 3000, height: 1500), flipped: false) { r in NSColor.red.setFill(); r.fill(); return true }
        let text = StudioEditor.text(of: picture)
        ok("a picture fits into a file", text.flatMap { Parsed.picture($0) }?.size.width == 1000)
    }

    private static func files() {
        for d in Templates.all {
            ok("\(d.name) is the same after saving", d.data.flatMap(Design.read) == d)
        }
        func read(_ s: String) -> Design? { Design.read(Data(s.utf8)) }
        ok("rubbish isn't a design", read("hello") == nil && read("[]") == nil && read("{}") == nil && read("") == nil)
        let old = read(##"{"name":"Old","layers":[{"kind":"text","text":"hi"},{"kind":"hologram"},{"kind":"shape","fill":{"a":"#FF0000"}},7]}"##)
        ok("a short file gets the usual values", old?.layers.isEmpty == false && old?.layers.first?.text == "hi" && old?.layers.first?.size == Layer().size)
        ok("an unknown layer is left out", old?.layers.count == 2 && old?.layers.last?.fill.a == "#FF0000")
        let wild = read(#"{"w":99999,"h":-4,"layers":[{"kind":"shape","w":-5,"x":1e300,"size":0,"speed":0,"lines":99999}]}"#)
        ok("wild numbers are tamed", wild?.w == BoardGrid.columns && wild?.h == 1 && wild?.layers.first?.w == 1 && wild?.layers.first?.x == 5000 && wild?.layers.first?.lines == 100)
        var evil = Design(); evil.commands = [Command(text: "say hi")]
        ok("commands count as running", evil.runs && !Design().runs)
        var link = Design(); var l = Layer(); l.tap = Tap(kind: "url", value: "x"); link.layers = [l]
        ok("a link counts as running", link.runs)
    }
}
#endif

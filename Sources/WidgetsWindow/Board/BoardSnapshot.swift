// Debug aid: draws the window to a picture, without showing it, over a made-up blurred
// desktop (a window can't photograph what's behind it).
import AppKit
import SwiftUI

@MainActor
enum BoardSnapshot {
    static private(set) var isOn = false

    static func write(to path: String, size: CGSize) {
        isOn = true
        // `--show group:Time`: every widget of a group, as large as it usually is. `group:Time:2` is the next sheet, `group:Time:1:least` as small as they go, and `group:=clock,music` only these.
        var items = ConfigStore.shared.items
        if let i = CommandLine.arguments.firstIndex(of: "--show"), CommandLine.arguments.indices.contains(i + 1), CommandLine.arguments[i + 1].hasPrefix("group:") {
            let p = CommandLine.arguments[i + 1].components(separatedBy: ":"), want = p.count > 2 ? Int(p[2]) ?? 1 : 1, small = p.last == "least"
            var sheet = 1
            items = []
            let some = p[1].hasPrefix("=") ? p[1].dropFirst().components(separatedBy: ",") : []
            for s in Catalog.all where s.group.rawValue.hasPrefix(p[1]) || p[1] == "All" || some.contains(s.id) {
                let size = small ? s.least : s.size
                func add() -> Bool { BoardGrid.room(w: size.w, h: size.h, in: items).map { items.append(BoardItem(id: s.id, kind: s.id, at: $0)) } != nil }
                if !add() { if sheet == want { break }; sheet += 1; items = []; _ = add() }
            }
        }
        // `--set chess.user=someone`, any number of times: an option for the widgets in the picture.
        for (i, a) in CommandLine.arguments.enumerated() where a == "--set" && CommandLine.arguments.indices.contains(i + 1) {
            let p = CommandLine.arguments[i + 1].split(separator: "=", maxSplits: 1).map(String.init), k = p[0].components(separatedBy: ".")
            if p.count == 2, k.count == 2, let n = items.firstIndex(where: { $0.kind == k[0] }) { items[n].options[k[1]] = p[1] }
        }
        let model = BoardModel(items: items)
        Stores.shared.screenTime.seconds = Demo.isOn ? [:] : Stores.shared.screenTime.seconds
        Stores.shared.activate(model.items)
        model.showAll()
        // `--show edit`, `add`, `options:weather` or `settings:gallery`: another state to draw.
        let args = CommandLine.arguments
        let show = args.firstIndex(of: "--show").flatMap { args.indices.contains($0 + 1) ? args[$0 + 1].components(separatedBy: ":") : nil } ?? []
        if let s = show.first, s != "settings", s != "studio", s != "group" {
            model.follow()
            model.edit(true)
            if s == "add" { model.add(true) }
            if show.count > 1 { LayoutEditor.shared.selected = model.items.first { $0.kind == show[1] }?.id }
        }
        let settings = SettingsSelection()
        if show.first == "settings", show.count > 1 { settings.tab = SettingsTab(rawValue: show[1]) ?? .general }
        if show.first == "studio", show.count > 1, let n = Int(show[1]), Templates.all.indices.contains(n) {
            let d = Templates.all[n]
            StudioWindow.shared.editor.open(d)
            if show.count > 2, let i = Int(show[2]), d.layers.indices.contains(i) { StudioWindow.shared.editor.selected = [d.layers[i].id] }
        }
        let host: NSView = show.first == "studio" ? NSHostingView(rootView: StudioView(editor: StudioWindow.shared.editor)) : show.first == "settings" ? NSHostingView(rootView: SettingsView(selection: settings)) : BoardHost(rootView: ZStack {
            LinearGradient(colors: [Color(red: 0.16, green: 0.22, blue: 0.36), Color(red: 0.36, green: 0.28, blue: 0.42), Color(red: 0.56, green: 0.36, blue: 0.34)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            BoardView(model: model)
        })
        // Far off any screen, so it never shows.
        let window = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: size.width, height: size.height), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + (Demo.isOn ? 2 : 15)) {
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            exit(0)
        }
    }
}

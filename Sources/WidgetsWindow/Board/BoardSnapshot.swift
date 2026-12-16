// Debug aid: draws the window to a picture, without showing it, over a made-up blurred
// desktop (a window can't photograph what's behind it).
import AppKit
import SwiftUI

@MainActor
enum BoardSnapshot {
    static private(set) var isOn = false

    static func write(to path: String, size: CGSize) {
        isOn = true
        let model = BoardModel(items: ConfigStore.shared.items)
        Stores.shared.screenTime.seconds = Demo.isOn ? [:] : Stores.shared.screenTime.seconds
        Stores.shared.activate(model.items)
        model.showAll()
        // `--show edit`, `add`, `options:weather` or `settings:gallery`: another state to draw.
        let args = CommandLine.arguments
        let show = args.firstIndex(of: "--show").flatMap { args.indices.contains($0 + 1) ? args[$0 + 1].components(separatedBy: ":") : nil } ?? []
        if let s = show.first, s != "settings" {
            model.follow()
            model.edit(true)
            if s == "add" { model.add(true) }
            if show.count > 1 { LayoutEditor.shared.selected = model.items.first { $0.kind == show[1] }?.id }
        }
        let settings = SettingsSelection()
        if show.first == "settings", show.count > 1 { settings.tab = SettingsTab(rawValue: show[1]) ?? .general }
        let host: NSView = show.first == "settings" ? NSHostingView(rootView: SettingsView(selection: settings)) : BoardHost(rootView: ZStack {
            LinearGradient(colors: [Color(red: 0.16, green: 0.22, blue: 0.36), Color(red: 0.36, green: 0.28, blue: 0.42), Color(red: 0.56, green: 0.36, blue: 0.34)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            BoardView(model: model)
        })
        // Far off any screen, so it never shows.
        let window = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: size.width, height: size.height), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + (Demo.isOn ? 2 : 6)) {
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            exit(0)
        }
    }
}

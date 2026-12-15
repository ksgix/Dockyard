// Debug aid: draws the window to a picture, without showing it, over a made-up blurred
// desktop (a window can't photograph what's behind it).
import AppKit
import SwiftUI

@MainActor
enum BoardSnapshot {
    static private(set) var isOn = false

    static func write(to path: String, size: CGSize) {
        isOn = true
        let model = BoardModel(kinds: ConfigStore.shared.enabled)
        Stores.shared.screenTime.seconds = Demo.isOn ? [:] : Stores.shared.screenTime.seconds
        Stores.shared.activate()
        model.showAll()
        let host = BoardHost(rootView: ZStack {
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

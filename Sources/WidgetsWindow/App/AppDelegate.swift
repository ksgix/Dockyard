import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var signalSources: [DispatchSourceSignal] = []

    func applicationWillFinishLaunching(_ notification: Notification) {
        // `printf %s TOKEN | WidgetsWindow --import-ticktick-token` saves a TickTick API token to
        // the Keychain as Widgets Window itself (so reading it later never prompts) and quits.
        // `WidgetsWindow --ticktick-check` prints the HTTP status of the habit and task calls (never the token).
        if CommandLine.arguments.contains("--ticktick-check") {
            guard let token = Keychain.get(.ticktick) else { print("no token"); exit(0) }
            let sem = DispatchSemaphore(value: 0)
            let from = Habits.stamp(Habits.lastDays(Habits.weeks * 7).first!), to = Habits.stamp(Date())
            Task.detached {
                var paths = ["/habit"]
                var hr = URLRequest(url: URL(string: "https://api.ticktick.com/open/v1/habit")!)
                hr.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                if let (d, _) = try? await URLSession.shared.data(for: hr),
                   let list = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] {
                    let ids = list.compactMap { $0["id"] as? String }.joined(separator: ",")
                    paths.append("/habit/checkins?habitIds=\(ids)&from=\(from)&to=\(to)")
                }
                for path in paths {
                    var req = URLRequest(url: URL(string: "https://api.ticktick.com/open/v1" + path)!)
                    req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                    do {
                        let (data, r) = try await URLSession.shared.data(for: req)
                        print(path, (r as? HTTPURLResponse)?.statusCode ?? 0, data.count, "bytes", String(decoding: data.prefix(120), as: UTF8.self).contains("error") ? String(decoding: data.prefix(200), as: UTF8.self) : "")
                    } catch { print(path, "failed:", error.localizedDescription) }
                }
                // Tasks: status and count only, never their contents.
                var tr = URLRequest(url: URL(string: "https://api.ticktick.com/open/v1/task/filter")!)
                tr.httpMethod = "POST"
                tr.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                tr.setValue("application/json", forHTTPHeaderField: "Content-Type")
                tr.httpBody = try? JSONSerialization.data(withJSONObject: ["status": [0]])
                if let (d, r) = try? await URLSession.shared.data(for: tr) {
                    let raw = (try? JSONSerialization.jsonObject(with: d) as? [Any])?.count ?? -1
                    let shown = TickTickTaskList.parse((try? JSONSerialization.jsonObject(with: d)) ?? [], now: Date())
                    print("/task/filter", (r as? HTTPURLResponse)?.statusCode ?? 0, "open tasks:", raw, "shown:", shown.count, "undated:", shown.filter { $0.due == nil }.count, "overdue:", shown.filter(\.overdue).count)
                } else { print("/task/filter failed") }
                sem.signal()
            }
            sem.wait()
            exit(0)
        }
        if CommandLine.arguments.contains("--import-ticktick-token") {
            let token = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
            Keychain.set(token, for: .ticktick)
            print(Keychain.get(.ticktick) == nil ? "not saved" : "saved")
            exit(0)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        #if DEBUG
        if args.contains("--check") { Checks.run() }
        #endif
        // Debug aid: `WidgetsWindow --demo --snapshot out.png [WIDTHxHEIGHT]` draws the window to a
        // picture without putting it on screen, and quits.
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            let wanted = i + 2 < args.count ? args[i + 2].split(separator: "x").compactMap { Double($0) } : []
            BoardSnapshot.write(to: args[i + 1], size: wanted.count == 2 ? CGSize(width: wanted[0], height: wanted[1]) : CGSize(width: 1728, height: 1117))
            return
        }
        // Debug aid: `WidgetsWindow --sky-snapshot out.png` renders every weather sky to one sheet.
        if let i = args.firstIndex(of: "--sky-snapshot"), i + 1 < args.count {
            SkySnapshots.write(to: args[i + 1])
            exit(0)
        }

        quitCleanlyOnSignals()
        SystemDock.restore()
        Stores.shared.follow()
        Board.shared.start()
        HotKey.shared.action = { Board.shared.toggle() }
        HotKey.shared.register(ConfigStore.shared.config.shortcut)
        setupStatusItem()
        NSApp.mainMenu = Self.keyMenu()
        #if DEBUG
        if args.contains("--drive") { Drive.run(); return }
        if args.contains("--idle") { Drive.idle(); return }
        #endif
        if args.contains("--open") { Board.shared.open() }
    }

    /// Opening Widgets Window again from Finder, the Dock or Spotlight shows the widgets.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        Board.shared.open()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard !Demo.isOn else { return }
        ConfigStore.shared.saveNow()
        if Stores.shared.screenTime.running {
            Stores.shared.screenTime.tick()
            Stores.shared.screenTime.save()
        }
    }

    /// `kill`, Activity Monitor's Quit and logging out send signals that would end the app
    /// without applicationWillTerminate, losing the last screen time. Route them through a
    /// normal quit.
    private func quitCleanlyOnSignals() {
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            signalSources.append(source)
        }
    }

    /// Never shown, as Widgets Window has no menu bar of its own. But ⌘V and the rest only work in
    /// text fields when a menu has them.
    private static func keyMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        for (title, action, key) in [("Undo", "undo:", "z"), ("Redo", "redo:", "Z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"),
                                     ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a"), ("Close", "performClose:", "w")] {
            edit.addItem(withTitle: title, action: Selector((action)), keyEquivalent: key)
        }
        edit.addItem(withTitle: "Refresh", action: #selector(Board.refresh), keyEquivalent: "r").target = Board.shared
        edit.addItem(withTitle: "Edit Widgets", action: #selector(Board.edit), keyEquivalent: "e").target = Board.shared
        let main = NSMenu()
        for menu in [NSMenu(title: "Widgets Window"), edit] {
            let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
            item.submenu = menu
            main.addItem(item)
        }
        return main
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: Sandbox.isOn ? "shippingbox" : "square.grid.2x2",
                                           accessibilityDescription: Sandbox.isOn ? "Widgets Window Sandbox" : "Widgets Window")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    /// Built each time it opens, so it shows the current shortcut.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(item("Show Widgets (\(ConfigStore.shared.config.shortcut.label))", #selector(showBoard), ""))
        menu.addItem(item("Edit Widgets", #selector(editBoard), ""))
        menu.addItem(item("Widget Studio…", #selector(openStudio), ""))
        menu.addItem(item("Settings…", #selector(openSettings), ","))
        menu.addItem(.separator())
        menu.addItem(item("Quit Widgets Window", #selector(quit), "q"))
    }

    @objc private func openStudio() { StudioWindow.shared.open() }

    /// A shared widget, opened in the Finder.
    func application(_ application: NSApplication, open urls: [URL]) { StudioWindow.shared.read(urls) }

    private func item(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    /// On the next turn: the menu is still closing, and would take the keyboard back.
    @objc private func showBoard() { DispatchQueue.main.async { Board.shared.open() } }
    @objc private func editBoard() { DispatchQueue.main.async { Board.shared.openEditing() } }
    @objc private func openSettings() { SettingsWindowController.shared.show() }
    @objc private func quit() { NSApp.terminate(nil) }
}

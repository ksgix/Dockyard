import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var dock: DockController!
    private var statusItem: NSStatusItem!
    private var signalSources: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let config = ConfigStore.shared
        quitCleanlyOnSignals()
        Cards.shared.start()
        dock = DockController()
        dock.show()
        setupStatusItem()

        if config.config.hideSystemDock {
            SystemDock.hide()
        }
        if config.isFirstLaunch {
            SettingsWindowController.shared.show()
        }

        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            let path = args[i + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                self?.dock.snapshot(to: path)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        ConfigStore.shared.saveNow()
        Cards.shared.screenTime.save()
        if ConfigStore.shared.config.hideSystemDock {
            SystemDock.restore()
        }
    }

    /// `kill`, Activity Monitor's Quit and logging out send signals that would end the
    /// app without applicationWillTerminate, leaving Apple's Dock hidden. Route them
    /// through a normal quit so the Dock always comes back.
    private func quitCleanlyOnSignals() {
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            signalSources.append(source)
        }
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(
            systemSymbolName: Sandbox.isOn ? "shippingbox" : "dock.rectangle",
            accessibilityDescription: Sandbox.isOn ? "Dockyard Sandbox" : "Dockyard"
        )

        let menu = NSMenu()
        menu.addItem(item("Settings…", #selector(openSettings), ","))
        menu.addItem(item("Toggle Dock Visibility", #selector(toggleDock), "d"))
        menu.addItem(.separator())
        if !Sandbox.isOn {
            menu.addItem(item("Restore macOS Dock", #selector(restoreSystemDock), ""))
            menu.addItem(.separator())
        }
        menu.addItem(item("Quit Dockyard", #selector(quit), "q"))
        statusItem.menu = menu
    }

    private func item(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    @objc private func openSettings() { SettingsWindowController.shared.show() }
    @objc private func toggleDock() { dock.toggleVisible() }
    @objc private func restoreSystemDock() {
        ConfigStore.shared.config.hideSystemDock = false
        SystemDock.restore()
    }
    @objc private func quit() { NSApp.terminate(nil) }
}

// Keeps windows above the bar, like Apple's Dock does for its own area. macOS only
// leaves room for Apple's Dock (which Dockyard tucks away), so zoom, tiling, window tools
// and resizing reach the bottom of the screen and run under the bar. Dockyard watches
// windows with the Accessibility API and, once you let go of the mouse:
// - a window resized, zoomed or tiled into the bar is shortened to end above it;
// - a window dropped with its bottom edge on the bar snaps up to sit on it, like a magnet;
// - a window pushed past the bottom of the screen is left there, as with Apple's Dock.
import AppKit
import ApplicationServices

@MainActor
final class WindowLimiter {
    static let shared = WindowLimiter()

    /// The strip along the bottom of the bar's screen that windows stay out of, in
    /// Accessibility's coordinates (top-left origin), or nil when nothing should be reserved
    /// (auto-hide on, bar hidden by hand). Set by the dock.
    var reservedArea: () -> CGRect? = { nil }

    /// What happened to a window, which decides how it's kept out of the bar.
    enum Change: Int, Comparable {
        case appeared, moved, resized
        static func < (a: Change, b: Change) -> Bool { a.rawValue < b.rawValue }
    }

    private var observers: [pid_t: AXObserver] = [:]
    private var pending: [CFHashCode: (work: DispatchWorkItem, change: Change)] = [:]
    private var trustTimer: Timer?
    private var started = false
    private static let promptedKey = "accessibilityPromptShown"

    var enabled: Bool { ConfigStore.shared.config.keepWindowsAboveBar && !Sandbox.isOn }
    var trusted: Bool { AXIsProcessTrusted() }

    func start() {
        guard !started else { return }
        started = true
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let pid = app?.processIdentifier
            MainActor.assumeIsolated {
                guard let pid else { return }
                WindowLimiter.shared.watch(pid)
                WindowLimiter.shared.checkWindows(of: pid)
                // A just-launched app's first window may not be visible to Accessibility yet.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { WindowLimiter.shared.checkWindows(of: pid) }
            }
        }
        ws.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { note in
            let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            MainActor.assumeIsolated {
                guard let pid, let obs = WindowLimiter.shared.observers.removeValue(forKey: pid) else { return }
                CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
            }
        }
        if enabled && !trusted && !UserDefaults.standard.bool(forKey: Self.promptedKey) {
            UserDefaults.standard.set(true, forKey: Self.promptedKey)
            requestTrust()
        }
        refresh()
    }

    /// Asks macOS to show its Accessibility prompt (the user decides in System Settings).
    func requestTrust() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        refresh()
    }

    /// Starts watching every app once allowed; until then checks back every 2 s, so it
    /// starts working as soon as permission is granted, without a restart.
    func refresh() {
        Self.log("refresh enabled=\(enabled) trusted=\(trusted)")
        guard enabled else { return }
        guard trusted else {
            if trustTimer == nil {
                trustTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
                    MainActor.assumeIsolated { WindowLimiter.shared.refresh() }
                }
            }
            return
        }
        trustTimer?.invalidate()
        trustTimer = nil
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            watch(app.processIdentifier)
        }
        if let front = NSWorkspace.shared.frontmostApplication { checkWindows(of: front.processIdentifier) }
    }

    private func watch(_ pid: pid_t) {
        guard enabled, trusted, observers[pid] == nil, pid != ProcessInfo.processInfo.processIdentifier else { return }
        var made: AXObserver?
        let callback: AXObserverCallback = { _, element, note, _ in
            let name = note as String
            MainActor.assumeIsolated {
                let limiter = WindowLimiter.shared
                // New or newly focused windows: watch their moves and resizes too (macOS
                // only reports those reliably to observers of the window itself).
                let change: Change
                switch name {
                case kAXWindowResizedNotification: change = .resized
                case kAXWindowMovedNotification: change = .moved
                default:
                    limiter.subscribe(element)
                    change = .appeared
                }
                limiter.windowChanged(element, change)
            }
        }
        let made_ = AXObserverCreate(pid, callback, &made)
        guard made_ == .success, let obs = made else { Self.log("observer for \(pid) failed: \(made_.rawValue)"); return }
        let app = AXUIElementCreateApplication(pid)
        for n in [kAXWindowResizedNotification, kAXWindowMovedNotification, kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification] {
            AXObserverAddNotification(obs, app, n as CFString, nil)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        observers[pid] = obs
        if let windows = Self.value(app, kAXWindowsAttribute) as? [AXUIElement] { windows.forEach(subscribe) }
    }

    /// Moves and resizes of one window. Registering twice is harmless (macOS says so and ignores it).
    private func subscribe(_ window: AXUIElement) {
        var pid: pid_t = 0
        guard AXUIElementGetPid(window, &pid) == .success, let obs = observers[pid] else { return }
        for n in [kAXWindowResizedNotification, kAXWindowMovedNotification] {
            AXObserverAddNotification(obs, window, n as CFString, nil)
        }
    }

    func checkWindows(of pid: pid_t) {
        guard enabled, trusted else { return }
        let app = AXUIElementCreateApplication(pid)
        let windows = Self.value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        Self.log("app \(pid) active: \(windows.count) windows")
        windows.forEach { subscribe($0); limit($0, .appeared) }
    }

    /// Zoom and tiling animate through several sizes, and drags send changes all the way:
    /// wait until the window settles and the mouse is up. A resize anywhere in a burst wins
    /// over moves (resizing from the top edge moves the window too).
    func windowChanged(_ window: AXUIElement, _ change: Change) {
        let key = CFHash(window)
        let combined = max(change, pending[key]?.change ?? .appeared)
        pending[key]?.work.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if NSEvent.pressedMouseButtons & 1 != 0 {
                self.windowChanged(window, combined)   // still dragging: look again shortly
                return
            }
            self.pending[key] = nil
            self.limit(window, combined)
        }
        pending[key] = (work, combined)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    private func limit(_ window: AXUIElement, _ change: Change) {
        guard enabled, trusted, let area = reservedArea(),
              Self.value(window, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole as String,
              (Self.value(window, "AXFullScreen") as? Bool) != true,
              let pos = Self.point(window, kAXPositionAttribute),
              let size = Self.size(window, kAXSizeAttribute) else { return }
        let barTop = area.minY, screenBottom = area.maxY
        let bottom = pos.y + size.height
        Self.log("\(change) window at \(pos) size \(size): bottom \(bottom), bar top \(barTop)")
        guard pos.x < area.maxX, pos.x + size.width > area.minX,   // on the bar's screen
              bottom > barTop + 0.5,                                // reaches into the bar
              bottom <= screenBottom + 3 else { return }            // not pushed past the bottom edge
        // Highest a window may go: just under the menu bar.
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        let screen = NSScreen.screens.first { $0.frame.minX <= pos.x + 1 && $0.frame.maxX > pos.x }
        let ceiling = screen.map { mainHeight - $0.visibleFrame.maxY } ?? 0

        switch change {
        case .moved:
            // Dropped on the bar: snap up so the bottom edge sits on it.
            let y = max(ceiling, barTop - size.height)
            set(window, position: CGPoint(x: pos.x, y: y))
            if y + size.height > barTop + 0.5 { set(window, size: CGSize(width: size.width, height: barTop - y)) }
        case .resized, .appeared:
            // Resized, zoomed, tiled or opened into the bar: end at its top instead.
            // Windows that would get too short move up instead of shrinking.
            if barTop - pos.y >= 150 {
                set(window, size: CGSize(width: size.width, height: (barTop - pos.y).rounded()))
            } else {
                set(window, position: CGPoint(x: pos.x, y: max(ceiling, barTop - size.height)))
            }
        }
    }

    private func set(_ window: AXUIElement, position: CGPoint) {
        var p = position
        guard let v = AXValueCreate(.cgPoint, &p) else { return }
        let r = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, v)
        Self.log("moved to \(position): \(r.rawValue)")
    }

    private func set(_ window: AXUIElement, size: CGSize) {
        var s = size
        guard let v = AXValueCreate(.cgSize, &s) else { return }
        let r = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, v)
        Self.log("resized to \(size): \(r.rawValue)")
    }

    /// Debug log (defaults write app.dockyard.Dockyard debugWindowLimiter -bool true), written to windowlimiter.log in the data folder.
    private static func log(_ message: String) {
        guard UserDefaults.standard.bool(forKey: "debugWindowLimiter") else { return }
        let url = Sandbox.dataDirectory.appendingPathComponent("windowlimiter.log")
        let line = Data("\(Date()) \(message)\n".utf8)
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line); try? h.close() }
        else { try? line.write(to: url) }
    }

    // MARK: Accessibility values

    private static func value(_ el: AXUIElement, _ attr: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success ? v : nil
    }

    private static func point(_ el: AXUIElement, _ attr: String) -> CGPoint? {
        guard let v = value(el, attr), CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero
        return AXValueGetValue(v as! AXValue, .cgPoint, &p) ? p : nil
    }

    private static func size(_ el: AXUIElement, _ attr: String) -> CGSize? {
        guard let v = value(el, attr), CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var s = CGSize.zero
        return AXValueGetValue(v as! AXValue, .cgSize, &s) ? s : nil
    }
}

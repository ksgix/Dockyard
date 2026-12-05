import Foundation

/// Hides/restores Apple's Dock. macOS gives no API to remove it, so this uses the
/// same trick as other dock replacements: auto-hide with a very long reveal delay.
/// Before the first change it saves a full copy of the Dock's settings
/// (see scripts/reset.sh to put it back). Does nothing in Sandbox mode.
enum SystemDock {
    private static let prevAutohideKey = "systemDockPreviousAutohide"

    static var backupURL: URL { Sandbox.dataDirectory.appendingPathComponent("com.apple.dock.backup.plist") }

    static var isHidden: Bool {
        let delay = CFPreferencesCopyAppValue("autohide-delay" as CFString, "com.apple.dock" as CFString) as? Double
        return (delay ?? 0) > 100
    }

    static func hide() {
        guard !Sandbox.isOn, !isHidden else { return }
        backupIfNeeded()
        let prev = CFPreferencesCopyAppValue("autohide" as CFString, "com.apple.dock" as CFString) as? Bool ?? false
        UserDefaults.standard.set(prev, forKey: prevAutohideKey)
        run("/usr/bin/defaults", ["write", "com.apple.dock", "autohide", "-bool", "true"])
        run("/usr/bin/defaults", ["write", "com.apple.dock", "autohide-delay", "-float", "1000"])
        run("/usr/bin/killall", ["Dock"])
    }

    static func restore() {
        guard !Sandbox.isOn, isHidden else { return }
        let prev = UserDefaults.standard.bool(forKey: prevAutohideKey)
        run("/usr/bin/defaults", ["delete", "com.apple.dock", "autohide-delay"])
        run("/usr/bin/defaults", ["write", "com.apple.dock", "autohide", "-bool", prev ? "true" : "false"])
        run("/usr/bin/killall", ["Dock"])
    }

    /// Keeps the first backup forever: it's the state from before Dockyard ever changed anything.
    private static func backupIfNeeded() {
        guard !FileManager.default.fileExists(atPath: backupURL.path) else { return }
        run("/usr/bin/defaults", ["export", "com.apple.dock", backupURL.path])
    }

    private static func run(_ tool: String, _ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        try? p.run()
        p.waitUntilExit()
    }
}

import Foundation

/// Hides/restores Apple's Dock. macOS gives no API to remove it, so this uses the
/// same trick as other dock replacements: auto-hide with a very long reveal delay.
enum SystemDock {
    private static let prevAutohideKey = "systemDockPreviousAutohide"

    static var isHidden: Bool {
        let delay = CFPreferencesCopyAppValue("autohide-delay" as CFString, "com.apple.dock" as CFString) as? Double
        return (delay ?? 0) > 100
    }

    static func hide() {
        guard !isHidden else { return }
        let prev = CFPreferencesCopyAppValue("autohide" as CFString, "com.apple.dock" as CFString) as? Bool ?? false
        UserDefaults.standard.set(prev, forKey: prevAutohideKey)
        run(["write", "com.apple.dock", "autohide", "-bool", "true"])
        run(["write", "com.apple.dock", "autohide-delay", "-float", "1000"])
        restartDock()
    }

    static func restore() {
        guard isHidden else { return }
        let prev = UserDefaults.standard.bool(forKey: prevAutohideKey)
        run(["delete", "com.apple.dock", "autohide-delay"])
        run(["write", "com.apple.dock", "autohide", "-bool", prev ? "true" : "false"])
        restartDock()
    }

    private static func run(_ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        p.arguments = args
        try? p.run()
        p.waitUntilExit()
    }

    private static func restartDock() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        p.arguments = ["Dock"]
        try? p.run()
        p.waitUntilExit()
    }
}

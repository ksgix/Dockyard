import Foundation

/// Earlier versions of Widgets Window replaced Apple's Dock and hid it with a very long reveal
/// delay. This puts it back if one of them left it hidden. Does nothing in Sandbox mode.
enum SystemDock {
    private static let prevAutohideKey = "systemDockPreviousAutohide"

    private static var isHidden: Bool {
        let delay = CFPreferencesCopyAppValue("autohide-delay" as CFString, "com.apple.dock" as CFString) as? Double
        return (delay ?? 0) > 100
    }

    /// They also made it tiny and moved it to the left edge, after saving these keys.
    private static let tuckedKey = "systemDockTucked"
    private static let tuckSettings: [(key: String, type: String)] = [
        ("tilesize", "-int"), ("orientation", "-string"), ("magnification", "-bool"),
    ]
    private static func prevKey(_ key: String) -> String { "systemDockPrevious-\(key)" }

    static func restore() {
        guard !Sandbox.isOn else { return }
        var changed = false
        if isHidden {
            let prev = UserDefaults.standard.bool(forKey: prevAutohideKey)
            run("/usr/bin/defaults", ["delete", "com.apple.dock", "autohide-delay"])
            run("/usr/bin/defaults", ["write", "com.apple.dock", "autohide", "-bool", prev ? "true" : "false"])
            changed = true
        }
        if UserDefaults.standard.bool(forKey: tuckedKey) {
            for s in tuckSettings {
                let saved = UserDefaults.standard.dictionary(forKey: prevKey(s.key))?["value"]
                switch saved {
                case let v as String: run("/usr/bin/defaults", ["write", "com.apple.dock", s.key, "-string", v])
                case let v as NSNumber where s.type == "-bool": run("/usr/bin/defaults", ["write", "com.apple.dock", s.key, "-bool", v.boolValue ? "true" : "false"])
                case let v as NSNumber: run("/usr/bin/defaults", ["write", "com.apple.dock", s.key, "-float", v.stringValue])
                default: run("/usr/bin/defaults", ["delete", "com.apple.dock", s.key])
                }
            }
            UserDefaults.standard.set(false, forKey: tuckedKey)
            changed = true
        }
        if changed { run("/usr/bin/killall", ["Dock"]) }
    }

    private static func run(_ tool: String, _ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        try? p.run()
        p.waitUntilExit()
    }
}

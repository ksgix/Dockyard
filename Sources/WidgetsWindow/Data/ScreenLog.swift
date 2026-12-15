// How long the screen has been on today, from macOS's power log. Widgets Window uses it once,
// at start, to fill in the part of the day it wasn't running.
import Foundation

enum ScreenLog {
    /// Adds up the time between "turned on" and "turned off" lines since `dayStart`.
    /// A restart writes no "off" line, so `boot` ends whatever was on before it.
    static func secondsOn(log: String, dayStart: Date, now: Date, boot: Date) -> Int {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        var total = 0.0
        var onSince: Date?
        func close(_ end: Date) {
            guard let start = onSince else { return }
            total += max(0, min(end, now).timeIntervalSince(max(start, dayStart)))
            onSince = nil
        }
        for line in log.split(separator: "\n") {
            guard let at = df.date(from: String(line.prefix(25))) else { continue }
            if let start = onSince, start < boot, at >= boot { close(boot) }
            if line.contains("Display is turned on") {
                if onSince == nil { onSince = at }
            } else if line.contains("Display is turned off") {
                close(at)
            }
        }
        if let start = onSince, start < boot { close(boot) }
        close(now)
        return Int(total)
    }

    /// Reads the log. It takes a second or two, so never on the main thread.
    static func secondsOnToday() -> Int {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "/usr/bin/pmset -g log | /usr/bin/grep 'Display is turned'"]
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return 0 }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        var boot = timeval(), size = MemoryLayout<timeval>.size
        sysctlbyname("kern.boottime", &boot, &size, nil, 0)
        return secondsOn(log: String(decoding: data, as: UTF8.self), dayStart: Calendar.current.startOfDay(for: Date()), now: Date(),
                         boot: Date(timeIntervalSince1970: Double(boot.tv_sec)))
    }
}

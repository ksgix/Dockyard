// Apps that have quit but left helpers running (VS Code's language servers, for example).
// Apple's Dock keeps their icon with a faded dot. NSWorkspace doesn't list them, but
// Apple's `lsappinfo` does, marked "exited-with-subordinates". A run takes about 10 ms.
import Foundation

enum LingeringApps {
    struct App {
        let id: String
        let url: URL
        /// macOS groups each app with the processes it starts in a "coalition". These are the
        /// app's own and those left from earlier launches.
        var coalitions: Set<UInt64> = []
    }

    /// Nil if the list couldn't be read. Call off the main thread.
    static func read() -> [App]? {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/lsappinfo")
        p.arguments = ["list"]
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }
        return parse(String(decoding: data, as: UTF8.self))
    }

    /// Each app is a header line (`67) "Code" ASN:…`) followed by indented lines: its
    /// bundleID, its bundle path, one with its type and state, then its coalitions.
    static func parse(_ text: String) -> [App] {
        var found: [App] = []
        var id: String?, path: String?, current: Int?
        for line in text.split(separator: "\n") {
            if line.contains(") \""), line.contains("ASN:"), !line.hasPrefix("    ") { id = nil; path = nil; current = nil }
            if let v = quoted(line, after: "    bundleID=") { id = v }
            if let v = quoted(line, after: "    bundle path=") { path = v }
            // "Foreground" apps are the ones with a Dock icon.
            if line.contains("(exited-with-subordinates)"), line.contains("type=\"Foreground\""), let id, let path,
               !found.contains(where: { $0.id == id }) {
                found.append(App(id: id, url: URL(fileURLWithPath: path)))
                current = found.count - 1
            }
            // "    coalition: 32017    relatedCoalitionIDs: ( 30051)  relatedCoalitionPIDs: ( 10625, …)"
            if let current, line.hasPrefix("    coalition: ") {
                let ids = line.components(separatedBy: "relatedCoalitionPIDs")[0].components(separatedBy: "{")[0]
                found[current].coalitions = Set(ids.split { !$0.isNumber }.compactMap { UInt64($0) })
            }
        }
        return found
    }

    /// Asks everything the app left running to quit (or ends it at once, with `force`).
    /// Reads the list afresh, so it never acts on old process numbers. Call off the main thread.
    static func quit(_ id: String, force: Bool) {
        guard let app = read()?.first(where: { $0.id == id }) else { return }
        for pid in processes(in: app.coalitions) { kill(pid, force ? SIGKILL : SIGTERM) }
    }

    static func processes(in coalitions: Set<UInt64>) -> [pid_t] {
        guard !coalitions.isEmpty else { return [] }
        var pids = [pid_t](repeating: 0, count: 16384)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        return pids.prefix(max(0, count)).filter { pid in
            guard pid > 1, pid != getpid() else { return false }
            // PROC_PIDCOALITIONINFO (20): the resource coalition, the app's coalition, then three spare values.
            var info = [UInt64](repeating: 0, count: 5)
            return proc_pidinfo(pid, 20, 1, &info, 40) == 40 && coalitions.contains(info[1])
        }
    }

    private static func quoted(_ line: Substring, after key: String) -> String? {
        guard line.hasPrefix(key + "\""), line.hasSuffix("\"") else { return nil }
        return String(line.dropFirst(key.count + 1).dropLast())
    }
}

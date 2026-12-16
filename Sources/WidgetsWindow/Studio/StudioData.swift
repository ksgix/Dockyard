// What a design can show and do: the names its formulas look up, all from macOS itself, and
// the actions behind a click.
import AppKit
import AVFoundation
import SwiftUI

@MainActor
enum StudioData {
    struct Name: Identifiable { let id: String, about: String; var style: String?; var write: String { "{" + id + (style.map { "|" + $0 } ?? "") + "}" } }

    /// For the editor's menu, and all that `look` knows.
    static let groups: [(title: String, names: [Name])] = [
        ("Time", [Name(id: "time", about: "The time", style: "j:mm"), Name(id: "time", about: "With seconds", style: "HH:mm:ss"), Name(id: "time", about: "The date", style: "EEEE d MMMM"), Name(id: "hour", about: "0 to 23"),
                  Name(id: "minute", about: "0 to 59"), Name(id: "second", about: "0 to 59"), Name(id: "weekday", about: "1 is Sunday"), Name(id: "day", about: "Of the month"), Name(id: "month", about: "1 to 12"), Name(id: "year", about: "The year"),
                  Name(id: "week", about: "Of the year"), Name(id: "day.passed", about: "Percent of the day", style: "0"), Name(id: "month.passed", about: "Percent of the month", style: "0"), Name(id: "year.passed", about: "Percent of the year", style: "0"),
                  Name(id: "moon.name", about: "Phase of the moon"), Name(id: "moon.light", about: "Percent of it lit", style: "0")]),
        ("Battery", [Name(id: "battery.level", about: "Percent", style: "0"), Name(id: "battery.charging", about: "Yes or No"), Name(id: "battery.plugged", about: "Yes or No"), Name(id: "battery.left", about: "Until empty or full", style: "duration")]),
        ("Mac", [Name(id: "cpu", about: "Processor, percent", style: "0"), Name(id: "cpu.past", about: "Last two minutes, for graphs"), Name(id: "gpu", about: "Graphics, percent", style: "0"), Name(id: "gpu.past", about: "For graphs"),
                 Name(id: "memory", about: "Percent in use", style: "0"), Name(id: "memory.used", about: "In use", style: "bytes"), Name(id: "memory.total", about: "All of it", style: "bytes"), Name(id: "memory.past", about: "For graphs"),
                 Name(id: "disk", about: "Percent full", style: "0"), Name(id: "disk.free", about: "Free space", style: "bytes"), Name(id: "disk.total", about: "All of it", style: "bytes"),
                 Name(id: "network.down", about: "Download", style: "speed"), Name(id: "network.up", about: "Upload", style: "speed"), Name(id: "network.down.past", about: "For graphs"), Name(id: "network.up.past", about: "For graphs"),
                 Name(id: "mac.name", about: "This Mac's name"), Name(id: "mac.user", about: "Your name"), Name(id: "mac.uptime", about: "Since it started", style: "duration"), Name(id: "mac.version", about: "Of macOS"),
                 Name(id: "mac.hot", about: "Slowed down by heat"), Name(id: "mac.saving", about: "Low Power Mode"), Name(id: "mac.dark", about: "Dark appearance")]),
        ("Sound and music", [Name(id: "volume", about: "Percent", style: "0"), Name(id: "volume.muted", about: "Yes or No"), Name(id: "volume.device", about: "Speakers or headphones"), Name(id: "music.title", about: "What's playing"),
                             Name(id: "music.artist", about: "Who by"), Name(id: "music.playing", about: "Yes or No"), Name(id: "music.position", about: "How far in", style: "timer"), Name(id: "music.length", about: "How long", style: "timer"),
                             Name(id: "music.passed", about: "Percent played", style: "0")]),
        ("Calendar and reminders", [Name(id: "event.title", about: "On now or next"), Name(id: "event.start", about: "When it starts", style: "j:mm"), Name(id: "event.end", about: "When it ends", style: "j:mm"), Name(id: "event.place", about: "Where"),
                                    Name(id: "event.until", about: "Until it starts", style: "duration"), Name(id: "event.count", about: "Left today"), Name(id: "reminder.title", about: "Due next"), Name(id: "reminder.count", about: "Due today")]),
        ("Apps", [Name(id: "app.name", about: "The one in front"), Name(id: "app.count", about: "How many are open"), Name(id: "screen.time", about: "At the Mac today", style: "duration")]),
    ]
    static let known = Set(groups.flatMap { $0.names.map(\.id) })

    /// What must be awake for these names.
    static func sources(_ names: Set<String>, _ stores: Stores) -> [Source] {
        let roots = Set(names.map { $0.components(separatedBy: ".")[0] })
        var s: [Source] = []
        if !roots.isDisjoint(with: ["cpu", "gpu", "memory", "disk", "network", "busy"]) { s.append(stores.mac) }
        if roots.contains("battery") { s.append(stores.batterySource) }
        if roots.contains("music") { s.append(stores.musicSource) }
        if roots.contains("event") { s.append(stores.agenda) }
        if roots.contains("reminder") { s.append(stores.remindersSource) }
        return s
    }

    /// Changes by itself within a minute.
    static func lively(_ names: Set<String>) -> Bool {
        !Set(names.map { $0.components(separatedBy: ".")[0] }).isDisjoint(with: ["second", "cpu", "gpu", "memory", "network", "volume", "music", "app", "run", "screen", "busy"])
    }

    static func look(_ name: String, now: Date, stores: Stores, my: [String: String], runs: [String: String]) -> Value {
        let c = Calendar.current
        func part(_ p: Calendar.Component) -> Value { .number(Double(c.component(p, from: now))) }
        func passed(_ p: Calendar.Component) -> Value { c.dateInterval(of: p, for: now).map { .number(100 * now.timeIntervalSince($0.start) / $0.duration) } ?? .none }
        func past(_ k: String, _ by: Double = 1) -> Value { .list((stores.mac.past[k] ?? []).map { $0 * by }) }
        func text(_ s: String) -> Value { s.isEmpty ? .none : .text(s) }
        let np = stores.nowPlaying, mac = stores.mac, sample = stores.feeds.sample, battery = sample || Demo.isOn ? Battery.sample : .shared
        if name.hasPrefix("my.") { return my[String(name.dropFirst(3))].map { .text($0) } ?? .none }
        if name.hasPrefix("run.") { return runs[String(name.dropFirst(4))].map { .text($0) } ?? (sample ? .text("What the command says") : .none) }
        switch name {
        case "time", "now", "today": return .date(now)
        case "hour": return part(.hour)
        case "minute": return part(.minute)
        case "second": return part(.second)
        case "weekday": return part(.weekday)
        case "day": return part(.day)
        case "month": return part(.month)
        case "year": return part(.year)
        case "week": return part(.weekOfYear)
        case "day.passed": return passed(.day)
        case "month.passed": return passed(.month)
        case "year.passed": return passed(.year)
        case "moon.name": return .text(Astro.moonName(now))
        case "moon.light": return .number(100 * Astro.moonLight(now))
        case "battery.level": return battery.present ? .number(battery.level * 100) : .none
        case "battery.charging": return .truth(battery.charging)
        case "battery.plugged": return .truth(battery.pluggedIn)
        case "battery.left": return battery.minutesLeft.map { .number(Double($0) * 60) } ?? .none
        case "cpu": return .number(mac.cpu * 100)
        case "cpu.past": return past("cpu", 100)
        case "gpu": return mac.gpu.map { .number($0 * 100) } ?? .none
        case "gpu.past": return past("gpu", 100)
        case "memory": return .number(mac.memory * 100)
        case "memory.used": return .number(mac.memoryUsed)
        case "memory.total": return .number(mac.memoryTotal)
        case "memory.past": return past("memory", 100)
        case "disk": return mac.drives.first.map { .number(100 * (1 - $0.free / $0.total)) } ?? .none
        case "disk.free": return mac.drives.first.map { .number($0.free) } ?? .none
        case "disk.total": return mac.drives.first.map { .number($0.total) } ?? .none
        case "network.down": return .number(mac.down)
        case "network.up": return .number(mac.up)
        case "network.down.past": return past("down")
        case "network.up.past": return past("up")
        case "mac.name": return .text(Host.current().localizedName ?? "Mac")
        case "mac.user": return .text(stores.feeds.sample ? "Anna" : NSFullUserName())
        case "mac.uptime": return .number(now.timeIntervalSince(Uptime.started))
        case "mac.version": let v = ProcessInfo.processInfo.operatingSystemVersion; return .text("\(v.majorVersion).\(v.minorVersion)")
        case "mac.hot": return .truth(ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue)
        case "mac.saving": return .truth(ProcessInfo.processInfo.isLowPowerModeEnabled)
        case "mac.dark": return .truth(UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark")
        case "volume" where sample: return .number(62)
        case "volume.muted" where sample: return .truth(false)
        case "volume": return Speaker.volume.map { .number($0 * 100) } ?? .none
        case "volume.muted": return .truth(Speaker.muted)
        case "volume.device": return .text(Speaker.name)
        case "music.title": return text(np.title)
        case "music.artist": return text(np.artist)
        case "music.playing": return .truth(np.playing)
        case "music.position": return .number(np.position)
        case "music.length": return .number(np.duration)
        case "music.passed": return .number(np.progress * 100)
        case "event.title": return stores.agenda.next(now).map { .text($0.title) } ?? .none
        case "event.start": return stores.agenda.next(now).map { .date($0.start) } ?? .none
        case "event.end": return stores.agenda.next(now).map { .date($0.end) } ?? .none
        case "event.place": return stores.agenda.next(now).flatMap { text($0.place) } ?? .none
        case "event.until": return stores.agenda.next(now).map { .number(max(0, $0.start.timeIntervalSince(now))) } ?? .none
        case "event.count": return .number(Double(stores.agenda.events.filter { $0.end > now && c.isDate($0.start, inSameDayAs: now) }.count))
        case "reminder.title": return stores.reminders.items.first.map { .text($0.title) } ?? .none
        case "reminder.count": return .number(Double(stores.reminders.items.filter { ($0.due ?? .distantFuture) < c.startOfDay(for: now).addingTimeInterval(86400) }.count))
        case "app.name": return NSWorkspace.shared.frontmostApplication?.localizedName.map { .text($0) } ?? .none
        case "app.count": return .number(Double(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.count))
        case "screen.time": return .number(Double(stores.screenTime.total))
        default: return .none
        }
    }

    struct Row: Identifiable { let id: String, title: String, side: String; var color: Color? }

    static func rows(_ what: String, now: Date, stores: Stores) -> [Row] {
        switch what {
        case "reminder": return stores.reminders.items.prefix(40).map { Row(id: $0.id, title: $0.title, side: $0.due.map { d in Calendar.current.isDateInToday(d) ? d.formatted(date: .omitted, time: .shortened) : d.formatted(.dateTime.day().month()) } ?? "", color: $0.color) }
        case "busy": return stores.mac.busy.map { Row(id: String($0.id), title: $0.name, side: "\(Int(($0.cpu * 100).rounded()))%", color: nil) }
        case "app": return stores.screenTime.top.prefix(12).map { Row(id: $0.id, title: Apps.name($0.id), side: $0.seconds.durationText, color: nil) }
        case "disk": return stores.mac.drives.map { Row(id: $0.id, title: $0.name, side: Bytes.text($0.free), color: nil) }
        default: return stores.agenda.events.filter { $0.end > now }.prefix(40).map { Row(id: $0.id, title: $0.title, side: $0.allDay ? "all day" : $0.start.formatted(date: .omitted, time: .shortened), color: $0.color) }
        }
    }
}

/// Runs a design's commands now and then, while it's on the open page.
@MainActor
final class CommandRunner: Source {
    private(set) static var all: [String: CommandRunner] = [:]
    static func of(_ d: Design) -> CommandRunner {
        let r = all[d.id] ?? CommandRunner()
        r.commands = d.commands
        r.id = d.id
        all[d.id] = r
        return r
    }

    private var id = ""
    private var commands: [Command] = []
    private var last: [String: Date] = [:]
    private var busy: Set<String> = []
    private(set) var answers: [String: String] = [:]

    func reload() { last = [:]; second() }
    func second() {
        guard !Designs.shared.held.contains(id) else { return }
        for c in commands where !c.text.isEmpty && !busy.contains(c.id) && Date().timeIntervalSince(last[c.id] ?? .distantPast) >= max(1, c.every) {
            last[c.id] = Date()
            busy.insert(c.id)
            Task {
                let a = await Self.run(c.kind, c.text)
                busy.remove(c.id)
                answers[c.name] = a
            }
        }
    }

    /// The last of what it prints, without the empty end. Stopped after 20 seconds.
    nonisolated static func run(_ kind: String, _ text: String) async -> String {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .utility).async {
                let p = Process(), out = Pipe()
                let file = FileManager.default.temporaryDirectory.appendingPathComponent("widget-\(UUID().uuidString).txt")
                defer { try? FileManager.default.removeItem(at: file) }
                if kind == "shortcut" {
                    p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
                    p.arguments = ["run", text, "--output-path", file.path, "--output-type", "public.plain-text"]
                } else {
                    p.executableURL = URL(fileURLWithPath: "/bin/zsh")
                    p.arguments = ["-c", text]
                }
                p.standardInput = FileHandle.nullDevice
                p.standardOutput = out
                p.standardError = FileHandle.nullDevice
                p.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
                guard (try? p.run()) != nil else { done.resume(returning: ""); return }
                let late = DispatchWorkItem { if p.isRunning { p.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + 20, execute: late)
                var data = Data()
                while let d = try? out.fileHandleForReading.read(upToCount: 65536), !d.isEmpty { data.append(d); if data.count > 200_000 { p.terminate(); break } }
                p.waitUntilExit()
                late.cancel()
                if kind == "shortcut" { data = (try? Data(contentsOf: file)) ?? data }
                done.resume(returning: String(String(decoding: data.prefix(200_000), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).prefix(4000)))
            }
        }
    }

    /// The names of the shortcuts you have.
    nonisolated static func shortcuts() async -> [String] { await run("shell", "/usr/bin/shortcuts list").components(separatedBy: "\n").filter { !$0.isEmpty } }
}

@MainActor
enum StudioActions {
    /// What a click can do, and what else it needs to know.
    static let all: [(id: String, title: String, needs: String?)] = [
        ("none", "Nothing", nil), ("app", "Open an app", "The app's bundle ID"), ("url", "Open a link or file", "https://…"), ("shortcut", "Run a shortcut", "The shortcut's name"), ("command", "Run a command", "Shell command"),
        ("set", "Change a setting", "count = my.count + 1"), ("music.toggle", "Play or pause", nil), ("music.next", "Next track", nil), ("music.back", "Previous track", nil),
        ("volume.up", "Volume up", nil), ("volume.down", "Volume down", nil), ("volume.mute", "Mute or unmute", nil), ("copy", "Copy a text", "The text"), ("speak", "Say a text", "The text"),
        ("screen.off", "Turn the display off", nil), ("screen.saver", "Start the screen saver", nil), ("close", "Close the widgets", nil),
    ]
    private static let voice = AVSpeechSynthesizer()

    static func run(_ t: Tap, design: Design, stores: Stores, look: (String) -> Value, set: (String, String) -> Void) {
        let text = Template(t.value).text(look)
        // Someone else's design starts nothing before you've allowed it.
        if Designs.shared.held.contains(design.id), ["command", "shortcut", "app", "url"].contains(t.kind) { NSSound.beep(); return }
        switch t.kind {
        case "app": Apps.open(text)
        case "url":
            if text.hasPrefix("/") || text.hasPrefix("~") { Board.shared.close(); NSWorkspace.shared.open(URL(fileURLWithPath: (text as NSString).expandingTildeInPath)) } else { Apps.open(url: text.contains(":") ? text : "https://" + text, yours: true) }
        case "shortcut", "command": Task { _ = await CommandRunner.run(t.kind == "command" ? "shell" : "shortcut", text); CommandRunner.all[design.id]?.reload() }
        case "set":
            let p = t.value.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard p.count == 2, let f = try? Formula.read(p[1]) else { NSSound.beep(); return }
            set(p[0].hasPrefix("my.") ? String(p[0].dropFirst(3)) : p[0], f.value(look).text)
        case "music.toggle": stores.nowPlaying.playPause()
        case "music.next": stores.nowPlaying.send("next track")
        case "music.back": stores.nowPlaying.send("previous track")
        case "volume.up": Speaker.volume = (Speaker.volume ?? 0) + 0.0625
        case "volume.down": Speaker.volume = (Speaker.volume ?? 0) - 0.0625
        case "volume.mute": Speaker.muted.toggle()
        case "copy":
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        case "speak":
            voice.stopSpeaking(at: .immediate)
            voice.speak(AVSpeechUtterance(string: String(text.prefix(2000))))
        case "screen.off": Board.shared.close(); Task { _ = await CommandRunner.run("shell", "/usr/bin/pmset displaysleepnow") }
        case "screen.saver": Board.shared.close(); NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app"))
        case "close": Board.shared.close()
        default: break
        }
    }
}

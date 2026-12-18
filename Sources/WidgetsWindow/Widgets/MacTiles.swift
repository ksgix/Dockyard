// How your Mac is doing, and quick ways to get at things on it.
import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension Catalog {
    static let macWidgets: [WidgetSpec] = [
        WidgetSpec("cpu", "Processor", "cpu", .mac, "How hard every core works, live", size: (3, 2), least: (2, 2), most: (6, 4), keywords: "activity monitor cpu gpu",
                   sources: { [$0.stores.mac.part(.cpu), $0.stores.mac.part(.gpu)] }) { ProcessorTile(mac: $0.stores.mac) },
        WidgetSpec("memory", "Memory", "memorychip", .mac, "A tank that fills up as programs take memory", size: (2, 2), most: (5, 5), keywords: "ram activity monitor",
                   sources: { [$0.stores.mac.part(.memory)] }) { MemoryTile(mac: $0.stores.mac) },
        WidgetSpec("network", "Network", "arrow.up.arrow.down", .mac, "What comes in and goes out, live", size: (3, 2), least: (2, 2), most: (8, 4), keywords: "internet speed wifi",
                   sources: { [$0.stores.mac.part(.network)] }) { NetworkTile(mac: $0.stores.mac) },
        WidgetSpec("disk", "Disk", "internaldrive", .mac, "Free space on your drives", size: (2, 2), most: (5, 5), keywords: "storage ssd",
                   sources: { [$0.stores.mac.part(.disk)] }) { DiskTile(mac: $0.stores.mac) },
        WidgetSpec("busy", "Busiest apps", "flame", .mac, "The apps that use the most processor or memory", size: (3, 3), least: (3, 2), most: (5, 8), scales: false, keywords: "activity monitor programs",
                   options: [.choice("by", "Sort by", [("cpu", "Processor"), ("memory", "Memory")])], sources: { [$0.stores.mac.part(.busy)] }) { BusyTile(mac: $0.stores.mac, byMemory: $0.options["by"] == "memory") },
        WidgetSpec("devices", "Device batteries", "airpodspro", .mac, "AirPods, mouse, keyboard and other Bluetooth things", size: (3, 2), least: (2, 2), most: (6, 4), readable: 0.72, keywords: "bluetooth airpods headphones",
                   sources: { [$0.feeds.get(DevicesFeed.self)] }) { DevicesTile(feed: $0.feeds.get(DevicesFeed.self)) },
        WidgetSpec("uptime", "Uptime", "power", .mac, "How long the Mac has been on", size: (2, 1), least: (2, 1), most: (4, 2)) { _ in UptimeTile() },
        WidgetSpec("volume", "Volume", "speaker.wave.2.fill", .mac, "Drag anywhere on it to set the volume", size: (3, 1), least: (2, 1), most: (6, 2), keywords: "sound",
                   sources: { [$0.feeds.get(VolumeFeed.self)] }) { VolumeTile(feed: $0.feeds.get(VolumeFeed.self)) },
        WidgetSpec("launcher", "Apps", "square.grid.2x2.fill", .mac, "Your favourite apps, one click away", size: (3, 2), least: (1, 1), most: (9, 6), scales: false, keywords: "launcher dock",
                   options: [WidgetOption(id: "apps", title: "Apps", form: .apps, usual: "com.apple.Safari,com.apple.mail,com.apple.iCal,com.apple.Notes,com.apple.Music,com.apple.Photos")]) { LauncherTile(apps: $0.options.list("apps")) },
        WidgetSpec("shortcuts", "Shortcuts", "square.stack.3d.up.fill", .mac, "Buttons for your shortcuts", size: (3, 2), least: (2, 1), most: (6, 6), scales: false, keywords: "automation siri",
                   options: [.text("names", "Shortcuts", "All of them", note: "Their names, separated by commas. Leave it empty for the first ones you have.")],
                   sources: { [$0.feeds.get(ShortcutsFeed.self)] }) { ShortcutsTile(feed: $0.feeds.get(ShortcutsFeed.self), names: $0.options.list("names")) },
        WidgetSpec("files", "Recent files", "doc.on.doc", .mac, "The newest files in a folder. Drag them anywhere", size: (3, 3), least: (3, 2), most: (6, 8), scales: false, keywords: "downloads desktop finder",
                   options: [WidgetOption(id: "folder", title: "Folder", form: .file(folders: true))], sources: { [$0.feeds.get(FolderFeed.self, $0.options["folder"])] }) { c in
            FilesTile(feed: c.feeds.get(FolderFeed.self, c.options["folder"]), choose: { FilePicker.pick(folders: true) { c.change("folder", $0) } })
        },
        WidgetSpec("agenda", "Agenda", "calendar.day.timeline.left", .tasks, "What's next in your calendars, with a button to join calls", size: (4, 4), least: (3, 2), most: (7, 10), scales: false, keywords: "calendar google outlook icloud events meetings",
                   options: [.choice("days", "Show", [("3", "3 days"), ("1", "Today"), ("7", "A week"), ("14", "Two weeks")])], sources: { [$0.stores.agenda] }) { AgendaTile(agenda: $0.stores.agenda, days: Int($0.options["days"]) ?? 3) },
        WidgetSpec("note", "Note", "note.text", .fun, "Paper you can write on", size: (3, 3), least: (2, 2), most: (8, 8), scales: false, shape: .page, keywords: "sticky",
                   options: [.choice("paper", "Paper", [("yellow", "Yellow"), ("white", "White"), ("pink", "Pink"), ("blue", "Blue"), ("green", "Green")]),
                             .choice("hand", "Writing", [("hand", "By hand"), ("plain", "Plain"), ("type", "Typewriter")]), .text("text", "Text")]) { c in
            NoteTile(text: c.options["text"], paper: c.options["paper"], hand: c.options["hand"], save: { c.change("text", $0) })
        },
        WidgetSpec("photos", "Photo frame", "photo.on.rectangle.angled", .fun, "Pictures from a folder that drift slowly by", size: (4, 3), least: (2, 2), most: (12, 10), shape: .cover, keywords: "pictures slideshow",
                   options: [WidgetOption(id: "folder", title: "Folder", form: .file(folders: true)), .choice("every", "New picture", [("15", "Every 15 seconds"), ("60", "Every minute"), ("600", "Every 10 minutes"), ("0", "Only when opened")])],
                   sources: { [$0.feeds.get(PhotoFeed.self, $0.options["folder"])] }) { c in
            PhotoTile(feed: c.feeds.get(PhotoFeed.self, c.options["folder"]), every: c.options.number("every") ?? 15, choose: { FilePicker.pick(folders: true) { c.change("folder", $0) } })
        },
        WidgetSpec("scene", "Scene", "sparkles", .fun, "Nothing to read. Only something nice to look at", size: (3, 3), least: (2, 1), most: (12, 10), keywords: "ambient relax animation",
                   options: [.choice("scene", "Scene", [("fireflies", "Fireflies"), ("snow", "Snow"), ("stars", "Night sky"), ("embers", "Embers"), ("aurora", "Northern lights")])]) { SceneTile(scene: $0.options["scene"]) },
    ]
}

/// What a share of the whole feels like: calm, busy, full.
private func heat(_ v: Double) -> Color { v < 0.6 ? Palette.green : v < 0.85 ? Palette.orange : Palette.red }

// MARK: - Processor, memory, network, disk

private struct ProcessorTile: View {
    @ObservedObject var mac: MacStats
    @Environment(\.unit) private var u
    @Environment(\.look) private var look

    var body: some View {
        let color = look.accent ?? Palette.teal
        VStack(alignment: .leading, spacing: 0) {
            Heading(text: "Processor", side: mac.gpu.map { "Graphics \(Int($0 * 100))%" } ?? "", help: "Open Activity Monitor") { Apps.open("com.apple.ActivityMonitor") }
            Spacer(minLength: 6 * u)
            HStack(alignment: .bottom, spacing: 14 * u) {
                HStack(alignment: .firstTextBaseline, spacing: 1 * u) {
                    RollingText(text: "\(Int((mac.cpu * 100).rounded()))", value: mac.cpu, size: 62)
                    Text("%").font(.system(size: 18 * u, weight: .medium)).foregroundStyle(.quiet)
                }
                .frame(height: 46 * u)
                Columns(values: mac.cores, color: color, gap: 3 * u)
                .frame(height: 58 * u)
            }
            Spacer(minLength: 8 * u)
            LiveLine(values: mac.past["cpu"] ?? [], low: 0, high: 1, color: color).frame(height: 30 * u)
        }
        .accessibilityElement(children: .combine)
        .card()
    }
}

/// Bars that rise and fall. Core Animation moves them, so the app itself does nothing per frame.
private struct Columns: NSViewRepresentable {
    let values: [Double], color: Color, gap: CGFloat
    func makeNSView(context: Context) -> ColumnsView { ColumnsView() }
    func updateNSView(_ v: ColumnsView, context: Context) { v.set(values, NSColor(color), NSColor(color.mix(0.45)), gap, calm: context.environment.accessibilityReduceMotion) }
}

private final class ColumnsView: NSView {
    private var bars: [(back: CALayer, fill: CAGradientLayer)] = []
    private var values: [Double] = [], top = NSColor.white, bottom = NSColor.white, gap: CGFloat = 0, calm = false
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true }
    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func set(_ values: [Double], _ top: NSColor, _ bottom: NSColor, _ gap: CGFloat, calm: Bool) {
        guard values != self.values || top != self.top || bottom != self.bottom || gap != self.gap else { return }
        let fresh = values.count != self.values.count
        (self.values, self.top, self.bottom, self.gap, self.calm) = (values, top, bottom, gap, calm)
        place(moves: !fresh && !calm)
    }
    override func layout() { super.layout(); place(moves: false) }

    private func place(moves: Bool) {
        guard bounds.width > 1, !values.isEmpty else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        while bars.count > values.count { let b = bars.removeLast(); b.back.removeFromSuperlayer(); b.fill.removeFromSuperlayer() }
        while bars.count < values.count {
            let b = (back: CALayer(), fill: CAGradientLayer())
            b.back.backgroundColor = NSColor.white.withAlphaComponent(0.1).cgColor
            b.fill.startPoint = CGPoint(x: 0.5, y: 1); b.fill.endPoint = CGPoint(x: 0.5, y: 0)
            b.fill.anchorPoint = CGPoint(x: 0.5, y: 0)
            layer?.addSublayer(b.back); layer?.addSublayer(b.fill)
            bars.append(b)
        }
        let w = (bounds.width - gap * CGFloat(values.count - 1)) / CGFloat(values.count), round = min(gap, w / 2)
        for (i, b) in bars.enumerated() {
            let x = CGFloat(i) * (w + gap), size = CGRect(x: 0, y: 0, width: w, height: max(gap, bounds.height * min(1, values[i])))
            b.back.frame = CGRect(x: x, y: 0, width: w, height: bounds.height); b.back.cornerRadius = round
            let from = b.fill.presentation()?.bounds ?? b.fill.bounds
            b.fill.position = CGPoint(x: x + w / 2, y: 0); b.fill.bounds = size; b.fill.cornerRadius = round
            b.fill.colors = [top.cgColor, bottom.cgColor]
            guard moves, abs(from.height - size.height) > 0.5 else { continue }
            let a = CABasicAnimation(keyPath: "bounds")
            a.fromValue = NSValue(rect: from); a.toValue = NSValue(rect: size); a.duration = 0.6; a.timingFunction = CAMediaTimingFunction(name: .easeOut)
            b.fill.add(a, forKey: "rise")
        }
        CATransaction.commit()
    }
}

/// The last two minutes, drawn plainly: it changes every second, so it doesn't draw itself in.
private struct LiveLine: View {
    let values: [Double]
    let low: Double, high: Double
    let color: Color
    @Environment(\.unit) private var u
    var body: some View {
        let all = Array(repeating: low, count: max(0, 120 - values.count)) + values
        ZStack {
            Line(values: all, low: low, high: high, closed: true).fill(LinearGradient(colors: [color.opacity(0.4), color.opacity(0)], startPoint: .top, endPoint: .bottom))
            Line(values: all, low: low, high: high).stroke(color, style: StrokeStyle(lineWidth: 1.8 * u, lineJoin: .round))
        }
    }
}

private struct MemoryTile: View {
    @ObservedObject var mac: MacStats
    @Environment(\.unit) private var u
    @Environment(\.look) private var look

    var body: some View {
        // The liquid follows in steps, so it can rest in between.
        let level = (mac.memory * 50).rounded() / 50
        ZStack(alignment: .topLeading) {
            Liquid(level: level, color: NSColor(look.accent ?? heat(mac.memory).mix(0.25)))
            VStack(alignment: .leading, spacing: 0) {
                TileTitle(text: "Memory", help: "Open Activity Monitor") { Apps.open("com.apple.ActivityMonitor") }
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: 1 * u) {
                    RollingText(text: "\(Int((mac.memory * 100).rounded()))", value: mac.memory, size: 62)
                    Text("%").font(.system(size: 18 * u, weight: .medium)).opacity(0.8)
                }
                .frame(height: 50 * u)
                Text("\(String(format: "%.1f", mac.memoryUsed / 1_073_741_824)) of \(Int(mac.memoryTotal / 1_073_741_824)) GB").font(.system(size: 13 * u)).monospacedDigit().opacity(0.85).padding(.top, 5 * u)
            }
            .padding(18 * u).shadow(color: .black.opacity(0.35), radius: 4 * u)
        }
        .foregroundStyle(.white).glass()
    }
}

private struct NetworkTile: View {
    @ObservedObject var mac: MacStats
    @Environment(\.unit) private var u

    var body: some View {
        let down = mac.past["down"] ?? [], up = mac.past["up"] ?? [], top = max(down.max() ?? 0, up.max() ?? 0, 50_000)
        VStack(alignment: .leading, spacing: 8 * u) {
            HStack(alignment: .top) {
                speed("arrow.down", "Down", mac.down, Palette.blue)
                Spacer()
                speed("arrow.up", "Up", mac.up, Palette.pink)
            }
            // Down goes up from the middle and up goes down from it, like a river and its banks.
            GeometryReader { g in
                VStack(spacing: 2 * u) {
                    LiveLine(values: down, low: 0, high: top, color: Palette.blue).frame(height: g.size.height * 0.6)
                    LiveLine(values: up, low: 0, high: top, color: Palette.pink).scaleEffect(y: -1)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .card()
    }

    private func speed(_ symbol: String, _ name: String, _ v: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2 * u) {
            Label(name, systemImage: symbol).font(.system(size: 13 * u, weight: .semibold)).foregroundStyle(color)
            RollingText(text: Bytes.text(v) + "/s", value: v, size: 28)
        }
    }
}

private struct DiskTile: View {
    @ObservedObject var mac: MacStats
    @Environment(\.unit) private var u
    @Environment(\.look) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 8 * u) {
            if let d = mac.drives.first {
                let used = 1 - d.free / max(1, d.total)
                Ring(part: used, color: look.accent ?? heat(used - 0.1), width: 11) {
                    VStack(spacing: 0) {
                        Text(Bytes.text(d.free)).font(.numeral(30 * u)).lineLimit(1).minimumScaleFactor(0.6)
                        Text("free").font(.system(size: 13 * u)).foregroundStyle(.quiet)
                    }
                    .padding(.horizontal, 12 * u)
                }
                .frame(maxWidth: .infinity)
                if mac.drives.count > 1 {
                    ForEach(mac.drives.dropFirst().prefix(1)) { e in Text("\(e.name): \(Bytes.text(e.free)) free").font(.system(size: 12 * u)).foregroundStyle(.quiet).lineLimit(1) }
                } else {
                    Text(d.name).font(.system(size: 13 * u, weight: .medium)).lineLimit(1).frame(maxWidth: .infinity)
                }
            } else {
                Waiting().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .card(16)
    }
}

// MARK: - Programs

private struct BusyTile: View {
    @ObservedObject var mac: MacStats
    let byMemory: Bool
    @Environment(\.unit) private var u

    var body: some View {
        let all = mac.busy.sorted { byMemory ? $0.memory > $1.memory : $0.cpu > $1.cpu }, most = max(all.first.map { byMemory ? $0.memory : $0.cpu } ?? 1, byMemory ? 1e9 : 0.5)
        VStack(alignment: .leading, spacing: 10 * u) {
            Heading(text: "Busiest apps", side: byMemory ? "Memory" : "Processor", help: "Open Activity Monitor") { Apps.open("com.apple.ActivityMonitor") }
            if all.isEmpty { Waiting().frame(maxWidth: .infinity, maxHeight: .infinity) }
            GeometryReader { g in
                let n = max(1, Int((g.size.height + 8 * u) / (36 * u)))
                VStack(spacing: 8 * u) {
                    ForEach(Array(all.prefix(n)), id: \.name) { b in BusyRow(b: b, part: (byMemory ? b.memory : b.cpu) / most, text: byMemory ? Bytes.text(b.memory) : "\(Int((b.cpu * 100).rounded()))%") { mac.quit(b) } }
                }
                .animation(.snappy(duration: 0.4), value: all.map(\.name))
            }
            .clipped()
        }
        .card()
    }
}

private struct BusyRow: View {
    let b: MacStats.Busy
    let part: Double, text: String
    let quit: () -> Void
    @State private var hover = false
    @Environment(\.unit) private var u

    var body: some View {
        HStack(spacing: 9 * u) {
            Group {
                if let path = b.bundle { Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable() } else { Image(systemName: "gearshape.fill").foregroundStyle(.quiet) }
            }
            .frame(width: 24 * u, height: 24 * u)
            VStack(alignment: .leading, spacing: 4 * u) {
                HStack {
                    Text(b.name).lineLimit(1)
                    Spacer(minLength: 4 * u)
                    Text(text).foregroundStyle(.quiet).monospacedDigit()
                }
                .font(.system(size: 13 * u, weight: .medium))
                Meter(part: part, color: Palette.orange, height: 4)
            }
            if hover, let path = b.bundle, NSWorkspace.shared.runningApplications.contains(where: { $0.bundleURL?.path == path && $0.activationPolicy == .regular }) {
                Button(action: quit) { Image(systemName: "xmark.circle.fill").font(.system(size: 15 * u)) }.buttonStyle(PressScale()).foregroundStyle(.quiet).help("Quit \(b.name)").accessibilityLabel("Quit \(b.name)")
            }
        }
        .frame(height: 28 * u)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}

// MARK: - Bluetooth batteries

final class DevicesFeed: Feed {
    struct Device: Identifiable, Equatable {
        let id: String, name: String, symbol: String
        /// What it is, and how full: ("", 0.8) or ("Left", 0.7), ("Right", 0.8), ("Case", 0.4).
        var levels: [(name: String, level: Double)]
        static func == (a: Device, b: Device) -> Bool { a.id == b.id && a.levels.map(\.level) == b.levels.map(\.level) }
    }
    @Published private(set) var devices: [Device] = []
    override var every: Double { 180 }

    override func load() async throws {
        let text = await CommandRunner.run("shell", "/usr/sbin/system_profiler SPBluetoothDataType -json | /usr/bin/head -c 190000")
        devices = Self.read(JSON(try? JSONSerialization.jsonObject(with: Data(text.utf8))))
    }

    static func read(_ j: JSON) -> [Device] {
        j["SPBluetoothDataType"][0]["device_connected"].list.flatMap { entry in
            entry.fields.compactMap { name, d -> Device? in
                let parts = [("", "device_batteryLevelMain"), ("", "device_batteryLevel"), ("Left", "device_batteryLevelLeft"), ("Right", "device_batteryLevelRight"), ("Case", "device_batteryLevelCase")]
                let levels = parts.compactMap { n, k in d[k].string.flatMap { Double($0.trimmingCharacters(in: CharacterSet(charactersIn: "% "))) }.map { (name: n, level: $0 / 100) } }
                return levels.isEmpty ? nil : Device(id: d["device_address"].string ?? name, name: name, symbol: symbol(name, d["device_minorType"].string ?? ""), levels: levels)
            }
        }
        .sorted { $0.name < $1.name }
    }

    private static func symbol(_ name: String, _ type: String) -> String {
        let n = (name + " " + type).lowercased()
        if n.contains("airpods max") { return "airpodsmax" }
        if n.contains("airpods pro") { return "airpodspro" }
        if n.contains("airpods") { return "airpods" }
        for (word, s) in [("keyboard", "keyboard.fill"), ("trackpad", "rectangle.and.hand.point.up.left.fill"), ("mouse", "magicmouse.fill"), ("controller", "gamecontroller.fill"), ("gamepad", "gamecontroller.fill"), ("pencil", "pencil"), ("watch", "applewatch"), ("phone", "iphone"), ("speaker", "hifispeaker.fill"), ("head", "headphones"), ("buds", "earbuds")] where n.contains(word) { return s }
        return "dot.radiowaves.left.and.right"
    }

    override func fill() {
        devices = [Device(id: "1", name: "AirPods Pro", symbol: "airpodspro", levels: [("Left", 0.82), ("Right", 0.78), ("Case", 0.41)]), Device(id: "2", name: "Magic Mouse", symbol: "magicmouse.fill", levels: [("", 0.64)]),
                   Device(id: "3", name: "Keyboard", symbol: "keyboard.fill", levels: [("", 0.17)])]
    }
}

private struct DevicesTile: View {
    let feed: DevicesFeed
    @Environment(\.unit) private var u
    @Environment(\.picture) private var p

    var body: some View {
        Fed(feed: feed) { f in
            if f.devices.isEmpty {
                VStack(alignment: .leading, spacing: 8 * u) {
                    Heading(text: "Device batteries")
                    TileNote(text: "Nothing with a battery is connected over Bluetooth.")
                }
            } else {
                HStack(alignment: .top, spacing: 8 * u) {
                    ForEach(f.devices.prefix(4)) { d in
                        let low = d.levels.filter { $0.name != "Case" }.map(\.level).min() ?? d.levels[0].level
                        VStack(spacing: 7 * u) {
                            Ring(part: low, color: low < 0.2 ? Palette.red : Palette.green, width: 7) { Image(systemName: d.symbol).font(.system(size: 24 * p)) }.frame(width: 74 * p, height: 74 * p)
                            Text("\(Int((low * 100).rounded()))%").font(.numeral(24 * u)).frame(height: 18 * u)
                            Text(d.name).font(.system(size: 12 * u, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                            if let c = d.levels.first(where: { $0.name == "Case" }) { Text("Case \(Int((c.level * 100).rounded()))%").font(.system(size: 11 * u)).foregroundStyle(.quiet) }
                        }
                        .frame(maxWidth: .infinity)
                        .help(d.levels.map { ($0.name.isEmpty ? "" : $0.name + " ") + "\(Int($0.level * 100))%" }.joined(separator: ", "))
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .card(16)
    }
}

// MARK: - Uptime and volume

private struct UptimeTile: View {
    @Environment(\.unit) private var u
    @Environment(\.sample) private var sample
    var body: some View {
        TimelineView(.everyMinute) { _ in
            let m = Demo.isOn || sample ? 5 * 1440 + 443 : max(0, Int(Date().timeIntervalSince(Uptime.started)) / 60)
            HStack(spacing: 12 * u) {
                PulseRing(color: NSColor(Palette.green)).frame(width: 34 * u, height: 34 * u).overlay(Circle().fill(Palette.green).frame(width: 10 * u, height: 10 * u))
                VStack(alignment: .leading, spacing: 1 * u) {
                    Text(m >= 1440 ? "\(m / 1440)d \(m / 60 % 24)h" : "\(m / 60)h \(m % 60)m").font(.numeral(34 * u)).lineLimit(1).minimumScaleFactor(0.7)
                    Text("since the last restart").font(.system(size: 12 * u)).foregroundStyle(.quiet).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .card(14)
    }
}

final class VolumeFeed: Feed {
    @Published var level: Double?
    @Published var muted = false
    @Published var name = ""
    private var held = Date.distantPast
    override var every: Double { .infinity }
    override func load() async throws { read() }
    override func second() { super.second(); if !sample { read() } }

    private func read() {
        guard Date().timeIntervalSince(held) > 0.6 else { return }
        let v = Speaker.volume, m = Speaker.muted, n = Speaker.name
        if level != v { level = v }
        if muted != m { muted = m }
        if name != n { name = n }
    }
    func put(_ v: Double) {
        held = Date()
        level = min(1, max(0, v))
        muted = false
        if !sample { Speaker.volume = level }
    }
    func mute() { muted.toggle(); if !sample { Speaker.muted = muted } }
    override func fill() { level = 0.56; name = "MacBook Speakers" }
}

private struct VolumeTile: View {
    @ObservedObject var feed: VolumeFeed
    @Environment(\.unit) private var u
    @Environment(\.look) private var look

    var body: some View {
        let v = feed.muted ? 0 : feed.level ?? 0
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(LinearGradient(colors: [(look.accent ?? Palette.blue).mix(0.2), look.accent ?? Palette.blue], startPoint: .leading, endPoint: .trailing)).frame(width: g.size.width * v)
                HStack(spacing: 12 * u) {
                    Button { feed.mute() } label: {
                        Image(systemName: feed.muted ? "speaker.slash.fill" : "speaker.wave.3.fill", variableValue: v).font(.system(size: 25 * u, weight: .medium)).frame(width: 40 * u, height: 40 * u).contentShape(Rectangle())
                    }
                    .buttonStyle(PressScale()).help(feed.muted ? "Unmute" : "Mute").accessibilityLabel(feed.muted ? "Unmute" : "Mute")
                    VStack(alignment: .leading, spacing: 0) {
                        Text(feed.level == nil ? "—" : "\(Int((v * 100).rounded()))").font(.numeral(36 * u)).contentTransition(.numericText(value: v))
                        Text(feed.level == nil && feed.loaded ? "Has its own volume" : feed.name).font(.system(size: 12 * u)).opacity(0.8).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14 * u).shadow(color: .black.opacity(0.25), radius: 3 * u)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 3).onChanged { d in if feed.level != nil { feed.put(d.location.x / g.size.width) } })
        }
        .animation(.easeOut(duration: 0.18), value: v)
        .foregroundStyle(.white).glass()
        .accessibilityElement(children: .ignore).accessibilityLabel("Volume").accessibilityValue("\(Int(v * 100)) percent")
        .accessibilityAdjustableAction { feed.put((feed.level ?? 0) + ($0 == .increment ? 0.06 : -0.06)) }
    }
}

// MARK: - Apps, shortcuts and files

private struct LauncherTile: View {
    let apps: [String]
    @Environment(\.unit) private var u

    var body: some View {
        GeometryReader { g in
            // The most columns that still let every app have a square as large as possible.
            let n = max(1, apps.count)
            let columns = (1...n).max { a, b in side(g.size, a, n) < side(g.size, b, n) } ?? 1, s = side(g.size, columns, n)
            let rows = (n + columns - 1) / columns
            VStack(spacing: 0) {
                ForEach(0..<rows, id: \.self) { r in
                    HStack(spacing: 0) { ForEach(apps.dropFirst(r * columns).prefix(columns), id: \.self) { AppButton(id: $0, size: s) } }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay { if apps.isEmpty { TileNote(text: "Choose apps in this widget's options.") } }
        .card(10)
    }

    private func side(_ s: CGSize, _ columns: Int, _ n: Int) -> CGFloat { min(s.width / CGFloat(columns), s.height / CGFloat((n + columns - 1) / columns), 110 * u) }
}

private struct AppButton: View {
    let id: String
    let size: CGFloat
    @State private var hover = false

    var body: some View {
        Button { Apps.open(id) } label: {
            Group {
                if let i = Apps.icon(id) { Image(nsImage: i).resizable() } else { Image(systemName: "app.dashed").resizable().foregroundStyle(.quiet) }
            }
            .frame(width: size * 0.78, height: size * 0.78)
            .scaleEffect(hover ? 1.14 : 1).offset(y: hover ? -size * 0.04 : 0).shadow(color: .black.opacity(hover ? 0.4 : 0), radius: size * 0.08, y: size * 0.05)
            .animation(.spring(duration: 0.3, bounce: 0.45), value: hover)
            .frame(width: size, height: size).contentShape(Rectangle())
        }
        .buttonStyle(PressScale()).onHover { hover = $0 }
        .help(Apps.name(id)).accessibilityLabel(Apps.name(id))
    }
}

final class ShortcutsFeed: Feed {
    @Published private(set) var names: [String] = []
    override var every: Double { 900 }
    override func load() async throws { names = await CommandRunner.shortcuts() }
    override func fill() { names = ["Start work", "Good night", "Log water", "Resize images", "Where's my phone?", "New note"] }
}

private struct ShortcutsTile: View {
    let feed: ShortcutsFeed
    let names: [String]
    @Environment(\.unit) private var u

    var body: some View {
        Fed(feed: feed) { f in
            let all = names.isEmpty ? f.names : names
            if all.isEmpty { TileNote(text: "You have no shortcuts yet.", button: "Open Shortcuts") { Apps.open("com.apple.shortcuts") } } else {
                GeometryReader { g in
                    let columns = max(1, Int(g.size.width / (125 * u))), rows = max(1, Int((g.size.height + 8 * u) / (48 * u))), shown = Array(all.prefix(columns * rows))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8 * u), count: columns), spacing: 8 * u) {
                        ForEach(Array(shown.enumerated()), id: \.offset) { i, n in ShortcutButton(name: n, color: Palette.all[i % Palette.all.count], sample: f.sample) }
                    }
                    .frame(maxHeight: .infinity)
                }
            }
        }
        .card(14)
    }
}

private struct ShortcutButton: View {
    let name: String, color: Color, sample: Bool
    @State private var state = 0
    @Environment(\.unit) private var u

    var body: some View {
        Button {
            guard state == 0, !sample else { return }
            state = 1
            Task {
                _ = await CommandRunner.run("shortcut", name)
                state = 2
                try? await Task.sleep(for: .seconds(1.5))
                state = 0
            }
        } label: {
            HStack(spacing: 7 * u) {
                Image(systemName: state == 0 ? "play.fill" : state == 1 ? "hourglass" : "checkmark").contentTransition(.symbolEffect(.replace)).font(.system(size: 12 * u)).frame(width: 16 * u)
                Text(name).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .font(.system(size: 13 * u, weight: .semibold)).padding(.horizontal, 11 * u).frame(height: 40 * u)
            .background(LinearGradient(colors: [color.mix(0.25), color.mix(0.45)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 12 * u, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale()).animation(.snappy, value: state).help("Run \(name)")
    }
}

final class FolderFeed: Feed {
    struct File: Identifiable, Equatable { let id: String, name: String, date: Date, size: Double }
    @Published private(set) var files: [File] = []
    override var every: Double { 5 }
    override func load() async throws {
        guard !key.isEmpty else { throw Problem(text: "Choose a folder.") }
        let path = key
        let found: [File]? = await Task.detached(priority: .utility) {
            let keys: Set<URLResourceKey> = [.addedToDirectoryDateKey, .contentModificationDateKey, .fileSizeKey]
            return try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: path), includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles).map { url in
                let v = try? url.resourceValues(forKeys: keys)
                return File(id: url.path, name: url.lastPathComponent, date: v?.addedToDirectoryDate ?? v?.contentModificationDate ?? .distantPast, size: Double(v?.fileSize ?? 0))
            }
            .sorted { $0.date > $1.date }.prefix(30).map { $0 }
        }.value
        guard let found else { throw Problem(text: "This folder can't be read. Choose it again in the widget's options.") }
        if files != found { files = found }
    }
    override func fill() {
        files = [("Trip plan.pdf", 240, 2.4e6), ("Screenshot.png", 900, 8.1e5), ("Budget 2027.numbers", 5400, 3.2e5), ("Interview.m4a", 9000, 4.4e7), ("Logo.svg", 90000, 1.2e4), ("Archive.zip", 180000, 9.8e7), ("Letter.docx", 260000, 5.1e4)]
            .map { File(id: "/sample/" + $0.0, name: $0.0, date: Date().addingTimeInterval(-$0.1), size: $0.2) }
    }
}

private struct FilesTile: View {
    @ObservedObject var feed: FolderFeed
    let choose: () -> Void
    @Environment(\.unit) private var u

    var body: some View {
        VStack(alignment: .leading, spacing: 10 * u) {
            Heading(text: feed.key.isEmpty ? "Recent files" : (feed.key as NSString).lastPathComponent, help: "Open the folder", open: feed.key.isEmpty ? nil : { Board.shared.close(); NSWorkspace.shared.open(URL(fileURLWithPath: feed.key)) })
            if feed.key.isEmpty, !feed.sample { TileNote(text: "Choose a folder to see its newest files here.", button: "Choose a folder", action: choose) } else {
                Fed(feed: feed) { f in
                    GeometryReader { g in
                        VStack(spacing: 4 * u) {
                            ForEach(Array(f.files.prefix(max(1, Int((g.size.height + 4 * u) / (38 * u)))))) { FileRow(file: $0).transition(.move(edge: .top).combined(with: .opacity)) }
                        }
                        .animation(.snappy, value: f.files.map(\.id))
                    }
                    .clipped()
                }
            }
        }
        .card()
    }
}

private struct FileRow: View {
    let file: FolderFeed.File
    @State private var hover = false
    @Environment(\.unit) private var u

    var body: some View {
        HStack(spacing: 10 * u) {
            Image(nsImage: file.id.hasPrefix("/sample/") ? NSWorkspace.shared.icon(for: .init(filenameExtension: (file.name as NSString).pathExtension) ?? .data) : NSWorkspace.shared.icon(forFile: file.id))
                .resizable().frame(width: 26 * u, height: 26 * u)
            Text(file.name).font(.system(size: 14 * u)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4 * u)
            Text(hover && file.size > 0 ? Bytes.text(file.size) : Dates.ago(file.date)).font(.system(size: 12 * u)).foregroundStyle(.quiet).monospacedDigit()
        }
        .padding(.horizontal, 6 * u).frame(height: 34 * u)
        .background(.white.opacity(hover ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 8 * u)).contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { guard !file.id.hasPrefix("/sample/") else { return }; Board.shared.close(); NSWorkspace.shared.open(URL(fileURLWithPath: file.id)) }
        .onDrag { NSItemProvider(object: URL(fileURLWithPath: file.id) as NSURL) }
        .help("Open \(file.name)")
    }
}

// MARK: - Agenda

private struct AgendaTile: View {
    @ObservedObject var agenda: Agenda
    let days: Int
    @Environment(\.unit) private var u

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let now = Date(), c = Calendar.current, end = c.date(byAdding: .day, value: days, to: c.startOfDay(for: now)) ?? now
            let all = agenda.events.filter { $0.end > now && $0.start < end }
            VStack(alignment: .leading, spacing: 12 * u) {
                HStack(alignment: .firstTextBaseline, spacing: 9 * u) {
                    Text("\(c.component(.day, from: now))").font(.numeral(44 * u)).foregroundStyle(Palette.red).frame(height: 32 * u)
                    VStack(alignment: .leading, spacing: 0) {
                        TileTitle(text: now.formatted(.dateTime.weekday(.wide)), help: "Open Calendar") { Apps.open("com.apple.iCal") }
                        Text(now.formatted(.dateTime.month(.wide))).font(.system(size: 13 * u)).foregroundStyle(.quiet)
                    }
                }
                if let p = agenda.problem {
                    TileNote(text: p.text, button: p.button) { if let l = p.link { Apps.open(url: l) } }
                } else if !agenda.loaded {
                    Waiting().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if all.isEmpty {
                    VStack(spacing: 8 * u) {
                        Looping(loop: "breathe", speed: 1) { Image(systemName: "sun.max.fill").font(.system(size: 30 * u)).foregroundStyle(Palette.yellow) }.frame(width: 44 * u, height: 44 * u)
                        Text(days == 1 ? "Nothing more today" : "Nothing in the next \(days) days").font(.system(size: 14 * u)).foregroundStyle(.quiet)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    GeometryReader { g in list(all, now, g.size.height) }.clipped()
                }
            }
        }
        .card()
    }

    /// As many as fit, with a line for each new day.
    private func list(_ all: [Agenda.Event], _ now: Date, _ height: CGFloat) -> some View {
        let c = Calendar.current
        var rows: [(day: String?, event: Agenda.Event)] = [], used: CGFloat = 0, last = ""
        for e in all {
            let d = max(e.start, c.startOfDay(for: now)), name = c.isDateInToday(d) ? "" : c.isDateInTomorrow(d) ? "Tomorrow" : d.formatted(.dateTime.weekday(.wide).day())
            let h = (name != last ? 28 : 0) * u + (e.allDay ? 30 : 48) * u
            if used + h > height + 6 * u { break }
            rows.append((name != last ? name : nil, e))
            used += h
            last = name
        }
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(rows, id: \.event.id) { r in
                if let d = r.day, !d.isEmpty { Text(d).font(.system(size: 12 * u, weight: .semibold)).foregroundStyle(.quiet).frame(height: 28 * u, alignment: .bottomLeading).padding(.bottom, 0) }
                AgendaRow(e: r.event, now: now)
            }
        }
    }
}

private struct AgendaRow: View {
    let e: Agenda.Event, now: Date
    @Environment(\.unit) private var u

    var body: some View {
        let on = e.now(now)
        HStack(spacing: 10 * u) {
            Capsule().fill(e.color).frame(width: 4 * u)
            if e.allDay { Text(e.title).font(.system(size: 14 * u, weight: .medium)).lineLimit(1) } else {
                VStack(alignment: .leading, spacing: 2 * u) {
                    Text(e.title).font(.system(size: 14 * u, weight: .semibold)).lineLimit(1)
                    Text(line(on)).font(.system(size: 12 * u)).foregroundStyle(on ? Palette.green : .quiet).monospacedDigit().lineLimit(1)
                }
            }
            Spacer(minLength: 4 * u)
            if let call = e.call, e.start.timeIntervalSince(now) < 1800 {
                Button("Join") { Apps.open(url: call.absoluteString) }.buttonStyle(TileButton()).foregroundStyle(Palette.green)
            }
        }
        .frame(height: (e.allDay ? 22 : 40) * u).padding(.vertical, 4 * u)
        .accessibilityElement(children: .combine)
    }

    private func line(_ on: Bool) -> String {
        let from = e.start.formatted(date: .omitted, time: .shortened), to = e.end.formatted(date: .omitted, time: .shortened), m = Int(e.start.timeIntervalSince(now) / 60)
        let when = on ? "Now, until \(to)" : m >= 0 && m < 60 ? "In \(m + 1) min, \(from)" : "\(from) – \(to)"
        return e.place.isEmpty || e.place.hasPrefix("http") ? when : when + ", " + e.place
    }
}

// MARK: - Note, photos and scenes

private struct NoteTile: View {
    let text: String, paper: String, hand: String
    let save: (String) -> Void
    @State private var draft = ""
    @FocusState private var writing: Bool
    @Environment(\.unit) private var u
    @Environment(\.sample) private var sample

    static let papers: [String: Color] = ["yellow": Color(red: 1, green: 0.9, blue: 0.5), "white": Color(red: 0.97, green: 0.97, blue: 0.95), "pink": Color(red: 1, green: 0.76, blue: 0.82),
                                          "blue": Color(red: 0.7, green: 0.86, blue: 1), "green": Color(red: 0.76, green: 0.93, blue: 0.72)]
    var body: some View {
        let color = Self.papers[paper] ?? Self.papers["yellow"]!, size = 19 * u
        ZStack(alignment: .topLeading) {
            NoteShape(fold: 26 * u).fill(LinearGradient(colors: [color, color.mix(0.05)], startPoint: .top, endPoint: .bottom))
            NoteFold(fold: 26 * u).fill(LinearGradient(colors: [color.mix(0.22), color.mix(0.08)], startPoint: .bottomTrailing, endPoint: .topLeading)).shadow(color: .black.opacity(0.25), radius: 3 * u, x: -1, y: -1)
            TextEditor(text: $draft).focused($writing).scrollContentBackground(.hidden).scrollIndicators(.never)
                .font(hand == "hand" ? .custom("Noteworthy-Bold", size: size) : hand == "type" ? .system(size: size * 0.86, design: .monospaced) : .system(size: size * 0.9))
                .foregroundStyle(Color(white: 0.13)).tint(Color(white: 0.2))
                .padding(.horizontal, 13 * u).padding(.vertical, 15 * u)
                .onExitCommand { if writing { writing = false } else { Board.shared.close() } }
            if draft.isEmpty { Text(writing ? "" : "Click to write").font(.custom("Noteworthy-Light", size: size)).foregroundStyle(Color(white: 0.13).opacity(0.5)).padding(.horizontal, 18 * u).padding(.vertical, 15 * u).allowsHitTesting(false) }
        }
        .environment(\.colorScheme, .light)
        .onAppear { draft = text.isEmpty && (sample || Demo.isOn) ? "Call Grandma\nWater the plants\nBook the train" : text }
        .onChange(of: text) { if !writing { draft = text } }
        .onChange(of: draft) { if writing { save(draft) } }
    }
}

/// Paper with its lower right corner turned up.
private struct NoteShape: Shape {
    let fold: CGFloat
    func path(in r: CGRect) -> Path {
        Path { p in
            p.addLines([CGPoint(x: 0, y: 0), CGPoint(x: r.maxX, y: 0), CGPoint(x: r.maxX, y: r.maxY - fold), CGPoint(x: r.maxX - fold, y: r.maxY), CGPoint(x: 0, y: r.maxY)])
            p.closeSubpath()
        }
    }
}
private struct NoteFold: Shape {
    let fold: CGFloat
    func path(in r: CGRect) -> Path {
        Path { p in
            p.addLines([CGPoint(x: r.maxX, y: r.maxY - fold), CGPoint(x: r.maxX - fold, y: r.maxY), CGPoint(x: r.maxX - fold * 0.92, y: r.maxY - fold * 0.92)])
            p.closeSubpath()
        }
    }
}

final class PhotoFeed: Feed {
    @Published private(set) var files: [URL] = []
    override var every: Double { 300 }
    override func load() async throws {
        guard !key.isEmpty else { throw Problem(text: "Choose a folder.") }
        let path = key
        files = await Task.detached(priority: .utility) {
            var found: [URL] = []
            let e = FileManager.default.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants])
            while let u = e?.nextObject() as? URL, found.count < 3000 { if ["jpg", "jpeg", "png", "heic", "heif", "webp", "tiff", "gif"].contains(u.pathExtension.lowercased()) { found.append(u) } }
            return found
        }.value
        if files.isEmpty { throw Problem(text: "There are no pictures in this folder.") }
    }

    /// Only as large as it's shown: photos can be 50 megapixels.
    nonisolated static func picture(_ url: URL, _ pixels: CGFloat) async -> NSImage? {
        await Task.detached(priority: .utility) {
            guard let s = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: pixels] as CFDictionary) else { return nil }
            return NSImage(cgImage: i, size: .zero)
        }.value
    }
}

private struct PhotoTile: View {
    @ObservedObject var feed: PhotoFeed
    let every: Double
    let choose: () -> Void
    @State private var image: NSImage?
    @State private var count = 0
    @Environment(\.unit) private var u
    @Environment(\.edge) private var edge

    var body: some View {
        GeometryReader { g in
            ZStack {
                if feed.sample || Demo.isOn {
                    Hills()
                } else if feed.key.isEmpty {
                    TileNote(text: "Choose a folder with pictures.", button: "Choose a folder", action: choose).padding(20 * u).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(.black.opacity(0.36))
                } else if let image {
                    Drift { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill).frame(width: g.size.width, height: g.size.height).clipped() }.id(count).transition(.opacity)
                } else {
                    Group { if let p = feed.problem { TileNote(text: p.text, button: "Choose another", action: choose) } else { Waiting() } }.padding(20 * u).frame(maxWidth: .infinity, maxHeight: .infinity).background(.black.opacity(0.36))
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 26 * edge, style: .continuous))
            .task(id: "\(feed.files.count)\(feed.key)\(every)") {
                guard !feed.files.isEmpty else { return }
                let size = max(g.size.width, g.size.height) * 2.4
                while !Task.isCancelled {
                    if let url = feed.files.randomElement(), let i = await PhotoFeed.picture(url, size) { withAnimation(.easeInOut(duration: 1.4)) { image = i; count += 1 } }
                    guard every > 0 else { return }
                    try? await Task.sleep(for: .seconds(every))
                }
            }
        }
        .foregroundStyle(.white)
    }
}

/// Moves and grows a little, very slowly, so a still picture seems alive.
private struct Drift<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View { Looping(loop: "drift", speed: 1) { content } }
}

/// A landscape for the gallery, where no one's own pictures belong.
private struct Hills: View {
    private static func ridge(_ i: Int) -> [Double] {
        let n = Double(i), pace = 0.31 + n * 0.13
        return (0...24).map { (k: Int) -> Double in
            let x = Double(k), big = sin(x * pace + n * 2.1), small = sin(x * 0.9 + n)
            return 0.5 + 0.3 * big + 0.12 * small
        }
    }
    private static func shade(_ i: Int) -> Color { let n = Double(i); return Color(red: 0.55 - n * 0.13, green: 0.33 - n * 0.06, blue: 0.44 - n * 0.07) }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.98, green: 0.6, blue: 0.42), Color(red: 1, green: 0.84, blue: 0.62)], startPoint: .top, endPoint: .center)
            GeometryReader { g in
                Circle().fill(Color(red: 1, green: 0.95, blue: 0.8)).frame(width: g.size.height * 0.24).position(x: g.size.width * 0.68, y: g.size.height * 0.36)
                ForEach(0..<4, id: \.self) { i in hill(i, g.size.height) }
            }
        }
    }

    private func hill(_ i: Int, _ h: CGFloat) -> some View {
        Line(values: Self.ridge(i), low: 0, high: 1, closed: true).fill(Self.shade(i))
            .frame(height: h * (0.56 - CGFloat(i) * 0.1)).frame(maxHeight: .infinity, alignment: .bottom)
    }
}

private struct SceneTile: View {
    let scene: String
    @Environment(\.look) private var look

    var body: some View {
        ZStack {
            switch scene {
            case "snow":
                LinearGradient(colors: [Color(red: 0.16, green: 0.22, blue: 0.38), Color(red: 0.42, green: 0.5, blue: 0.66)], startPoint: .top, endPoint: .bottom)
                Particles(style: "snow", color: .white, speed: 0.7, size: 0.7).opacity(0.7)
                Particles(style: "snow", color: .white, speed: 1, size: 1.3)
            case "stars":
                LinearGradient(colors: [Color(red: 0.02, green: 0.03, blue: 0.1), Color(red: 0.14, green: 0.12, blue: 0.3)], startPoint: .top, endPoint: .bottom)
                Particles(style: "stars", color: .white, speed: 0.6, size: 0.8)
                Particles(style: "stars", color: NSColor(red: 0.75, green: 0.85, blue: 1, alpha: 1), speed: 0.35, size: 1.4)
            case "embers":
                LinearGradient(colors: [Color(red: 0.07, green: 0.03, blue: 0.04), Color(red: 0.4, green: 0.13, blue: 0.05)], startPoint: .top, endPoint: .bottom)
                Particles(style: "sparks", color: NSColor(look.accent ?? Palette.orange), speed: 0.6, size: 1.4)
            case "aurora":
                LinearGradient(colors: [Color(red: 0.02, green: 0.04, blue: 0.11), Color(red: 0.04, green: 0.12, blue: 0.18)], startPoint: .top, endPoint: .bottom)
                Glow(colors: [NSColor(red: 0.2, green: 0.95, blue: 0.6, alpha: 1), NSColor(red: 0.25, green: 0.6, blue: 0.95, alpha: 1), NSColor(red: 0.6, green: 0.35, blue: 0.95, alpha: 1)], speed: 0.8).opacity(0.75)
                    .mask(LinearGradient(colors: [.clear, .white, .white.opacity(0.1), .clear], startPoint: .top, endPoint: .bottom))
                Particles(style: "stars", color: .white, speed: 0.5, size: 0.6)
            default:
                LinearGradient(colors: [Color(red: 0.05, green: 0.1, blue: 0.14), Color(red: 0.09, green: 0.2, blue: 0.16)], startPoint: .top, endPoint: .bottom)
                Particles(style: "fireflies", color: NSColor(look.accent ?? Palette.yellow), speed: 0.8, size: 1.2)
            }
        }
        .glass()
        .accessibilityHidden(true)
    }
}

// A widget made in the studio: a size and a list of layers, kept as a JSON file of its own.
import SwiftUI
import UniformTypeIdentifiers

struct Paint: Codable, Equatable {
    /// none, color, linear, radial.
    var kind = "color"
    var a = "#FFFFFF", b = "#6C9DFF"
    var angle = 90.0
    var opacity = 1.0

    static let none = Paint(kind: "none")
    static func color(_ hex: String, _ opacity: Double = 1) -> Paint { Paint(kind: "color", a: hex, opacity: opacity) }
    static func linear(_ a: String, _ b: String, _ angle: Double = 90) -> Paint { Paint(kind: "linear", a: a, b: b, angle: angle) }

    var style: AnyShapeStyle {
        let x = Color(hex: a) ?? .white, y = Color(hex: b) ?? .white
        switch kind {
        case "none": return AnyShapeStyle(.clear)
        case "linear":
            let r = angle * .pi / 180, dx = cos(r) / 2, dy = sin(r) / 2
            return AnyShapeStyle(LinearGradient(colors: [x, y], startPoint: UnitPoint(x: 0.5 - dx, y: 0.5 - dy), endPoint: UnitPoint(x: 0.5 + dx, y: 0.5 + dy)).opacity(opacity))
        case "radial": return AnyShapeStyle(EllipticalGradient(colors: [x, y], center: .center).opacity(opacity))
        default: return AnyShapeStyle(x.opacity(opacity))
        }
    }
}

struct Rule: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var when = "battery.level < 20"
    /// color, opacity or hide.
    var does = "color"
    var value = "#FF6B5E"
}

struct Tap: Codable, Equatable {
    /// See `StudioActions`.
    var kind = "none"
    var value = ""
}

struct Layer: Codable, Equatable, Identifiable {
    enum Kind: String, Codable, CaseIterable {
        case text, symbol, shape, image, bar, ring, graph, columns, slider, clock, month, list, liquid, glow, particles
    }
    var id = UUID().uuidString
    var kind = Kind.text
    var name = ""
    var x = 20.0, y = 20.0, w = 120.0, h = 40.0
    var turn = 0.0
    var opacity = 1.0
    var hidden = false, locked = false

    /// Text with formulas, a symbol's name, or a picture's file.
    var text = ""
    var size = 20.0
    var weight = "semibold"
    /// default, rounded, serif, monospaced, compressed.
    var face = "default"
    /// leading, center, trailing.
    var align = "leading"
    var lines = 1

    var fill = Paint()
    var stroke = Paint.none
    var line = 2.0
    var corner = 0.0
    /// rectangle, capsule, ellipse, triangle, star, line.
    var shape = "rectangle"
    var shadow = 0.0, blur = 0.0
    /// The part that isn't filled, as on a bar or a ring.
    var track = Paint.color("#FFFFFF", 0.16)

    /// A formula, and what counts as empty and full.
    var value = ""
    var low = 0.0, high = 100.0

    /// What a slider sets.
    var control = "volume"

    /// none, spin, pulse, float, swing, blink, breathe.
    var loop = "none"
    var speed = 1.0
    /// none, fade, rise, grow, slide.
    var entrance = "none"
    var delay = 0.0
    /// none, grow, lift, glow, turn.
    var hover = "none"

    var showIf = ""
    var rules: [Rule] = []
    var tap = Tap()

    var title: String { !name.isEmpty ? name : kind == .text && !text.isEmpty ? text : kind.title }
    var rect: CGRect {
        get { CGRect(x: x, y: y, width: w, height: h) }
        set { x = newValue.minX; y = newValue.minY; w = newValue.width; h = newValue.height }
    }

    init(_ kind: Kind = .text) { self.kind = kind }
}

extension Layer.Kind {
    var title: String {
        switch self {
        case .text: "Text"
        case .symbol: "Symbol"
        case .shape: "Shape"
        case .image: "Picture"
        case .bar: "Bar"
        case .ring: "Ring"
        case .graph: "Graph"
        case .columns: "Columns"
        case .slider: "Slider"
        case .clock: "Clock hands"
        case .month: "Month"
        case .list: "List"
        case .liquid: "Liquid"
        case .glow: "Moving colours"
        case .particles: "Particles"
        }
    }
    var symbol: String {
        switch self {
        case .text: "textformat"
        case .symbol: "star"
        case .shape: "square.on.circle"
        case .image: "photo"
        case .bar: "rectangle.lefthalf.filled"
        case .ring: "circle.dashed"
        case .graph: "chart.xyaxis.line"
        case .columns: "chart.bar"
        case .slider: "slider.horizontal.below.rectangle"
        case .clock: "clock"
        case .month: "calendar"
        case .list: "list.bullet"
        case .liquid: "drop.halffull"
        case .glow: "aqi.medium"
        case .particles: "sparkles"
        }
    }
}

/// A value the person using the widget can change in its options, as {my.name}.
struct Setting: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var name = "goal", title = "Goal", usual = ""
    /// text, toggle or day.
    var form = "text"
}

/// Something to run, whose answer is {run.name}.
struct Command: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var name = "answer"
    /// shell or shortcut.
    var kind = "shell"
    var text = ""
    /// Seconds between runs.
    var every = 60.0
}

struct Design: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var name = "New widget"
    var symbol = "square.on.circle"
    /// In cells of the board.
    var w = 3, h = 2
    var layers: [Layer] = []
    /// On top of the widget's own surface.
    var background = Paint.none
    /// The smoked glass under it.
    var glass = true
    var settings: [Setting] = []
    var commands: [Command] = []

    var size: CGSize { CGSize(width: BoardLayout.length(w), height: BoardLayout.length(h)) }
    var kind: String { "studio:" + id }

    /// Everything it looks up, so only that is fetched.
    var names: Set<String> {
        layers.filter { !$0.hidden }.reduce(into: []) { all, l in
            if l.kind == .text || l.kind == .symbol || (l.kind == .image && !l.text.hasPrefix("data:")) { all.formUnion(Template(l.text).names) }
            for f in [l.value, l.showIf] + l.rules.map(\.when) where !f.isEmpty { if let f = try? Formula.read(f) { all.formUnion(f.names) } }
            if l.kind == .slider { all.insert("volume") }
            if l.kind == .list { all.insert(l.value + ".list") }
        }
    }

    /// Whether it starts or opens anything: that needs your OK when the design came from someone else.
    var runs: Bool { !commands.isEmpty || layers.contains { ["command", "shortcut", "app", "url"].contains($0.tap.kind) } }
}

// MARK: - Files

extension UTType {
    static let widgetDesign = UTType(exportedAs: "app.dockyard.widget", conformingTo: .json)
}

extension Design {
    /// Reads a file on top of the usual values: one from an older or newer version still opens,
    /// and a layer that can't be read is left out.
    static func read(_ data: Data) -> Design? {
        guard let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any], saved["layers"] is [Any] else { return nil }
        var d = over(Design(), saved, without: ["layers", "settings", "commands"]) ?? Design()
        let layers = list(saved["layers"]).prefix(300)
        d.layers = layers.compactMap { l in
            var layer = over(Layer(), l, without: ["rules"])
            layer?.rules = list(l["rules"]).prefix(20).compactMap { over(Rule(), $0) }
            return layer
        }
        d.settings = list(saved["settings"]).prefix(30).compactMap { over(Setting(), $0) }
        d.commands = list(saved["commands"]).prefix(10).compactMap { over(Command(), $0) }
        d.w = min(BoardGrid.columns, max(1, d.w))
        d.h = min(BoardGrid.rows, max(1, d.h))
        for i in d.layers.indices { d.layers[i].tidy() }
        return d
    }

    /// The entries that are something, whatever else is between them.
    private static func list(_ v: Any?) -> [[String: Any]] { (v as? [Any] ?? []).compactMap { $0 as? [String: Any] } }

    private static func over<T: Codable>(_ usual: T, _ saved: [String: Any], without: Set<String> = []) -> T? {
        guard let data = try? JSONEncoder().encode(usual), var base = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        for (k, v) in saved where !without.contains(k) {
            if let inner = v as? [String: Any], let old = base[k] as? [String: Any] { base[k] = old.merging(inner) { _, new in new } } else { base[k] = v }
        }
        return (try? JSONSerialization.data(withJSONObject: base)).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    var data: Data? {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? e.encode(self)
    }
}

extension Layer {
    /// Numbers no drawing can handle, from a file somebody wrote by hand.
    mutating func tidy() {
        func ok(_ v: Double, _ lo: Double, _ hi: Double) -> Double { v.isFinite ? min(hi, max(lo, v)) : lo }
        x = ok(x, -5000, 5000); y = ok(y, -5000, 5000); w = ok(w, 1, 5000); h = ok(h, 1, 5000)
        turn = ok(turn, -3600, 3600); opacity = ok(opacity, 0, 1); size = ok(size, 1, 1000); line = ok(line, 0, 500)
        corner = ok(corner, 0, 2500); shadow = ok(shadow, 0, 100); blur = ok(blur, 0, 100); speed = ok(speed, 0.05, 20); delay = ok(delay, 0, 10)
        lines = min(100, max(1, lines)); low = ok(low, -1e12, 1e12); high = ok(high, -1e12, 1e12)
    }
}

/// The designs you made or opened, one file each.
@MainActor
final class Designs: ObservableObject {
    static let shared = Designs()
    @Published private(set) var all: [Design] = []
    /// Designs that came from a file and may not run anything until you say so.
    @Published private(set) var held: Set<String> = []

    static let folder: URL = {
        let f = Sandbox.dataDirectory.appendingPathComponent("Studio", isDirectory: true)
        if !Demo.isOn { try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true) }
        return f
    }()
    private var heldFile: URL { Self.folder.appendingPathComponent("held.json") }

    private init() {
        guard !Demo.isOn else { return }
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        all = files.filter { $0.pathExtension == "widget" }.compactMap { (try? Data(contentsOf: $0)).flatMap(Design.read) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        held = Set((try? JSONDecoder().decode([String].self, from: Data(contentsOf: heldFile))) ?? [])
    }

    func get(_ id: String) -> Design? { all.first { $0.id == id } }

    func save(_ d: Design) {
        if let i = all.firstIndex(where: { $0.id == d.id }) { if all[i] != d { all[i] = d } else { return } } else { all.append(d) }
        guard !Demo.isOn, let data = d.data else { return }
        try? data.write(to: Self.file(d.id), options: .atomic)
    }

    /// Into the Trash, so it can be brought back.
    func delete(_ id: String) {
        all.removeAll { $0.id == id }
        guard !Demo.isOn else { return }
        try? FileManager.default.trashItem(at: Self.file(id), resultingItemURL: nil)
        allow(id)
    }

    /// Opens a shared design as a new one of yours.
    func open(_ url: URL) -> Design? {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 30_000_000,
              let data = try? Data(contentsOf: url), var d = Design.read(data) else { return nil }
        d.id = UUID().uuidString
        if d.runs { held.insert(d.id); saveHeld() }
        save(d)
        return d
    }

    func hold(_ id: String) { held.insert(id); saveHeld() }
    func allow(_ id: String) { if held.remove(id) != nil { saveHeld() } }

    private func saveHeld() { if !Demo.isOn, let d = try? JSONEncoder().encode(Array(held)) { try? d.write(to: heldFile, options: .atomic) } }

    /// Ids are made by the app, but a file by hand could have anything in it.
    private static func file(_ id: String) -> URL { folder.appendingPathComponent(id.filter { $0.isLetter || $0.isNumber || $0 == "-" } + ".widget") }
}

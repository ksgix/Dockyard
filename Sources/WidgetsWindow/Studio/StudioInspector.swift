// Everything about the selected layer, or about the widget when nothing is selected.
import AppKit
import SwiftUI

struct StudioInspector: View {
    @ObservedObject var editor: StudioEditor
    let design: Design

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if editor.trying {
                    Text("Trying it out. Click its buttons, and turn “Try it” off to go on editing.").font(.callout).foregroundStyle(.secondary)
                    ForEach(design.settings) { s in Part(s.title) { TextField(s.usual, text: Binding(get: { editor.tried[s.name] ?? s.usual }, set: { editor.tried[s.name] = $0 })).textFieldStyle(.roundedBorder) } }
                } else if let l = editor.one {
                    LayerInspector(editor: editor, layer: l).id(l.id).disabled(l.locked)
                    if l.locked { Text("This layer is locked.").font(.caption).foregroundStyle(.secondary) }
                } else if !editor.picked.isEmpty {
                    many
                } else {
                    DesignInspector(editor: editor, design: design)
                }
            }
            .padding(14)
        }
        .controlSize(.small)
    }

    private var many: some View {
        VStack(alignment: .leading, spacing: 16) {
            Part("\(editor.picked.count) layers") {
                AlignButtons(editor: editor)
                HStack {
                    Button("Space across") { editor.distribute(across: true) }
                    Button("Space down") { editor.distribute(across: false) }
                }
                .disabled(editor.picked.count < 3)
            }
            Part("All of them") {
                LabeledContent("Colour") { ColorPicker("", selection: Binding(get: { Color(hex: editor.picked.first?.fill.a) ?? .white }, set: { c in editor.edit(as: "all colour") { $0.fill.a = c.hex } }), supportsOpacity: false).labelsHidden() }
                LabeledContent("Opacity") { Slider(value: Binding(get: { editor.picked.first?.opacity ?? 1 }, set: { v in editor.edit(as: "all opacity") { $0.opacity = v } }), in: 0...1) }
            }
        }
    }
}

/// A titled group of fields.
private struct Part<Content: View>: View {
    let title: String
    let content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.system(size: 12, weight: .semibold))
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct AlignButtons: View {
    @ObservedObject var editor: StudioEditor
    var body: some View {
        HStack(spacing: 4) {
            ForEach([("left", "align.horizontal.left"), ("centre", "align.horizontal.center"), ("right", "align.horizontal.right"), ("top", "align.vertical.top"), ("middle", "align.vertical.center"), ("bottom", "align.vertical.bottom")], id: \.0) { side, symbol in
                Button { editor.align(side) } label: { Image(systemName: symbol).frame(maxWidth: .infinity) }.help("Align \(side)")
            }
        }
    }
}

// MARK: - A layer

private struct LayerInspector: View {
    @ObservedObject var editor: StudioEditor
    let layer: Layer

    private func bind<T>(_ path: WritableKeyPath<Layer, T>) -> Binding<T> {
        Binding(get: { editor.one?[keyPath: path] ?? layer[keyPath: path] }, set: { v in editor.edit(as: "\(layer.id)\(path)") { $0[keyPath: path] = v } })
    }

    var body: some View {
        content
        Part("Place") {
            Grid(horizontalSpacing: 8, verticalSpacing: 6) {
                GridRow { NumberField("X", bind(\.x)); NumberField("Y", bind(\.y)) }
                GridRow { NumberField("Width", bind(\.w)); NumberField("Height", bind(\.h)) }
                GridRow { NumberField("Turn", bind(\.turn)); NumberField("Opacity", Binding(get: { (bind(\.opacity).wrappedValue * 100).rounded() }, set: { bind(\.opacity).wrappedValue = $0 / 100 })) }
            }
            AlignButtons(editor: editor)
        }
        look
        if layer.kind != .particles, layer.kind != .glow {
            Part("Movement") {
                choice("Always", \.loop, [("none", "Still"), ("spin", "Spin"), ("pulse", "Pulse"), ("breathe", "Breathe"), ("float", "Float"), ("swing", "Swing"), ("blink", "Blink")])
                if layer.loop != "none" { LabeledContent("Speed") { Slider(value: bind(\.speed), in: 0.2...4) } }
            }
        }
        Part("Coming in and the mouse") {
            choice("Comes in", \.entrance, [("none", "With the widget"), ("fade", "Fading"), ("rise", "Rising"), ("grow", "Growing"), ("slide", "From the left")])
            if layer.entrance != "none" { LabeledContent("After \(layer.delay.formatted(.number.precision(.fractionLength(1)))) s") { Slider(value: bind(\.delay), in: 0...3) } }
            choice("Mouse over", \.hover, [("none", "Nothing"), ("grow", "Grows"), ("lift", "Lifts"), ("glow", "Glows"), ("turn", "Turns")])
        }
        Part("When it's clicked") { TapFields(tap: bind(\.tap), editor: editor) }
        Part("Conditions") {
            FormulaField(title: "Show only if", text: bind(\.showIf), prompt: "battery.charging", editor: editor)
            ForEach(layer.rules) { r in RuleRow(rule: r, editor: editor) { new in edit(r, new) } }
            Button("Add a rule") { editor.edit { $0.rules.append(Rule()) } }
        }
    }

    private func edit(_ r: Rule, _ new: Rule?) {
        editor.edit(as: "rule \(r.id)") { l in
            guard let i = l.rules.firstIndex(where: { $0.id == r.id }) else { return }
            if let new { l.rules[i] = new } else { l.rules.remove(at: i) }
        }
    }

    private func choice(_ title: String, _ path: WritableKeyPath<Layer, String>, _ all: [(String, String)]) -> some View {
        Picker(title, selection: bind(path)) { ForEach(all, id: \.0) { Text($0.1).tag($0.0) } }
    }

    // MARK: What's in it

    @ViewBuilder private var content: some View {
        switch layer.kind {
        case .text:
            Part("Text") {
                FormulaField(title: nil, text: bind(\.text), prompt: "Hello {mac.user}", template: true, editor: editor)
                choice("Typeface", \.face, [("default", "System"), ("compressed", "Tall numerals"), ("rounded", "Rounded"), ("serif", "Serif"), ("monospaced", "Monospaced")])
                weights
                HStack { NumberField("Size", bind(\.size)); Stepper("Lines: \(layer.lines)", value: bind(\.lines), in: 1...20) }
                Picker("Align", selection: bind(\.align)) {
                    Image(systemName: "text.alignleft").tag("leading"); Image(systemName: "text.aligncenter").tag("center"); Image(systemName: "text.alignright").tag("trailing")
                }
                .pickerStyle(.segmented)
            }
        case .symbol: Part("Symbol") { SymbolField(text: bind(\.text), editor: editor); weights }
        case .shape: Part("Shape") { outline; if layer.shape == "line" { NumberField("Thickness", bind(\.line)) } }
        case .image: Part("Picture") { ImageField(text: bind(\.text)); outline }
        case .bar, .ring, .liquid:
            Part("Value") {
                FormulaField(title: nil, text: bind(\.value), prompt: "battery.level", editor: editor)
                HStack { NumberField("Empty at", bind(\.low)); NumberField("Full at", bind(\.high)) }
                if layer.kind == .ring { NumberField("Thickness", bind(\.line)) }
                if layer.kind == .bar { NumberField("Corner", bind(\.corner)) }
                if layer.kind == .liquid { outline }
            }
        case .graph, .columns:
            Part("Values") {
                FormulaField(title: nil, text: bind(\.value), prompt: "cpu.past", editor: editor)
                HStack { NumberField("Lowest", bind(\.low)); NumberField("Highest", bind(\.high)) }
                Text("With 0 as the highest, it fits the values.").font(.caption).foregroundStyle(.secondary)
                NumberField("Thickness", bind(\.line))
            }
        case .slider: Part("Volume") { NumberField("Corner", bind(\.corner)) }
        case .clock:
            Part("Clock") {
                Toggle("Second hand", isOn: Binding(get: { layer.lines != 2 }, set: { on in editor.edit { $0.lines = on ? 1 : 2 } }))
                NumberField("Thickness", bind(\.line))
            }
        case .month: EmptyView()
        case .list:
            Part("List") {
                choice("Of", \.value, [("event", "Calendar events"), ("reminder", "Reminders"), ("busy", "Busiest programs"), ("app", "Apps used today"), ("disk", "Disks")])
                choice("Typeface", \.face, [("default", "System"), ("rounded", "Rounded"), ("serif", "Serif"), ("monospaced", "Monospaced")])
                weights
                NumberField("Size", bind(\.size))
            }
        case .glow: Part("Moving colours") { LabeledContent("Speed") { Slider(value: bind(\.speed), in: 0.2...6) }; outline }
        case .particles:
            Part("Particles") {
                choice("Kind", \.text, [("snow", "Snow"), ("stars", "Stars"), ("fireflies", "Fireflies"), ("sparks", "Sparks"), ("bubbles", "Bubbles")])
                LabeledContent("Size") { Slider(value: bind(\.line), in: 0.5...8) }
                LabeledContent("Speed") { Slider(value: bind(\.speed), in: 0.2...4) }
            }
        }
    }

    private var weights: some View {
        choice("Weight", \.weight, [("thin", "Thin"), ("light", "Light"), ("regular", "Regular"), ("medium", "Medium"), ("semibold", "Semibold"), ("bold", "Bold"), ("heavy", "Heavy"), ("black", "Black")])
    }

    @ViewBuilder private var outline: some View {
        choice("Outline", \.shape, [("rectangle", "Rectangle"), ("capsule", "Capsule"), ("ellipse", "Ellipse"), ("triangle", "Triangle"), ("star", "Star")] + (layer.kind == .shape ? [("line", "Line")] : []))
        if layer.shape == "rectangle" { LabeledContent("Corner") { Slider(value: bind(\.corner), in: 0...max(1, min(layer.w, layer.h) / 2)) } }
    }

    @ViewBuilder private var look: some View {
        Part("Look") {
            switch layer.kind {
            case .image: EmptyView()
            case .clock:
                well("Hands", bind(\.fill.a)); well("Second hand", bind(\.fill.b)); PaintField(title: "Marks", paint: bind(\.track))
            case .month: well("Days", bind(\.fill.a)); well("Today", bind(\.fill.b))
            case .glow: well("First", bind(\.fill.a)); well("Second", bind(\.fill.b)); well("Third", bind(\.track.a))
            case .particles, .liquid: well("Colour", bind(\.fill.a))
            default: PaintField(title: "Fill", paint: bind(\.fill))
            }
            if [.bar, .ring, .slider].contains(layer.kind) { PaintField(title: "Behind it", paint: bind(\.track)) }
            if [.shape, .image, .liquid].contains(layer.kind), layer.shape != "line" {
                PaintField(title: "Border", paint: bind(\.stroke))
                if layer.stroke.kind != "none" { NumberField("Thickness", bind(\.line)) }
            }
            LabeledContent("Shadow") { Slider(value: bind(\.shadow), in: 0...40) }
            LabeledContent("Blur") { Slider(value: bind(\.blur), in: 0...40) }
        }
    }

    private func well(_ title: String, _ hex: Binding<String>) -> some View {
        LabeledContent(title) { ColorPicker("", selection: Binding(get: { Color(hex: hex.wrappedValue) ?? .white }, set: { hex.wrappedValue = $0.hex }), supportsOpacity: false).labelsHidden() }
    }
}

// MARK: - The widget

private struct DesignInspector: View {
    @ObservedObject var editor: StudioEditor
    let design: Design

    private func bind<T>(_ path: WritableKeyPath<Design, T>) -> Binding<T> {
        Binding(get: { editor.design?[keyPath: path] ?? design[keyPath: path] }, set: { v in editor.change(as: "design \(path)") { $0[keyPath: path] = v } })
    }

    var body: some View {
        Part("Widget") {
            Stepper("Width: \(design.w)", value: bind(\.w), in: 1...BoardGrid.columns)
            Stepper("Height: \(design.h)", value: bind(\.h), in: 1...BoardGrid.rows)
            Toggle("Smoked glass behind it", isOn: bind(\.glass))
            PaintField(title: "Background", paint: bind(\.background))
            LabeledContent("Symbol") { SymbolField(text: bind(\.symbol), editor: nil) }
        }
        Part("Its own settings") {
            Text("Whoever uses the widget can change these in its options. In a formula, write my. and the name.").font(.caption).foregroundStyle(.secondary)
            ForEach(design.settings) { s in
                VStack(spacing: 5) {
                    HStack {
                        TextField("name", text: setting(s, \.name, clean: true)).frame(width: 80)
                        Picker("", selection: setting(s, \.form)) { Text("Text").tag("text"); Text("On or off").tag("toggle"); Text("Day").tag("day") }.labelsHidden()
                        Button { editor.change { $0.settings.removeAll { $0.id == s.id } } } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).help("Remove")
                    }
                    HStack {
                        TextField("Title", text: setting(s, \.title))
                        TextField(s.form == "toggle" ? "true or false" : s.form == "day" ? "2027-01-01" : "Usual value", text: setting(s, \.usual))
                    }
                }
                .textFieldStyle(.roundedBorder).padding(8).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
            }
            Button("Add a setting") { editor.change { d in d.settings.append(Setting(name: free("value", d.settings.map(\.name)), title: "Value")) } }
        }
        Part("Commands") {
            Text("The last thing a shell command or a shortcut printed. In a formula, write run. and the name.").font(.caption).foregroundStyle(.secondary)
            ForEach(design.commands) { c in
                VStack(spacing: 5) {
                    HStack {
                        TextField("name", text: command(c, \.name, clean: true)).frame(width: 80)
                        Picker("", selection: command(c, \.kind)) { Text("Shell").tag("shell"); Text("Shortcut").tag("shortcut") }.labelsHidden()
                        Button { editor.change { $0.commands.removeAll { $0.id == c.id } } } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).help("Remove")
                    }
                    if c.kind == "shortcut" { ShortcutField(text: command(c, \.text)) } else { TextField("uptime", text: command(c, \.text), axis: .vertical).lineLimit(1...5).font(.system(size: 11, design: .monospaced)) }
                    Picker("Every", selection: command(c, \.every)) { ForEach([1.0, 5, 15, 60, 300, 900, 3600], id: \.self) { Text($0 < 60 ? "\(Int($0)) s" : "\(Int($0 / 60)) min").tag($0) } }
                }
                .textFieldStyle(.roundedBorder).padding(8).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
            }
            Button("Add a command") { editor.change { d in d.commands.append(Command(name: free("answer", d.commands.map(\.name)))) } }
        }
        Text("Arrow keys move a layer, with Shift by ten. Hold Shift while resizing to keep its shape, Option while dragging to copy it, and Command to leave out snapping.").font(.caption).foregroundStyle(.secondary)
    }

    private func free(_ name: String, _ taken: [String]) -> String {
        if !taken.contains(name) { return name }
        return (2...).lazy.map { "\(name)\($0)" }.first { !taken.contains($0) }!
    }
    /// Names go into formulas, so only letters, digits and _.
    private func tidy(_ s: String) -> String {
        let t = String(s.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }.prefix(30))
        return t.first?.isNumber ?? false ? "_" + t : t
    }
    private func setting(_ s: Setting, _ path: WritableKeyPath<Setting, String>, clean: Bool = false) -> Binding<String> {
        Binding(get: { editor.design?.settings.first { $0.id == s.id }?[keyPath: path] ?? "" }, set: { v in
            editor.change(as: "setting \(s.id)\(path)") { d in if let i = d.settings.firstIndex(where: { $0.id == s.id }) { d.settings[i][keyPath: path] = clean ? tidy(v) : v } }
        })
    }
    private func command<T>(_ c: Command, _ path: WritableKeyPath<Command, T>, clean: Bool = false) -> Binding<T> {
        Binding(get: { (editor.design?.commands.first { $0.id == c.id } ?? c)[keyPath: path] }, set: { v in
            editor.change(as: "command \(c.id)\(path)") { d in if let i = d.commands.firstIndex(where: { $0.id == c.id }) { d.commands[i][keyPath: path] = clean ? (tidy(v as? String ?? "") as? T ?? v) : v } }
        })
    }
}

// MARK: - Fields

private struct NumberField: View {
    let title: String
    let value: Binding<Double>
    init(_ title: String, _ value: Binding<Double>) { self.title = title; self.value = value }
    var body: some View {
        HStack(spacing: 4) {
            Text(title).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
            TextField(title, value: value, format: .number.precision(.fractionLength(0...1)).grouping(.never)).labelsHidden().textFieldStyle(.roundedBorder).monospacedDigit()
        }
    }
}

private struct PaintField: View {
    let title: String
    @Binding var paint: Paint

    private func well(_ hex: WritableKeyPath<Paint, String>) -> some View {
        ColorPicker("", selection: Binding(get: { Color(hex: paint[keyPath: hex]) ?? .white }, set: { paint[keyPath: hex] = $0.hex }), supportsOpacity: false).labelsHidden()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Picker(title, selection: $paint.kind) { Text("None").tag("none"); Text("Colour").tag("color"); Text("Gradient").tag("linear"); Text("Round gradient").tag("radial") }
                if paint.kind != "none" { well(\.a) }
                if paint.kind == "linear" || paint.kind == "radial" { well(\.b) }
            }
            if paint.kind != "none" {
                HStack {
                    Text("Opacity").font(.system(size: 11)).foregroundStyle(.secondary)
                    Slider(value: $paint.opacity, in: 0...1)
                    if paint.kind == "linear" { NumberField("Angle", $paint.angle).frame(width: 90) }
                }
            }
        }
    }
}

/// A formula or a text with formulas in it: a menu of what there is, what it says now, and what's wrong.
private struct FormulaField: View {
    let title: String?
    @Binding var text: String
    var prompt = ""
    var template = false
    let editor: StudioEditor

    private var trouble: String? {
        if template { return Template(text).trouble }
        guard !text.isEmpty else { return nil }
        do { _ = try Formula.read(text); return nil } catch { return (error as? Formula.Trouble)?.text }
    }
    /// Names it doesn't know: usually a typing mistake.
    private var strange: [String] {
        let names = template ? Template(text).names : (try? Formula.read(text))?.names ?? []
        let mine = Set((editor.design?.settings.map { "my." + $0.name } ?? []) + (editor.design?.commands.map { "run." + $0.name } ?? []))
        return names.filter { !StudioData.known.contains($0) && !mine.contains($0) && $0 != "now" && $0 != "today" }.sorted()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 5) {
                TextField(title ?? "", text: $text, prompt: Text(prompt), axis: .vertical).labelsHidden().lineLimit(1...6).textFieldStyle(.roundedBorder).font(.system(size: 12, design: template ? .default : .monospaced))
                Menu {
                    ForEach(StudioData.groups, id: \.title) { g in
                        Menu(g.title) { ForEach(g.names.indices, id: \.self) { i in let n = g.names[i]; Button("\(n.about)  —  \(n.id)") { add(n) } } }
                    }
                    if let d = editor.design, !d.settings.isEmpty { Menu("Its own settings") { ForEach(d.settings) { s in Button(s.title) { put("my." + s.name) } } } }
                    if let d = editor.design, !d.commands.isEmpty { Menu("Commands") { ForEach(d.commands) { c in Button(c.name) { put("run." + c.name) } } } }
                } label: { Image(systemName: "curlybraces") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Put in something live")
            }
            if let title { Text(title).font(.system(size: 11)).foregroundStyle(.secondary) }
            if let t = trouble { Text(t).font(.caption).foregroundStyle(.red) }
            else if !strange.isEmpty { Text("Nothing is called \(strange.joined(separator: ", ")).").font(.caption).foregroundStyle(.orange) }
            else if !text.isEmpty, !template || text.contains("{") { Text("Now: \(now)").font(.caption).foregroundStyle(.secondary).lineLimit(2) }
        }
    }

    private var now: String {
        let my = Dictionary(editor.design?.settings.map { ($0.name, $0.usual) } ?? [], uniquingKeysWith: { a, _ in a })
        let w = DesignWorld(now: Date(), stores: .shared, my: my, runs: editor.design.map { CommandRunner.of($0).answers } ?? [:])
        if template { return Template(text).text(w.look) }
        switch (try? Formula.read(text))?.value(w.look) ?? .none {
        case .list(let l): return "\(l.count) values"
        case .truth(let b): return b ? "yes" : "no"
        case .none: return "nothing"
        case let v: return v.text
        }
    }

    private func add(_ n: StudioData.Name) { if template { text += n.write } else { put(n.id) } }
    private func put(_ name: String) { if template { text += "{\(name)}" } else { text += text.isEmpty || text.hasSuffix(" ") ? name : " " + name } }
}

private struct RuleRow: View {
    let rule: Rule
    let editor: StudioEditor
    let edit: (Rule?) -> Void

    private func bind(_ path: WritableKeyPath<Rule, String>) -> Binding<String> { Binding(get: { rule[keyPath: path] }, set: { var r = rule; r[keyPath: path] = $0; edit(r) }) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            FormulaField(title: "When this is true", text: bind(\.when), prompt: "battery.level < 20", editor: editor)
            HStack {
                Picker("", selection: Binding(get: { rule.does }, set: { d in var r = rule; r.does = d; r.value = d == "color" ? "#FF6B5E" : d == "opacity" ? "0.3" : ""; edit(r) })) {
                    Text("Change colour").tag("color"); Text("Change opacity").tag("opacity"); Text("Hide it").tag("hide")
                }
                .labelsHidden()
                if rule.does == "color" { ColorPicker("", selection: Binding(get: { Color(hex: rule.value) ?? .red }, set: { var r = rule; r.value = $0.hex; edit(r) }), supportsOpacity: false).labelsHidden() }
                if rule.does == "opacity" { Slider(value: Binding(get: { Double(rule.value) ?? 1 }, set: { var r = rule; r.value = String(format: "%.2f", $0); edit(r) }), in: 0...1) }
                Button { edit(nil) } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).help("Remove")
            }
        }
        .padding(8).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct TapFields: View {
    @Binding var tap: Tap
    let editor: StudioEditor

    var body: some View {
        Picker("Do", selection: Binding(get: { tap.kind }, set: { tap = Tap(kind: $0, value: "") })) { ForEach(StudioActions.all, id: \.id) { Text($0.title).tag($0.id) } }
        if tap.kind == "shortcut" { ShortcutField(text: $tap.value) }
        else if let needs = StudioActions.all.first(where: { $0.id == tap.kind })?.needs {
            HStack {
                TextField(needs, text: $tap.value, axis: .vertical).labelsHidden().lineLimit(1...4).textFieldStyle(.roundedBorder)
                if tap.kind == "app" { Button("Choose…") { FilePicker.pick(apps: true) { if let id = Bundle(path: $0)?.bundleIdentifier { tap.value = id } } } }
            }
            if tap.kind == "set" { Text("The name of one of the widget's settings, = and a formula.").font(.caption).foregroundStyle(.secondary) }
        }
    }
}

private struct ShortcutField: View {
    @Binding var text: String
    @State private var all: [String] = []
    var body: some View {
        HStack {
            TextField("The shortcut's name", text: $text).labelsHidden().textFieldStyle(.roundedBorder)
            Menu { ForEach(all, id: \.self) { n in Button(n) { text = n } }; if all.isEmpty { Text("No shortcuts found") } } label: { Image(systemName: "list.bullet") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
        .task { all = await CommandRunner.shortcuts() }
    }
}

private struct ImageField: View {
    @Binding var text: String
    var body: some View {
        Picker("Show", selection: Binding(get: { ["music.cover", "app.icon"].contains(text) ? text : "file" }, set: { text = $0 == "file" ? "" : $0 })) {
            Text("A picture").tag("file"); Text("The album cover").tag("music.cover"); Text("The app in front").tag("app.icon")
        }
        if !["music.cover", "app.icon"].contains(text) {
            Button("Choose a picture…") {
                FilePicker.pick { path in if let i = NSImage(contentsOfFile: path), let t = StudioEditor.text(of: i) { text = t } else { NSSound.beep() } }
            }
            Text("It becomes part of the widget, so you can share it. You can also paste one.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct SymbolField: View {
    @Binding var text: String
    let editor: StudioEditor?
    @State private var open = false
    @State private var search = ""

    private static let common = """
    star.fill heart.fill bolt.fill flame.fill drop.fill leaf.fill sun.max.fill moon.fill moon.stars.fill cloud.fill cloud.rain.fill snowflake sparkles wand.and.stars clock.fill alarm.fill timer hourglass calendar \
    bell.fill flag.fill bookmark.fill tag.fill house.fill building.2.fill car.fill airplane bicycle figure.run figure.walk dumbbell.fill trophy.fill medal.fill gamecontroller.fill music.note headphones speaker.wave.2.fill \
    speaker.slash.fill mic.fill play.fill pause.fill forward.fill backward.fill camera.fill photo.fill film.fill tv.fill desktopcomputer laptopcomputer iphone applewatch airpods printer.fill keyboard.fill cpu memorychip \
    internaldrive.fill externaldrive.fill network wifi antenna.radiowaves.left.and.right battery.100 battery.50 battery.25 powerplug.fill power lock.fill lock.open.fill key.fill shield.fill person.fill person.2.fill \
    envelope.fill message.fill phone.fill video.fill bubble.left.fill doc.fill folder.fill tray.fill trash.fill pencil paintbrush.fill scissors paperclip link globe map.fill location.fill mappin cart.fill creditcard.fill \
    bag.fill gift.fill cup.and.saucer.fill fork.knife wineglass.fill bed.double.fill bathtub.fill lightbulb.fill fan.fill thermometer.medium gauge.medium chart.bar.fill chart.pie.fill chart.line.uptrend.xyaxis book.fill \
    graduationcap.fill brain.head.profile eye.fill hand.thumbsup.fill pawprint.fill ladybug.fill tree.fill mountain.2.fill water.waves checkmark.circle.fill xmark.circle.fill plus.circle.fill minus.circle.fill \
    exclamationmark.triangle.fill questionmark.circle.fill info.circle.fill arrow.up arrow.down arrow.left arrow.right arrow.clockwise gearshape.fill terminal.fill hammer.fill wrench.and.screwdriver.fill app.fill circle.fill square.fill
    """.split(whereSeparator: \.isWhitespace).map(String.init)

    var body: some View {
        HStack {
            TextField("star.fill", text: $text).labelsHidden().textFieldStyle(.roundedBorder)
            Button { open = true } label: { Image(systemName: "square.grid.3x3.fill") }
                .popover(isPresented: $open) {
                    VStack {
                        TextField("Search, or the name of any SF Symbol", text: $search).textFieldStyle(.roundedBorder)
                        ScrollView {
                            LazyVGrid(columns: Array(repeating: GridItem(.fixed(34)), count: 7), spacing: 6) {
                                ForEach(found, id: \.self) { n in
                                    Button { text = n; open = false } label: { Image(systemName: n).font(.system(size: 17)).frame(width: 32, height: 30).contentShape(Rectangle()) }.buttonStyle(.plain).help(n)
                                }
                            }
                        }
                    }
                    .padding(12).frame(width: 320, height: 300)
                }
        }
    }

    private var found: [String] {
        guard !search.isEmpty else { return Self.common }
        let exact = NSImage(systemSymbolName: search, accessibilityDescription: nil) != nil && !Self.common.contains(search) ? [search] : []
        return exact + Self.common.filter { $0.localizedCaseInsensitiveContains(search) }
    }
}

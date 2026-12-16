// The studio: where you make widgets of your own.
import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class StudioWindow {
    static let shared = StudioWindow()
    let editor = StudioEditor()
    private var window: NSWindow?

    /// Nil: your designs and the templates.
    func open(_ id: String? = nil) {
        Board.shared.close()
        editor.open(id.flatMap { Designs.shared.get($0) })
        if window == nil {
            let w = StudioPanel(contentViewController: NSHostingController(rootView: StudioView(editor: editor)))
            w.editor = editor
            w.title = "Widget Studio"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            w.setContentSize(NSSize(width: 1240, height: 760))
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    /// Opens shared designs, from the open panel or from the Finder.
    func read(_ urls: [URL]) {
        let opened = urls.compactMap { Designs.shared.open($0) }
        if let d = opened.last { open(d.id) } else { NSSound.beep() }
    }

    func importFile() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.widgetDesign, UTType(filenameExtension: "widget") ?? .json, .json]
        p.allowsMultipleSelection = true
        p.begin { a in MainActor.assumeIsolated { if a == .OK { self.read(p.urls) } } }
    }

    func export(_ d: Design) {
        let p = NSSavePanel()
        p.nameFieldStringValue = d.name.replacingOccurrences(of: "/", with: "-") + ".widget"
        p.begin { a in
            MainActor.assumeIsolated {
                guard a == .OK, let url = p.url, let data = d.data else { return }
                do { try data.write(to: url, options: .atomic) } catch { NSAlert(error: error).runModal() }
            }
        }
    }
}

/// Keys and the Edit menu, when no text field is using them.
final class StudioPanel: NSWindow {
    weak var editor: StudioEditor?
    private var ready: StudioEditor? { editor.flatMap { $0.design == nil || $0.trying ? nil : $0 } }

    @objc func undo(_ s: Any?) { editor?.undo() }
    @objc func redo(_ s: Any?) { editor?.redo() }
    @objc func copy(_ s: Any?) { ready?.copy() }
    @objc func cut(_ s: Any?) { ready?.copy(); ready?.delete() }
    @objc func paste(_ s: Any?) { ready?.paste() }
    override func selectAll(_ s: Any?) { ready?.selectAll() }

    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        let m = e.modifierFlags.intersection([.command, .shift, .option, .control])
        if let editor = ready, m == .command {
            switch e.charactersIgnoringModifiers {
            case "d": editor.duplicate(); return true
            case "]": editor.reorder(1); return true
            case "[": editor.reorder(-1); return true
            case "=", "+": editor.zoom = min(4, editor.zoom * 1.2); return true
            case "-": editor.zoom = max(0.4, editor.zoom / 1.2); return true
            default: break
            }
        }
        return super.performKeyEquivalent(with: e)
    }

    override func keyDown(with e: NSEvent) {
        guard let editor = ready else { return super.keyDown(with: e) }
        let by = e.modifierFlags.contains(.shift) ? 10.0 : 1
        switch e.keyCode {
        case 51, 117: editor.delete()
        case 53: editor.selected = []
        case 123: editor.nudge(-by, 0)
        case 124: editor.nudge(by, 0)
        case 125: editor.nudge(0, by)
        case 126: editor.nudge(0, -by)
        default: super.keyDown(with: e)
        }
    }
}

struct StudioView: View {
    @ObservedObject var editor: StudioEditor
    @ObservedObject private var designs = Designs.shared

    var body: some View {
        Group {
            if let d = editor.design { open(d) } else { StudioHome { editor.open(designs.get($0)) } }
        }
        .frame(minWidth: 980, minHeight: 560)
        // What's in the fields is up to date only while the Mac's own numbers are read.
        .modifier(StudioAwake(names: editor.design?.names ?? [], design: editor.design))
    }

    private func open(_ d: Design) -> some View {
        VStack(spacing: 0) {
            StudioBar(editor: editor, design: d)
            Divider()
            if designs.held.contains(d.id) { HeldNote(design: d); Divider() }
            HStack(spacing: 0) {
                StudioLayers(editor: editor).frame(width: 216)
                Divider()
                StudioCanvas(editor: editor, design: d).frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                StudioInspector(editor: editor, design: d).frame(width: 300)
            }
        }
    }
}

/// Keeps what a design shows up to date while the studio is open: the widgets are closed then,
/// and nothing else would.
private struct StudioAwake: ViewModifier {
    let names: Set<String>
    let design: Design?
    private let beat = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    @State private var awake: [ObjectIdentifier: Source] = [:]

    func body(content: Content) -> some View {
        content
            .onAppear { follow() }
            .onChange(of: names) { follow() }
            .onDisappear { awake.values.forEach { $0.closed() }; awake = [:] }
            .onReceive(beat) { _ in
                guard NSApp.isActive, !Demo.isOn else { return }
                awake.values.forEach { $0.second() }
                if let d = design, !d.commands.isEmpty { CommandRunner.of(d).second() }
            }
    }

    private func follow() {
        let want = Dictionary(StudioData.sources(names, .shared).map { (ObjectIdentifier($0), $0) }, uniquingKeysWith: { a, _ in a })
        for (id, s) in awake where want[id] == nil { s.closed() }
        for (id, s) in want where awake[id] == nil { s.opened() }
        awake = want
    }
}

private struct HeldNote: View {
    let design: Design

    private var does: [String] {
        design.commands.map { "\($0.kind == "shortcut" ? "Shortcut" : "Command"): \($0.text)" }
            + design.layers.filter { ["command", "shortcut", "app", "url"].contains($0.tap.kind) }.map { l in "On a click: \(StudioActions.all.first { $0.id == l.tap.kind }?.title ?? "") \(l.tap.value)" }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text("This widget came from a file, and it can start things on your Mac. Nothing runs until you allow it.").font(.callout)
                ScrollView { Text(does.joined(separator: "\n")).font(.system(size: 11, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 80).fixedSize(horizontal: false, vertical: true)
            }
            Button("Allow") { Designs.shared.allow(design.id) }
        }
        .padding(12).background(.orange.opacity(0.08))
    }
}

// MARK: - Along the top

private struct StudioBar: View {
    @ObservedObject var editor: StudioEditor
    let design: Design
    @State private var said: String?

    var body: some View {
        HStack(spacing: 12) {
            Button { editor.open(nil) } label: { Label("All widgets", systemImage: "chevron.left") }
            TextField("Name", text: Binding(get: { design.name }, set: { n in editor.change(as: "name") { $0.name = n } })).textFieldStyle(.roundedBorder).frame(width: 170)
            Divider().frame(height: 18)
            Button { editor.undo() } label: { Image(systemName: "arrow.uturn.backward") }.disabled(!editor.canUndo).help("Undo")
            Button { editor.redo() } label: { Image(systemName: "arrow.uturn.forward") }.disabled(!editor.canRedo).help("Redo")
            Toggle(isOn: $editor.snaps) { Image(systemName: "ruler") }.toggleStyle(.button).help("Snap to edges and other layers. Hold Command to turn it off for a moment.")
            Spacer()
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            Slider(value: $editor.zoom, in: 0.4...4).frame(width: 100).help("Zoom")
            Toggle(isOn: $editor.trying) { Label("Try it", systemImage: "cursorarrow.click") }.toggleStyle(.button).help("Click its buttons and see it move in")
            Button { StudioWindow.shared.export(design) } label: { Image(systemName: "square.and.arrow.up") }.help("Save it as a file to share")
            Button(said ?? "Add to widgets") {
                said = LayoutEditor.shared.add(design.kind) ? "Added" : "No room on this page"
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { said = nil }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }
}

// MARK: - On the left

private struct StudioLayers: View {
    @ObservedObject var editor: StudioEditor
    @State private var renaming: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Add").font(.headline).padding([.horizontal, .top], 12).padding(.bottom, 6)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(Layer.Kind.allCases, id: \.self) { k in
                    Button { editor.add(k) } label: {
                        VStack(spacing: 3) {
                            Image(systemName: k.symbol).font(.system(size: 15)).frame(height: 18)
                            Text(k.title).font(.system(size: 9)).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 6).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            Text("Layers").font(.headline).padding([.horizontal, .top], 12).padding(.bottom, 2)
            // The topmost first, as you see them.
            List(selection: $editor.selected) {
                ForEach(editor.layers.reversed()) { l in row(l).tag(l.id).contextMenu { StudioLayerMenu(editor: editor, layer: l); Button("Rename") { renaming = l.id } } }
                    .onMove { from, to in editor.change { d in var r = Array(d.layers.reversed()); r.move(fromOffsets: from, toOffset: to); d.layers = r.reversed() } }
            }
            .listStyle(.sidebar).scrollContentBackground(.hidden)
        }
    }

    private func row(_ l: Layer) -> some View {
        HStack(spacing: 6) {
            Image(systemName: l.kind.symbol).font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 16)
            if renaming == l.id {
                TextField("Name", text: Binding(get: { l.name }, set: { n in editor.edit(l.id) { $0.name = n } })).textFieldStyle(.plain).onSubmit { renaming = nil }
            } else {
                Text(l.title.hasPrefix("data:") ? l.kind.title : l.title).font(.system(size: 12)).lineLimit(1).foregroundStyle(l.hidden ? .tertiary : .primary)
            }
            Spacer(minLength: 0)
            Button { editor.edit(l.id) { $0.locked.toggle() } } label: { Image(systemName: l.locked ? "lock.fill" : "lock.open").opacity(l.locked ? 1 : 0.3) }.help(l.locked ? "Unlock" : "Lock")
            Button { editor.edit(l.id) { $0.hidden.toggle() } } label: { Image(systemName: l.hidden ? "eye.slash" : "eye").opacity(l.hidden ? 1 : 0.4) }.help(l.hidden ? "Show" : "Hide")
        }
        .font(.system(size: 10)).buttonStyle(.plain)
    }
}

// MARK: - Your designs and the templates

struct StudioHome: View {
    /// Opens a design by its id.
    var open: (String) -> Void
    @ObservedObject private var designs = Designs.shared
    @State private var doomed: Design?

    private let columns = [GridItem(.adaptive(minimum: 210, maximum: 280), spacing: 18)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Your widgets").font(.title2.bold())
                    Spacer()
                    Button("Open a file…") { StudioWindow.shared.importFile() }
                    Button("New widget") { make(Design()) }.buttonStyle(.borderedProminent)
                }
                if designs.all.isEmpty { Text("Nothing here yet. Start from an empty widget, or from one of the templates below.").foregroundStyle(.secondary) }
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(designs.all) { d in
                        DesignCard(design: d, title: d.name) { open(d.id) }
                            .contextMenu {
                                Button("Edit") { open(d.id) }
                                Button("Duplicate") { var c = d; c.name += " copy"; make(c, held: designs.held.contains(d.id)) }
                                Button("Save as a file…") { StudioWindow.shared.export(d) }
                                Divider()
                                Button("Delete…", role: .destructive) { doomed = d }
                            }
                    }
                }
                Text("Templates").font(.title2.bold()).padding(.top, 12)
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(Templates.all) { t in DesignCard(design: t, title: t.name) { make(t) } }
                }
            }
            .padding(22)
        }
        .confirmationDialog("Delete “\(doomed?.name ?? "")”?", isPresented: Binding(get: { doomed != nil }, set: { if !$0 { doomed = nil } })) {
            Button("Move to Trash", role: .destructive) { if let d = doomed { remove(d) } }
        } message: { Text("It also disappears from your pages.") }
    }

    private func make(_ from: Design, held: Bool = false) {
        var d = from
        d.id = UUID().uuidString
        Designs.shared.save(d)
        if held { Designs.shared.hold(d.id) }
        open(d.id)
    }

    private func remove(_ d: Design) {
        ConfigStore.shared.config.pages = ConfigStore.shared.config.pages.map { p in var p = p; p.items.removeAll { $0.kind == d.kind }; return p }
        Designs.shared.delete(d.id)
    }
}

private struct DesignCard: View {
    let design: Design
    let title: String
    let tap: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: tap) {
            VStack(alignment: .leading, spacing: 8) {
                GeometryReader { g in
                    let k = min((g.size.width - 20) / design.size.width, (g.size.height - 20) / design.size.height, 1)
                    DesignFace(design: design, world: DesignWorld(now: Date(), stores: .sample, my: Dictionary(design.settings.map { ($0.name, $0.usual) }, uniquingKeysWith: { a, _ in a })), editing: true)
                        .environment(\.unit, k).environment(\.sample, true).environment(\.colorScheme, .dark)
                        .frame(width: design.size.width * k, height: design.size.height * k)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .allowsHitTesting(false)
                }
                .frame(height: 150)
                .background(LinearGradient(colors: [Color(red: 0.16, green: 0.2, blue: 0.33), Color(red: 0.36, green: 0.27, blue: 0.38)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor, lineWidth: over ? 2 : 0))
                Text(title).font(.system(size: 13, weight: .semibold))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { over = $0 }
    }
}

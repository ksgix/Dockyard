// A widget's choices as a form, drawn from its `WidgetSpec`. Used on the window and in Settings.
import SwiftUI

struct OptionsForm: View {
    let item: BoardItem
    @ObservedObject private var editor = LayoutEditor.shared
    @ObservedObject private var accounts = Accounts.shared

    var body: some View {
        if let spec = item.spec {
            let options = Options(item.options, spec.options + TileLook.options(spec))
            VStack(alignment: .leading, spacing: 14) {
                ForEach(spec.options.filter { visible($0, options) }) { field($0, options) }
                ForEach(spec.services(options).filter { !accounts.isReady($0) }) { s in
                    HStack {
                        Text("\(s.title) isn't connected yet.").font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button("Connect") { SettingsWindowController.shared.show(tab: .accounts, service: s) }
                    }
                }
                let looks = TileLook.options(spec)
                if !spec.options.isEmpty { Divider() }
                ForEach(looks.filter { visible($0, options) }) { field($0, options) }
            }
        }
    }

    private func visible(_ o: WidgetOption, _ all: Options) -> Bool { o.when.map { $0.values.contains(all[$0.id]) } ?? true }

    @ViewBuilder private func field(_ o: WidgetOption, _ all: Options) -> some View {
        let value = Binding(get: { all[o.id] }, set: { editor.set(item.id, o.id, to: $0) })
        VStack(alignment: .leading, spacing: 5) {
            switch o.form {
            case .choice(let values):
                HStack {
                    Text(o.title)
                    Spacer(minLength: 12)
                    Picker(o.title, selection: value) { ForEach(values, id: \.value) { Text($0.title).tag($0.value) } }.labelsHidden().fixedSize()
                }
            case .toggle:
                Toggle(isOn: Binding(get: { value.wrappedValue == "1" }, set: { value.wrappedValue = $0 ? "1" : "0" })) { Text(o.title).frame(maxWidth: .infinity, alignment: .leading) }
                    .toggleStyle(.switch).controlSize(.small)
            case .text(let prompt):
                Text(o.title)
                TextField(o.title, text: value, prompt: Text(prompt)).labelsHidden().textFieldStyle(.roundedBorder)
            case .city:
                Text(o.title)
                CityField(value: value)
            case .day:
                DatePicker(o.title, selection: Binding(get: { Dates.read(value.wrappedValue) ?? Date() }, set: { value.wrappedValue = Dates.minute($0) }))
            case .color:
                HStack {
                    Text(o.title)
                    Spacer()
                    ForEach(TileLook.colors, id: \.self) { hex in
                        Button { value.wrappedValue = hex } label: {
                            Circle().fill(Color(hex: hex) ?? .gray).frame(width: 18, height: 18)
                                .overlay(Circle().strokeBorder(.primary, lineWidth: value.wrappedValue == hex ? 2 : 0).padding(-3))
                        }
                        .buttonStyle(.plain).accessibilityLabel("Colour \(hex)")
                    }
                }
            case .file(let folders):
                HStack {
                    Text(o.title)
                    Spacer()
                    Text(value.wrappedValue.isEmpty ? "None" : (value.wrappedValue as NSString).lastPathComponent).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Button("Choose…") { FilePicker.pick(folders: folders) { value.wrappedValue = $0 } }
                }
            case .apps:
                AppsField(value: value)
            case .percent(let range):
                let now = Double(value.wrappedValue) ?? 100
                HStack {
                    Text(o.title)
                    Spacer()
                    if now != 100 { Button("Reset") { value.wrappedValue = "100" }.buttonStyle(.link) }
                    Text("\(Int(now))%").monospacedDigit().foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    Image(systemName: "textformat.size.smaller").foregroundStyle(.secondary)
                    Slider(value: Binding(get: { now }, set: { value.wrappedValue = String(Int(($0 / 10).rounded() * 10)) }), in: range) { Text(o.title) }
                        .labelsHidden().accessibilityValue("\(Int(now))%")
                    Image(systemName: "textformat.size.larger").foregroundStyle(.secondary)
                }
            }
            if let note = o.note { Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
        .id(item.id + o.id)
    }
}

/// Saved as "Lisbon, Portugal|38.72|-9.13".
struct City: Equatable {
    var label: String, lat: Double, lon: Double
    var name: String { label.components(separatedBy: ",").first ?? label }
    var text: String { "\(label.replacingOccurrences(of: "|", with: " "))|\(lat)|\(lon)" }

    init(label: String, lat: Double, lon: Double) { self.label = label; self.lat = lat; self.lon = lon }
    init?(_ text: String) {
        let p = text.components(separatedBy: "|")
        guard p.count == 3, let lat = Double(p[1]), let lon = Double(p[2]), abs(lat) <= 90, abs(lon) <= 180 else { return nil }
        self.init(label: p[0], lat: lat, lon: lon)
    }
}

private struct CityField: View {
    @Binding var value: String
    @State private var query = ""
    @State private var found: [Weather.Place] = []
    @State private var nothing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField("City", text: $query, prompt: Text(City(value)?.label ?? "The one in Settings")).labelsHidden().textFieldStyle(.roundedBorder).onSubmit(search)
                Button("Search", action: search).disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
                if !value.isEmpty { Button("Clear") { value = "" } }
            }
            ForEach(found.prefix(5)) { p in
                Button(p.label) { value = City(label: p.label, lat: p.latitude, lon: p.longitude).text; found = []; query = "" }.buttonStyle(.link)
            }
            if nothing { Text("No city with that name.").font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func search() {
        Task { found = await Weather.search(query); nothing = found.isEmpty }
    }
}

/// Bundle IDs, separated by commas.
private struct AppsField: View {
    @Binding var value: String
    private var ids: [String] { value.split(separator: ",").map(String.init) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(ids, id: \.self) { id in
                HStack(spacing: 8) {
                    if let i = Apps.icon(id) { Image(nsImage: i).resizable().frame(width: 20, height: 20) }
                    Text(Apps.name(id)).lineLimit(1)
                    Spacer()
                    Button { value = ids.filter { $0 != id }.joined(separator: ",") } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless).accessibilityLabel("Remove \(Apps.name(id))")
                }
            }
            Button("Add an app…") {
                FilePicker.pick(apps: true) { path in
                    guard let id = Bundle(path: path)?.bundleIdentifier, !ids.contains(id) else { return }
                    value = (ids + [id]).joined(separator: ",")
                }
            }
        }
    }
}

/// The open panel, which would otherwise make the widgets go away: it takes the keyboard.
@MainActor
enum FilePicker {
    static func pick(folders: Bool = false, apps: Bool = false, _ done: @escaping (String) -> Void) {
        let p = NSOpenPanel()
        p.canChooseDirectories = folders
        p.canChooseFiles = !folders
        if apps { p.directoryURL = URL(fileURLWithPath: "/Applications"); p.allowedContentTypes = [.application] }
        Board.shared.waiting = true
        // Above the widgets, when they're what asked.
        if Board.shared.isOpen { p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3) }
        NSApp.activate()
        p.begin { answer in
            MainActor.assumeIsolated {
                if answer == .OK, let url = p.url { done(url.path) }
                Board.shared.waitingEnded()
            }
        }
    }
}

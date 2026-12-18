import SwiftUI
import AppKit
import ServiceManagement

enum SettingsTab: String, CaseIterable, Identifiable {
    case general, layout, gallery, studio, accounts
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .layout: "Layout"
        case .gallery: "Gallery"
        case .studio: "Studio"
        case .accounts: "Accounts"
        }
    }
    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .layout: "rectangle.3.group"
        case .gallery: "square.grid.2x2"
        case .studio: "paintbrush.pointed"
        case .accounts: "person.crop.circle"
        }
    }
}

@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?
    private let selection = SettingsSelection()

    func show(tab: SettingsTab? = nil, service: Service? = nil) {
        Board.shared.close()
        if let tab { selection.tab = tab }
        selection.service = service
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(selection: selection)))
            w.title = "Widgets Window Settings"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            w.setContentSize(NSSize(width: 980, height: 640))
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

final class SettingsSelection: ObservableObject {
    @Published var tab: SettingsTab = .general
    /// The account to open in the Accounts tab.
    @Published var service: Service?
}

struct SettingsView: View {
    @ObservedObject var selection: SettingsSelection

    var body: some View {
        NavigationSplitView {
            List(SettingsTab.allCases, selection: Binding(get: { selection.tab }, set: { if let t = $0 { selection.tab = t } })) { t in
                Label(t.title, systemImage: t.symbol).tag(t)
            }
            .navigationSplitViewColumnWidth(min: 150, ideal: 170, max: 220)
        } detail: {
            Group {
                switch selection.tab {
                case .general: GeneralSettings()
                case .layout: LayoutSettings()
                case .gallery: GallerySettings()
                case .studio: StudioHome { StudioWindow.shared.open($0) }
                case .accounts: AccountsSettings(selection: selection)
                }
            }
            .navigationTitle(selection.tab.title)
        }
        .frame(minWidth: 820, minHeight: 520)
    }
}

// MARK: - General

private struct GeneralSettings: View {
    @ObservedObject private var store = ConfigStore.shared
    @ObservedObject private var hotKey = HotKey.shared
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            if Sandbox.isOn {
                Section {
                    Label("Sandbox mode: settings and tokens stay in ~/Library/Application Support/Dockyard-Sandbox. Widgets Window won't touch your Keychain or login items here. Run scripts/reset.sh to wipe it.", systemImage: "shippingbox")
                        .font(.callout)
                }
            }
            Section("Shortcut") {
                LabeledContent("Show and hide the widgets") { ShortcutRecorder() }
                if let problem = hotKey.problem { Text(problem).font(.caption).foregroundStyle(.red) }
                Text("Esc or a click on an empty spot also hides them. ⌘R refreshes them all, ⌘E edits them, and the arrow keys turn pages.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Look") {
                Picker("Widgets appear", selection: $store.config.opening) {
                    Text("Coming into focus").tag("focus")
                    Text("Rising").tag("rise")
                    Text("Popping up").tag("pop")
                    Text("Fading in").tag("fade")
                }
                LabeledContent("Background") { Slider(value: $store.config.dim, in: 0...0.7) { } minimumValueLabel: { Text("Lighter").font(.caption) } maximumValueLabel: { Text("Darker").font(.caption) }.frame(width: 260) }
                LabeledContent("Size") { Slider(value: $store.config.zoom, in: 0.5...1) { } minimumValueLabel: { Text("Smaller").font(.caption) } maximumValueLabel: { Text("Larger").font(.caption) }.frame(width: 260) }
                Toggle("Widgets lean under the pointer", isOn: $store.config.tilt)
            }
            WeatherSection()
            Section("Music") {
                Toggle("Moving covers", isOn: $store.config.movingCovers)
                Text("The cover moves softly with the bass, with light in its own colours behind it. For that, Widgets Window listens to Spotify while the widgets are open and music plays. It only measures the bass, and keeps and sends nothing. If the cover stays still, allow Widgets Window under System Audio Recording.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Open Privacy Settings") { Links.open("x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") }
            }
            Section("Screen time") {
                Stepper("Daily goal: \(store.config.screenTimeGoalHours.formatted()) h", value: $store.config.screenTimeGoalHours, in: 0.5...16, step: 0.5)
                Text("Widgets Window counts the time itself while it runs, because macOS doesn't share its own Screen Time.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Startup") {
                Toggle("Open Widgets Window at login", isOn: Binding(
                    get: { launchAtLogin },
                    set: { on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            loginError = nil
                        } catch {
                            loginError = "Move Widgets Window to /Applications first. (\(error.localizedDescription))"
                        }
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                    }
                ))
                .disabled(Sandbox.isOn)
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
            }
        }
        .formStyle(.grouped)
    }
}

/// Click, then press the new shortcut. Esc keeps the old one.
private struct ShortcutRecorder: View {
    @ObservedObject private var store = ConfigStore.shared
    @State private var monitor: Any?

    var body: some View {
        HStack {
            Button(monitor == nil ? store.config.shortcut.label : "Press a shortcut with ⌘, ⌥ or ⌃") {
                monitor == nil ? record() : stop()
            }
            if store.config.shortcut != .standard, monitor == nil {
                Button("Use \(Shortcut.standard.label)") { set(.standard) }.buttonStyle(.link)
            }
        }
        .onDisappear { stop() }
    }

    private func record() {
        HotKey.shared.unregister()   // so the current shortcut can be pressed again
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stop() } else if let s = Shortcut(event) { set(s) }
            return nil
        }
    }

    private func set(_ shortcut: Shortcut) {
        store.config.shortcut = shortcut
        stop()
        HotKey.shared.register(shortcut)
    }

    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        HotKey.shared.register(store.config.shortcut)
    }
}

// MARK: - Layout

private struct LayoutSettings: View {
    @ObservedObject private var store = ConfigStore.shared
    @ObservedObject private var editor = LayoutEditor.shared
    @State private var sureToReset = false

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Picker("Page", selection: Binding(get: { store.config.page }, set: { editor.go($0) })) {
                        ForEach(editor.pages.indices, id: \.self) { Text(editor.title($0)).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                    Button { editor.addPage() } label: { Image(systemName: "plus") }.help("Add a page")
                    Spacer()
                    Button { editor.arrange() } label: { Label("Nice layout", systemImage: "wand.and.stars") }.disabled(editor.arranging).help("Put the widgets in order. Click again for another way.")
                    Button { editor.undo() } label: { Image(systemName: "arrow.uturn.backward") }.disabled(!editor.canUndo).help("Undo")
                    Button { editor.redo() } label: { Image(systemName: "arrow.uturn.forward") }.disabled(!editor.canRedo).help("Redo")
                    Button("Edit full screen") { Board.shared.openEditing() }
                }
                .padding(12)
                GeometryReader { g in
                    let used = BoardGrid.bounds(editor.items)
                    let layout = BoardLayout(editor.items, whole: (min(BoardGrid.columns, max(14, used.w + 1)), min(BoardGrid.rows, max(8, used.h + 1))))
                    let scale = layout.scale(in: g.size)
                    BoardCanvas(items: editor.items, scale: scale, stores: .sample, editing: true) { $1 }
                        .frame(width: layout.size.width * scale, height: layout.size.height * scale, alignment: .topLeading)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background { Color.clear.contentShape(Rectangle()).onTapGesture { editor.selected = nil } }
                }
                .background(LinearGradient(colors: [Color(red: 0.16, green: 0.2, blue: 0.33), Color(red: 0.36, green: 0.27, blue: 0.38)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .environment(\.colorScheme, .dark)
                .overlay(alignment: .bottom) {
                    if let note = editor.note { Text(note).font(.callout).foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 7).background(.black.opacity(0.7), in: Capsule()).padding(12) }
                }
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let item = editor.item(editor.selected) { widget(item) } else { page }
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(width: 270)
        }
    }

    @ViewBuilder private func widget(_ item: BoardItem) -> some View {
        Label(item.spec?.title ?? "Widget", systemImage: item.spec?.symbol ?? "questionmark").font(.headline)
        if let about = item.spec?.about { Text(about).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        OptionsForm(item: item)
        Divider()
        HStack {
            Button("Duplicate") { editor.duplicate(item.id) }
            Spacer()
            Button("Remove", role: .destructive) { editor.remove(item.id) }
        }
    }

    @ViewBuilder private var page: some View {
        Text(editor.title(store.config.page)).font(.headline)
        TextField("Name", text: Binding(get: { editor.pages[store.config.page].name }, set: { editor.rename(store.config.page, $0) }), prompt: Text("Name this page")).textFieldStyle(.roundedBorder)
        Text("Drag a widget to move it, or its corner to resize it. Click one to see its options. The data in this preview is made up.")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Divider()
        if editor.pages.count > 1 { Button("Remove this page") { editor.removePage(store.config.page) } }
        Button("Go back to the usual widgets…") { sureToReset = true }
            .confirmationDialog("Replace the widgets on this page with the usual ones?", isPresented: $sureToReset) { Button("Replace") { editor.reset() } } message: { Text("You can undo this.") }
    }
}

private struct GallerySettings: View {
    @ObservedObject private var editor = LayoutEditor.shared
    @State private var said: String?

    var body: some View {
        Gallery { s in
            said = editor.add(s.id) ? "\(s.title) is on \(editor.title(editor.page))." : editor.note
            let now = said
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { if said == now { said = nil } }
        }
        .overlay(alignment: .bottom) {
            if let said { Text(said).font(.callout).foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 8).background(.black.opacity(0.8), in: Capsule()).padding(14) }
        }
    }
}

// MARK: - Accounts

private struct AccountsSettings: View {
    @ObservedObject var selection: SettingsSelection
    @ObservedObject private var store = ConfigStore.shared
    @ObservedObject private var tick = TickTickAuth.shared
    @ObservedObject private var gh = Stores.shared.github
    @State private var hasGitHubToken = Keychain.get(.github) != nil
    @State private var githubToken = ""
    @State private var githubMessage: String?
    @State private var tickSecret = Keychain.get(.tickTickSecret) ?? ""
    @State private var tickToken = ""
    @ObservedObject private var polar = PolarAuth.shared
    @State private var polarSecret = Keychain.get(.polarSecret) ?? ""

    var body: some View {
        Form {
            Section("GitHub") {
                TextField("Username", text: $store.config.githubUser, prompt: Text("octocat"))
                    .onSubmit { gh.refresh() }
                Text("Without a token the widget shows this user's public contributions.")
                    .font(.caption).foregroundStyle(.secondary)
                if hasGitHubToken {
                    LabeledContent("Status") {
                        HStack {
                            Text(gh.login.isEmpty ? "Token saved" : "Connected as @\(gh.login)")
                            Spacer()
                            Button("Remove") {
                                Keychain.set(nil, for: .github)
                                hasGitHubToken = false
                                gh.refresh()
                            }
                        }
                    }
                }
                SecureField("Personal access token", text: $githubToken)
                HStack {
                    Button("Save Token") {
                        Keychain.set(githubToken, for: .github)
                        githubToken = ""
                        hasGitHubToken = Keychain.get(.github) != nil
                        gh.refresh()
                    }
                    .disabled(githubToken.isEmpty)
                    Button("Use GitHub CLI Login") {
                        if let t = GitHub.tokenFromGHCLI() {
                            Keychain.set(t, for: .github)
                            githubMessage = "Imported token from gh."
                            hasGitHubToken = true
                            gh.refresh()
                        } else {
                            githubMessage = "Couldn't read a token. Run `gh auth login` first."
                        }
                    }
                    Button("Create Token…") {
                        Links.open("https://github.com/settings/tokens/new?scopes=notifications,read:user&description=Widgets Window")
                    }
                    .buttonStyle(.link)
                }
                if let githubMessage { Text(githubMessage).font(.caption).foregroundStyle(.secondary) }
                Text("Optional: adds private contributions and unread notifications. Needs the notifications and read:user scopes. Stored in your Keychain.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("TickTick") {
                if tick.hasToken {
                    LabeledContent("Status") {
                        HStack {
                            Text("Connected")
                            Spacer()
                            Button("Disconnect") { tick.disconnect() }
                        }
                    }
                }
                HStack {
                    SecureField("API token", text: $tickToken, prompt: Text("tp_…"))
                    Button("Save") {
                        tick.saveToken(tickToken)
                        tickToken = ""
                    }
                    .disabled(tickToken.isEmpty)
                }
                Text("In TickTick, open Settings → Account → API Token and paste the token here. Stored in your Keychain.")
                    .font(.caption).foregroundStyle(.secondary)
                DisclosureGroup("Or connect with a developer app") {
                    TextField("Client ID", text: $store.config.tickTickClientID)
                    SecureField("Client Secret", text: $tickSecret)
                    HStack {
                        Button(tick.connecting ? "Waiting for browser…" : "Connect TickTick") {
                            tick.connect(clientID: store.config.tickTickClientID, clientSecret: tickSecret)
                        }
                        .disabled(store.config.tickTickClientID.isEmpty || tickSecret.isEmpty || tick.connecting)
                        Button("Register an App…") { Links.open("https://developer.ticktick.com/manage") }
                            .buttonStyle(.link)
                    }
                    Text("Register an app at developer.ticktick.com with the redirect URL \(TickTickAuth.redirectURI), then paste its Client ID and Secret here.")
                        .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
                if let e = tick.error { Text(e).font(.caption).foregroundStyle(.red) }
            }

            Section("Polar") {
                if polar.hasToken {
                    LabeledContent("Status") {
                        HStack {
                            Text("Connected")
                            Spacer()
                            Button("Disconnect") { polar.disconnect() }
                        }
                    }
                }
                TextField("Client ID", text: $store.config.polarClientID)
                SecureField("Client Secret", text: $polarSecret)
                HStack {
                    Button(polar.connecting ? "Waiting for browser…" : "Connect Polar") {
                        polar.connect(clientID: store.config.polarClientID, clientSecret: polarSecret)
                    }
                    .disabled(store.config.polarClientID.isEmpty || polarSecret.isEmpty || polar.connecting)
                    Button("Create a Client…") { Links.open("https://admin.polaraccesslink.com") }
                        .buttonStyle(.link)
                }
                Text("Sign in at admin.polaraccesslink.com with your Polar Flow account and create a client with the redirect URL \(PolarAuth.redirectURI). Then paste its Client ID and Secret here. The Secret is stored in your Keychain.")
                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                if let e = polar.error { Text(e).font(.caption).foregroundStyle(.red) }
            }

            ForEach(Service.allCases.filter { !$0.fields.isEmpty }) { ServiceSection(service: $0, open: selection.service == $0) }

            Section("Music and Reminders") {
                Text("These need no account. macOS asks once whether Widgets Window may control your music app, and see your reminders or calendar, the first time a widget needs it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

/// An account's form, drawn from what `Service` says it needs.
private struct ServiceSection: View {
    let service: Service
    @State var open: Bool
    @ObservedObject private var accounts = Accounts.shared
    @ObservedObject private var oauth = OAuth.shared
    @State private var typed: [String: String] = [:]
    @State private var pairing = false
    @State private var said: String?

    var body: some View {
        Section {
            DisclosureGroup(isExpanded: $open) {
                ForEach(service.fields) { f in
                    if service == .healthfile {
                        LabeledContent(f.title) {
                            Text(accounts.value(service, f.id).isEmpty ? f.prompt : (accounts.value(service, f.id) as NSString).lastPathComponent).foregroundStyle(.secondary)
                            Button("Choose…") { FilePicker.pick(folders: true) { accounts.set(service, f.id, $0) } }
                        }
                    } else if f.secret {
                        SecureField(f.title, text: binding(f), prompt: Text(accounts.value(service, f.id).isEmpty ? f.prompt : "Saved"))
                    } else {
                        TextField(f.title, text: binding(f), prompt: Text(f.prompt))
                    }
                }
                HStack {
                    if service != .healthfile { Button("Save", action: save).disabled(typed.isEmpty) }
                    if service.oauth != nil {
                        Button(oauth.connecting == service ? "Waiting for browser…" : "Connect \(service.title)") { save(); oauth.connect(service) }.disabled(oauth.connecting != nil)
                    }
                    if service == .hue {
                        Button(pairing ? "Pairing…" : "Pair") {
                            save()
                            pairing = true
                            Task { said = await HueFeed.pair(); pairing = false }
                        }
                        .disabled(pairing || accounts.value(.hue, "url").isEmpty && typed["url"] == nil)
                    }
                    if let l = service.link { Button(l.title) { Links.open(l.url) }.buttonStyle(.link) }
                    Spacer()
                    if accounts.isReady(service) { Button("Remove") { typed = [:]; accounts.remove(service) } }
                }
                if let e = oauth.errors[service] ?? said { Text(e).font(.caption).foregroundStyle(.red) }
                Text(service.help).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            } label: {
                HStack {
                    Label { VStack(alignment: .leading, spacing: 1) { Text(service.title); Text(service.what).font(.caption).foregroundStyle(.secondary) } } icon: { Image(systemName: service.symbol) }
                    Spacer()
                    if accounts.isReady(service) { Label("Ready", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green) }
                }
                .contentShape(Rectangle()).onTapGesture { withAnimation { open.toggle() } }
            }
        }
    }

    /// What's typed, or what was saved when that's not a secret.
    private func binding(_ f: Service.Field) -> Binding<String> {
        Binding(get: { typed[f.id] ?? (f.secret ? "" : accounts.value(service, f.id)) }, set: { typed[f.id] = $0 })
    }

    private func save() {
        for (k, v) in typed { accounts.set(service, k, v) }
        typed = [:]
    }
}

// MARK: - Weather

private struct WeatherSection: View {
    @ObservedObject private var store = ConfigStore.shared
    @State private var query = ""
    @State private var results: [Weather.Place] = []
    @State private var searching = false

    var body: some View {
            Section("Weather") {
                LabeledContent("City", value: store.config.weatherCity.isEmpty ? "Your time zone's city" : store.config.weatherCity)
                HStack {
                    TextField("Search for a city", text: $query).onSubmit(search)
                    Button("Search", action: search).disabled(query.isEmpty || searching)
                }
                ForEach(results) { place in
                    Button {
                        store.config.weatherCity = place.label
                        store.config.weatherLat = place.latitude
                        store.config.weatherLon = place.longitude
                        results = []
                        query = ""
                        Stores.shared.weather.refresh()
                    } label: {
                        Text(place.label).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Picker("Temperature", selection: $store.config.useFahrenheit) {
                    Text("Celsius").tag(false)
                    Text("Fahrenheit").tag(true)
                }
                .onChange(of: store.config.useFahrenheit) { _, _ in Stores.shared.weather.refresh() }
                Text("Weather data from Open-Meteo.com.").font(.caption).foregroundStyle(.secondary)
            }
    }

    private func search() {
        searching = true
        Task {
            results = await Weather.search(query)
            searching = false
        }
    }
}

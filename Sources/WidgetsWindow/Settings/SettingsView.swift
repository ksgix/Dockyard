import SwiftUI
import AppKit
import ServiceManagement

enum SettingsTab: String, CaseIterable, Identifiable {
    case general, widgets, accounts, weather
    var id: String { rawValue }
}

@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?
    private let selection = SettingsSelection()

    func show(tab: SettingsTab? = nil) {
        Board.shared.close()
        if let tab { selection.tab = tab }
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(selection: selection)))
            w.title = "Widgets Window Settings"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            w.setContentSize(NSSize(width: 680, height: 540))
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
}

struct SettingsView: View {
    @ObservedObject var selection: SettingsSelection

    var body: some View {
        TabView(selection: $selection.tab) {
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }.tag(SettingsTab.general)
            WidgetsSettings().tabItem { Label("Widgets", systemImage: "square.stack.3d.up") }.tag(SettingsTab.widgets)
            AccountsSettings().tabItem { Label("Accounts", systemImage: "person.crop.circle") }.tag(SettingsTab.accounts)
            WeatherSettings().tabItem { Label("Weather", systemImage: "cloud.sun") }.tag(SettingsTab.weather)
        }
        .padding()
        .frame(minWidth: 620, minHeight: 480)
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
                Text("Esc or a click on an empty spot also hides them. ⌘R refreshes them all.").font(.caption).foregroundStyle(.secondary)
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

// MARK: - Widgets

private struct WidgetsSettings: View {
    @ObservedObject private var store = ConfigStore.shared

    var body: some View {
        Form {
            Section {
                List {
                    ForEach($store.config.board) { $w in
                        Toggle(isOn: $w.enabled) { Label(w.kind.title, systemImage: w.kind.symbol) }
                    }
                    .onMove { store.config.board.move(fromOffsets: $0, toOffset: $1) }
                }
                .frame(minHeight: 270)
            } footer: {
                HStack(alignment: .firstTextBaseline) {
                    Text("Drag to reorder. Each widget goes into the first free spot it fits, from the top left.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Reset") { store.config.board = Config().board }
                        .disabled(store.config.board == Config().board)
                }
            }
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
        }
        .formStyle(.grouped)
    }
}

// MARK: - Accounts

private struct AccountsSettings: View {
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
                TextField("Username", text: $store.config.githubUser, prompt: Text("ksgix"))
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

            Section("Now Playing & Reminders") {
                Text("Now Playing follows Spotify; macOS asks once for permission to control it. Reminders asks for access the first time you open the widgets.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Weather

private struct WeatherSettings: View {
    @ObservedObject private var store = ConfigStore.shared
    @State private var query = ""
    @State private var results: [Weather.Place] = []
    @State private var searching = false

    var body: some View {
        Form {
            Section("Location") {
                LabeledContent("Current", value: store.config.weatherCity.isEmpty ? "Your time zone's city" : store.config.weatherCity)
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
            }
            Section("Units") {
                Picker("Temperature", selection: $store.config.useFahrenheit) {
                    Text("Celsius").tag(false)
                    Text("Fahrenheit").tag(true)
                }
                .onChange(of: store.config.useFahrenheit) { _, _ in Stores.shared.weather.refresh() }
            }
            Text("Weather data from Open-Meteo.com.").font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }

    private func search() {
        searching = true
        Task {
            results = await Weather.search(query)
            searching = false
        }
    }
}

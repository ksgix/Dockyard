// The accounts some widgets need. Each one says what to fill in and where to get it, and the
// Accounts tab draws its form from that.
import AppKit
import SwiftUI

enum Service: String, CaseIterable, Identifiable, Codable {
    case github, ticktick, todoist, linear, asana, clickup
    case polar, strava, intervals, oura, whoop, healthfile
    case lastfm, listenbrainz
    case wakatime, twelvedata, steam, homeassistant
    var id: String { rawValue }

    struct Field: Identifiable {
        let id: String, title: String
        var prompt = ""
        /// Kept in the Keychain. The rest goes into the settings file.
        var secret = true
    }

    var title: String {
        switch self {
        case .github: "GitHub"
        case .ticktick: "TickTick"
        case .todoist: "Todoist"
        case .linear: "Linear"
        case .asana: "Asana"
        case .clickup: "ClickUp"
        case .polar: "Polar"
        case .strava: "Strava"
        case .intervals: "Garmin and others"
        case .oura: "Oura"
        case .whoop: "WHOOP"
        case .healthfile: "Apple Health"
        case .lastfm: "Last.fm"
        case .listenbrainz: "ListenBrainz"
        case .wakatime: "WakaTime"
        case .twelvedata: "Twelve Data"
        case .steam: "Steam"
        case .homeassistant: "Home Assistant"
        }
    }

    var symbol: String {
        switch self {
        case .github: "chevron.left.forwardslash.chevron.right"
        case .ticktick, .todoist, .asana, .clickup: "checklist"
        case .linear: "line.diagonal"
        case .polar, .intervals: "applewatch"
        case .strava: "figure.run"
        case .oura: "circle.circle"
        case .whoop: "waveform.path.ecg"
        case .healthfile: "heart.fill"
        case .lastfm, .listenbrainz: "music.note"
        case .wakatime: "keyboard"
        case .twelvedata: "chart.line.uptrend.xyaxis"
        case .steam: "gamecontroller"
        case .homeassistant: "house"
        }
    }

    var what: String {
        switch self {
        case .github: "Contributions, pull requests, issues and notifications"
        case .ticktick: "Tasks and habits"
        case .todoist, .asana, .clickup: "Tasks"
        case .linear: "Issues assigned to you"
        case .polar, .oura, .whoop: "Sleep, recovery, heart rate and workouts"
        case .strava: "Workouts"
        case .intervals: "Garmin, Suunto, COROS, Wahoo and more, through Intervals.icu"
        case .healthfile: "A file your iPhone saves to iCloud Drive"
        case .lastfm, .listenbrainz: "What you're listening to, from any player"
        case .wakatime: "Coding time"
        case .twelvedata: "Share prices"
        case .steam: "Games you play"
        case .homeassistant: "Your home's sensors and lights"
        }
    }

    /// GitHub, TickTick and Polar have forms of their own.
    var fields: [Field] {
        switch self {
        case .github, .ticktick, .polar: []
        case .todoist: [Field(id: "token", title: "API token")]
        case .linear: [Field(id: "token", title: "Personal API key", prompt: "lin_api_…")]
        case .asana: [Field(id: "token", title: "Personal access token")]
        case .clickup: [Field(id: "token", title: "Personal API token", prompt: "pk_…")]
        case .strava, .oura, .whoop: [Field(id: "client", title: "Client ID", secret: false), Field(id: "secret", title: "Client Secret")]
        case .intervals: [Field(id: "token", title: "API key")]
        case .healthfile: [Field(id: "path", title: "File or folder", prompt: "Choose the folder with the exports", secret: false)]
        case .lastfm: [Field(id: "user", title: "User name", secret: false), Field(id: "token", title: "API key")]
        case .listenbrainz: [Field(id: "user", title: "User name", secret: false)]
        case .wakatime: [Field(id: "token", title: "Secret API key", prompt: "waka_…")]
        case .twelvedata: [Field(id: "token", title: "API key")]
        case .steam: [Field(id: "user", title: "Steam ID (17 digits)", prompt: "7656119…", secret: false), Field(id: "token", title: "Web API key")]
        case .homeassistant: [Field(id: "url", title: "Address", prompt: "http://homeassistant.local:8123", secret: false), Field(id: "token", title: "Long-lived access token")]
        }
    }

    /// How to get what the form asks for.
    var help: String {
        switch self {
        case .github, .ticktick, .polar: ""
        case .todoist: "In Todoist, open Settings → Integrations → Developer and copy the API token."
        case .linear: "In Linear, open Settings → Security & access and create a personal API key. Reading is enough."
        case .asana: "In Asana's developer console, create a personal access token."
        case .clickup: "In ClickUp, open Settings → Apps and generate a personal API token."
        case .strava: "Create an API application on Strava's website and put localhost as the Authorization Callback Domain. Since June 2026 Strava asks for a paid subscription for this."
        case .intervals: "Garmin gives no data to personal apps, but Intervals.icu can: it's free, and you connect your Garmin, Suunto, COROS, Wahoo or other account there once. Then create an API key at the bottom of its settings."
        case .oura: "Create an application in Oura's developer portal with the redirect URL \(OAuth.redirect)"
        case .whoop: "Create an app in WHOOP's developer dashboard with the redirect URL \(OAuth.redirect) and switch on every read scope."
        case .healthfile: "Apple Health isn't on the Mac. Let the iPhone app Health Auto Export save JSON to iCloud Drive once a day, and choose that folder here. Nothing leaves your Mac."
        case .lastfm: "Works with Tidal, Deezer, YouTube Music and everything else that scrobbles. Create an API account to get a key."
        case .listenbrainz: "No key needed. Your listens are public there."
        case .wakatime: "Copy the secret key from your WakaTime settings."
        case .twelvedata: "The free plan gives a key with 800 requests a day, which is plenty."
        case .steam: "Get a key with any domain name, and set your game details to public in Steam's privacy settings."
        case .homeassistant: "In Home Assistant, open your profile → Security and create a long-lived access token."
        }
    }

    var link: (title: String, url: String)? {
        switch self {
        case .todoist: ("Open Todoist", "https://app.todoist.com/app/settings/integrations/developer")
        case .linear: ("Open Linear", "https://linear.app/settings/account/security")
        case .asana: ("Open Asana", "https://app.asana.com/0/my-apps")
        case .clickup: ("Open ClickUp", "https://app.clickup.com/settings/apps")
        case .strava: ("Open Strava", "https://www.strava.com/settings/api")
        case .intervals: ("Open Intervals.icu", "https://intervals.icu/settings")
        case .oura: ("Open Oura", "https://cloud.ouraring.com/oauth/applications")
        case .whoop: ("Open WHOOP", "https://developer-dashboard.whoop.com")
        case .healthfile: ("See Health Auto Export", "https://www.healthyapps.dev")
        case .lastfm: ("Open Last.fm", "https://www.last.fm/api/account/create")
        case .listenbrainz: ("Open ListenBrainz", "https://listenbrainz.org")
        case .wakatime: ("Open WakaTime", "https://wakatime.com/settings/account")
        case .twelvedata: ("Open Twelve Data", "https://twelvedata.com/account/api-keys")
        case .steam: ("Open Steam", "https://steamcommunity.com/dev/apikey")
        case .github, .ticktick, .polar, .homeassistant: nil
        }
    }

    var oauth: OAuth.Site? {
        switch self {
        case .strava: .init(authorize: "https://www.strava.com/oauth/authorize", token: "https://www.strava.com/oauth/token",
                            scope: "read,activity:read_all", extra: ["approval_prompt": "auto"])
        case .oura: .init(authorize: "https://cloud.ouraring.com/oauth/authorize", token: "https://api.ouraring.com/oauth/token",
                          scope: "daily heartrate workout personal")
        case .whoop: .init(authorize: "https://api.prod.whoop.com/oauth/oauth2/auth", token: "https://api.prod.whoop.com/oauth/oauth2/token",
                           scope: "offline read:recovery read:cycles read:sleep read:workout")
        default: nil
        }
    }
}

/// What's filled in for each account. Secrets are in the Keychain.
@MainActor
final class Accounts: ObservableObject {
    static let shared = Accounts()
    @Published private var changes = 0

    func value(_ s: Service, _ field: String) -> String {
        if s.fields.first(where: { $0.id == field })?.secret == false { return ConfigStore.shared.config.accounts["\(s.rawValue).\(field)"] ?? "" }
        return Keychain.get(.init("\(s.rawValue).\(field)")) ?? ""
    }

    func set(_ s: Service, _ field: String, _ value: String) {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.fields.first(where: { $0.id == field })?.secret == false {
            ConfigStore.shared.config.accounts["\(s.rawValue).\(field)"] = v.isEmpty ? nil : v
        } else {
            Keychain.set(v, for: .init("\(s.rawValue).\(field)"))
        }
        changed()
    }

    func isReady(_ s: Service) -> Bool {
        switch s {
        case .github: Keychain.get(.github) != nil || !ConfigStore.shared.config.githubUser.isEmpty
        case .ticktick: TickTickAuth.shared.hasToken
        case .polar: PolarAuth.shared.hasToken
        default: s.oauth != nil ? Keychain.get(.init("\(s.rawValue).oauth")) != nil : s.fields.allSatisfy { !value(s, $0.id).isEmpty }
        }
    }

    func remove(_ s: Service) {
        for f in s.fields where f.secret || s.oauth == nil { set(s, f.id, "") }
        Keychain.set(nil, for: .init("\(s.rawValue).oauth"))
        changed()
    }

    func changed() {
        changes += 1
        Stores.shared.feeds.forgetAll()
    }

    /// A field's value, or the problem to show when the account isn't set up.
    func need(_ s: Service, _ field: String = "token") throws -> String {
        let v = value(s, field)
        guard !v.isEmpty else { throw Problem.connect(s, s == .healthfile ? "Choose where your iPhone saves your health data." : "Connect \(s.title) to see this.") }
        return v
    }
}

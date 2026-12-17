// The accounts some widgets need. Each one says what to fill in and where to get it, and the
// Accounts tab draws its form from that.
import AppKit
import SwiftUI

enum Service: String, CaseIterable, Identifiable, Codable {
    case github, ticktick, todoist, linear, asana, clickup
    case polar, strava, intervals, oura, whoop, healthfile
    case lastfm, listenbrainz
    case wakatime, twelvedata, steam, homeassistant
    case notion, jira, gitlab, slack, toggl, vercel, sentry, plausible
    case withings, twitch, plex, jellyfin, readwise, hue
    case trading212, ibkr, capital, alpaca, coinbase, kraken, binance, bybit
    var id: String { rawValue }

    struct Field: Identifiable {
        let id: String, title: String
        var prompt = ""
        /// Kept in the Keychain. The rest goes into the settings file.
        var secret = true
        /// Used when nothing is filled in.
        var usual = ""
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
        case .notion: "Notion"
        case .jira: "Jira"
        case .gitlab: "GitLab"
        case .slack: "Slack"
        case .toggl: "Toggl Track"
        case .vercel: "Vercel"
        case .sentry: "Sentry"
        case .plausible: "Plausible"
        case .withings: "Withings"
        case .twitch: "Twitch"
        case .plex: "Plex"
        case .jellyfin: "Jellyfin"
        case .readwise: "Readwise"
        case .hue: "Philips Hue"
        case .trading212: "Trading 212"
        case .alpaca: "Alpaca"
        case .ibkr: "Interactive Brokers"
        case .capital: "Capital.com"
        case .coinbase: "Coinbase"
        case .kraken: "Kraken"
        case .binance: "Binance"
        case .bybit: "Bybit"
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
        case .notion: "doc.richtext"
        case .jira: "square.stack.3d.up"
        case .gitlab: "chevron.left.forwardslash.chevron.right"
        case .slack: "number"
        case .toggl: "stopwatch"
        case .vercel: "triangle.fill"
        case .sentry: "ant"
        case .plausible: "chart.bar.xaxis"
        case .withings: "scalemass"
        case .twitch: "play.tv"
        case .plex: "play.rectangle.on.rectangle"
        case .jellyfin: "play.rectangle.on.rectangle"
        case .readwise: "quote.opening"
        case .hue: "lightbulb"
        case .trading212: "chart.pie"
        case .alpaca: "chart.pie"
        case .ibkr: "chart.pie"
        case .capital: "chart.pie"
        case .coinbase: "chart.pie"
        case .kraken: "chart.pie"
        case .binance: "chart.pie"
        case .bybit: "chart.pie"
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
        case .notion: "Tasks from a database"
        case .jira: "Issues assigned to you"
        case .gitlab: "Issues, reviews and pipelines"
        case .slack: "Messages that mention you"
        case .toggl: "Tracked time"
        case .vercel: "Deployments"
        case .sentry: "Errors nobody has fixed yet"
        case .plausible: "Visitors on your website"
        case .withings: "Weight, sleep, steps and workouts"
        case .twitch: "Who is live"
        case .plex: "What you're in the middle of"
        case .jellyfin: "What you're in the middle of"
        case .readwise: "Your highlights"
        case .hue: "Your lights"
        case .trading212: "Your Invest or ISA account"
        case .alpaca: "Your account, real or paper"
        case .ibkr: "Your account at the last close"
        case .capital: "Your balance and open trades"
        case .coinbase: "Your coins"
        case .kraken: "Your coins"
        case .binance: "Your coins"
        case .bybit: "Your coins"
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
        case .notion: [Field(id: "token", title: "Integration secret", prompt: "ntn_…"), Field(id: "page", title: "Link to the database", prompt: "https://www.notion.so/…", secret: false)]
        case .jira: [Field(id: "url", title: "Address", prompt: "https://yourteam.atlassian.net", secret: false), Field(id: "user", title: "Email", secret: false), Field(id: "token", title: "API token")]
        case .gitlab: [Field(id: "url", title: "Address", prompt: "https://gitlab.com", secret: false, usual: "https://gitlab.com"), Field(id: "token", title: "Personal access token", prompt: "glpat-…")]
        case .slack: [Field(id: "token", title: "User OAuth token", prompt: "xoxp-…")]
        case .toggl: [Field(id: "token", title: "API token")]
        case .vercel: [Field(id: "token", title: "Access token")]
        case .sentry: [Field(id: "org", title: "Organisation", prompt: "The name in your Sentry address", secret: false), Field(id: "token", title: "Personal token")]
        case .plausible: [Field(id: "url", title: "Address", prompt: "https://plausible.io", secret: false, usual: "https://plausible.io"), Field(id: "site", title: "Website", prompt: "example.com", secret: false), Field(id: "token", title: "Stats API key")]
        case .withings: [Field(id: "client", title: "Client ID", secret: false), Field(id: "secret", title: "Client Secret")]
        case .twitch: [Field(id: "client", title: "Client ID", secret: false), Field(id: "secret", title: "Client Secret")]
        case .plex: [Field(id: "url", title: "Address", prompt: "http://localhost:32400", secret: false, usual: "http://localhost:32400"), Field(id: "token", title: "X-Plex-Token")]
        case .jellyfin: [Field(id: "url", title: "Address", prompt: "http://localhost:8096", secret: false, usual: "http://localhost:8096"), Field(id: "user", title: "User name", secret: false), Field(id: "token", title: "API key")]
        case .readwise: [Field(id: "token", title: "Access token")]
        case .hue: [Field(id: "url", title: "Bridge address", prompt: "192.168.1.20", secret: false), Field(id: "token", title: "Key")]
        case .trading212: [Field(id: "key", title: "API key"), Field(id: "token", title: "API secret")]
        case .alpaca: [Field(id: "key", title: "Key ID", prompt: "AK… or PK…"), Field(id: "token", title: "Secret key")]
        case .ibkr: [Field(id: "query", title: "Flex query ID", secret: false), Field(id: "token", title: "Flex token")]
        case .capital: [Field(id: "login", title: "Email", secret: false), Field(id: "key", title: "API key"), Field(id: "token", title: "The key's custom password")]
        case .coinbase: [Field(id: "key", title: "Key name", prompt: "organizations/…/apiKeys/…"), Field(id: "token", title: "Private key")]
        case .kraken: [Field(id: "key", title: "API key"), Field(id: "token", title: "Private key")]
        case .binance: [Field(id: "key", title: "API key"), Field(id: "token", title: "Secret key")]
        case .bybit: [Field(id: "key", title: "API key"), Field(id: "token", title: "API secret")]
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
        case .notion: "Create an internal integration at Notion, copy its secret, then open your task database, choose ••• → Connections and add the integration. Paste the database's link here."
        case .jira: "Create an API token in your Atlassian account. The address is the one you open Jira with."
        case .gitlab: "Create a personal access token with the read_api scope. It can read, but not change anything."
        case .slack: "Create an app for your workspace at Slack, add the user token scope search:read, install it, and copy the User OAuth Token. Your workspace may have to approve it."
        case .toggl: "At the bottom of your Toggl Track profile page, reveal the API token and copy it."
        case .vercel: "Create an access token in your account settings. Vercel's tokens can also change things, so give it an end date and the smallest scope."
        case .sentry: "Create a personal token that may read issues and events."
        case .plausible: "Create a Stats API key in Plausible's settings. Your own server works too."
        case .withings: "Create a Public API application in Withings' developer portal with the callback URL \(OAuth.redirect)"
        case .twitch: "Register an application in Twitch's developer console. Any name works, with https://localhost as the redirect URL. It can only see what's public."
        case .plex: "Plex explains on its support site how to find your token."
        case .jellyfin: "In Jellyfin, open Dashboard → API Keys and create one."
        case .readwise: "Copy the access token from Readwise."
        case .hue: "The address is in the Hue app, under the bridge's settings. Save it, press the round button on the bridge, and click Pair within half a minute."
        case .trading212: "In Trading 212, open Settings → API and generate a key that may only read account data and the portfolio. Widgets Window never places an order."
        case .alpaca: "Create API keys on Alpaca's dashboard. Keys that start with PK belong to the paper account. Widgets Window only reads."
        case .ibkr: "In the Client Portal, open Performance & Reports → Flex Queries. Create an Activity query in XML with Open Positions and Net Asset Value in Base, then switch on the Flex Web Service for a token. These reports can't trade."
        case .capital: "In Capital.com, switch on two-factor sign-in, then open Settings → API integrations and generate a key. Fill in the custom password you give that key, not the one you sign in with. Capital.com has no read-only keys, so whoever has this one could also trade with it. Widgets Window only reads, and keeps the key in your Keychain. You can pause the key in Capital.com at any time. The same key reads your demo account: switch between Live and Demo on the portfolio widget."
        case .coinbase: "Create a Secret API key with only the View permission, and paste both parts."
        case .kraken: "Create an API key with only the Query Funds permission."
        case .binance: "Create an HMAC API key and leave only Enable Reading switched on."
        case .bybit: "Create an API key and choose Read-Only."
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
        case .notion: ("Open Notion", "https://www.notion.so/profile/integrations")
        case .jira: ("Open Atlassian", "https://id.atlassian.com/manage-profile/security/api-tokens")
        case .gitlab: ("Open GitLab", "https://gitlab.com/-/user_settings/personal_access_tokens")
        case .slack: ("Open Slack", "https://api.slack.com/apps")
        case .toggl: ("Open Toggl Track", "https://track.toggl.com/profile")
        case .vercel: ("Open Vercel", "https://vercel.com/account/settings/tokens")
        case .sentry: ("Open Sentry", "https://sentry.io/settings/account/api/auth-tokens/")
        case .plausible: ("Open Plausible", "https://plausible.io/settings/api-keys")
        case .withings: ("Open Withings", "https://developer.withings.com/dashboard/")
        case .twitch: ("Open Twitch", "https://dev.twitch.tv/console/apps")
        case .plex: ("See how", "https://support.plex.tv/articles/204059436-finding-an-authentication-token-x-plex-token/")
        case .jellyfin: nil
        case .readwise: ("Open Readwise", "https://readwise.io/access_token")
        case .hue: nil
        case .trading212: ("See how", "https://helpcentre.trading212.com/hc/en-us/articles/14584770928157-Trading-212-API-key")
        case .alpaca: ("Open Alpaca", "https://app.alpaca.markets")
        case .capital: ("Open Capital.com", "https://capital.com/trading/platform")
        case .ibkr: ("Open Interactive Brokers", "https://www.interactivebrokers.com/sso/resolver?action=RM_FLEX_QUERIES")
        case .coinbase: ("Open Coinbase", "https://portal.cdp.coinbase.com/access/api")
        case .kraken: ("Open Kraken", "https://pro.kraken.com/app/settings/api")
        case .binance: ("Open Binance", "https://www.binance.com/en/my/settings/api-management")
        case .bybit: ("Open Bybit", "https://www.bybit.com/app/user/api-management")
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
        case .withings: .init(authorize: "https://account.withings.com/oauth2_user/authorize2", token: "https://wbsapi.withings.net/v2/oauth2",
                              scope: "user.info,user.metrics,user.activity", ask: ["action": "requesttoken"])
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
        if let f = s.fields.first(where: { $0.id == field }), !f.secret { return ConfigStore.shared.config.accounts["\(s.rawValue).\(field)"] ?? f.usual }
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

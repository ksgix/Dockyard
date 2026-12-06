// The cards in the bar, drawn after the reference design: big numbers, quiet grey
// labels, rounded dark cards. Each card has a mini window (its *Detail view) that
// opens on hover or click.
import AppKit
import SwiftUI

/// Owns every card's data and ticks only the cards that are in the bar.
@MainActor
final class Cards: ObservableObject {
    static let shared = Cards()

    let nowPlaying = NowPlaying()
    let weather = Weather()
    let github = GitHub()
    let habits = Habits()
    let reminders = RemindersStore()
    let screenTime = ScreenTime()
    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            Task { @MainActor in Cards.shared.tick() }
        }
    }

    private func tick() {
        let store = ConfigStore.shared
        if store.isEnabled(.nowplaying) { nowPlaying.tick() }
        if store.isEnabled(.weather) { weather.tick() }
        if store.isEnabled(.github) { github.tick() }
        if store.isEnabled(.habits) { habits.tick() }
        if store.isEnabled(.reminders) { reminders.tick() }
        if store.isEnabled(.screentime) { screenTime.tick() }
    }

    /// Re-fetches everything, e.g. after a setting changed.
    func refresh(_ kind: WidgetKind? = nil) {
        if kind == nil || kind == .weather { weather.refresh() }
        if kind == nil || kind == .github { github.refresh() }
        if kind == nil || kind == .habits { habits.refresh() }
        if kind == nil || kind == .reminders { reminders.refresh() }
        if kind == nil || kind == .nowplaying { nowPlaying.poll() }
    }
}

/// The card face for a kind, at card height h.
struct CardFace: View {
    let kind: WidgetKind
    let h: CGFloat
    private var cards: Cards { .shared }

    var body: some View {
        Group {
            switch kind {
            case .clock: ClockCard(h: h)
            case .weather: WeatherCard(w: cards.weather, h: h)
            case .folder: FolderCard(h: h)
            case .habits: HabitsCard(model: cards.habits, h: h)
            case .nowplaying: NowPlayingCard(np: cards.nowPlaying, h: h)
            case .github: GitHubCard(gh: cards.github, h: h)
            case .reminders: RemindersCard(r: cards.reminders, h: h)
            case .screentime: ScreenTimeCard(st: cards.screenTime, h: h)
            }
        }
        .frame(width: (h * kind.aspect).rounded(), height: h)
        .background(CardBackground(h: h))
        .clipShape(RoundedRectangle(cornerRadius: CardStyle.radius(h), style: .continuous))
        .environment(\.colorScheme, .dark)
    }
}

/// The mini window for a kind.
struct CardDetail: View {
    let kind: WidgetKind
    private var cards: Cards { .shared }

    var body: some View {
        switch kind {
        case .clock: ClockDetail()
        case .weather: WeatherDetail(w: cards.weather)
        case .folder: FolderDetail()
        case .habits: HabitsDetail(h: cards.habits)
        case .nowplaying: NowPlayingDetail(np: cards.nowPlaying)
        case .github: GitHubDetail(gh: cards.github)
        case .reminders: RemindersDetail(r: cards.reminders)
        case .screentime: ScreenTimeDetail(st: cards.screenTime)
        }
    }
}

// MARK: - Clock

struct ClockCard: View {
    let h: CGFloat
    var body: some View {
        TimelineView(.everyMinute) { ctx in
            VStack(spacing: h * 0.03) {
                Text(ctx.date, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                    .font(.system(size: h * 0.33, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(.white)
                Text(ctx.date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                    .font(.system(size: h * 0.135, weight: .medium))
                    .foregroundStyle(CardStyle.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, h * 0.08)
        }
    }
}

struct ClockDetail: View {
    var body: some View {
        DetailCard(title: Date().formatted(.dateTime.weekday(.wide).month(.wide).day()),
                   action: ("Open Calendar", { Apps.open("com.apple.iCal") })) {
            MonthView()
        }
    }
}

// MARK: - Weather

/// Today on the left over the live sky, then the next three days.
struct WeatherCard: View {
    @ObservedObject var w: Weather
    let h: CGFloat
    @Environment(\.cardsLively) private var lively

    var body: some View {
        HStack(spacing: 0) {
            today
                .frame(width: h * 0.92)
            HStack(spacing: 0) {
                ForEach(w.days.dropFirst().prefix(3)) { d in
                    VStack(spacing: h * 0.06) {
                        Text(d.date.formatted(.dateTime.weekday(.abbreviated)))
                            .font(.system(size: h * 0.12, weight: .medium)).foregroundStyle(CardStyle.secondary)
                        Image(systemName: d.sky.symbol(isDay: true)).symbolRenderingMode(.multicolor)
                            .font(.system(size: h * 0.19)).frame(height: h * 0.22)
                        Text("\(Int(d.high.rounded()))°")
                            .font(.system(size: h * 0.14, weight: .semibold)).foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity)
                }
                if w.days.count < 2 {
                    Text(w.error ?? "Loading…").font(.system(size: h * 0.12)).foregroundStyle(CardStyle.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.trailing, h * 0.06)
        }
    }

    private var today: some View {
        ZStack(alignment: .bottomLeading) {
            // The sky fades into the card, so rain, sun or stars play behind today's number.
            SkyScene(sky: w.sky, isDay: w.isDay, sunX: 0.74, fps: lively ? 20 : SkyScene.idleFPS(w.sky))
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.55), .init(color: .clear, location: 1)],
                                     startPoint: .leading, endPoint: .trailing))
                .opacity(0.9)
            LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 0) {
                Text(w.temp.map { "\(Int($0.rounded()))°" } ?? "--")
                    .font(.system(size: h * 0.34, weight: .semibold)).monospacedDigit()
                Text("Today")
                    .font(.system(size: h * 0.13, weight: .medium)).opacity(0.75)
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
            .padding(.leading, h * 0.14)
            .padding(.bottom, h * 0.13)
        }
    }
}

// MARK: - App folder

struct FolderCard: View {
    let h: CGFloat
    @ObservedObject private var store = ConfigStore.shared

    var body: some View {
        let apps = Array(Folder.apps.prefix(4))
        let pad = h * 0.13, gap = h * 0.07
        let cell = (h - 2 * pad - gap) / 2
        LazyVGrid(columns: [GridItem(.fixed(cell), spacing: gap), GridItem(.fixed(cell), spacing: gap)], spacing: gap) {
            ForEach(apps, id: \.self) { id in
                Button { Apps.open(id) } label: {
                    if let icon = Apps.icon(id) {
                        Image(nsImage: icon).resizable().interpolation(.high).frame(width: cell, height: cell)
                    }
                }
                .buttonStyle(.plain)
                .help(Apps.name(id))
            }
        }
        .frame(width: h, height: h)
    }
}

// MARK: - Rings (habits, screen time)

/// A big number in a progress ring, like the reference's "57" card.
struct RingCard: View {
    let progress: Double
    let value: String
    let caption: String
    let color: Color
    let h: CGFloat

    var body: some View {
        let line = h * 0.085
        ZStack {
            Circle().stroke(Color.white.opacity(0.1), lineWidth: line)
            Circle().trim(from: 0, to: min(1, progress))
                .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(progress > 0.005 ? 1 : 0)   // no lone dot at zero
                .animation(.easeOut(duration: 0.6), value: progress)
            VStack(spacing: 0) {
                Text(value).font(.system(size: h * 0.25, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                    .minimumScaleFactor(0.5)
                Text(caption).font(.system(size: h * 0.095, weight: .medium)).foregroundStyle(CardStyle.secondary)
            }
            .lineLimit(1)
            .padding(.horizontal, line * 1.6)
        }
        .padding(h * 0.14)
    }
}

struct HabitsCard: View {
    @ObservedObject var model: Habits
    let h: CGFloat
    var body: some View {
        let total = model.habits.count
        let pct = total > 0 ? Double(model.doneCount) / Double(total) : 0
        RingCard(progress: pct,
                 value: total > 0 ? "\(Int((pct * 100).rounded()))" : "–",
                 caption: total > 0 ? "\(model.doneCount) of \(total)" : (model.error == nil ? "habits" : "TickTick"),
                 color: CardStyle.green, h: h)
    }
}

struct ScreenTimeCard: View {
    @ObservedObject var st: ScreenTime
    @ObservedObject private var store = ConfigStore.shared
    let h: CGFloat
    var body: some View {
        let goal = max(0.25, store.config.screenTimeGoalHours) * 3600
        let total = st.total
        let (value, unit) = total < 3600
            ? ("\(total / 60)", "min")
            : (String(format: "%.1f", Double(total) / 3600), "hours")
        RingCard(progress: Double(total) / goal, value: value, caption: unit,
                 color: Double(total) > goal ? .orange : Color(red: 0.25, green: 0.6, blue: 1), h: h)
    }
}

// MARK: - Now playing

struct NowPlayingCard: View {
    @ObservedObject var np: NowPlaying
    let h: CGFloat

    var body: some View {
        let pad = h * 0.12
        VStack(spacing: h * 0.065) {
            HStack(spacing: h * 0.1) {
                art
                VStack(alignment: .leading, spacing: h * 0.015) {
                    let title = np.title.isEmpty ? (np.error ?? "Not Playing") : np.title
                    Marquee(text: title, font: .system(size: h * 0.135, weight: .semibold), color: .white).id(title)
                    Marquee(text: np.artist.isEmpty ? (np.player?.rawValue ?? "Music") : np.artist,
                            font: .system(size: h * 0.12, weight: .medium), color: CardStyle.secondary).id(np.artist)
                }
            }
            GeometryReader { g in
                Capsule().fill(Color.white.opacity(0.15))
                    .overlay(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.85)).frame(width: max(0, g.size.width * np.progress))
                    }
            }
            .frame(height: max(2, h * 0.035))
            .animation(.linear(duration: 1), value: np.progress)
            HStack(spacing: h * 0.14) {
                round("backward.fill", h * 0.235, primary: false) { np.send("previous track") }
                round(np.playing ? "pause.fill" : "play.fill", h * 0.27, primary: true) {
                    np.player == nil ? Apps.open("com.apple.Music") : np.send("playpause")
                }
                round("forward.fill", h * 0.235, primary: false) { np.send("next track") }
            }
        }
        .padding(pad)
    }

    private var art: some View {
        let side = h * 0.34
        return ZStack {
            RoundedRectangle(cornerRadius: h * 0.07, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.98, green: 0.3, blue: 0.45), Color(red: 0.98, green: 0.55, blue: 0.25)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            if let image = np.artwork {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note").font(.system(size: side * 0.45, weight: .bold)).foregroundStyle(.white)
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: h * 0.07, style: .continuous))
    }

    private func round(_ symbol: String, _ d: CGFloat, primary: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: d * 0.4, weight: .bold))
                .foregroundStyle(primary ? Color.black : .white)
                .frame(width: d, height: d)
                .background(Circle().fill(primary ? Color.white : Color.white.opacity(0.12)))
                .contentShape(Circle())
        }
        .buttonStyle(PressScale())
    }
}

/// Buttons on cards shrink a little while pressed.
struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.9 : 1).opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - GitHub

struct GitHubCard: View {
    @ObservedObject var gh: GitHub
    let h: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: h * 0.07) {
            HStack(alignment: .firstTextBaseline, spacing: h * 0.05) {
                if let e = gh.error, gh.days.isEmpty {
                    Text(e).font(.system(size: h * 0.12, weight: .medium)).foregroundStyle(CardStyle.secondary).lineLimit(2)
                } else {
                    Text("\(gh.today)").font(.system(size: h * 0.24, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                    Text("today").font(.system(size: h * 0.12, weight: .medium)).foregroundStyle(CardStyle.secondary)
                    Spacer(minLength: 0)
                    if let n = gh.notifications, n > 0 {
                        Label("\(n)", systemImage: "bell.fill").font(.system(size: h * 0.11, weight: .semibold)).foregroundStyle(.orange)
                    } else if gh.streak > 0 {
                        Label("\(gh.streak)d", systemImage: "flame.fill").font(.system(size: h * 0.11, weight: .semibold))
                            .foregroundStyle(CardStyle.green)
                    }
                }
            }
            .lineLimit(1)
            Heatmap(days: gh.days)
        }
        .padding(h * 0.12)
    }
}

// MARK: - Reminders

struct RemindersCard: View {
    @ObservedObject var r: RemindersStore
    let h: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: h * 0.05) {
            HStack(alignment: .firstTextBaseline, spacing: h * 0.05) {
                Text("\(r.items.count)").font(.system(size: h * 0.24, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(r.items.contains(where: \.overdue) ? Color.red : .white)
                Text("to do").font(.system(size: h * 0.12, weight: .medium)).foregroundStyle(CardStyle.secondary)
            }
            if let e = r.error {
                Text(e).font(.system(size: h * 0.11, weight: .medium)).foregroundStyle(CardStyle.secondary).lineLimit(2)
            } else if r.items.isEmpty {
                Label("All done", systemImage: "checkmark.circle.fill").font(.system(size: h * 0.12, weight: .medium))
                    .foregroundStyle(CardStyle.green)
            }
            ForEach(r.items.prefix(2)) { item in
                HStack(spacing: h * 0.06) {
                    Button { r.complete(item) } label: {
                        Circle().strokeBorder(item.color, lineWidth: max(1.2, h * 0.02))
                            .frame(width: h * 0.12, height: h * 0.12).contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    Text(item.title).font(.system(size: h * 0.115, weight: .medium)).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(h * 0.12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

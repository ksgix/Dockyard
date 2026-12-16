// The training week and the nights, from any of the watches and apps.
import SwiftUI

extension Catalog {
    static let healthWidgets: [WidgetSpec] = [
        WidgetSpec("training", "Training week", "figure.run", .health, "A week of workouts next to the one before", size: (4, 3), least: (3, 2), most: (8, 6),
                   keywords: "strava polar garmin run ride swim whoop oura apple health", options: [healthApp()], services: healthAccount, sources: healthSource) { c in
            if let app = HealthApp(c.options), app != .polar { FeedTraining(feed: c.feeds.get(HealthFeed.self, app.rawValue)) } else { PolarTraining(polar: c.stores.polar) }
        },
        WidgetSpec("sleep", "Sleep", "bed.double.fill", .health, "Last night's stages, and the week of nights", size: (4, 3), least: (3, 2), most: (8, 6),
                   keywords: "polar garmin oura whoop apple health night", options: [healthApp(HealthApp.sleepers)], services: healthAccount, sources: healthSource) { c in
            if let app = HealthApp(c.options), app != .polar { FeedSleep(feed: c.feeds.get(HealthFeed.self, app.rawValue)) } else { PolarSleep(polar: c.stores.polar) }
        },
    ]
}

private struct FeedTraining: View {
    let feed: HealthFeed
    var body: some View { Fed(feed: feed) { TrainingWeek(all: $0.workouts, name: $0.app.name, page: $0.app.page) }.card() }
}
private struct FeedSleep: View {
    let feed: HealthFeed
    var body: some View { Fed(feed: feed) { Nights(all: $0.nights, recovery: $0.day?.recovery) }.card() }
}

/// Polar has a store of its own.
private struct FromPolar<Content: View>: View {
    @ObservedObject var polar: Polar
    @ObservedObject private var auth = PolarAuth.shared
    @ViewBuilder let content: (Polar) -> Content
    @Environment(\.sample) private var sample
    init(polar: Polar, @ViewBuilder content: @escaping (Polar) -> Content) { self.polar = polar; self.content = content }
    var body: some View {
        Group {
            if !Demo.isOn, !sample, !auth.hasToken {
                TileNote(text: "Connect Polar to see this.", button: "Connect Polar") { SettingsWindowController.shared.show(tab: .accounts, service: .polar) }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if polar.day == nil {
                if let e = polar.error { TileNote(text: e).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) } else { Waiting().frame(maxWidth: .infinity, maxHeight: .infinity) }
            } else { content(polar) }
        }
        .card()
    }
}
private struct PolarTraining: View {
    let polar: Polar
    var body: some View { FromPolar(polar: polar) { TrainingWeek(all: $0.past, name: "Polar", page: HealthApp.polar.page) } }
}
private struct PolarSleep: View {
    let polar: Polar
    var body: some View { FromPolar(polar: polar) { p in Nights(all: p.nights, recovery: p.day?.rechargeName.map { "Recovery: \($0)" }) } }
}

// MARK: - Training

private struct TrainingWeek: View {
    let all: [PolarDay.Workout]
    let name: String, page: String?
    @State private var picked: String?
    @Environment(\.unit) private var u
    @Environment(\.look) private var look

    private struct Day: Identifiable { let id: Int, date: Date, done: [PolarDay.Workout], before: Double; var minutes: Double { done.map { Double($0.seconds) / 60 }.reduce(0, +) } }

    private var days: [Day] {
        let c = Calendar.current, today = c.startOfDay(for: Date())
        return (0..<7).map { i in
            let d = c.date(byAdding: .day, value: i - 6, to: today) ?? today, w = c.date(byAdding: .day, value: -7, to: d) ?? d
            return Day(id: i, date: d, done: all.filter { c.isDate($0.start, inSameDayAs: d) }, before: all.filter { c.isDate($0.start, inSameDayAs: w) }.map { Double($0.seconds) / 60 }.reduce(0, +))
        }
    }

    var body: some View {
        let days = days, week = days.flatMap(\.done), far = week.compactMap(\.distance).reduce(0, +), most = max(30, days.map { max($0.minutes, $0.before) }.max() ?? 30)
        let color = look.accent ?? Palette.orange, shown = week.first { $0.id == picked } ?? week.last
        VStack(alignment: .leading, spacing: 0) {
            Heading(text: name, side: week.isEmpty ? "" : "\(week.count) workout\(week.count == 1 ? "" : "s")", help: "Open \(name)", open: page.map { p in { Apps.open(url: p) } })
            HStack(alignment: .firstTextBaseline, spacing: 8 * u) {
                Text(Int(week.map(\.seconds).reduce(0, +)).hoursText).font(.numeral(42 * u)).lineLimit(1)
                Text("in seven days" + (far > 100 ? ", " + far.roadText : "")).font(.system(size: 13 * u)).foregroundStyle(.quiet).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(height: 40 * u).padding(.top, 8 * u)
            HStack(alignment: .bottom, spacing: 8 * u) {
                ForEach(days) { d in
                    VStack(spacing: 5 * u) {
                        GeometryReader { g in
                            ZStack(alignment: .bottom) {
                                // Last week's day stands behind this one.
                                RoundedRectangle(cornerRadius: 6 * u).fill(.white.opacity(0.09)).frame(height: max(4 * u, g.size.height * d.before / most))
                                DrawnIn(delay: 0.1 + 0.07 * Double(d.id), time: 0.7) { t in
                                    VStack(spacing: 2 * u) {
                                        ForEach(d.done) { w in
                                            let h = g.size.height * Double(w.seconds) / 60 / most * t
                                            RoundedRectangle(cornerRadius: 6 * u).fill(LinearGradient(colors: [color, color.opacity(0.55)], startPoint: .top, endPoint: .bottom)).opacity(shown?.id == w.id ? 1 : 0.62)
                                                .overlay { if h > 22 * u { Image(systemName: w.symbol).font(.system(size: 13 * u, weight: .semibold)).opacity(t) } }
                                                .frame(height: max(3 * u, h))
                                                .onHover { if $0 { withAnimation(.easeOut(duration: 0.15)) { picked = w.id } } }
                                        }
                                    }
                                }
                            }
                            .frame(maxHeight: .infinity, alignment: .bottom)
                        }
                        Text(d.date.formatted(.dateTime.weekday(.narrow))).font(.system(size: 12 * u, weight: d.id == 6 ? .bold : .regular)).foregroundStyle(d.id == 6 ? .white : .quiet)
                    }
                }
            }
            .padding(.top, 8 * u)
            Text(shown.map(line) ?? "No workouts this week yet").font(.system(size: 13 * u)).lineLimit(1).minimumScaleFactor(0.75).padding(.top, 9 * u)
        }
    }

    private func line(_ w: PolarDay.Workout) -> String {
        ["\(w.sport), \(w.start.formatted(.dateTime.weekday(.wide)))", w.distance?.roadText, w.seconds.durationText, w.average.map { "\($0) bpm" }].compactMap { $0 }.joined(separator: ", ")
    }
}

extension Double {
    /// Metres in the units used where you live.
    var roadText: String { Measurement(value: self, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.fractionLength(0...1)))) }
}
private extension Int {
    var hoursText: String { "\(self / 3600)h \(self % 3600 / 60)m" }
}

// MARK: - Sleep

private struct Nights: View {
    let all: [PolarDay.Night]
    let recovery: String?
    @State private var over: Date?
    @Environment(\.unit) private var u

    var body: some View {
        if let last = all.last {
            let week = Array(all.suffix(7)), shown = week.first { $0.day == over } ?? last, most = max(9, Double(week.map(\.asleep).max() ?? 0) / 3600)
            VStack(alignment: .leading, spacing: 0) {
                Heading(text: "Sleep", side: shown.score.map { "Score \($0)" } ?? "")
                HStack(alignment: .firstTextBaseline, spacing: 8 * u) {
                    Text("\(shown.asleep / 3600)h \(shown.asleep % 3600 / 60)m").font(.numeral(42 * u)).contentTransition(.numericText(value: Double(shown.asleep))).animation(.snappy, value: shown.asleep)
                    Text(shown.day == last.day ? recovery ?? "last night" : "to \(shown.day.formatted(.dateTime.weekday(.wide)))").font(.system(size: 13 * u)).foregroundStyle(.quiet).lineLimit(1)
                }
                .frame(height: 40 * u).padding(.top, 8 * u)
                if shown.stages.count > 1 {
                    Hypnogram(night: shown).frame(minHeight: 40 * u).padding(.top, 8 * u).id(shown.day)
                    HStack {
                        Text(shown.start.formatted(date: .omitted, time: .shortened))
                        Spacer()
                        Text(shown.end.formatted(date: .omitted, time: .shortened))
                    }
                    .font(.system(size: 11 * u)).monospacedDigit().foregroundStyle(.quiet).padding(.top, 4 * u)
                }
                HStack(alignment: .bottom, spacing: 8 * u) {
                    ForEach(Array(week.enumerated()), id: \.element.day) { i, n in
                        VStack(spacing: 4 * u) {
                            GeometryReader { g in
                                DrawnIn(delay: 0.1 + 0.06 * Double(i), time: 0.6) { t in
                                    RoundedRectangle(cornerRadius: 6 * u).fill(Palette.violet.opacity(n.day == shown.day ? 1 : 0.4)).frame(height: max(5 * u, g.size.height * Double(n.asleep) / 3600 / most * t)).frame(maxHeight: .infinity, alignment: .bottom)
                                }
                            }
                            Text(n.day.formatted(.dateTime.weekday(.narrow))).font(.system(size: 11 * u)).foregroundStyle(n.day == shown.day ? .white : .quiet)
                        }
                        .contentShape(Rectangle()).onHover { h in if h { over = n.day } else if over == n.day { over = nil } }
                        .help("\(n.day.formatted(.dateTime.weekday(.wide))): \(n.asleep.durationText)")
                    }
                }
                .frame(maxHeight: shown.stages.count > 1 ? 56 * u : .infinity).padding(.top, 10 * u)
            }
        } else {
            VStack(alignment: .leading) { Heading(text: "Sleep"); Spacer(); Text("No nights yet. Wear your watch to bed and sync it.").font(.system(size: 13 * u)).foregroundStyle(.quiet); Spacer() }
        }
    }
}

/// The night from left to right: awake at the top, deep sleep at the bottom.
private struct Hypnogram: View {
    let night: PolarDay.Night
    @Environment(\.unit) private var u
    private static func level(_ s: PolarDay.Stage) -> (Double, Color) {
        switch s {
        case .awake: (0, Palette.orange)
        case .rem: (1, Palette.teal)
        case .lighter, .light, .unknown: (2, Palette.blue)
        case .deep: (3, Palette.violet)
        }
    }

    var body: some View {
        DrawnIn(delay: 0.1, time: 1.1) { t in
            Canvas { c, size in
                let long = max(1, night.end.timeIntervalSince(night.start)), h = size.height / 4
                func x(_ d: Date) -> CGFloat { size.width * d.timeIntervalSince(night.start) / long }
                var before: (CGFloat, Double)?
                for s in night.stages {
                    let (n, color) = Self.level(s.stage), box = CGRect(x: x(s.start), y: h * n + h * 0.14, width: max(1.5, x(s.end) - x(s.start)), height: h * 0.72)
                    // A thin line to the next stage.
                    if let b = before, b.1 != n { c.fill(Path(CGRect(x: box.minX - 0.5 * u, y: h * (min(b.1, n) + 0.5), width: 1.2 * u, height: h * abs(b.1 - n))), with: .color(.white.opacity(0.22))) }
                    c.fill(Path(roundedRect: box, cornerRadius: min(3 * u, box.width / 2)), with: .color(color))
                    before = (box.maxX, n)
                }
            }
            .mask(alignment: .leading) { GeometryReader { g in Rectangle().frame(width: g.size.width * t) } }
        }
        .accessibilityLabel("Sleep stages")
    }
}

// The Polar widget: your day as one strip, from falling asleep at the top down to now.
// Sleep runs down the left edge, deeper sleep further out, and your heart rate beside it.
// A workout is a band over the time it took, with its training data under the strip.
import SwiftUI

struct PolarTile: View {
    @ObservedObject var polar: Polar
    @Environment(\.sample) private var sample
    @ObservedObject private var auth = PolarAuth.shared

    var body: some View {
        DayTile(day: polar.day, name: "Polar", page: "https://flow.polar.com/diary",
                problem: !Demo.isOn && !sample && !auth.hasToken ? .connect(.polar, "Connect Polar to see your sleep, heart rate and activity here.")
                    : polar.day == nil ? polar.error.map { Problem(text: $0, account: .polar) } : nil)
    }
}

/// The same day from another app.
struct HealthTile: View {
    @ObservedObject var feed: HealthFeed
    var body: some View { DayTile(day: feed.day, name: feed.app.name, page: feed.app.page, problem: feed.problem) }
}

struct DayTile: View {
    let day: PolarDay?
    let name: String
    let page: String?
    let problem: Problem?
    @Environment(\.unit) private var u
    /// The workout last pointed at. Until then it's the latest one.
    @State private var picked: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TileTitle(text: name, help: "Open \(name)", open: page.map { p in { Apps.open(url: p) } })
                .padding(.bottom, 16 * u)
            if let p = problem {
                TileNote(text: p.text, button: p.account.map { "Connect \($0.title)" }) { SettingsWindowController.shared.show(tab: .accounts, service: p.account) }
                Spacer()
            } else if let day {
                if day.isEmpty {
                    Text("Nothing yet today. Sync your watch with its app.")
                        .font(.system(size: 13 * u)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                } else {
                    summary(day)
                    let workout = day.workouts.first { $0.id == picked } ?? day.workouts.last
                    if day.beats.count > 1 || workout != nil || day.night?.stages.isEmpty == false && day.start < Calendar.current.startOfDay(for: day.end) {
                        DayStrip(day: day, shown: workout?.id, picked: $picked).padding(.vertical, 20 * u)
                    } else {
                        Text("No heart rate yet today.")
                            .font(.system(size: 13 * u)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true).padding(.top, 20 * u)
                        Spacer()
                    }
                    if let workout {
                        // All of them take up room, so the strip doesn't move under the pointer
                        // when another one is picked.
                        ZStack(alignment: .topLeading) {
                            ForEach(Array(day.workouts.enumerated()), id: \.element.id) { i, w in
                                WorkoutSummary(workout: w, place: i + 1, count: day.workouts.count)
                                    .contentShape(Rectangle())
                                    .onTapGesture { picked = day.workouts[(i + 1) % day.workouts.count].id }
                                    .opacity(w.id == workout.id ? 1 : 0)
                                    .allowsHitTesting(w.id == workout.id)
                                    .accessibilityHidden(w.id != workout.id)
                            }
                        }
                        .padding(.bottom, 20 * u)
                    }
                    activity(day)
                }
            } else {
                Text("Getting your day").font(.system(size: 13 * u)).foregroundStyle(.quiet)
                Spacer()
            }
        }
        .foregroundStyle(.white)
        .padding(20 * u)
        .glass()
    }

    @ViewBuilder private func summary(_ day: PolarDay) -> some View {
        if let night = day.night {
            Text(night.asleep.durationText).font(.numeral(52 * u)).lineLimit(1).minimumScaleFactor(0.8).frame(height: 40 * u)
            Text(slept(night)).font(.system(size: 13 * u)).foregroundStyle(.quiet).padding(.top, 8 * u)
        }
        if let r = day.recovery {
            Text(r).font(.system(size: 13 * u)).padding(.top, 3 * u)
        } else if let name = day.rechargeName {
            Text("Recovery: \(name)").font(.system(size: 13 * u)).padding(.top, 3 * u)
                .help("Polar's Nightly Recharge: how well your body recovered during the night")
        }
    }

    private func slept(_ night: PolarDay.Night) -> String {
        let when = Calendar.current.isDateInToday(night.day) ? "asleep" : "night to \(night.day.formatted(.dateTime.weekday(.abbreviated)))"
        return night.score.map { "\(when), score \($0)" } ?? when
    }

    @ViewBuilder private func activity(_ day: PolarDay) -> some View {
        if let steps = day.steps {
            Text(steps.formatted()).font(.numeral(34 * u)).frame(height: 26 * u)
            Text(day.activity.map { "steps, \(Int($0.rounded()))% of your goal" } ?? "steps today")
                .font(.system(size: 13 * u)).foregroundStyle(.quiet).lineLimit(1).minimumScaleFactor(0.85).padding(.top, 6 * u)
            if let percent = day.activity {
                GeometryReader { g in
                    Capsule().fill(.white.opacity(0.14))
                    Capsule().fill(.white.opacity(0.85)).frame(width: max(5 * u, g.size.width * min(1, percent / 100)))
                }
                .frame(height: 5 * u)
                .padding(.top, 10 * u)
            }
        }
    }
}

/// One workout's training data.
private struct WorkoutSummary: View {
    let workout: PolarDay.Workout
    let place: Int, count: Int
    @Environment(\.unit) private var u

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 0) {
                Text(workout.seconds.durationText).font(.numeral(34 * u)).lineLimit(1)
                Spacer(minLength: 6 * u)
                Image(systemName: workout.symbol).font(.system(size: 22 * u)).foregroundStyle(workoutTeal)
            }
            .frame(height: 26 * u)
            line(workout.sport + (count > 1 ? ", \(place) of \(count)" : " at \(workout.start.formatted(date: .omitted, time: .shortened))"))
                .padding(.top, 6 * u)
            if !effort.isEmpty { line(effort).padding(.top, 2 * u) }
            if !pulse.isEmpty { line(pulse).padding(.top, 2 * u) }
            if let load = workout.load {
                line("Cardio load \(load)" + (workout.loadLevel.map { ", \($0)" } ?? "")).padding(.top, 2 * u)
                    .help("How hard the workout was on your heart")
            }
            if workout.beats.count >= 5 { WorkoutCurve(workout: workout, u: u).equatable().frame(height: 36 * u).padding(.top, 10 * u) }
            if workout.zones.contains(where: { $0.seconds > 0 }) { ZoneBar(workout: workout).padding(.top, 8 * u) }
        }
        .help(count > 1 ? "Click for the next workout" : "")
        .accessibilityElement(children: .combine)
    }

    private func line(_ text: String) -> some View {
        Text(text).font(.system(size: 13 * u)).foregroundStyle(.quiet).lineLimit(1).minimumScaleFactor(0.8)
    }

    private var effort: String {
        [workout.distance.map { Measurement(value: $0, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.fractionLength(0...1)))) },
         workout.calories.map { "\($0) kcal" }].compactMap { $0 }.joined(separator: ", ")
    }

    private var pulse: String {
        [workout.average.map { "\($0) bpm average" }, workout.maximum.map { "\($0) max" }].compactMap { $0 }.joined(separator: ", ")
    }
}

/// The workout's heart rate from start to finish: on the strip it's too short to show its shape.
private struct WorkoutCurve: View, Equatable {
    let workout: PolarDay.Workout
    let u: CGFloat

    var body: some View {
        Canvas { c, size in
            let low = (workout.beats.map(\.bpm).min() ?? 0) - 2, high = (workout.beats.map(\.bpm).max() ?? 1) + 2
            let points = workout.beats.map { b in
                CGPoint(x: size.width * b.time.timeIntervalSince(workout.start) / max(1, workout.end.timeIntervalSince(workout.start)),
                        y: u + (size.height - 2 * u) * (high - b.bpm) / max(20, high - low))
            }
            var line = Path()
            line.addLines(points)
            var area = line
            area.addLine(to: CGPoint(x: points.last?.x ?? 0, y: size.height))
            area.addLine(to: CGPoint(x: points.first?.x ?? 0, y: size.height))
            area.closeSubpath()
            c.fill(area, with: .linearGradient(Gradient(colors: [heartRed.opacity(0.3), heartRed.opacity(0.04)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            c.stroke(line, with: .color(heartRed), style: StrokeStyle(lineWidth: 1.75 * u, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

/// The time in each heart rate zone, easiest first. Names the longest one, or the one at the pointer.
private struct ZoneBar: View {
    let workout: PolarDay.Workout
    @State private var pointed: Int?
    @Environment(\.unit) private var u
    private static let shades = [(0.137, 0.373, 0.349), (0.102, 0.502, 0.463), (0.106, 0.659, 0.604), (0.271, 0.788, 0.729), (0.498, 0.922, 0.867)]
        .map { Color(red: $0.0, green: $0.1, blue: $0.2) }

    var body: some View {
        let zones = workout.zones.filter { $0.seconds > 0 }
        let total = Double(zones.map(\.seconds).reduce(0, +))
        VStack(alignment: .leading, spacing: 4 * u) {
            GeometryReader { g in
                let gap = 2 * u, thin = 3 * u
                let room = g.size.width - gap * CGFloat(zones.count - 1) - thin * CGFloat(zones.count)
                HStack(spacing: gap) {
                    ForEach(zones, id: \.index) { z in
                        RoundedRectangle(cornerRadius: 2 * u).fill(Self.shades[min(5, max(1, z.index)) - 1])
                            .opacity(pointed == nil || pointed == z.index ? 1 : 0.45)
                            .frame(width: thin + room * Double(z.seconds) / total, height: 7 * u)
                            // Easier to point at than it looks.
                            .frame(height: 19 * u).contentShape(Rectangle())
                            .onHover { inside in if inside { pointed = z.index } else if pointed == z.index { pointed = nil } }
                    }
                }
            }
            .frame(height: 19 * u).padding(.vertical, -6 * u)
            Text(caption).font(.system(size: 11 * u)).monospacedDigit().foregroundStyle(.quiet).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private var caption: String {
        if let z = workout.zones.first(where: { $0.index == pointed }) { return "Zone \(z.index), \(z.low) to \(z.high) bpm: \(z.seconds.durationText)" }
        return workout.mainZone.map { "Mostly zone \($0.index): \($0.seconds.durationText)" } ?? ""
    }
}

/// Where things go on the strip.
private struct StripScale {
    let day: PolarDay
    let size: CGSize
    let u: CGFloat
    private let low: Double, high: Double

    init(_ day: PolarDay, _ size: CGSize, _ u: CGFloat) {
        self.day = day
        self.size = size
        self.u = u
        low = (day.beats.map(\.bpm).min() ?? 50) - 4
        // A calm day shouldn't look like a workout.
        high = max((day.beats.map(\.bpm).max() ?? 100) + 4, low + 60)
    }

    /// Sleep's left edge, after the hours, and the room heart rate has.
    var sleepX: CGFloat { 31 * u }
    var heart: ClosedRange<CGFloat> { 56 * u...max(57 * u, size.width - 6 * u) }

    func y(_ t: Date) -> CGFloat { size.height * t.timeIntervalSince(day.start) / max(1, day.end.timeIntervalSince(day.start)) }
    func time(_ y: CGFloat) -> Date { day.start.addingTimeInterval(day.end.timeIntervalSince(day.start) * min(1, max(0, y / max(1, size.height)))) }
    func x(_ bpm: Double) -> CGFloat { heart.lowerBound + (heart.upperBound - heart.lowerBound) * (bpm - low) / (high - low) }
    func point(_ b: PolarDay.Beat) -> CGPoint { CGPoint(x: x(b.bpm), y: y(b.time)) }
}

private let heartRed = Color(red: 0.94, green: 0.376, blue: 0.373)
private let sleepBlue = Color(red: 0.482, green: 0.549, blue: 1)
private let workoutTeal = Color(red: 0.106, green: 0.659, blue: 0.604)

/// The strip, and what it says at the pointer: the time, the stage of sleep, and a dot
/// beating as fast as your heart did.
private struct DayStrip: View {
    let day: PolarDay
    /// The workout whose data is under the strip.
    let shown: String?
    @Binding var picked: String?
    @State private var at: CGFloat?
    @Environment(\.unit) private var u
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        GeometryReader { g in
            let scale = StripScale(day, g.size, u)
            ZStack(alignment: .topLeading) {
                StripDrawing(day: day, shown: shown, u: u).equatable().opacity(at == nil ? 1 : 0.6)
                if let at { reading(scale, at) }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    if let at, abs(at - p.y) < 0.5 { return }
                    at = min(g.size.height, max(0, p.y))
                    // A short workout is only a few points tall, so nearly on it is enough.
                    if let w = day.workouts.last(where: { scale.y($0.start) - 4 * u <= p.y && p.y <= scale.y($0.end) + 4 * u }), picked != w.id { picked = w.id }
                case .ended: at = nil
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(spoken)
    }

    @ViewBuilder private func reading(_ scale: StripScale, _ y: CGFloat) -> some View {
        let time = scale.time(y)
        let beat = day.beat(near: time)
        let stage = day.stage(at: time)
        let workout = day.workout(at: time)
        let zone = beat.flatMap { b in workout?.zone(of: b.bpm) }
        let during = workout?.sport.lowercased() ?? stage?.name
        let under = y < 64 * u
        Rectangle().fill(.white.opacity(0.35)).frame(height: 1).offset(y: y)
        if let beat {
            BeatingDot(bpm: beat.bpm, moves: !calm).frame(width: 30 * u, height: 30 * u)
                .position(x: scale.x(beat.bpm), y: y)
        }
        VStack(alignment: .leading, spacing: 1 * u) {
            if let beat {
                Text("\(Int(beat.bpm)) bpm" + (zone.map { ", zone \($0.index)" } ?? "")).font(.system(size: 15 * u, weight: .semibold)).monospacedDigit()
            }
            Text(time.formatted(date: .omitted, time: .shortened) + (during.map { ", \($0)" } ?? "") + (beat == nil && during == nil ? ", no data" : ""))
                .font(.system(size: 11 * u)).monospacedDigit().opacity(0.8)
        }
        .fixedSize()
        .padding(.horizontal, 9 * u).padding(.vertical, 6 * u)
        .background(RoundedRectangle(cornerRadius: 9 * u, style: .continuous).fill(Color(white: 0.1).opacity(0.92)))
        .frame(width: scale.size.width, height: 48 * u, alignment: under ? .topTrailing : .bottomTrailing)
        .offset(y: under ? y + 16 * u : y - 64 * u)
        .allowsHitTesting(false)
    }

    private var spoken: String {
        ([heard] + day.workouts.map { "\($0.sport) from \($0.start.formatted(date: .omitted, time: .shortened)) to \($0.end.formatted(date: .omitted, time: .shortened))" }).joined(separator: ". ")
    }

    private var heard: String {
        guard let low = day.beats.map(\.bpm).min(), let high = day.beats.map(\.bpm).max(), let last = day.beats.last else { return "Sleep stages of last night" }
        return "Heart rate from \(Int(low)) to \(Int(high)) beats per minute, last \(Int(last.bpm)) at \(last.time.formatted(date: .omitted, time: .shortened))"
    }
}

/// The still part, drawn once and not again when the pointer moves.
private struct StripDrawing: View, Equatable {
    let day: PolarDay
    let shown: String?
    let u: CGFloat

    var body: some View {
        Canvas { c, size in
            let s = StripScale(day, size, u)
            hours(c, s)
            workouts(c, s)
            sleep(c, s)
            heart(c, s)
        }
    }

    private func hours(_ c: GraphicsContext, _ s: StripScale) {
        let calendar = Calendar.current
        let span = day.end.timeIntervalSince(day.start) / 3600
        let step = span > 12 ? 3 : span > 5 ? 2 : 1
        var t = calendar.dateInterval(of: .hour, for: day.start)?.end ?? day.start
        while t < day.end {
            if calendar.component(.hour, from: t) % step == 0 {
                let y = s.y(t)
                c.fill(Path(CGRect(x: s.sleepX, y: y, width: s.size.width - s.sleepX, height: 1)), with: .color(.white.opacity(0.08)))
                // Not cut off at either end.
                if y > 7 * u, y < s.size.height - 7 * u {
                    c.draw(Text(t.formatted(.dateTime.hour(.defaultDigits(amPM: .narrow)))).font(.system(size: 11 * u)).monospacedDigit().foregroundStyle(.white.opacity(0.62)),
                           at: CGPoint(x: 0, y: y), anchor: .leading)
                }
            }
            t = t.addingTimeInterval(3600)
        }
    }

    private func workouts(_ c: GraphicsContext, _ s: StripScale) {
        for w in day.workouts {
            let top = s.y(max(w.start, day.start)), bottom = s.y(min(w.end, day.end))
            let band = CGRect(x: s.sleepX, y: top, width: s.size.width - s.sleepX, height: max(3 * u, bottom - top))
            let round = min(5 * u, band.height / 2)
            var inside = c
            inside.clip(to: Path(roundedRect: band, cornerRadius: round))
            inside.fill(Path(band), with: .color(workoutTeal.opacity(w.id == shown ? 0.34 : 0.2)))
            inside.fill(Path(CGRect(x: band.minX, y: band.minY, width: 3 * u, height: band.height)), with: .color(workoutTeal))
            // Between the edge and the heart rate, so the line never runs over it.
            guard band.height >= 9 * u else { continue }
            let icon = c.resolve(Text(Image(systemName: w.symbol)).font(.system(size: min(15 * u, band.height))).foregroundStyle(.white))
            c.draw(icon, at: CGPoint(x: (s.sleepX + 3 * u + s.heart.lowerBound) / 2, y: band.midY))
        }
    }

    private func sleep(_ c: GraphicsContext, _ s: StripScale) {
        guard let night = day.night, night.end > day.start else { return }
        let spans = night.stages.isEmpty ? [PolarDay.Span(start: night.start, end: night.end, stage: .light)] : night.stages
        for span in spans where span.end > day.start {
            let (width, strength): (CGFloat, Double) = switch span.stage {
            case .awake: (2, 0.35)
            case .rem: (6, 0.55)
            case .lighter, .unknown: (9, 0.65)
            case .light: (11, 0.75)
            case .deep: (17, 1)
            }
            let top = s.y(max(span.start, day.start))
            c.fill(Path(CGRect(x: s.sleepX, y: top, width: width * u, height: max(1, s.y(span.end) - top))), with: .color(sleepBlue.opacity(strength)))
        }
    }

    private func heart(_ c: GraphicsContext, _ s: StripScale) {
        guard let first = day.beats.first, let last = day.beats.last else { return }
        var line = Path()
        var before = first
        line.move(to: s.point(first))
        for b in day.beats.dropFirst() {
            // The watch was off: a gap, not a guess.
            if b.time.timeIntervalSince(before.time) > 20 * 60 { line.move(to: s.point(b)) } else { line.addLine(to: s.point(b)) }
            before = b
        }
        c.stroke(line, with: .color(heartRed), style: StrokeStyle(lineWidth: 2 * u, lineCap: .round, lineJoin: .round))

        // Only the two ends of the range get a number.
        if let low = day.beats.min(by: { $0.bpm < $1.bpm }) { label(c, s, low, right: true) }
        if let high = day.beats.max(by: { $0.bpm < $1.bpm }) { label(c, s, high, right: false) }

        let rest = s.size.height - s.y(last.time)
        if rest > 54 * u {
            c.draw(Text("No sync since\n\(last.time.formatted(date: .omitted, time: .shortened))").font(.system(size: 11 * u)).foregroundStyle(.white.opacity(0.62)),
                   in: CGRect(x: s.heart.lowerBound, y: s.y(last.time) + 14 * u, width: s.size.width - s.heart.lowerBound, height: 32 * u))
        }
    }

    private func label(_ c: GraphicsContext, _ s: StripScale, _ b: PolarDay.Beat, right: Bool) {
        let p = s.point(b)
        c.fill(Path(ellipseIn: CGRect(x: p.x - 3.5 * u, y: p.y - 3.5 * u, width: 7 * u, height: 7 * u)), with: .color(heartRed))
        let text = c.resolve(Text("\(Int(b.bpm))").font(.system(size: 12 * u, weight: .semibold)).monospacedDigit().foregroundStyle(.white))
        let room = text.measure(in: s.size)
        // In a workout's band, beside its icon: there it would cover the workout's own line.
        if !right, let w = day.workout(at: b.time), case let top = s.y(max(w.start, day.start)), case let bottom = s.y(min(w.end, day.end)), bottom - top >= 11 * u {
            c.draw(text, at: CGPoint(x: s.heart.lowerBound + 1 * u, y: (top + bottom) / 2), anchor: .leading)
            return
        }
        let box = CGRect(x: right ? p.x + 8 * u : p.x - 8 * u - room.width, y: p.y - room.height / 2, width: room.width, height: room.height)
        // Keeps the number readable where the line runs under it.
        c.fill(Path(roundedRect: box.insetBy(dx: -3 * u, dy: 0), cornerRadius: 4 * u), with: .color(.black.opacity(0.45)))
        c.draw(text, in: box)
    }
}

/// A dot that beats at a given rate. Core Animation runs it, so nothing is redrawn while the pointer is still.
private struct BeatingDot: NSViewRepresentable {
    let bpm: Double
    let moves: Bool

    func makeNSView(context: Context) -> DotView { DotView() }
    func updateNSView(_ v: DotView, context: Context) { v.set(bpm: bpm, moves: moves) }

    final class DotView: NSView {
        private let dot = CALayer()

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.masksToBounds = false
            dot.backgroundColor = NSColor(srgbRed: 0.94, green: 0.376, blue: 0.373, alpha: 1).cgColor
            dot.borderColor = .white
            layer?.addSublayer(dot)
        }

        required init?(coder: NSCoder) { fatalError("not used") }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let d = bounds.width * 0.4
            dot.bounds = CGRect(x: 0, y: 0, width: d, height: d)
            dot.position = CGPoint(x: bounds.midX, y: bounds.midY)
            dot.cornerRadius = d / 2
            dot.borderWidth = d / 6
            CATransaction.commit()
        }

        /// One beat a second, sped up or slowed down without starting over.
        func set(bpm: Double, moves: Bool) {
            guard moves else { dot.removeAllAnimations(); return }
            if dot.animation(forKey: "beat") == nil {
                let beat = CAKeyframeAnimation(keyPath: "transform.scale")
                beat.values = [1, 1.5, 1.1, 1.3, 1, 1]
                beat.keyTimes = [0, 0.12, 0.24, 0.36, 0.6, 1]
                beat.duration = 1
                beat.repeatCount = .infinity
                dot.add(beat, forKey: "beat")
            }
            let speed = Float(bpm / 60)
            guard abs(dot.speed - speed) > 0.01 else { return }
            let now = CACurrentMediaTime()
            dot.timeOffset = dot.convertTime(now, from: nil)
            dot.beginTime = now
            dot.speed = speed
        }
    }
}

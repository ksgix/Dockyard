// The Claude widget: how much of the 5-hour and weekly limits is used, and when they reset.
import SwiftUI

struct ClaudeTile: View {
    @ObservedObject var usage: ClaudeUsage
    @Environment(\.unit) private var u

    var body: some View {
        HStack(spacing: 22 * u) {
            VStack(alignment: .leading, spacing: 3 * u) {
                HStack(spacing: 8 * u) {
                    ClaudeSpark(asking: usage.asking).frame(width: 20 * u, height: 20 * u)
                    TileTitle(text: "Claude", help: "Open your usage on claude.ai") { Apps.open(url: "https://claude.ai/settings/usage") }
                }
                if let old = usage.old {
                    Text("as of \(old.formatted(date: .omitted, time: .shortened))").font(.system(size: 11 * u)).foregroundStyle(.quiet)
                }
            }
            .fixedSize()
            if usage.session == nil, usage.week == nil {
                note
            } else {
                // The time left counts down by itself.
                TimelineView(.everyMinute) { t in
                    HStack(spacing: 22 * u) {
                        if let l = usage.session { LimitMeter(limit: l, name: "5 hours", now: max(t.date, Date()), asking: usage.asking) }
                        if let l = usage.week { LimitMeter(limit: l, name: "week", now: max(t.date, Date()), asking: usage.asking) }
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 22 * u)
        .frame(maxHeight: .infinity)
        .glass()
    }

    @ViewBuilder private var note: some View {
        Text(usage.error ?? (usage.hasAddOn ? "Claude Code hasn't shared your limits yet. Press ⌘R to ask again." : "Claude Code needs a small add\u{2011}on to share your limits."))
            .font(.system(size: 13 * u)).opacity(0.75).lineLimit(3).minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
        if !usage.hasAddOn { Button("Add it") { usage.install() }.buttonStyle(TileButton()).fixedSize() }
    }
}

private struct LimitMeter: View {
    let limit: ClaudeLimit
    let name: String
    let now: Date
    let asking: Bool
    /// What the number shows: it counts up as the bar burns along.
    @State private var counted = 0.0
    @State private var hot = false
    @Environment(\.unit) private var u
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        let used = limit.used(at: now)
        let tight = used >= 90
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 5 * u) {
                Percent(value: counted).font(.numeral(26 * u)).foregroundStyle(tight ? Color(nsColor: ClaudeColor.warning) : .white)
                Text(name).font(.system(size: 12 * u)).foregroundStyle(.quiet)
            }
            .frame(height: 22 * u)
            FuseBar(used: used / 100, tight: tight, hot: hot, asking: asking)
                .frame(height: 5 * u).padding(.top, 8 * u)
            // Under the pointer: the time itself instead of how long it takes.
            Text(hot ? limit.exact(at: now) : limit.caption(at: now)).font(.system(size: 11 * u)).monospacedDigit().foregroundStyle(.quiet)
                .lineLimit(1).minimumScaleFactor(0.8).padding(.top, 6 * u)
                .contentTransition(.opacity)
        }
        .contentShape(Rectangle())
        .onHover { on in withAnimation(.easeOut(duration: 0.2)) { hot = on } }
        .onAppear { withAnimation(calm ? nil : .easeOut(duration: 0.9).delay(0.45)) { counted = used } }
        .onChange(of: used) { withAnimation(calm ? nil : .easeOut(duration: 0.9)) { counted = used } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name == "week" ? "Weekly" : "5-hour") limit: \(Int(used.rounded())) percent used, \(limit.caption(at: now))")
    }
}

/// A number that counts through the ones in between when it changes.
private struct Percent: View, Animatable {
    var value: Double
    var animatableData: Double { get { value } set { value = newValue } }
    var body: some View { Text("\(Int(value.rounded()))%") }
}

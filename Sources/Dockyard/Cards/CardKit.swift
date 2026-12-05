// Shared pieces for every card: the look, the mini window layout, helpers.
import AppKit
import SwiftUI

// MARK: - Look

/// Colours and proportions of the card bar, taken from the reference design:
/// a near-black bar holding rounded dark-grey cards.
enum CardStyle {
    static let cardFill = LinearGradient(colors: [Color(white: 0.165), Color(white: 0.13)], startPoint: .top, endPoint: .bottom)
    static let stroke = Color.white.opacity(0.07)
    static let secondary = Color.white.opacity(0.5)
    static let green = Color(red: 0.19, green: 0.82, blue: 0.35)
    static func radius(_ h: CGFloat) -> CGFloat { (h * 0.22).rounded() }
}

/// The rounded card every widget sits on.
struct CardBackground: View {
    let h: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: CardStyle.radius(h), style: .continuous)
            .fill(CardStyle.cardFill)
            .overlay(RoundedRectangle(cornerRadius: CardStyle.radius(h), style: .continuous).strokeBorder(CardStyle.stroke, lineWidth: 1))
    }
}

/// The mini window's frosted background.
struct Frosted: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// Standard layout for a mini window: title row, then content.
struct DetailCard<Content: View>: View {
    let title: String
    var action: (label: String, run: () -> Void)?
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.system(size: 13, weight: .bold)).foregroundStyle(.secondary)
                Spacer()
                if let action {
                    Button(action.label, action: action.run).buttonStyle(.link).font(.system(size: 12))
                }
            }
            content
        }
        .padding(16)
        .frame(width: 300, alignment: .leading)
        .environment(\.colorScheme, .dark)
    }
}

struct Marquee: View {
    let text: String
    let font: Font
    let color: Color
    @State private var textWidth: CGFloat = 0

    var body: some View {
        Text(text).font(font).lineLimit(1).opacity(0)       // sets the height; width comes from the parent
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .leading) {
                GeometryReader { g in
                    let overflow = max(0, textWidth - g.size.width)
                    if overflow > 0 {
                        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
                            label.offset(x: -Self.offset(overflow, ctx.date.timeIntervalSinceReferenceDate))
                        }
                        .frame(width: g.size.width, height: g.size.height, alignment: .leading)
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.06),
                                                     .init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                                             startPoint: .leading, endPoint: .trailing))
                    } else {
                        label
                    }
                }
            }
            .clipped()
    }

    private var label: some View {
        Text(text).font(font).foregroundStyle(color).lineLimit(1).fixedSize()
            .background(GeometryReader { t in
                Color.clear.onAppear { textWidth = t.size.width }
                    .onChange(of: t.size.width) { _, w in textWidth = w }
            })
    }

    /// Pause at the start, glide to the end at 25 pt/s, pause, glide back.
    static func offset(_ overflow: CGFloat, _ t: TimeInterval) -> CGFloat {
        let pause = 2.0, glide = Double(overflow) / 25
        let phase = t.truncatingRemainder(dividingBy: 2 * (pause + glide))
        switch phase {
        case ..<pause: return 0
        case ..<(pause + glide): return overflow * CGFloat((phase - pause) / glide)
        case ..<(2 * pause + glide): return overflow
        default: return overflow * CGFloat(1 - (phase - 2 * pause - glide) / glide)
        }
    }
}


// MARK: - Helpers

enum Apps {
    static func open(_ bundleID: String) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }

    static func open(url: String) {
        if let u = URL(string: url) { NSWorkspace.shared.open(u) }
    }

    @MainActor private static var icons: [String: NSImage] = [:]

    @MainActor static func icon(_ bundleID: String) -> NSImage? {
        if let cached = icons[bundleID] { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        icons[bundleID] = image
        return image
    }

    static func name(_ bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
}

extension Int {
    /// 7_384 s → "2h 3m"
    var durationText: String {
        if self < 60 { return "<1m" }
        let h = self / 3600, m = (self % 3600) / 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }
}

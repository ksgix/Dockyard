// Shared pieces for every widget: kinds and their config, the card look, helpers.
import AppKit
import Security
import SwiftUI

enum WidgetKind: String, CaseIterable {
    case nowplaying, weather, github, ticktick, folder, reminders, screentime
    case clock, system   // older widgets, still available

    var title: String {
        switch self {
        case .nowplaying: "Now Playing"
        case .weather: "Weather"
        case .github: "GitHub"
        case .ticktick: "Habits"
        case .folder: "Apps"
        case .reminders: "Reminders"
        case .screentime: "Screen Time"
        case .clock: "Clock"
        case .system: "System"
        }
    }

    /// Icons wide, when the config doesn't say. Folders are square like an app icon.
    var defaultWidth: Int { self == .folder ? 1 : 3 }
}

/// One entry of `defaults write app.dockyard.tile.overlay widgets -array "nowplaying:3" "folder" …`
struct WidgetConfig: Equatable {
    let kind: WidgetKind
    let width: Int

    static let defaults = ["nowplaying", "weather", "github", "ticktick", "folder", "reminders", "screentime"]

    static func load() -> [WidgetConfig] {
        (UserDefaults.standard.stringArray(forKey: "widgets") ?? defaults).compactMap { entry in
            let parts = entry.split(separator: ":")
            guard let kind = parts.first.flatMap({ WidgetKind(rawValue: String($0)) }) else { return nil }
            let width = parts.count > 1 ? Int(parts[1]) ?? kind.defaultWidth : kind.defaultWidth
            return WidgetConfig(kind: kind, width: max(1, width))
        }
    }
}

// MARK: - Look

/// The dark rounded card every widget sits on. Sizes scale with s = height / 48.
struct WidgetCard<Content: View>: View {
    let s: CGFloat
    var padding: CGFloat?
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(.horizontal, padding ?? 10 * s)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(CardBackground(s: s))
    }
}

struct CardBackground: View {
    let s: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: 11 * s, style: .continuous)
            .fill(LinearGradient(colors: [Color(white: 0.20), Color(white: 0.07)], startPoint: .top, endPoint: .bottom))
            .overlay(RoundedRectangle(cornerRadius: 11 * s, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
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

/// Tokens the Widgets Window app saved (Settings → GitHub / TickTick), from the login keychain.
/// macOS asks once whether Dock Overlay may read them.
enum DockyardKeychain {
    static func token(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "Dockyard",
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data,
              let s = String(data: data, encoding: .utf8), !s.isEmpty else { return nil }
        return s
    }
}

final class ClosureMenuItem: NSMenuItem {
    private var handler: () -> Void = {}
    convenience init(_ title: String, _ handler: @escaping () -> Void) {
        self.init(title: title, action: #selector(fire), keyEquivalent: "")
        self.handler = handler
        target = self
    }
    @objc private func fire() { handler() }
}

extension Int {
    /// 7_384 s → "2h 3m"
    var durationText: String {
        if self < 60 { return "<1m" }
        let h = self / 3600, m = (self % 3600) / 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }
}

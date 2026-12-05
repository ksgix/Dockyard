import SwiftUI
import UniformTypeIdentifiers

private struct SizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let n = nextValue()
        if n != .zero { value = n }
    }
}

/// Fills the panel; measures the dock bar's natural size and reports it so the
/// panel can shrink-wrap around it.
struct DockRootView: View {
    var onSize: (CGSize) -> Void

    var body: some View {
        DockBar()
            .fixedSize()
            .padding(.horizontal, 12)
            .padding(.top, 14)
            .padding(.bottom, 6)
            .background(GeometryReader { g in Color.clear.preference(key: SizeKey.self, value: g.size) })
            .onPreferenceChange(SizeKey.self) { onSize($0) }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }
}

struct DockBar: View {
    @ObservedObject private var store = ConfigStore.shared
    @ObservedObject private var apps = AppsModel.shared

    var body: some View {
        let pinnedIDs = store.config.pinnedApps
        let pinned = apps.pinnedApps(pinnedIDs)
        let extraRunning = store.config.showRunningApps
            ? apps.running.filter { !pinnedIDs.contains($0.id) }
            : []
        let widgets = store.config.widgets.filter(\.enabled)

        HStack(alignment: .center, spacing: 6) {
            if Sandbox.isOn {
                Text("SANDBOX")
                    .font(.system(size: 9, weight: .heavy))
                    .rotationEffect(.degrees(-90))
                    .fixedSize()
                    .frame(width: 14)
                    .foregroundStyle(.orange)
                    .help("Dockyard Sandbox: isolated data, no system changes")
            }
            ForEach(pinned) { AppIconView(app: $0, pinned: true) }

            if !extraRunning.isEmpty {
                DockDivider()
                ForEach(extraRunning) { AppIconView(app: $0, pinned: false) }
            }

            if !widgets.isEmpty {
                DockDivider()
                ForEach(widgets) { WidgetView(kind: $0.kind) }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .modifier(DockBackground())
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in AppsModel.shared.pin(appAt: url) }
                }
            }
            return true
        }
        .contextMenu {
            Button("Dockyard Settings…") { SettingsWindowController.shared.show() }
        }
    }
}

struct DockDivider: View {
    @ObservedObject private var store = ConfigStore.shared
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.2))
            .frame(width: 1, height: store.config.iconSize * 0.8)
            .padding(.horizontal, 4)
    }
}

struct DockBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: .rect(cornerRadius: 22))
        } else {
            content
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.18))
                )
                .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
        }
    }
}

struct WidgetView: View {
    let kind: WidgetKind

    var body: some View {
        switch kind {
        case .spotify: SpotifyWidget()
        case .weather: WeatherWidget()
        case .claude: ClaudeUsageWidget()
        case .github: GitHubWidget()
        case .ticktick: TickTickWidget()
        case .reminders: RemindersWidget()
        case .servers: ServersWidget()
        case .system: SystemWidget()
        case .clock: ClockWidget()
        case .pomodoro: PomodoroWidget()
        case .notes: NotesWidget()
        case .clipboard: ClipboardWidget()
        case .downloads: DownloadsWidget()
        case .trash: TrashWidget()
        }
    }
}

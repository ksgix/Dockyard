import AppKit
import Combine

struct DockApp: Identifiable, Equatable {
    let id: String      // bundle identifier
    let url: URL
    let name: String
}

@MainActor
final class AppsModel: ObservableObject {
    static let shared = AppsModel()

    @Published private(set) var running: [DockApp] = []
    @Published private(set) var runningIDs: Set<String> = []
    @Published private(set) var activeID: String?

    private var iconCache: [String: NSImage] = [:]
    private var urlCache: [String: URL] = [:]

    private init() {
        refresh()
        let nc = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
        ]
        for name in names {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
        }
    }

    func refresh() {
        var seen = Set<String>()
        var list: [DockApp] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let id = app.bundleIdentifier, let url = app.bundleURL, !seen.contains(id) else { continue }
            seen.insert(id)
            list.append(DockApp(id: id, url: url, name: app.localizedName ?? url.deletingPathExtension().lastPathComponent))
        }
        running = list
        runningIDs = seen
        activeID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    func pinnedApps(_ ids: [String]) -> [DockApp] {
        ids.compactMap(app(for:))
    }

    func app(for bundleID: String) -> DockApp? {
        if let r = running.first(where: { $0.id == bundleID }) { return r }
        let url: URL
        if let cached = urlCache[bundleID] {
            url = cached
        } else if let found = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            urlCache[bundleID] = found
            url = found
        } else {
            return nil
        }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        return DockApp(id: bundleID, url: url, name: name)
    }

    func icon(for app: DockApp) -> NSImage {
        if let i = iconCache[app.id] { return i }
        let i = NSWorkspace.shared.icon(forFile: app.url.path)
        i.size = NSSize(width: 128, height: 128)
        iconCache[app.id] = i
        return i
    }

    func open(_ app: DockApp) {
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: app.url, configuration: cfg)
    }

    private func runningInstances(_ app: DockApp) -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: app.id)
    }

    func quit(_ app: DockApp) { runningInstances(app).forEach { $0.terminate() } }
    func hide(_ app: DockApp) { runningInstances(app).forEach { $0.hide() } }
    func reveal(_ app: DockApp) { NSWorkspace.shared.activateFileViewerSelecting([app.url]) }

    // MARK: Pinning

    func isPinned(_ id: String) -> Bool { ConfigStore.shared.config.pinnedApps.contains(id) }

    func pin(_ id: String) {
        guard !isPinned(id) else { return }
        ConfigStore.shared.config.pinnedApps.append(id)
    }

    func unpin(_ id: String) {
        ConfigStore.shared.config.pinnedApps.removeAll { $0 == id }
    }

    func move(_ id: String, by offset: Int) {
        var list = ConfigStore.shared.config.pinnedApps
        guard let i = list.firstIndex(of: id) else { return }
        let j = i + offset
        guard list.indices.contains(j) else { return }
        list.swapAt(i, j)
        ConfigStore.shared.config.pinnedApps = list
    }

    func pin(appAt url: URL) {
        guard url.pathExtension == "app", let id = Bundle(url: url)?.bundleIdentifier else { return }
        urlCache[id] = url
        pin(id)
    }
}

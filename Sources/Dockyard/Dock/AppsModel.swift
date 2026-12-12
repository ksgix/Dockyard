import AppKit
import Combine
import CoreImage
import SwiftUI
import UniformTypeIdentifiers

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
    /// Quit, but with helpers still running: shown with a faded dot, as in Apple's Dock.
    @Published private(set) var lingering: [DockApp] = []

    private var iconCache: [String: NSImage] = [:]
    private var urlCache: [String: URL] = [:]
    private var recheck: Timer?
    /// The app in front, kept from macOS's announcements: asking NSWorkspace each time is a
    /// round trip to a system service, and the bar checks several times a second.
    private(set) var front: NSRunningApplication? = NSWorkspace.shared.frontmostApplication
    private var lastLingerCheck = Date.distantPast
    private var checkingLingering = false
    /// Faded-dot apps that were asked to quit: if they're still there, the menu offers Force Quit.
    @Published private(set) var askedToQuit: Set<String> = []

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
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let activated = name == NSWorkspace.didActivateApplicationNotification
                Task { @MainActor in
                    if activated, let app { self?.front = app }
                    self?.refresh()
                    // An app that turns into a normal app (or back) does so as its window opens
                    // or closes, which changes the app in front: look again once it's settled.
                    if activated { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.refresh() } }
                }
            }
        }
        // Some background apps (TickTick, for one) turn into normal apps and back while they
        // run, and macOS posts no notification for that. Besides the look after each
        // activation, check every 10 s; each check asks macOS about every running app.
        // (Observing NSRunningApplication.activationPolicy instead crashed inside AppKit.)
        recheck = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, !DockUIState.shared.animationsPaused else { return }
                self.refresh()
                // Quitting apps trigger a check on their own; this only catches helpers that
                // finish later. Each check starts `lsappinfo`, so not too often.
                if Date().timeIntervalSince(self.lastLingerCheck) > 60 { self.refreshLingering() }
            }
        }
        recheck?.tolerance = 2
        refreshLingering()
        // An app that just quit either disappears or stays with a faded dot.
        nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.refreshLingering() }
        }
    }

    private func refreshLingering() {
        guard !Demo.isOn, !checkingLingering else { return }
        checkingLingering = true
        lastLingerCheck = Date()
        Task {
            let found = await Task.detached(priority: .utility) { LingeringApps.read() }.value
            checkingLingering = false
            guard let found else { return }
            let list = found.filter { !runningIDs.contains($0.id) }.map { app in
                DockApp(id: app.id, url: app.url,
                        name: FileManager.default.displayName(atPath: app.url.path).replacingOccurrences(of: ".app", with: ""))
            }
            let stillHere = askedToQuit.intersection(list.map(\.id))
            if stillHere != askedToQuit { askedToQuit = stillHere }
            guard list != lingering else { return }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { lingering = list }
        }
    }

    /// Stops what an app left running, so its icon goes away.
    func quitLingering(_ app: DockApp, force: Bool = false) {
        guard isLingering(app.id) else { return }
        Task {
            await Task.detached { LingeringApps.quit(app.id, force: force) }.value
            try? await Task.sleep(for: .seconds(1.5))
            askedToQuit.insert(app.id)
            refreshLingering()
        }
    }

    func isLingering(_ id: String) -> Bool { !runningIDs.contains(id) && lingering.contains { $0.id == id } }

    /// Apps in the bar that aren't pinned: the running ones, then those that only left helpers.
    func unpinnedApps(_ pinned: [String]) -> [DockApp] {
        let left = lingering.filter { isLingering($0.id) && !($0.id == NowPlaying.bundleID && ConfigStore.shared.isEnabled(.nowplaying)) }
        return (running.filter { !coveredByCard($0.id) } + left).filter { !pinned.contains($0.id) }
    }

    func refresh() {
        var seen = Set<String>()
        var list: [DockApp] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let id = app.bundleIdentifier, let url = app.bundleURL, !seen.contains(id) else { continue }
            seen.insert(id)
            list.append(DockApp(id: id, url: url, name: app.localizedName ?? url.deletingPathExtension().lastPathComponent))
        }
        // Apps slide in and out of the bar like in Apple's Dock.
        if list.map(\.id) != running.map(\.id) {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) {
                running = list
                runningIDs = seen
            }
        } else if seen != runningIDs {
            runningIDs = seen
        }
        let frontID = front?.bundleIdentifier
        if frontID != activeID { activeID = frontID }   // publishing redraws the bar
    }

    func pinnedApps(_ ids: [String]) -> [DockApp] {
        ids.compactMap(app(for:))
    }

    /// Spotify while it's open and the Now Playing card is in the bar: the card stands in
    /// for its icon. A pinned icon comes back when Spotify quits, to open it again.
    func coveredByCard(_ id: String) -> Bool {
        id == NowPlaying.bundleID && runningIDs.contains(id) && ConfigStore.shared.isEnabled(.nowplaying)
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
        let style = Self.colorStyle(for: app.id)
        let key = "\(app.id)|\(style)"
        if let i = iconCache[key] { return i }
        var i = NSImage(contentsOf: Self.customIconURL(app.id)) ?? NSWorkspace.shared.icon(forFile: app.url.path)
        if !style.isEmpty, let recoloured = Self.recolour(i, style) { i = recoloured }
        i.size = NSSize(width: 128, height: 128)
        iconCache[key] = i
        return i
    }

    // MARK: Icon colours

    /// Tints offered in the menus (Apple's system colours).
    static let tints: [(name: String, hex: String)] = [
        ("Red", "#FF3B30"), ("Orange", "#FF9500"), ("Yellow", "#FFCC00"), ("Green", "#34C759"),
        ("Mint", "#00C7BE"), ("Teal", "#30B0C7"), ("Blue", "#007AFF"), ("Indigo", "#5856D6"),
        ("Purple", "#AF52DE"), ("Pink", "#FF2D55"), ("Graphite", "#8E8E93"),
    ]

    /// This app's colour: its own choice, or the one for all apps.
    static func colorStyle(for id: String) -> String {
        let c = ConfigStore.shared.config
        return c.appIconColors[id] ?? c.iconColor
    }

    /// Sets one app's colour (nil follows the all-apps choice).
    func setColor(_ style: String?, for id: String) {
        ConfigStore.shared.config.appIconColors[id] = style
        iconVersion += 1
    }

    func setColorForAll(_ style: String) {
        ConfigStore.shared.config.iconColor = style
        iconVersion += 1
    }

    private static let ciContext = CIContext()

    /// Debug aid: draws the pinned apps in every colour style to one PNG.
    static func writeIconSheet(to path: String, cell: CGFloat = 64) {
        let apps = Array(shared.running.prefix(6))
        let styles = ["", "mono"] + tints.map(\.hex)
        let size = NSSize(width: cell * CGFloat(apps.count), height: cell * CGFloat(styles.count))
        let sheet = NSImage(size: size)
        sheet.lockFocus()
        NSColor(white: 0.1, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()
        for (r, style) in styles.enumerated() {
            for (c, app) in apps.enumerated() {
                var i = NSImage(contentsOf: customIconURL(app.id)) ?? NSWorkspace.shared.icon(forFile: app.url.path)
                if !style.isEmpty, let x = recolour(i, style) { i = x }
                i.draw(in: NSRect(x: CGFloat(c) * cell + 4, y: size.height - CGFloat(r + 1) * cell + 4, width: cell - 8, height: cell - 8))
            }
        }
        sheet.unlockFocus()
        if let tiff = sheet.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: path))
        }
    }

    /// "mono" keeps the icon's light and shade in grey; a "#RRGGBB" tint redraws it in
    /// shades of that colour, like the tinted icons in recent macOS.
    /// The icon in grey, opaque, with its tones squeezed into floor...1 (no rim at the edges).
    private static func lifted(_ input: CIImage, floor f: CGFloat) -> CIImage {
        input.applyingFilter("CIColorControls", parameters: ["inputSaturation": 0])
            .unpremultiplyingAlpha()
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 1 - f, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: 1 - f, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 1 - f, w: 0),
                "inputBiasVector": CIVector(x: f, y: f, z: f, w: 0),
            ])
            .settingAlphaOne(in: input.extent)
    }

    private static func recolour(_ image: NSImage, _ style: String) -> NSImage? {
        // Ask for the 512 px artwork: with no size the icon hands back its 32 pt
        // version, which looked soft once tinted.
        var rect = NSRect(x: 0, y: 0, width: 512, height: 512)
        guard let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: [.interpolation: NSImageInterpolation.high.rawValue]) else { return nil }
        let input = CIImage(cgImage: cg)
        let output: CIImage
        if style == "mono" {
            // Grey, with blacks lifted to a soft charcoal.
            output = lifted(input, floor: 0.12)
                .applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: input])
        } else if let color = NSColor(hexString: style), let ci = CIColor(color: color) {
            // Overlay the colour on the grey icon, with its darkest tones lifted first: shadows
            // become a deep shade of the colour (not black), mid tones take the colour and
            // white stays white. Soft and even, like a hand-made flat icon. Then keep only the
            // icon's own shape.
            let fill = CIImage(color: ci).cropped(to: input.extent)
            output = fill.applyingFilter("CIOverlayBlendMode", parameters: [kCIInputBackgroundImageKey: lifted(input, floor: 0.3)])
                .applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: input])
        } else {
            return nil
        }
        guard let out = ciContext.createCGImage(output, from: input.extent) else { return nil }
        return NSImage(cgImage: out, size: image.size)
    }

    // MARK: Custom icons
    //
    // Only Dockyard shows them: the app itself, Finder and Launchpad keep the original.

    /// Bumped when an icon changes, so icon views redraw.
    @Published private(set) var iconVersion = 0

    static var iconsDirectory: URL { Sandbox.dataDirectory.appendingPathComponent("Icons", isDirectory: true) }
    static func customIconURL(_ id: String) -> URL { iconsDirectory.appendingPathComponent("\(id).png") }

    func hasCustomIcon(_ id: String) -> Bool { FileManager.default.fileExists(atPath: Self.customIconURL(id).path) }

    /// Asks for an image (or an app, to borrow its icon) and uses it for this app.
    func chooseIcon(for app: DockApp) {
        let panel = NSOpenPanel()
        panel.title = "Choose an icon for \(app.name)"
        panel.message = "Pick an image, or an app to use its icon."
        panel.allowedContentTypes = [.image, .application, .icns]
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        setIcon(for: app.id, from: url)
    }

    /// Uses the image (or the app's icon) at `url` for the app with this bundle ID.
    @discardableResult
    func setIcon(for id: String, from url: URL) -> Bool {
        let isApp = url.pathExtension == "app"
        let source = isApp ? NSWorkspace.shared.icon(forFile: url.path) : NSImage(contentsOf: url)
        guard let source, let png = Self.iconPNG(from: source, borrowed: isApp) else { return false }
        try? FileManager.default.createDirectory(at: Self.iconsDirectory, withIntermediateDirectories: true)
        guard (try? png.write(to: Self.customIconURL(id), options: .atomic)) != nil else { return false }
        iconCache = iconCache.filter { !$0.key.hasPrefix("\(id)|") }
        iconVersion += 1
        return true
    }

    func resetIcon(for app: DockApp) {
        try? FileManager.default.removeItem(at: Self.customIconURL(app.id))
        iconCache = iconCache.filter { !$0.key.hasPrefix("\(app.id)|") }
        iconVersion += 1
    }

    /// 512×512 PNG. App icons and images with transparent corners are used as they are;
    /// a plain opaque picture is rounded and inset to sit on the same grid as macOS icons.
    private static func iconPNG(from image: NSImage, borrowed: Bool) -> Data? {
        let side = 512
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        let canvas = NSRect(x: 0, y: 0, width: side, height: side)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        if borrowed || hasTransparentCorner(image) {
            image.draw(in: fit(image.size, in: canvas), from: .zero, operation: .sourceOver, fraction: 1)
        } else {
            let body = canvas.insetBy(dx: CGFloat(side) * 0.098, dy: CGFloat(side) * 0.098)   // macOS's 824/1024 grid
            NSBezierPath(roundedRect: body, xRadius: body.width * 0.225, yRadius: body.width * 0.225).addClip()
            image.draw(in: fill(image.size, in: body), from: .zero, operation: .sourceOver, fraction: 1)
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    private static func hasTransparentCorner(_ image: NSImage) -> Bool {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let data = cg.dataProvider?.data, let ptr = CFDataGetBytePtr(data),
              cg.alphaInfo != .none, cg.alphaInfo != .noneSkipFirst, cg.alphaInfo != .noneSkipLast, cg.bitsPerPixel == 32 else { return false }
        let alphaFirst = [.first, .premultipliedFirst].contains(cg.alphaInfo)
        return ptr[alphaFirst ? 0 : 3] < 250   // top-left pixel
    }

    private static func fit(_ size: NSSize, in r: NSRect) -> NSRect {
        let k = min(r.width / max(size.width, 1), r.height / max(size.height, 1))
        let w = size.width * k, h = size.height * k
        return NSRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h)
    }

    private static func fill(_ size: NSSize, in r: NSRect) -> NSRect {
        let k = max(r.width / max(size.width, 1), r.height / max(size.height, 1))
        let w = size.width * k, h = size.height * k
        return NSRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h)
    }

    func open(_ app: DockApp) {
        if app.id == FinderWindow.bundleID, FinderWindow.openHere() { return }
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

extension NSColor {
    convenience init?(hexString: String) {
        var h = hexString.trimmingCharacters(in: .whitespaces)
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6, let v = Int(h, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1)
    }
}

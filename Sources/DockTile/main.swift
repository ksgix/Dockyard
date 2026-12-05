// DockTile: a tiny app whose icon in Apple's real Dock is a live widget.
// Which widget it shows comes from the DockTileKind key in its Info.plist
// (scripts/build-tiles.sh builds one .app per kind). Left-click shows a detail
// panel above the icon; right-click shows a custom menu.
import AppKit
import SwiftUI

enum TileKind: String {
    case clock, cpu
}

// MARK: - Data

@MainActor
final class TileModel: ObservableObject {
    @Published var now = Date()
    @Published var cpu: Double = 0
    @Published var history: [Double] = Array(repeating: 0, count: 24)
    private var prev: (UInt32, UInt32, UInt32, UInt32)?

    func tick() {
        now = Date()
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &load) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return }
        let t = load.cpu_ticks
        if let p = prev {
            let busy = Double(t.0 &- p.0) + Double(t.1 &- p.1) + Double(t.3 &- p.3)
            let total = busy + Double(t.2 &- p.2)
            if total > 0 {
                cpu = busy / total
                history.append(cpu)
                history.removeFirst()
            }
        }
        prev = t
    }
}

// MARK: - Dock icon views (drawn into a 128×128 tile)

struct ClockTile: View {
    @ObservedObject var model: TileModel
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.16), Color(white: 0.05)], startPoint: .top, endPoint: .bottom))
            VStack(spacing: 0) {
                Text(model.now, format: .dateTime.weekday(.abbreviated))
                    .font(.system(size: 17, weight: .bold)).foregroundStyle(.red).textCase(.uppercase)
                Text(model.now, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                    .font(.system(size: 30, weight: .semibold, design: .rounded)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .foregroundStyle(.white)
                Text(model.now, format: .dateTime.day().month(.abbreviated))
                    .font(.system(size: 15, weight: .medium)).foregroundStyle(.white.opacity(0.6))
            }
        }
        .padding(10)
    }
}

struct CPUTile: View {
    @ObservedObject var model: TileModel
    var body: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color(white: 0.08))
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Array(model.history.enumerated()), id: \.offset) { _, v in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(v > 0.8 ? Color.red : v > 0.5 ? .orange : .green)
                        .frame(height: max(2, 80 * v))
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
            Text("\(Int(model.cpu * 100))%")
                .font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(.white)
                .shadow(radius: 3)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, 14)
        }
        .padding(10)
    }
}

// MARK: - App

@MainActor
final class TileApp: NSObject, NSApplicationDelegate {
    let kind = TileKind(rawValue: Bundle.main.object(forInfoDictionaryKey: "DockTileKind") as? String ?? "") ?? .clock
    let model = TileModel()
    var timer: Timer?
    var panel: NSPanel?

    func applicationDidFinishLaunching(_ n: Notification) {
        let tileView: AnyView = switch kind {
        case .clock: AnyView(ClockTile(model: model))
        case .cpu: AnyView(CPUTile(model: model))
        }
        let host = NSHostingView(rootView: tileView.frame(width: 128, height: 128))
        host.frame = NSRect(x: 0, y: 0, width: 128, height: 128)
        NSApp.dockTile.contentView = host
        model.tick()
        NSApp.dockTile.display()
        timer = Timer.scheduledTimer(withTimeInterval: kind == .clock ? 5 : 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.model.tick()
                NSApp.dockTile.display()
            }
        }
    }

    // Right-click menu on the Dock icon.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let m = NSMenu()
        switch kind {
        case .clock:
            m.addItem(withTitle: model.now.formatted(date: .complete, time: .shortened), action: nil, keyEquivalent: "")
            m.addItem(.separator())
            m.addItem(item("Open Calendar") { Self.open("com.apple.iCal") })
            m.addItem(item("Open Clock") { Self.open("com.apple.clock") })
        case .cpu:
            m.addItem(withTitle: "CPU \(Int(model.cpu * 100))%", action: nil, keyEquivalent: "")
            m.addItem(.separator())
            m.addItem(item("Open Activity Monitor") { Self.open("com.apple.ActivityMonitor") })
        }
        return m
    }

    // Left-click on the Dock icon (while running) shows a detail panel above it.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        togglePanel()
        return false
    }

    func applicationDidResignActive(_ n: Notification) { panel?.orderOut(nil) }

    private func togglePanel() {
        if let panel, panel.isVisible { panel.orderOut(nil); return }
        let content: AnyView = switch kind {
        case .clock: AnyView(ClockDetail(model: model))
        case .cpu: AnyView(CPUDetail(model: model))
        }
        let p = panel ?? NSPanel(contentRect: .zero, styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        p.isMovableByWindowBackground = true
        p.level = .popUpMenu
        p.contentView = NSHostingView(rootView: content.padding(16).frame(width: 260))
        p.setContentSize(p.contentView!.fittingSize)
        let mouse = NSEvent.mouseLocation
        p.setFrameOrigin(NSPoint(x: mouse.x - p.frame.width / 2, y: mouse.y + 40))
        panel = p
        p.makeKeyAndOrderFront(nil)
    }

    private func item(_ title: String, _ action: @escaping () -> Void) -> NSMenuItem {
        let i = ClosureMenuItem(title: title, action: #selector(ClosureMenuItem.fire), keyEquivalent: "")
        i.target = i
        i.handler = action
        return i
    }

    static func open(_ id: String) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }
}

final class ClosureMenuItem: NSMenuItem {
    var handler: (() -> Void)?
    @objc func fire() { handler?() }
}

struct ClockDetail: View {
    @ObservedObject var model: TileModel
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.now, format: .dateTime.hour().minute().second()).font(.system(size: 34, weight: .semibold)).monospacedDigit()
            Text(model.now, format: .dateTime.weekday(.wide).day().month(.wide).year()).foregroundStyle(.secondary)
            Text("Week \(Calendar.current.component(.weekOfYear, from: model.now))").font(.caption).foregroundStyle(.tertiary)
        }
    }
}

struct CPUDetail: View {
    @ObservedObject var model: TileModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("CPU \(Int(model.cpu * 100))%").font(.title2.bold()).monospacedDigit()
            ProgressView(value: model.cpu)
            Text("\(ProcessInfo.processInfo.activeProcessorCount) cores · up \(Int(ProcessInfo.processInfo.systemUptime / 3600))h")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = TileApp()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
}

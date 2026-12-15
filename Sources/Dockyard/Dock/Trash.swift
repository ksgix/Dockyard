// The Trash at the right end of the bar, as in Apple's Dock: click to open it, drop files to
// delete them, right-click to empty it.
import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class Trash: ObservableObject {
    static let shared = Trash()

    @Published private(set) var isFull = false
    @Published private(set) var emptying = false

    nonisolated static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")

    private init() { tick() }

    /// Called every second with the cards. Two `lstat` calls, so it costs next to nothing.
    func tick() {
        let full = !Demo.isOn && Self.itemCount(in: Self.folder) > 0
        if full != isFull { isFull = full }
    }

    /// How many items a folder holds, not counting Finder's own .DS_Store. Looking inside the
    /// Trash needs Full Disk Access, but a folder's link count doesn't: on APFS it's the
    /// number of entries plus 2.
    nonisolated static func itemCount(in folder: URL) -> Int {
        var info = stat(), hidden = stat()
        guard lstat(folder.path, &info) == 0 else { return 0 }
        let finderFile = lstat(folder.appendingPathComponent(".DS_Store").path, &hidden) == 0 ? 1 : 0
        return max(0, Int(info.st_nlink) - 2 - finderFile)
    }

    func open() { NSWorkspace.shared.open(Self.folder) }

    /// Moves files to the Trash, where Finder's Put Back works on them. A disk is ejected
    /// instead, as in Apple's Dock.
    func take(_ urls: [URL]) {
        guard !Demo.isOn, !Sandbox.isOn else { return }
        let isDisk = { (url: URL) in (try? url.resourceValues(forKeys: [.isVolumeKey]))?.isVolume == true }
        for disk in urls.filter(isDisk) {
            FileManager.default.unmountVolume(at: disk, options: [.allPartitionsAndEjectDisk, .withoutUI]) { error in
                guard let message = error?.localizedDescription else { return }
                Task { @MainActor in Self.alert("“\(disk.lastPathComponent)” couldn’t be ejected", message) }
            }
        }
        let files = urls.filter { !isDisk($0) }
        guard !files.isEmpty else { return }
        NSWorkspace.shared.recycle(files) { _, error in
            let message = error?.localizedDescription
            Task { @MainActor in
                Trash.shared.tick()
                if let message { Self.alert("Some items couldn’t be moved to the Trash", message) }
            }
        }
    }

    /// Asks first: this can't be undone. Finder does the emptying, so it also covers the
    /// Trash on other disks.
    func confirmAndEmpty() {
        guard !Demo.isOn, !Sandbox.isOn, !emptying else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Are you sure you want to permanently erase the items in the Trash?"
        alert.informativeText = "You can’t undo this action."
        let empty = alert.addButton(withTitle: "Empty Trash")
        empty.hasDestructiveAction = true
        empty.keyEquivalent = ""          // Return must not erase anything
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        if Self.run(alert) == .alertFirstButtonReturn { emptyNow() }
    }

    private func emptyNow() {
        emptying = true
        Task {
            let result = await AppleScript.runInBackground(Self.emptyScript)
            emptying = false
            tick()
            guard case .failure(let e) = result, e.code != -128 else { return }   // -128: cancelled in Finder
            Self.alert("The Trash couldn’t be emptied", e.code == -1743
                ? "Allow Dockyard to control Finder in System Settings → Privacy & Security → Automation."
                : e.message.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    nonisolated static let emptyScript = """
    with timeout of 3600 seconds
      tell application "Finder" to empty trash
    end timeout
    """

    private static func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        _ = run(a)
    }

    /// Shows a dialog, then hands the keyboard back to the app you were in. Otherwise
    /// Dockyard would stay active and get your next ⌘Q.
    private static func run(_ alert: NSAlert) -> NSApplication.ModalResponse {
        let previous = NSWorkspace.shared.frontmostApplication
        NSApp.activate(ignoringOtherApps: true)
        let answer = alert.runModal()
        if let previous, previous != .current { previous.activate() }
        return answer
    }

    /// Apple's own Trash pictures.
    static func image(full: Bool) -> NSImage {
        let file = "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/\(full ? "FullTrashIcon" : "TrashIcon").icns"
        return NSImage(contentsOfFile: file) ?? NSImage(named: full ? NSImage.trashFullName : NSImage.trashEmptyName) ?? NSImage()
    }
}

struct TrashIcon: View {
    let size: CGFloat
    @ObservedObject private var trash = Trash.shared
    @State private var hovering = false
    @State private var targeted = false

    private static let empty = Trash.image(full: false)
    private static let full = Trash.image(full: true)

    var body: some View {
        Image(nsImage: trash.isFull ? Self.full : Self.empty)
            .resizable().interpolation(.high)
            .frame(width: size, height: size)
            .opacity(trash.emptying ? 0.5 : 1)
            .brightness(targeted ? -0.2 : 0)
            .scaleEffect(targeted ? 1.2 : hovering ? 1.1 : 1, anchor: .bottom)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hovering)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: targeted)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .help("Trash")
            .onTapGesture { trash.open() }
            .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
                Task { @MainActor in
                    var urls: [URL] = []
                    for p in providers {
                        if let url = await Self.url(from: p) { urls.append(url) }
                    }
                    trash.take(urls)   // together, so it's one step
                }
                return true
            }
            .contextMenu {
                Text("Trash")
                Divider()
                Button("Open") { trash.open() }
                Button("Empty Trash…") { trash.confirmAndEmpty() }
                    .disabled(!trash.isFull || trash.emptying)
                Divider()
                Button("Remove from Dock") { ConfigStore.shared.config.showTrash = false }
            }
    }

    private static func url(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { done in
            _ = provider.loadObject(ofClass: URL.self) { url, _ in done.resume(returning: url) }
        }
    }
}

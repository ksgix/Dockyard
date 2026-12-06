import AppKit
import SwiftUI

/// Sandbox mode: a separate build ("Dockyard Sandbox.app", its own bundle ID) that keeps
/// all data in its own folder, never touches the macOS Dock, Keychain or login items,
/// and disables destructive actions such as emptying the Trash.
enum Sandbox {
    static let isOn: Bool =
        (Bundle.main.object(forInfoDictionaryKey: "DockyardSandbox") as? Bool) == true
        || ProcessInfo.processInfo.environment["DOCKYARD_SANDBOX"] == "1"
        || CommandLine.arguments.contains("--sandbox")

    static let dataDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent(isOn ? "Dockyard-Sandbox" : "Dockyard", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static let disabledNote = "Disabled in Sandbox mode."
}

/// `--demo`: made-up data in every card, for screenshots. Reads nothing personal, saves
/// nothing, and leaves Apple's Dock and other windows alone (see Support/Demo.swift).
enum Demo {
    static let isOn = CommandLine.arguments.contains("--demo")
}

enum Fmt {
    static func tokens(_ n: Int) -> String {
        let d = Double(n)
        if d >= 1e9 { return String(format: "%.1fB", d / 1e9) }
        if d >= 1e6 { return String(format: "%.1fM", d / 1e6) }
        if d >= 1e3 { return String(format: "%.1fK", d / 1e3) }
        return "\(n)"
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let m = max(0, Int(seconds) / 60)
        let h = m / 60
        return h > 0 ? "\(h)h \(m % 60)m" : "\(m)m"
    }

    static func clock(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    static func bytes(_ b: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: b, countStyle: .memory)
    }

    static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()
}

enum AppleScript {
    struct Failure: Error { let code: Int; let message: String }

    /// Runs on the main thread (NSAppleScript is not thread-safe).
    @MainActor
    static func run(_ source: String) -> Result<String, Failure> {
        var err: NSDictionary?
        guard let script = NSAppleScript(source: source) else {
            return .failure(Failure(code: -1, message: "Could not compile script"))
        }
        let result = script.executeAndReturnError(&err)
        if let err {
            return .failure(Failure(
                code: err[NSAppleScript.errorNumber] as? Int ?? -1,
                message: err[NSAppleScript.errorMessage] as? String ?? "AppleScript error"
            ))
        }
        return .success(result.stringValue ?? "")
    }

    private static let queue = DispatchQueue(label: "dockyard.osascript")

    /// Runs a script via osascript on a background queue, so a pending macOS
    /// permission prompt (or a slow app) can never freeze the dock.
    static func runInBackground(_ source: String) async -> Result<String, Failure> {
        await withCheckedContinuation { cont in
            queue.async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                p.arguments = ["-e", source]
                let out = Pipe(), err = Pipe()
                p.standardOutput = out
                p.standardError = err
                do { try p.run() } catch {
                    cont.resume(returning: .failure(Failure(code: -1, message: error.localizedDescription)))
                    return
                }
                let outData = out.fileHandleForReading.readDataToEndOfFile()
                let errData = err.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                let stdout = String(data: outData, encoding: .utf8) ?? ""
                if p.terminationStatus == 0 {
                    // osascript adds a trailing newline.
                    cont.resume(returning: .success(stdout.hasSuffix("\n") ? String(stdout.dropLast()) : stdout))
                } else {
                    let msg = String(data: errData, encoding: .utf8) ?? ""
                    // Errors look like "...: execution error: Not authorized ... (-1743)"
                    let code = msg.range(of: #"\((-?\d+)\)\s*$"#, options: .regularExpression)
                        .flatMap { Int(msg[$0].trimmingCharacters(in: CharacterSet(charactersIn: "() \n"))) } ?? -1
                    cont.resume(returning: .failure(Failure(code: code, message: msg)))
                }
            }
        }
    }
}

enum Links {
    static func open(_ s: String) {
        if let url = URL(string: s) { NSWorkspace.shared.open(url) }
    }

    static func openApp(_ bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}

/// Small section header used inside widget popovers.
struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
    }
}

/// Text field + button for adding a task/reminder from a popover.
struct AddField: View {
    let placeholder: String
    let onSubmit: (String) -> Void
    @State private var text = ""

    var body: some View {
        HStack {
            TextField(placeholder, text: $text)
                .textFieldStyle(.roundedBorder)
                .onSubmit(submit)
            Button(action: submit) { Image(systemName: "plus") }
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func submit() {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        onSubmit(t)
        text = ""
    }
}

/// Small numeric badge.
struct CountBadge: View {
    let count: Int
    var color: Color = .red
    var body: some View {
        Text("\(count)")
            .font(.system(size: 10, weight: .bold))
            .monospacedDigit()
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Capsule().fill(color))
            .foregroundStyle(.white)
    }
}

/// Placeholder shown when a widget needs setup.
struct SetupHint: View {
    let message: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(message).font(.callout).foregroundStyle(.secondary)
            Button("Open Settings…") { SettingsWindowController.shared.show() }
        }
    }
}

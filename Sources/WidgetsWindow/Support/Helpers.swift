import AppKit
import SwiftUI

/// Sandbox mode: a separate build ("Widgets Window Sandbox.app", its own bundle ID) that keeps
/// all data in its own folder and never touches the macOS Dock, the Keychain or login items.
enum Sandbox {
    static let isOn: Bool =
        (Bundle.main.object(forInfoDictionaryKey: "WidgetsWindowSandbox") as? Bool) == true
        || ProcessInfo.processInfo.environment["WIDGETS_WINDOW_SANDBOX"] == "1"
        || CommandLine.arguments.contains("--sandbox")

    static let dataDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent(isOn ? "Dockyard-Sandbox" : "Dockyard", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static let disabledNote = "Disabled in Sandbox mode."
}

/// `--demo`: made-up data in every widget, for screenshots. Reads nothing personal and saves
/// nothing (see Support/Demo.swift).
enum Demo {
    static let isOn = CommandLine.arguments.contains("--demo")
}

enum Links {
    static func open(_ s: String) {
        if let url = URL(string: s) { NSWorkspace.shared.open(url) }
    }
}

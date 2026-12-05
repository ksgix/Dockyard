// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Dockyard",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Dockyard",
            path: "Sources/Dockyard",
            // The widgets from before the card bar, kept on disk but no longer built.
            exclude: ["Widgets", "Dock/WidgetTile.swift"]
        ),
        // Prototype: an app whose icon in Apple's real Dock is a live widget.
        .executableTarget(
            name: "DockTile",
            path: "Sources/DockTile"
        ),
        // Prototype: wide widgets floated over spacer tiles in Apple's real Dock.
        .executableTarget(
            name: "DockOverlay",
            path: "Sources/DockOverlay"
        ),
    ]
)

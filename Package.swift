// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "WidgetsWindow",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "WidgetsWindow",
            path: "Sources/WidgetsWindow"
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

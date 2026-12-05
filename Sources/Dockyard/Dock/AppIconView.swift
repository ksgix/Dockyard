import SwiftUI

struct AppIconView: View {
    let app: DockApp
    let pinned: Bool

    @ObservedObject private var apps = AppsModel.shared
    @ObservedObject private var store = ConfigStore.shared
    @ObservedObject private var ui = DockUIState.shared
    @State private var hovering = false
    @State private var bounce = false

    var body: some View {
        let size = (store.config.iconSize * ui.fitScale).rounded()
        let isRunning = apps.runningIDs.contains(app.id)

        let icon = Image(nsImage: apps.icon(for: app)).resizable().interpolation(.high)
        icon
            .frame(width: size, height: size)
            .scaleEffect(hovering ? 1.1 : 1, anchor: .bottom)
            .offset(y: bounce ? -12 : 0)
            // The running dot hangs below the icon, so icons and cards share a centre line.
            .overlay(alignment: .bottom) {
                Circle()
                    .fill(Color.white.opacity(isRunning ? 0.8 : 0))
                    .frame(width: 4, height: 4)
                    .offset(y: 8)
            }
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hovering)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .help(app.name)
            .onTapGesture {
                if !isRunning {
                    withAnimation(.easeOut(duration: 0.2)) { bounce = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { bounce = false }
                    }
                }
                apps.open(app)
            }
            .modifier(PinnedDrag(app: app, pinned: pinned, image: icon, size: size))
            .contextMenu { menu(isRunning: isRunning) }
    }

    @ViewBuilder
    private func menu(isRunning: Bool) -> some View {
        Text(app.name)
        Divider()
        if apps.isPinned(app.id) {
            Button("Move Left") { apps.move(app.id, by: -1) }
            Button("Move Right") { apps.move(app.id, by: 1) }
            Button("Remove from Dock") { apps.unpin(app.id) }
        } else {
            Button("Keep in Dock") { apps.pin(app.id) }
        }
        Button("Show in Finder") { apps.reveal(app) }
        if isRunning {
            Divider()
            Button("Hide") { apps.hide(app) }
            Button("Quit") { apps.quit(app) }
        }
    }
}

/// Pinned apps can be dragged to a new place, or off the bar to unpin them.
private struct PinnedDrag: ViewModifier {
    let app: DockApp
    let pinned: Bool
    let image: Image
    let size: CGFloat

    func body(content: Content) -> some View {
        if pinned {
            content.dockItem(.app(app.id)) { AnyView(image.frame(width: size, height: size)) }
        } else {
            content
        }
    }
}

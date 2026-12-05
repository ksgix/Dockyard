import SwiftUI

struct AppIconView: View {
    let app: DockApp
    let pinned: Bool

    @ObservedObject private var apps = AppsModel.shared
    @ObservedObject private var store = ConfigStore.shared
    @State private var hovering = false
    @State private var bounce = false

    var body: some View {
        let size = store.config.iconSize
        let isRunning = apps.runningIDs.contains(app.id)

        VStack(spacing: 2) {
            Image(nsImage: apps.icon(for: app))
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .scaleEffect(hovering ? 1.12 : 1, anchor: .bottom)
                .offset(y: bounce ? -10 : 0)
            Circle()
                .fill(Color.primary.opacity(isRunning ? 0.75 : 0))
                .frame(width: 4, height: 4)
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

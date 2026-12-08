// An app folder: the card shows the first four app icons; the mini window shows every
// app in the folder, and a click there opens it.
import AppKit
import SwiftUI

enum Folder {
    /// Installed apps from Settings → Widgets → App folder.
    @MainActor static var apps: [String] {
        ConfigStore.shared.config.folderApps.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
    }
}

struct FolderDetail: View {
    var body: some View {
        let apps = Folder.apps
        DetailCard(title: "Apps") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 12) {
                ForEach(apps, id: \.self) { id in
                    Button {
                        Apps.open(id)
                        CardPopover.shared.hide(force: true)
                    } label: {
                        VStack(spacing: 4) {
                            if let icon = Apps.icon(id) { Image(nsImage: icon).resizable().frame(width: 46, height: 46) }
                            Text(Apps.name(id)).font(.system(size: 10)).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// An app folder: four app icons in one Dock slot (click one to open it); the mini
// window shows every app in the folder.
// Apps: `defaults write app.dockyard.tile.overlay folder -array com.apple.finder com.apple.Music …`
import AppKit
import SwiftUI

enum Folder {
    static let defaultApps = ["com.apple.finder", "com.apple.Music", "com.apple.Photos", "com.apple.mail",
                              "com.apple.FaceTime", "com.apple.Maps", "com.apple.AddressBook", "com.apple.TV"]

    static var apps: [String] {
        (UserDefaults.standard.stringArray(forKey: "folder") ?? defaultApps)
            .filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
    }
}

struct FolderWidget: View {
    let s: CGFloat
    var body: some View {
        let apps = Array(Folder.apps.prefix(4))
        let pad = 4 * s, gap = 3 * s
        GeometryReader { g in
            let cell = (g.size.width - 2 * pad - gap) / 2
            LazyVGrid(columns: [GridItem(.fixed(cell), spacing: gap), GridItem(.fixed(cell), spacing: gap)], spacing: gap) {
                ForEach(apps, id: \.self) { id in
                    Button { Apps.open(id) } label: {
                        if let icon = Apps.icon(id) {
                            Image(nsImage: icon).resizable().interpolation(.high).frame(width: cell, height: cell)
                        }
                    }
                    .buttonStyle(.plain)
                    .help(Apps.name(id))
                }
            }
            .padding(pad)
        }
        .background(
            RoundedRectangle(cornerRadius: 11 * s, style: .continuous)
                .fill(.white.opacity(0.16))
                .overlay(RoundedRectangle(cornerRadius: 11 * s, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
        )
    }
}

struct FolderDetail: View {
    var body: some View {
        let apps = Folder.apps
        DetailCard(title: "Apps") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 12) {
                ForEach(apps, id: \.self) { id in
                    Button { Apps.open(id) } label: {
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

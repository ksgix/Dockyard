// The apps kept in Apple's Dock, which Dockyard brings over when it starts. Only reads them.
import Foundation

enum SystemDockApps {
    /// Bundle IDs of the apps kept in Apple's Dock, in its order. Finder isn't in the list:
    /// Apple's Dock always shows it. Empty if the list can't be read.
    static func read() -> [String] {
        parse(CFPreferencesCopyAppValue("persistent-apps" as CFString, "com.apple.dock" as CFString))
            .filter { $0 != Bundle.main.bundleIdentifier }
    }

    /// Skips spacers and repeats.
    static func parse(_ value: Any?) -> [String] {
        guard let tiles = value as? [[String: Any]] else { return [] }
        var ids: [String] = []
        for tile in tiles where tile["tile-type"] as? String == "file-tile" {
            guard let data = tile["tile-data"] as? [String: Any],
                  let id = data["bundle-identifier"] as? String ?? appID(data["file-data"]),
                  !ids.contains(id) else { continue }
            ids.append(id)
        }
        return ids
    }

    private static func appID(_ fileData: Any?) -> String? {
        guard let s = (fileData as? [String: Any])?["_CFURLString"] as? String else { return nil }
        let url = s.hasPrefix("/") ? URL(fileURLWithPath: s) : URL(string: s)
        return url.flatMap { Bundle(url: $0)?.bundleIdentifier }
    }

    /// Adds the kept apps Dockyard hasn't brought over before (`seen`), each next to its
    /// neighbour in Apple's Dock. Never removes or reorders what's already pinned, and an app
    /// unpinned in Dockyard since then stays out.
    static func merge(kept: [String], into pinned: [String], seen: [String]) -> [String] {
        var result = pinned
        for (i, id) in kept.enumerated() where !result.contains(id) && !seen.contains(id) {
            if let before = kept[..<i].last(where: result.contains), let at = result.firstIndex(of: before) {
                result.insert(id, at: at + 1)
            } else if let after = kept[(i + 1)...].first(where: result.contains), let at = result.firstIndex(of: after) {
                result.insert(id, at: at)
            } else {
                result.append(id)
            }
        }
        return result
    }
}

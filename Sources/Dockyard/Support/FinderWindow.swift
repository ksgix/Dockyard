// Finder is always running, so opening it only brings it forward. If its windows are all
// on other desktops, nothing visible happens. In that case Dockyard picks Finder's own
// "New Finder Window" menu item, which opens a window on the desktop you're on.
import AppKit
import ApplicationServices

@MainActor
enum FinderWindow {
    static let bundleID = "com.apple.finder"

    /// True if it opened a window here. False if Finder should just be opened the normal
    /// way: it has a window on this desktop or a minimised one, or Accessibility is off.
    static func openHere() -> Bool {
        guard AXIsProcessTrusted(),
              let finder = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
              !hasWindowHere(finder.processIdentifier) else { return false }
        let app = AXUIElementCreateApplication(finder.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 1)   // don't hang the bar if Finder is busy
        let windows = value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        if windows.contains(where: { value($0, kAXMinimizedAttribute) as? Bool == true }) { return false }
        guard let item = newWindowItem(app),
              AXUIElementPerformAction(item, kAXPressAction as CFString) == .success else { return false }
        AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        return true
    }

    /// Finder's desktop isn't on the normal window level, and its menu bar stand-ins are
    /// only 30 pt high.
    private static func hasWindowHere(_ pid: pid_t) -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { w in
            guard w[kCGWindowOwnerPID as String] as? pid_t == pid, w[kCGWindowLayer as String] as? Int == 0,
                  let bounds = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: bounds) else { return false }
            return r.height > 100
        }
    }

    /// The menu item with the plain ⌘N shortcut, so this works in every language.
    private static func newWindowItem(_ app: AXUIElement) -> AXUIElement? {
        guard let bar = value(app, kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return nil }
        for title in children(bar as! AXUIElement) {
            for menu in children(title) {
                if let item = children(menu).first(where: {
                    value($0, kAXMenuItemCmdCharAttribute) as? String == "N" && value($0, kAXMenuItemCmdModifiersAttribute) as? Int == 0
                }) { return item }
            }
        }
        return nil
    }

    private static func children(_ el: AXUIElement) -> [AXUIElement] { value(el, kAXChildrenAttribute) as? [AXUIElement] ?? [] }

    private static func value(_ el: AXUIElement, _ attr: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success ? v : nil
    }
}

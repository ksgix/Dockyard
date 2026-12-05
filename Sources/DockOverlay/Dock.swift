// Reads Apple's Dock through its accessibility tree and works out where widgets go.
//
// Layout in the Dock (built by `lab/dock-tweaks.sh widgets`):
//   [apps …] [small spacer] [spacer × N] | [Downloads] [Trash]
// The run of full spacers is one block; widgets fill it left to right, each taking
// as many spacers as its width. A small spacer next to a block gets a separator line
// drawn over it, so the widgets sit between two "|" like a Dock section of their own.
import AppKit
import ApplicationServices

struct DockItem {
    let subrole: String
    let frame: CGRect   // accessibility coordinates: origin at the top-left of the main screen
}

struct DockLayout: Equatable {
    struct Slot: Equatable {
        let kind: WidgetKind
        let rect: CGRect        // where the widget is drawn (AX coordinates)
        let dockTop: CGFloat    // top of the Dock items, for placing the mini window above it
    }
    var slots: [Slot] = []
    var separators: [CGRect] = []
}

enum DockScanner {
    static func items() -> [DockItem] {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return [] }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        guard let list = children(app).first(where: { string($0, kAXRoleAttribute) == kAXListRole }) else { return [] }
        return children(list).compactMap { e in
            guard let p = value(e, kAXPositionAttribute, CGPoint.zero, .cgPoint),
                  let s = value(e, kAXSizeAttribute, CGSize.zero, .cgSize) else { return nil }
            return DockItem(subrole: string(e, kAXSubroleAttribute) ?? "", frame: CGRect(origin: p, size: s))
        }
    }

    static func layout(_ items: [DockItem], widgets: [WidgetConfig]) -> DockLayout {
        guard let reference = items.first(where: { $0.subrole == "AXApplicationDockItem" })?.frame else { return DockLayout() }
        let isFull = { (i: DockItem) in i.subrole == "AXSpacerDockItem" && i.frame.width >= reference.width * 0.8 }
        let isSmall = { (i: DockItem) in i.subrole == "AXSpacerDockItem" && i.frame.width < reference.width * 0.8 }

        // Runs of adjacent full spacers.
        var runs: [[CGRect]] = []
        var run: [CGRect] = []
        for item in items {
            if isFull(item) { run.append(item.frame) } else if !run.isEmpty { runs.append(run); run = [] }
        }
        if !run.isEmpty { runs.append(run) }

        // Fill the runs with widgets, in order.
        var out = DockLayout()
        var queue = widgets[...]
        for run in runs {
            var i = 0
            while let next = queue.first, i + next.width <= run.count {
                let span = run[i..<(i + next.width)].reduce(run[i]) { $0.union($1) }
                out.slots.append(.init(kind: next.kind, rect: iconRect(span, reference), dockTop: span.minY))
                i += next.width
                queue.removeFirst()
            }
        }

        // Separator lines over small spacers that touch a block.
        for (j, item) in items.enumerated() where isSmall(item) {
            let before = j > 0 && isFull(items[j - 1])
            let after = j + 1 < items.count && isFull(items[j + 1])
            guard before || after else { continue }
            let icon = iconRect(item.frame, reference)
            out.separators.append(CGRect(x: item.frame.midX - 0.5, y: icon.minY - 3, width: 1, height: icon.height + 5.5))
        }
        return out
    }

    /// Where icons are drawn inside a Dock item (or a span of items).
    /// Measured on macOS 26 at two Dock sizes (items 38×50 and 46×58): the visible icon is
    /// 77.5% of the item's width, centred, and its bottom sits 11 pt above the item's
    /// reported bottom (10 pt running-indicator area + 1 pt the Dock's rounded frames add).
    static func iconRect(_ span: CGRect, _ reference: CGRect) -> CGRect {
        let side = (reference.width * 0.775).rounded()
        let inset = (reference.width - side) / 2
        return CGRect(x: span.minX + inset, y: span.maxY - 11 - side, width: max(side, span.width - 2 * inset), height: side)
    }

    private static func children(_ e: AXUIElement) -> [AXUIElement] {
        var v: AnyObject?
        guard AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &v) == .success else { return [] }
        return v as? [AXUIElement] ?? []
    }
    private static func string(_ e: AXUIElement, _ name: String) -> String? {
        var v: AnyObject?
        guard AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success else { return nil }
        return v as? String
    }
    private static func value<T: BitwiseCopyable>(_ e: AXUIElement, _ name: String, _ initial: T, _ type: AXValueType) -> T? {
        var v: AnyObject?
        guard AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success, let v,
              CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var out = initial
        return withUnsafeMutableBytes(of: &out) { AXValueGetValue(v as! AXValue, type, $0.baseAddress!) } ? out : nil
    }
}

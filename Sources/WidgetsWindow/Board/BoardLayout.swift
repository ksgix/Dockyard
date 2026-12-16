// From places on the grid to points on the screen.
import CoreGraphics

struct BoardLayout: Equatable {
    static let cell: CGFloat = 88
    static let gap: CGFloat = 18
    static let step = cell + gap

    private(set) var frames: [String: CGRect] = [:]
    private(set) var size = CGSize.zero

    /// `whole`: the size of the grid to show while editing, rather than only what's used of it.
    init(_ items: [BoardItem], whole: (w: Int, h: Int)? = nil) {
        for i in items { frames[i.id] = Self.rect(i.at) }
        let used = whole ?? BoardGrid.bounds(items)
        size = CGSize(width: Self.length(used.w), height: Self.length(used.h))
    }

    static func rect(_ r: GridRect) -> CGRect {
        CGRect(x: CGFloat(r.x) * step, y: CGFloat(r.y) * step, width: length(r.w), height: length(r.h))
    }

    /// `n` cells with the gaps between them.
    static func length(_ n: Int) -> CGFloat { n <= 0 ? 0 : CGFloat(n) * cell + CGFloat(n - 1) * gap }

    /// How much to scale the board so it fits a screen with air around it.
    func scale(in screen: CGSize, most: CGFloat = 1.35) -> CGFloat {
        guard size.width > 0, size.height > 0 else { return 1 }
        return max(0.05, min(most, screen.width * 0.92 / size.width, screen.height * 0.84 / size.height))
    }
}

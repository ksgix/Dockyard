// Which widgets there are, how big each one is, and where they go.
import CoreGraphics

enum BoardKind: String, Codable, CaseIterable, Identifiable {
    // In packing order: all of them fill a 14 × 8 grid exactly, and without Polar the
    // rest fill 12 × 8. Claude goes under the tasks, which make room for it.
    case weather, clock, music, polar, tasks, reminders, habits, github, screentime, battery, claude

    var id: String { rawValue }

    /// Columns × rows.
    var span: (w: Int, h: Int) {
        switch self {
        case .weather: (5, 4)
        case .clock: (3, 3)
        case .music: (4, 3)
        case .polar: (2, 8)
        case .tasks: (4, 5)
        case .reminders: (3, 3)
        case .habits: (5, 2)
        case .github: (3, 2)
        case .screentime: (2, 2)
        case .battery: (3, 2)
        case .claude: (4, 1)
        }
    }

    var title: String {
        switch self {
        case .weather: "Weather"
        case .clock: "Clock"
        case .music: "Music"
        case .polar: "Polar"
        case .tasks: "TickTick tasks"
        case .reminders: "Calendar and reminders"
        case .habits: "TickTick habits"
        case .github: "GitHub"
        case .screentime: "Screen time"
        case .battery: "Battery"
        case .claude: "Claude limits"
        }
    }

    var symbol: String {
        switch self {
        case .weather: "cloud.sun"
        case .clock: "clock"
        case .music: "music.note"
        case .polar: "waveform.path.ecg"
        case .tasks: "checklist"
        case .reminders: "calendar"
        case .habits: "square.grid.3x3.square"
        case .github: "square.grid.3x3.fill"
        case .screentime: "hourglass"
        case .battery: "battery.75percent"
        case .claude: "gauge.with.needle"
        }
    }
}

struct BoardLayout {
    static let cell: CGFloat = 88
    static let gap: CGFloat = 18

    private(set) var frames: [BoardKind: CGRect] = [:]
    private(set) var size = CGSize.zero

    /// 12 or 14 columns, whichever leaves fewer holes; 12 if they tie.
    init(_ kinds: [BoardKind]) {
        let tries = [12, 14].map { BoardLayout(kinds, columns: $0) }
        self = tries[1].holes < tries[0].holes ? tries[1] : tries[0]
    }

    /// Grid cells inside the board with nothing in them.
    private var holes = 0

    /// Puts each widget in the first free spot, reading left to right and top to bottom.
    private init(_ kinds: [BoardKind], columns: Int) {
        var taken: Set<Int> = []
        var right = 0, bottom = 0
        for kind in kinds where frames[kind] == nil {
            let w = kind.span.w
            var h = kind.span.h
            if kind == .tasks, kinds.contains(.claude) { h -= BoardKind.claude.span.h }
            var spot = 0
            while true {
                let col = spot % columns, row = spot / columns
                if col + w <= columns {
                    let cells = (0..<h).flatMap { y in (0..<w).map { (row + y) * columns + col + $0 } }
                    if taken.isDisjoint(with: cells) {
                        taken.formUnion(cells)
                        frames[kind] = CGRect(x: Self.length(col) + (col > 0 ? Self.gap : 0), y: Self.length(row) + (row > 0 ? Self.gap : 0),
                                              width: Self.length(w), height: Self.length(h))
                        right = max(right, col + w)
                        bottom = max(bottom, row + h)
                        break
                    }
                }
                spot += 1
            }
        }
        holes = right * bottom - taken.count
        size = CGSize(width: Self.length(right), height: Self.length(bottom))
    }

    /// `n` cells with the gaps between them.
    private static func length(_ n: Int) -> CGFloat { n == 0 ? 0 : CGFloat(n) * cell + CGFloat(n - 1) * gap }

    /// How much to scale the board so it fits a screen with air around it.
    func scale(in screen: CGSize) -> CGFloat {
        guard size.width > 0, size.height > 0 else { return 1 }
        return min(1.35, screen.width * 0.92 / size.width, screen.height * 0.84 / size.height)
    }
}

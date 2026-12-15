// What the widgets share: the size unit, the type, and the few surfaces they're made of.
import SwiftUI

private struct UnitKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }

extension EnvironmentValues {
    /// One design point at this screen's size. Sizes are multiplied by it, rather than
    /// scaling the finished widget, so text stays sharp.
    var unit: CGFloat {
        get { self[UnitKey.self] }
        set { self[UnitKey.self] = newValue }
    }
}

extension Font {
    /// Big numbers: SF's compressed width, so they can be tall without being wide.
    static func numeral(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight).width(.compressed).monospacedDigit()
    }
}

extension ShapeStyle where Self == Color {
    static var quiet: Color { .white.opacity(0.62) }
}

struct BoardTile: View {
    let kind: BoardKind
    private var stores: Stores { .shared }

    var body: some View {
        Group {
            switch kind {
            case .weather: WeatherTile(w: stores.weather)
            case .clock: ClockTile()
            case .music: MusicTile(np: stores.nowPlaying)
            case .tasks: TasksTile(tasks: stores.tasks)
            case .polar: PolarTile(polar: stores.polar)
            case .reminders: RemindersTile(r: stores.reminders)
            case .habits: HabitsTile(h: stores.habits)
            case .github: GitHubTile(gh: stores.github)
            case .screentime: ScreenTimeTile(st: stores.screenTime)
            case .battery: BatteryTile(battery: .shared)
            case .claude: ClaudeTile(usage: stores.claude)
            }
        }
        // A click on a widget isn't a click on empty space.
        .contentShape(Rectangle())
        .onTapGesture {}
        .modifier(PointerLight(kind: kind))
    }
}

/// Smoked glass over the blurred desktop, for widgets that are lists or graphs.
struct Glass: ViewModifier {
    @Environment(\.unit) private var u
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26 * u, style: .continuous)
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(shape.fill(Color.black.opacity(0.36)))
            .overlay(shape.strokeBorder(.white.opacity(0.09), lineWidth: 1))
            .clipShape(shape)
    }
}

extension View {
    func glass() -> some View { modifier(Glass()) }
}

/// A widget's name. Clicking it opens the app behind the widget.
struct TileTitle: View {
    let text: String
    var help = ""
    var open: (() -> Void)?
    @State private var hover = false
    @Environment(\.unit) private var u

    var body: some View {
        if let open {
            Button(action: open) {
                Text(text).underline(hover).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hover = $0 }
            .help(help)
            .font(.system(size: 17 * u, weight: .semibold))
        } else {
            Text(text).font(.system(size: 17 * u, weight: .semibold))
        }
    }
}

/// A sentence, and a way to fix what it says.
struct TileNote: View {
    let text: String
    var button: String?
    var action: () -> Void = {}
    @Environment(\.unit) private var u

    var body: some View {
        VStack(alignment: .leading, spacing: 10 * u) {
            Text(text).font(.system(size: 13 * u)).opacity(0.75).fixedSize(horizontal: false, vertical: true)
            if let button { Button(button, action: action).buttonStyle(TileButton()) }
        }
    }
}

/// A button drawn by SwiftUI. The standard one is an AppKit control, which stops taking
/// clicks while its widget leans under the pointer.
struct TileButton: ButtonStyle {
    @Environment(\.unit) private var u
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13 * u, weight: .semibold))
            .padding(.horizontal, 13 * u).frame(height: 30 * u)
            .background(.foreground.opacity(configuration.isPressed ? 0.3 : 0.16), in: Capsule())
            .contentShape(Capsule())
    }
}

struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.9 : 1).opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

@MainActor func openAccounts() { SettingsWindowController.shared.show(tab: .accounts) }

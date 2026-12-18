// What the widgets share: the size unit, the type, and the few surfaces they're made of.
import SwiftUI

private struct UnitKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }
private struct EdgeKey: EnvironmentKey { static let defaultValue: CGFloat? = nil }
private struct PictureKey: EnvironmentKey { static let defaultValue: CGFloat? = nil }
private struct LettersKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }

extension EnvironmentValues {
    /// One design point at this screen's size. Sizes are multiplied by it, rather than
    /// scaling the finished widget, so text stays sharp.
    var unit: CGFloat {
        get { self[UnitKey.self] }
        set { self[UnitKey.self] = newValue }
    }
    /// The same for a widget's rounded corners, which match its neighbours' whatever its text size.
    var edge: CGFloat {
        get { self[EdgeKey.self] ?? unit }
        set { self[EdgeKey.self] = newValue }
    }
    /// The same for pictures that fill their place already, which don't grow with the text.
    var picture: CGFloat {
        get { min(unit, self[PictureKey.self] ?? unit) }
        set { self[PictureKey.self] = newValue }
    }
    /// How much larger to write in a design from the studio, where everything else has its place.
    var letters: CGFloat {
        get { self[LettersKey.self] }
        set { self[LettersKey.self] = newValue }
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
    let item: BoardItem
    var stores = Stores.shared
    /// Doesn't answer the pointer: while editing, and in the gallery.
    var still = false
    @Environment(\.unit) private var u

    var body: some View {
        if let spec = item.spec {
            let size = TileSize(spec, w: item.at.w, h: item.at.h, text: item.options["textsize"])
            spec.view(WidgetContext(id: item.id, options: Options(item.options, spec.options), at: item.at, stores: stores,
                                    change: { ConfigStore.shared.change(item.id, $0, to: $1) }))
                // A click on a widget isn't a click on empty space.
                .contentShape(Rectangle())
                .onTapGesture {}
                .modifier(PointerLight(shape: spec.shape, off: still))
                .environment(\.look, TileLook(Options(item.options, [])))
                .environment(\.sample, stores.feeds.sample && !Demo.isOn)
                .environment(\.unit, u * size.unit)
                .environment(\.edge, u * size.edge)
                .environment(\.picture, u * size.picture)
                .environment(\.letters, size.letters)
                .environment(\.minimumScaleFactor, size.give)
        } else {
            VStack(spacing: 6 * u) {
                Image(systemName: "questionmark.square.dashed").font(.system(size: 22 * u))
                Text("This version doesn't have this widget").font(.system(size: 12 * u)).multilineTextAlignment(.center)
            }
            .foregroundStyle(.quiet).padding(10 * u)
            .frame(maxWidth: .infinity, maxHeight: .infinity).glass()
        }
    }
}

/// How large to draw a widget in its box.
struct TileSize: Equatable {
    static let texts = 70.0...140.0
    let unit: CGFloat, edge: CGFloat, picture: CGFloat, letters: CGFloat
    /// How far a text that doesn't fit may shrink, where it was made larger than its box asks for.
    let give: CGFloat

    init(_ spec: WidgetSpec, w: Int, h: Int, text: String?) {
        // How much larger the box is than the widget was designed for.
        let box = spec.scales ? min(BoardLayout.length(w) / BoardLayout.length(spec.size.w), BoardLayout.length(h) / BoardLayout.length(spec.size.h)) : 1
        // In a smaller box the text shrinks less than the box, so it can still be read.
        let read = max(box, min(1, spec.readable))
        let chosen = text.flatMap(Double.init).map { CGFloat(min(Self.texts.upperBound, max(Self.texts.lowerBound, $0)) / 100) } ?? 1
        let drawn = spec.group == .studio
        unit = drawn ? box : read * chosen
        letters = drawn ? read / box * chosen : 1
        picture = drawn ? box : read
        edge = max(1, box)
        give = max(0.6, min(1, box / (read * chosen)))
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

// How a widget's surface looks: smoked glass, or something you chose for it.
import SwiftUI

struct TileLook: Equatable {
    var surface = "glass"
    var accent: Color?

    init(_ options: Options? = nil) {
        guard let options else { return }
        if let s = options.chosen["look"] { surface = s }
        if let hex = options.chosen["accent"], !hex.isEmpty { accent = Color(hex: hex) }
    }

    static let colors = ["#FF6B5E", "#FF9F45", "#FFD24A", "#5FD38A", "#4FC3D9", "#6C9DFF", "#A98BFF", "#F28BC4"]

    static func options(_ spec: WidgetSpec) -> [WidgetOption] {
        let text = WidgetOption(id: "textsize", title: "Text size", form: .percent(TileSize.texts), usual: "100")
        guard spec.shape == .card else { return [text] }
        return [text, .choice("look", "Surface", [("glass", "Smoked glass"), ("clear", "None"), ("black", "Black"), ("frost", "Frosted"), ("tint", "Colour")]),
                WidgetOption(id: "accent", title: "Colour", form: .color)]
    }
}

private struct LookKey: EnvironmentKey { static let defaultValue = TileLook() }
private struct SampleKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var look: TileLook {
        get { self[LookKey.self] }
        set { self[LookKey.self] = newValue }
    }
    /// Shown with made-up data, in the gallery.
    var sample: Bool {
        get { self[SampleKey.self] }
        set { self[SampleKey.self] = newValue }
    }
}

/// The background of a widget that's a card.
struct Glass: ViewModifier {
    @Environment(\.edge) private var edge
    @Environment(\.look) private var look

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26 * edge, style: .continuous)
        content
            // Never larger than its place, however large the text.
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
            .background(shape.fill(fill))
            .overlay(shape.strokeBorder(.white.opacity(look.surface == "clear" ? 0 : look.surface == "frost" ? 0.2 : 0.09), lineWidth: 1))
            .clipShape(shape)
    }

    private var fill: AnyShapeStyle {
        switch look.surface {
        case "clear": AnyShapeStyle(.clear)
        case "black": AnyShapeStyle(.black)
        case "frost": AnyShapeStyle(LinearGradient(colors: [.white.opacity(0.2), .white.opacity(0.09)], startPoint: .topLeading, endPoint: .bottomTrailing))
        case "tint":
            // Dark enough for white text, whatever the colour.
            AnyShapeStyle(LinearGradient(colors: [(look.accent ?? .blue).mix(0.42), (look.accent ?? .blue).mix(0.66)], startPoint: .topLeading, endPoint: .bottomTrailing))
        default: AnyShapeStyle(Color.black.opacity(0.36))
        }
    }
}

extension Color {
    /// As #RRGGBB.
    var hex: String {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return "#FFFFFF" }
        func byte(_ v: CGFloat) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent))
    }

    /// Towards black by this much.
    func mix(_ amount: Double) -> Color {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return self }
        let k = 1 - amount
        return Color(red: c.redComponent * k, green: c.greenComponent * k, blue: c.blueComponent * k)
    }
}

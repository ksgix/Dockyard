// Small pieces the widgets for other apps have in common.
import SwiftUI

extension WidgetSpec {
    /// A widget with one feed: the same one wakes up with the page and fills the view.
    @MainActor static func fed<F: Feed, V: View>(_ id: String, _ title: String, _ symbol: String, _ group: WidgetGroup, _ about: String,
                                                 size: Size, least: Size? = nil, most: Size? = nil, scales: Bool = true, readable: CGFloat = 0.8, shape: TileShape = .card, keywords: String = "", options: [WidgetOption] = [],
                                                 services: @escaping @MainActor (Options) -> [Service] = { _ in [] }, _ feed: F.Type, key: @escaping @MainActor (Options) -> String = { _ in "" },
                                                 @ViewBuilder view: @escaping @MainActor (F, WidgetContext) -> V) -> WidgetSpec {
        WidgetSpec(id, title, symbol, group, about, size: size, least: least, most: most, scales: scales, readable: readable, shape: shape, keywords: keywords, options: options, services: services,
                   sources: { [$0.feeds.get(F.self, key($0.options))] }) { view($0.feeds.get(F.self, key($0.options)), $0) }
    }
}

/// Lights up under the pointer and opens something.
private struct Opens: ViewModifier {
    let does: (() -> Void)?
    @State private var hover = false
    @Environment(\.unit) private var u
    @Environment(\.sample) private var sample
    func body(content: Content) -> some View {
        if let does {
            content.padding(.horizontal, 8 * u).background(.white.opacity(hover ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 10 * u, style: .continuous)).padding(.horizontal, -8 * u)
                .contentShape(Rectangle()).onHover { hover = $0 }.onTapGesture { if !sample, !Demo.isOn { does() } }
                .accessibilityElement(children: .combine).accessibilityAddTraits(.isLink)
        } else { content.accessibilityElement(children: .combine) }
    }
}

extension View {
    func opens(_ url: String?) -> some View { modifier(Opens(does: url.flatMap { $0.isEmpty ? nil : $0 }.map { u in { Apps.open(url: u) } })) }
    func opens(_ does: @escaping () -> Void) -> some View { modifier(Opens(does: does)) }
}

/// A round picture, or the first letter on a colour of its own.
struct Face: View {
    let name: String
    var url: String?
    var size: CGFloat = 36
    var square = false
    @Environment(\.unit) private var u
    var body: some View {
        WebPicture(url: url) {
            LinearGradient(colors: [hue(name), hue(name).mix(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay(Text(name.prefix(1).uppercased()).font(.system(size: size * 0.45 * u, weight: .bold, design: .rounded)))
        }
        .frame(width: size * u, height: size * u).clipShape(RoundedRectangle(cornerRadius: size * u * (square ? 0.24 : 0.5), style: .continuous))
        .accessibilityHidden(true)
    }
}

/// The same colour for the same name, every time.
func hue(_ name: String) -> Color { Palette.all[Int((name.unicodeScalars.reduce(UInt32(2_166_136_261)) { ($0 ^ $1.value) &* 16_777_619 } >> 9) % UInt32(Palette.all.count))] }

/// A poster or a book cover. Without a picture it's a printed one, with the title on it.
struct Poster: View {
    let title: String
    var url: String?
    @Environment(\.unit) private var u
    var body: some View {
        GeometryReader { g in
            WebPicture(url: url) {
                let c = hue(title)
                LinearGradient(colors: [c.mix(0.15), c.mix(0.62)], startPoint: .top, endPoint: .bottom)
                    .overlay(alignment: .bottomTrailing) { Circle().fill(c.mix(-0.3).opacity(0.5)).frame(width: g.size.width * 0.9).offset(x: g.size.width * 0.3, y: g.size.width * 0.35) }
                    .overlay(alignment: .topLeading) { Text(title).font(.system(size: max(7 * u, g.size.width * 0.13), weight: .bold, design: .serif)).lineLimit(5).minimumScaleFactor(0.7).padding(g.size.width * 0.09) }
            }
            .frame(width: g.size.width, height: g.size.height).clipped()
        }
        .clipShape(RoundedRectangle(cornerRadius: 6 * u, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 6 * u, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 5 * u, y: 3 * u).help(title)
    }
}

/// What to say when a list is empty.
struct Nothing: View {
    let text: String
    @Environment(\.unit) private var u
    var body: some View { Text(text).font(.system(size: 14 * u)).foregroundStyle(.quiet).multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: .infinity) }
}

/// XML as plain facts: what each element of some kinds holds, by name, and its attributes as "name@attribute".
final class Tags: NSObject, XMLParserDelegate {
    private let wanted: Set<String>
    private var now: [String: String]?, depth = 0, start = 0, text = "", head: [String: String] = [:], found: [(kind: String, facts: [String: String])] = []

    private init(_ w: Set<String>) { wanted = w }

    /// The elements called `wanted`, and what stands before and between them.
    static func read(_ d: Data, _ wanted: Set<String>) -> (head: [String: String], items: [(kind: String, facts: [String: String])]) {
        let t = Tags(wanted), p = XMLParser(data: d)
        p.shouldResolveExternalEntities = false
        p.delegate = t
        p.parse()
        return (t.head, t.found)
    }

    private func put(_ k: String, _ v: String) {
        guard !v.isEmpty else { return }
        if now != nil { if now?[k] == nil { now?[k] = v } } else if head[k] == nil { head[k] = v }
    }
    func parser(_ parser: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
        depth += 1
        text = ""
        if now == nil, wanted.contains(e) { now = [:]; start = depth; for (k, v) in a { put(k, v) } } else { for (k, v) in a { put(e + "@" + k, v) } }
    }
    func parser(_ parser: XMLParser, foundCharacters s: String) { if text.utf8.count < 100_000 { text += s } }
    func parser(_ parser: XMLParser, foundCDATA d: Data) { if text.utf8.count < 100_000 { text += String(decoding: d, as: UTF8.self) } }
    func parser(_ parser: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
        if let n = now, depth == start, wanted.contains(e) { if found.count < 2000 { found.append((e, n)) }; now = nil } else { put(e, text.trimmingCharacters(in: .whitespacesAndNewlines)) }
        depth -= 1
        text = ""
    }
}

// A number that changes every second. Only the characters that differ roll to the next one, and
// Core Animation moves them: the app draws each character once and does nothing per frame.
// SwiftUI's own rolling numbers blur and redraw the whole text for every frame.
import AppKit
import SwiftUI

struct RollingText: View {
    let text: String, value: Double, size: CGFloat
    var color = Color.white
    @Environment(\.unit) private var u
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        // Keeps the space and the baseline, and is what VoiceOver reads.
        Text(text).font(.numeral(size * u)).lineLimit(1).fixedSize().opacity(0)
            .overlay { Digits(text: text, value: value, size: size * u, color: NSColor(color), calm: calm).accessibilityHidden(true) }
            .accessibilityLabel(text)
    }

    static func font(_ size: CGFloat) -> NSFont {
        let f = NSFont.systemFont(ofSize: size, weight: .medium, width: .compressed)
        let even = [NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType, .selectorIdentifier: kMonospacedNumbersSelector]
        return NSFont(descriptor: f.fontDescriptor.addingAttributes([.featureSettings: [even]]), size: size) ?? f
    }
}

private struct Digits: NSViewRepresentable {
    let text: String, value: Double, size: CGFloat, color: NSColor, calm: Bool
    func makeNSView(context: Context) -> DigitsView { DigitsView() }
    func updateNSView(_ v: DigitsView, context: Context) { v.set(text, value, size, color, calm: calm) }
}

final class DigitsView: NSView {
    private var letters: [(sign: Character, layer: CATextLayer)] = []
    private var text = "", value = 0.0, size: CGFloat = 0, color = NSColor.white
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true }
    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var isFlipped: Bool { true }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); size = 0; show(moves: false) }

    private var wanted = (text: "", value: 0.0, size: CGFloat(0), color: NSColor.white)
    func set(_ text: String, _ value: Double, _ size: CGFloat, _ color: NSColor, calm: Bool) {
        guard text != self.text || size != self.size || color != self.color else { return }
        wanted = (text, value, size, color)
        show(moves: !calm && !self.text.isEmpty && size == self.size && color == self.color && window != nil)
    }

    private func show(moves: Bool) {
        guard wanted.size > 0, let layer else { return }
        let up: CGFloat = wanted.value >= value ? 1 : -1, font = RollingText.font(wanted.size), signs = Array(wanted.text), fresh = wanted.size != size || wanted.color != color
        (text, value, size, color) = wanted
        let high = ceil(font.ascender - font.descender + font.leading), step = high * 0.35
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var x: CGFloat = 0, next: [(sign: Character, layer: CATextLayer)] = []
        for (i, c) in signs.enumerated() {
            let wide = (String(c) as NSString).size(withAttributes: [.font: font]).width
            let spot = CGRect(x: x, y: 0, width: ceil(wide) + 1, height: high)
            // Counted from the right, so 9 turning into 10 keeps its ones in place.
            let old = letters.count - (signs.count - i)
            if !fresh, old >= 0, letters[old].sign == c {
                let l = letters[old].layer, from = l.presentation()?.position.x ?? l.position.x
                l.frame = spot
                if moves, abs(from - l.position.x) > 0.5 { l.add(slide("position.x", from, l.position.x), forKey: "along") }
                next.append((c, l))
            } else {
                let l = CATextLayer()
                l.contentsScale = window?.backingScaleFactor ?? 2
                l.string = NSAttributedString(string: String(c), attributes: [.font: font, .foregroundColor: color])
                l.frame = spot
                layer.addSublayer(l)
                if moves { l.add(slide("position.y", l.position.y + step * up, l.position.y), forKey: "in"); l.add(slide("opacity", 0, 1), forKey: "show") }
                next.append((c, l))
            }
            x += wide
        }
        for l in letters.map(\.layer) where !next.contains(where: { $0.layer === l }) {
            guard moves else { l.removeFromSuperlayer(); continue }
            CATransaction.begin()
            CATransaction.setCompletionBlock { l.removeFromSuperlayer() }
            l.opacity = 0
            l.add(slide("opacity", 1, 0), forKey: "show")
            l.add(slide("position.y", l.position.y, l.position.y - step * up), forKey: "out")
            CATransaction.commit()
        }
        letters = next
        CATransaction.commit()
    }

    private func slide(_ key: String, _ from: CGFloat, _ to: CGFloat) -> CABasicAnimation {
        let a = CABasicAnimation(keyPath: key)
        a.fromValue = from; a.toValue = to; a.duration = 0.35; a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        return a
    }
}

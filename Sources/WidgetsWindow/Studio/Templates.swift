// Designs to start from. Each also shows what the studio can do.
import Foundation

enum Templates {
    private static func layer(_ kind: Layer.Kind, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ edit: (inout Layer) -> Void = { _ in }) -> Layer {
        var l = Layer(kind)
        l.x = x; l.y = y; l.w = w; l.h = h
        edit(&l)
        return l
    }
    private static func text(_ t: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double, size: Double, face: String = "default", weight: String = "semibold", align: String = "leading", color: Paint = .color("#FFFFFF")) -> Layer {
        layer(.text, x, y, w, h) { $0.text = t; $0.size = size; $0.face = face; $0.weight = weight; $0.align = align; $0.fill = color }
    }
    private static let faint = Paint.color("#FFFFFF", 0.6)

    static let all: [Design] = [
        Design(name: "Northern lights", symbol: "sparkles", w: 4, h: 2, layers: [
            layer(.glow, 0, 0, 406, 194) { $0.corner = 26; $0.fill = Paint(a: "#14C7A0", b: "#3B6CF6"); $0.track = .color("#8D4BE0") },
            layer(.particles, 0, 0, 406, 194) { $0.text = "stars"; $0.fill = .color("#FFFFFF") },
            text("{time|j:mm}", 24, 22, 300, 110, size: 104, face: "compressed"),
            text("{time|EEEE d MMMM}", 26, 142, 340, 28, size: 18, weight: "medium", color: .color("#FFFFFF", 0.85)),
        ]),
        Design(name: "Mac at work", symbol: "cpu", w: 4, h: 2, layers: ["cpu", "memory", "disk"].enumerated().flatMap { i, n -> [Layer] in
            let x = 22 + Double(i) * 124, color = ["#4FC3D9", "#A98BFF", "#FFB454"][i]
            return [layer(.ring, x, 24, 114, 114) { $0.line = 11; $0.value = n; $0.fill = .color(color); $0.rules = [Rule(when: "\(n) > 90", does: "color", value: "#FF6B5E")] },
                    text("{\(n)|0}%", x, 60, 114, 42, size: 30, face: "compressed", align: "center"),
                    text(["Processor", "Memory", "Disk"][i], x, 148, 114, 24, size: 14, weight: "medium", align: "center", color: faint)]
        }),
        Design(name: "Now playing", symbol: "music.note", w: 4, h: 2, layers: [
            layer(.image, 20, 20, 154, 154) { $0.text = "music.cover"; $0.corner = 18; $0.hover = "grow"; $0.tap = Tap(kind: "music.toggle") },
            text("{music.title || \"Nothing playing\"}", 192, 28, 196, 52, size: 20, weight: "bold"),
            text("{music.artist}", 192, 78, 196, 22, size: 14, weight: "medium", color: faint),
            layer(.bar, 192, 112, 194, 6) { $0.value = "music.passed" },
            layer(.symbol, 206, 136, 26, 26) { $0.text = "backward.fill"; $0.hover = "grow"; $0.tap = Tap(kind: "music.back") },
            layer(.symbol, 274, 132, 32, 32) { $0.text = "{music.playing ? \"pause.fill\" : \"play.fill\"}"; $0.hover = "grow"; $0.tap = Tap(kind: "music.toggle") },
            layer(.symbol, 346, 136, 26, 26) { $0.text = "forward.fill"; $0.hover = "grow"; $0.tap = Tap(kind: "music.next") },
        ]),
        Design(name: "Next up", symbol: "calendar", w: 3, h: 3, layers: [
            text("{time|d}", 22, 14, 90, 76, size: 76, face: "compressed", color: .color("#FF6B5E")),
            text("{time|EEEE}", 116, 26, 160, 26, size: 20),
            text("{event.count} {event.count == 1 ? \"event\" : \"events\"} left today", 116, 54, 170, 22, size: 14, weight: "medium", color: faint),
            layer(.list, 22, 108, 256, 170) { $0.value = "event"; $0.size = 15; $0.weight = "medium" },
        ]),
        Design(name: "A cup of battery", symbol: "battery.75", w: 2, h: 2, layers: [
            layer(.liquid, 0, 0, 194, 194) { $0.corner = 26; $0.value = "battery.level"; $0.fill = .color("#35B57A"); $0.rules = [Rule(when: "battery.level < 20", does: "color", value: "#E5484D")] },
            layer(.particles, 0, 0, 194, 194) { $0.text = "bubbles"; $0.showIf = "battery.charging"; $0.fill = .color("#FFFFFF", 0.8) },
            text("{battery.level|0}%", 0, 58, 194, 64, size: 60, face: "compressed", align: "center"),
            text("{battery.charging ? \"Charging\" : \"On battery\"}", 0, 122, 194, 24, size: 14, weight: "medium", align: "center", color: .color("#FFFFFF", 0.8)),
        ]),
        Design(name: "This year", symbol: "hourglass", w: 4, h: 1, layers: [
            text("{year}", 20, 14, 120, 34, size: 30, face: "compressed"),
            text("{year.passed|0}% gone", 200, 20, 186, 24, size: 15, weight: "medium", align: "trailing", color: faint),
            layer(.bar, 20, 56, 366, 12) { $0.value = "year.passed"; $0.fill = .linear("#FFB454", "#F2668B", 0) },
        ]),
        Design(name: "Network", symbol: "network", w: 4, h: 2, layers: [
            layer(.graph, 0, 70, 406, 124) { $0.value = "network.down.past"; $0.high = 0; $0.fill = .color("#4FC3D9"); $0.line = 3 },
            layer(.graph, 0, 110, 406, 84) { $0.value = "network.up.past"; $0.high = 0; $0.fill = .color("#F28BC4"); $0.line = 2 },
            layer(.symbol, 22, 24, 16, 18) { $0.text = "arrow.down"; $0.fill = .color("#4FC3D9") },
            text("{network.down|speed}", 46, 20, 150, 28, size: 20),
            layer(.symbol, 218, 24, 16, 18) { $0.text = "arrow.up"; $0.fill = .color("#F28BC4") },
            text("{network.up|speed}", 242, 20, 150, 28, size: 20),
        ]),
        Design(name: "Hello", symbol: "sun.max", w: 4, h: 2, layers: [
            layer(.symbol, 306, 24, 72, 72) { $0.text = "{hour < 6 ? \"moon.stars.fill\" : hour < 18 ? \"sun.max.fill\" : \"sunset.fill\"}"; $0.fill = .color("#FFD24A"); $0.loop = "breathe" },
            text("{hour < 12 ? \"Good morning\" : hour < 18 ? \"Good afternoon\" : \"Good evening\"}", 24, 26, 280, 36, size: 28, weight: "bold"),
            text("{mac.user}", 24, 62, 280, 36, size: 28, weight: "bold", color: .color("#FFD24A")),
            text("{event.title ? \"Next: \" + event.title : \"Nothing else in your calendar\"}", 24, 136, 358, 26, size: 16, weight: "medium", color: faint),
        ]),
        Design(name: "Counter", symbol: "plusminus", w: 2, h: 2, layers: [
            text("{my.title}", 12, 18, 170, 22, size: 14, weight: "medium", align: "center", color: faint),
            text("{my.count}", 12, 42, 170, 82, size: 80, face: "compressed", align: "center"),
            layer(.symbol, 32, 138, 34, 34) { $0.text = "minus.circle.fill"; $0.hover = "grow"; $0.tap = Tap(kind: "set", value: "count = max(0, my.count - 1)") },
            layer(.symbol, 128, 138, 34, 34) { $0.text = "plus.circle.fill"; $0.fill = .color("#5FD38A"); $0.hover = "grow"; $0.tap = Tap(kind: "set", value: "count = my.count + 1") },
        ], settings: [Setting(name: "title", title: "Title", usual: "Glasses of water"), Setting(name: "count", title: "Count", usual: "0")]),
        Design(name: "Winter night", symbol: "snowflake", w: 3, h: 3, layers: [
            layer(.shape, 0, 0, 300, 300) { $0.corner = 26; $0.fill = .linear("#0B1437", "#34507F") },
            layer(.particles, 0, 0, 300, 300) { $0.text = "stars"; $0.line = 1.4 },
            layer(.symbol, 206, 30, 60, 60) { $0.text = "moon.fill"; $0.fill = .color("#FFF1C4"); $0.loop = "float"; $0.speed = 0.5; $0.shadow = 12 },
            layer(.shape, -40, 226, 240, 140) { $0.shape = "ellipse"; $0.fill = .color("#E8F0FF") },
            layer(.shape, 120, 244, 260, 140) { $0.shape = "ellipse"; $0.fill = .color("#CFDDF7") },
            layer(.particles, 0, 0, 300, 300) { $0.text = "snow"; $0.line = 2.4 },
            text("{time|j:mm}", 24, 26, 180, 72, size: 68, face: "compressed"),
            text("{moon.name}", 26, 98, 200, 22, size: 14, weight: "medium", color: .color("#FFFFFF", 0.8)),
        ], glass: false),
        Design(name: "Sweeping clock", symbol: "clock", w: 2, h: 2, layers: [
            layer(.clock, 14, 14, 166, 166) { $0.line = 2.4; $0.fill = Paint(a: "#FFFFFF", b: "#FF6B5E"); $0.track = .color("#FFFFFF", 0.4) },
        ]),
        Design(name: "Volume", symbol: "speaker.wave.2", w: 1, h: 3, layers: [
            layer(.slider, 14, 14, 60, 232) { $0.corner = 18; $0.fill = .linear("#A98BFF", "#6C9DFF") },
            layer(.symbol, 30, 256, 28, 26) { $0.text = "{volume.muted ? \"speaker.slash.fill\" : \"speaker.wave.2.fill\"}"; $0.tap = Tap(kind: "volume.mute"); $0.hover = "grow" },
        ]),
        Design(name: "Month", symbol: "calendar", w: 3, h: 3, layers: [
            text("{time|LLLL}", 24, 18, 180, 32, size: 24, weight: "bold"),
            layer(.month, 18, 58, 264, 224) { $0.fill = Paint(a: "#FFFFFF", b: "#FF6B5E") },
        ]),
        Design(name: "From a command", symbol: "terminal", w: 3, h: 2, layers: [
            layer(.symbol, 20, 22, 22, 18) { $0.text = "terminal.fill"; $0.fill = .color("#5FD38A") },
            text("Disk and load", 50, 18, 230, 26, size: 15),
            text("{run.answer}", 20, 54, 260, 124, size: 12, face: "monospaced", weight: "regular", color: .color("#FFFFFF", 0.85)),
        ].map { l in var l = l; if l.text.contains("run.") { l.lines = 8 }; return l }, commands: [Command(name: "answer", kind: "shell", text: "df -h / | tail -1; uptime", every: 60)]),
    ]
}

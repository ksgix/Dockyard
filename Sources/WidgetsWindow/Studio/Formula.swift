// The studio's small formula language. In a text, everything in {braces} is worked out:
//   {battery.level}%   {time|HH:mm}   {if(cpu > 80, "Busy", "Calm")}   {disk.free|bytes}
// After a bar comes how to write it: a date pattern, a number pattern like 0.0, or a word.
import Foundation

enum Value: Equatable {
    case none, number(Double), text(String), date(Date), truth(Bool), list([Double])

    var number: Double? {
        switch self {
        case .number(let n): n.isFinite ? n : nil
        case .text(let s): Double(s.trimmingCharacters(in: .whitespaces))
        case .truth(let b): b ? 1 : 0
        case .date(let d): d.timeIntervalSince1970
        case .list(let l): l.last
        case .none: nil
        }
    }

    var isTrue: Bool {
        switch self {
        case .none: false
        case .number(let n): n != 0
        case .text(let s): !s.isEmpty && s != "0" && s.lowercased() != "false"
        case .date: true
        case .truth(let b): b
        case .list(let l): !l.isEmpty
        }
    }

    var text: String {
        switch self {
        case .none: ""
        case .number(let n): Formula.plain(n)
        case .text(let s): s
        case .date(let d): d.formatted(date: .omitted, time: .shortened)
        case .truth(let b): b ? "Yes" : "No"
        case .list(let l): l.map(Formula.plain).joined(separator: ", ")
        }
    }
}

/// A formula, read once and worked out as often as needed.
indirect enum Formula: Equatable {
    case value(Value)
    case name(String)
    case minus(Formula), not(Formula)
    case both(String, Formula, Formula)
    case call(String, [Formula])

    struct Trouble: Error, Equatable { let text: String }

    // MARK: Working it out

    func value(_ look: (String) -> Value) -> Value {
        switch self {
        case .value(let v): return v
        case .name(let n): return look(n)
        case .minus(let f): return f.value(look).number.map { .number(-$0) } ?? .none
        case .not(let f): return .truth(!f.value(look).isTrue)
        case .both("&&", let a, let b): return .truth(a.value(look).isTrue && b.value(look).isTrue)
        case .both("||", let a, let b): // The first that has something in it, so `music.title || "Nothing"` works.
            let first = a.value(look)
            return first.isTrue ? first : b.value(look)
        case .both(let op, let a, let b): return Self.work(op, a.value(look), b.value(look))
        case .call("if", let a): return a[0].value(look).isTrue ? a[1].value(look) : a.count > 2 ? a[2].value(look) : .none
        case .call(let f, let a): return Self.run(f, a.map { $0.value(look) })
        }
    }

    private static func work(_ op: String, _ a: Value, _ b: Value) -> Value {
        switch op {
        case "==", "!=":
            let same: Bool
            if case .text(let s) = a { same = s.lowercased() == b.text.lowercased() }
            else if case .text(let s) = b { same = s.lowercased() == a.text.lowercased() }
            else { same = a.number == b.number }
            return .truth(same == (op == "=="))
        case "+":
            // With a text on either side it joins, unless both can be read as numbers.
            if case .date(let d) = a, let n = b.number { return .date(d.addingTimeInterval(n)) }
            guard let x = a.number, let y = b.number else { return .text(a.text + b.text) }
            return .number(x + y)
        case "-":
            if case .date(let x) = a, case .date(let y) = b { return .number(x.timeIntervalSince(y)) }
            if case .date(let d) = a, let n = b.number { return .date(d.addingTimeInterval(-n)) }
        default: break
        }
        guard let x = a.number, let y = b.number else { return .none }
        switch op {
        case "-": return .number(x - y)
        case "*": return .number(x * y)
        case "/": return y == 0 ? .none : .number(x / y)
        case "%": return y == 0 ? .none : .number(x.truncatingRemainder(dividingBy: y))
        case "<": return .truth(x < y)
        case ">": return .truth(x > y)
        case "<=": return .truth(x <= y)
        case ">=": return .truth(x >= y)
        default: return .none
        }
    }

    /// Every function, with how many values it takes.
    static let functions: [String: ClosedRange<Int>] = [
        "if": 2...3, "round": 1...2, "floor": 1...1, "ceil": 1...1, "abs": 1...1, "sqrt": 1...1, "min": 1...9, "max": 1...9, "clamp": 3...3,
        "sin": 1...1, "cos": 1...1, "upper": 1...1, "lower": 1...1, "length": 1...1, "first": 2...2, "contains": 2...2, "replace": 3...3,
        "pick": 2...40, "format": 2...2, "date": 1...1, "days": 1...1, "average": 1...1, "highest": 1...1, "lowest": 1...1, "random": 2...2,
    ]

    private static func run(_ f: String, _ a: [Value]) -> Value {
        func num(_ i: Int) -> Double? { a.indices.contains(i) ? a[i].number : nil }
        func one(_ g: (Double) -> Double) -> Value { num(0).map { .number(g($0)) } ?? .none }
        switch f {
        case "round":
            let k = pow(10, min(9, max(0, num(1) ?? 0)))
            return one { ($0 * k).rounded() / k }
        case "floor": return one { $0.rounded(.down) }
        case "ceil": return one { $0.rounded(.up) }
        case "abs": return one(Swift.abs)
        case "sqrt": return num(0).map { $0 < 0 ? .none : .number($0.squareRoot()) } ?? .none
        case "sin": return one { Foundation.sin($0 * .pi / 180) }
        case "cos": return one { Foundation.cos($0 * .pi / 180) }
        case "min": return a.compactMap(\.number).min().map { .number($0) } ?? .none
        case "max": return a.compactMap(\.number).max().map { .number($0) } ?? .none
        case "clamp":
            guard let v = num(0), let lo = num(1), let hi = num(2) else { return .none }
            return .number(Swift.max(lo, Swift.min(hi, v)))
        case "upper": return .text(a[0].text.uppercased())
        case "lower": return .text(a[0].text.lowercased())
        case "length": return .number(Double(a[0].text.count))
        case "first": return .text(String(a[0].text.prefix(Int(Swift.min(10_000, Swift.max(0, num(1) ?? 0))))))
        case "contains": return .truth(a[0].text.localizedCaseInsensitiveContains(a[1].text))
        case "replace": return .text(a[1].text.isEmpty ? a[0].text : a[0].text.replacingOccurrences(of: a[1].text, with: a[2].text))
        case "pick":
            // pick(weekday, "Sun", "Mon", …): the first one is number 1.
            guard let n = num(0), n >= 1, n < Double(a.count) else { return .none }
            return a[Int(n)]
        case "format": return .text(write(a[0], as: a[1].text))
        case "date": return readDate(a[0].text).map { .date($0) } ?? .none
        case "days":
            let day: Date
            if case .date(let d) = a[0] { day = d } else if let d = readDate(a[0].text) { day = d } else { return .none }
            let c = Calendar.current
            return .number(Double(c.dateComponents([.day], from: c.startOfDay(for: Date()), to: c.startOfDay(for: day)).day ?? 0))
        case "average": if case .list(let l) = a[0], !l.isEmpty { return .number(l.reduce(0, +) / Double(l.count)) }; return a[0]
        case "highest": if case .list(let l) = a[0] { return l.max().map { .number($0) } ?? .none }; return a[0]
        case "lowest": if case .list(let l) = a[0] { return l.min().map { .number($0) } ?? .none }; return a[0]
        case "random":
            // The same all day, so it doesn't flicker.
            guard let lo = num(0), let hi = num(1), hi >= lo, hi - lo < 1e9 else { return .none }
            let day = UInt64(Swift.max(0, Calendar.current.startOfDay(for: Date()).timeIntervalSince1970 / 3600))
            return .number(lo + Double((day &* 2_654_435_761) % 1_000_003) .truncatingRemainder(dividingBy: (hi - lo).rounded(.down) + 1))
        default: return .none
        }
    }

    /// 2026-12-24, with or without 18:30.
    static func readDate(_ s: String) -> Date? {
        for f in ["yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
            let d = DateFormatter()
            d.locale = Locale(identifier: "en_US_POSIX")
            d.dateFormat = f
            if let r = d.date(from: s.trimmingCharacters(in: .whitespaces)) { return r }
        }
        return nil
    }

    // MARK: Writing values

    static func plain(_ n: Double) -> String {
        guard n.isFinite else { return "" }
        if n == n.rounded(), Swift.abs(n) < 1e15 { return String(Int64(n)) }
        return String(format: Swift.abs(n) < 10 ? "%.2f" : "%.1f", n)
    }

    static let styles = ["bytes", "speed", "duration", "timer", "percent", "relative", "upper", "lower", "title"]

    static func write(_ v: Value, as style: String) -> String {
        if case .none = v { return "" }
        let s = style.trimmingCharacters(in: .whitespaces)
        if case .date(let d) = v {
            if s == "relative" { let f = RelativeDateTimeFormatter(); f.unitsStyle = .full; return f.localizedString(for: d, relativeTo: Date()) }
            let f = DateFormatter()
            // "j:mm" follows the Mac's own 12 or 24 hours.
            if s.contains("j") { f.setLocalizedDateFormatFromTemplate(s) } else { f.dateFormat = s }
            return f.string(from: d)
        }
        switch s {
        case "upper": return v.text.uppercased()
        case "lower": return v.text.lowercased()
        case "title": return v.text.capitalized
        default: break
        }
        guard let n = v.number else { return v.text }
        switch s {
        case "bytes": return bytes(n)
        case "speed": return bytes(n) + "/s"
        case "percent": return plain((n * 100).rounded()) + "%"
        case "duration":
            let t = Int(clamping: Int64(Swift.max(-1e12, Swift.min(1e12, n)))), m = Swift.abs(t) / 60
            if m >= 1440 { return "\(m / 1440)d \(m % 1440 / 60)h" }
            return m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m"
        case "timer":
            let t = Int(Swift.max(0, Swift.min(1e9, n)))
            return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
        default: break
        }
        // 0, 00, 0.0, 0,000
        guard s.contains("0"), s.allSatisfy({ "0.,#".contains($0) }) else { return v.text }
        let f = NumberFormatter()
        f.locale = Locale.current
        f.numberStyle = .decimal
        f.usesGroupingSeparator = s.contains(",")
        let parts = s.replacingOccurrences(of: ",", with: "").split(separator: ".", omittingEmptySubsequences: false)
        f.minimumIntegerDigits = Swift.min(12, Swift.max(1, s.contains(",") ? 1 : parts[0].filter { $0 == "0" }.count))
        f.minimumFractionDigits = parts.count > 1 ? Swift.min(9, parts[1].filter { $0 == "0" }.count) : 0
        f.maximumFractionDigits = parts.count > 1 ? Swift.min(9, parts[1].count) : 0
        return f.string(from: NSNumber(value: n)) ?? plain(n)
    }

    private static func bytes(_ b: Double) -> String {
        var v = Swift.max(0, b), i = 0
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        while v >= 999.5, i < units.count - 1 { v /= 1000; i += 1 }
        return String(format: v < 9.95 && i > 1 ? "%.1f" : "%.0f", v) + " " + units[i]
    }

    /// Every name it looks up.
    var names: Set<String> {
        switch self {
        case .value: []
        case .name(let n): [n]
        case .minus(let f), .not(let f): f.names
        case .both(_, let a, let b): a.names.union(b.names)
        case .call(_, let a): a.reduce(into: []) { $0.formUnion($1.names) }
        }
    }
}

// MARK: - Reading formulas

extension Formula {
    static func read(_ s: String) throws -> Formula {
        var p = Reader(s)
        let f = try p.either()
        guard p.atEnd else { throw Trouble(text: "“\(p.rest)” doesn't belong here.") }
        return f
    }

    private struct Reader {
        private var c: [Character]
        private var i = 0
        private var depth = 0
        init(_ s: String) { c = Array(s.prefix(4000)) }

        private mutating func space() { while i < c.count, c[i].isWhitespace { i += 1 } }
        var atEnd: Bool { mutating get { space(); return i >= c.count } }
        var rest: String { String(c[min(i, c.count)...].prefix(12)) }

        private mutating func take(_ s: String) -> Bool {
            space()
            let t = Array(s)
            guard i + t.count <= c.count, Array(c[i..<i + t.count]) == t else { return false }
            i += t.count
            return true
        }

        private mutating func chain(_ ops: [String], _ next: (inout Reader) throws -> Formula) throws -> Formula {
            var a = try next(&self)
            while let op = ops.first(where: { take($0) }) { a = .both(op, a, try next(&self)) }
            return a
        }

        mutating func either() throws -> Formula {
            depth += 1
            defer { depth -= 1 }
            guard depth < 60 else { throw Trouble(text: "Too many brackets inside each other.") }
            let f = try chain(["||"]) { try $0.chain(["&&"]) { try $0.compare() } }
            guard take("?") else { return f }
            let a = try either()
            guard take(":") else { throw Trouble(text: "There's a ? without a :") }
            return .call("if", [f, a, try either()])
        }
        private mutating func compare() throws -> Formula {
            let a = try sum()
            for op in ["==", "!=", "<=", ">=", "<", ">"] where take(op) { return .both(op, a, try sum()) }
            return a
        }
        private mutating func sum() throws -> Formula { try chain(["+", "-"]) { try $0.chain(["*", "/", "%"]) { try $0.single() } } }

        private mutating func single() throws -> Formula {
            depth += 1
            defer { depth -= 1 }
            guard depth < 60 else { throw Trouble(text: "Too many signs in a row.") }
            space()
            guard i < c.count else { throw Trouble(text: "Something is missing at the end.") }
            if take("-") { return .minus(try single()) }
            if c[i] == "!" { i += 1; return .not(try single()) }
            if take("(") {
                let f = try either()
                guard take(")") else { throw Trouble(text: "A ) is missing.") }
                return f
            }
            if c[i] == "\"" || c[i] == "'" {
                let end = c[i]
                var s = ""
                i += 1
                while i < c.count, c[i] != end {
                    if c[i] == "\\", i + 1 < c.count { i += 1 }
                    s.append(c[i])
                    i += 1
                }
                guard i < c.count else { throw Trouble(text: "A \(end) is missing.") }
                i += 1
                return .value(.text(s))
            }
            if c[i].isNumber || c[i] == "." {
                var s = ""
                while i < c.count, c[i].isNumber || c[i] == "." { s.append(c[i]); i += 1 }
                guard let n = Double(s) else { throw Trouble(text: "“\(s)” isn't a number.") }
                return .value(.number(n))
            }
            guard c[i].isLetter || c[i] == "_" else { throw Trouble(text: "“\(c[i])” doesn't belong here.") }
            var s = ""
            while i < c.count, c[i].isLetter || c[i].isNumber || "._".contains(c[i]) { s.append(c[i]); i += 1 }
            if s == "true" || s == "false" { return .value(.truth(s == "true")) }
            guard take("(") else { return .name(s) }
            guard let many = Formula.functions[s] else { throw Trouble(text: "There's no function called \(s).") }
            var a: [Formula] = []
            if !take(")") {
                repeat { a.append(try either()) } while take(",")
                guard take(")") else { throw Trouble(text: "A ) is missing after \(s)(.") }
            }
            guard many.contains(a.count) else { throw Trouble(text: "\(s) needs \(many.lowerBound == many.upperBound ? "\(many.lowerBound)" : "\(many.lowerBound) to \(many.upperBound)") values.") }
            return .call(s, a)
        }
    }
}

// MARK: - Texts with formulas in them

struct Template: Equatable {
    enum Part: Equatable { case plain(String), formula(Formula, style: String?), broken(String) }
    let parts: [Part]
    /// The first thing that's wrong, for the editor.
    let trouble: String?

    init(_ text: String) {
        var parts: [Part] = [], plain = "", trouble: String?
        let c = Array(text)
        var i = 0
        while i < c.count {
            if c[i] == "{", i + 1 < c.count, c[i + 1] == "{" { plain.append("{"); i += 2; continue }
            if c[i] == "}", i + 1 < c.count, c[i + 1] == "}" { plain.append("}"); i += 2; continue }
            guard c[i] == "{" else { plain.append(c[i]); i += 1; continue }
            var j = i + 1, quote: Character?, bar: Int?
            while j < c.count {
                if let q = quote { if c[j] == "\\" { j += 1 } else if c[j] == q { quote = nil } }
                else if bar == nil, c[j] == "\"" || c[j] == "'" { quote = c[j] }
                else if c[j] == "}" { break }
                // A single bar starts the style; two mean "or".
                else if c[j] == "|", bar == nil { if j + 1 < c.count, c[j + 1] == "|" { j += 1 } else { bar = j } }
                j += 1
            }
            guard j < c.count else { trouble = trouble ?? "A } is missing."; plain += String(c[i...]); break }
            if !plain.isEmpty { parts.append(.plain(plain)); plain = "" }
            do {
                let f = try Formula.read(String(c[(i + 1)..<(bar ?? j)]))
                parts.append(.formula(f, style: bar.map { String(c[($0 + 1)..<j]) }))
            } catch {
                trouble = trouble ?? (error as? Formula.Trouble)?.text
                parts.append(.broken(String(c[i...j])))
            }
            i = j + 1
        }
        if !plain.isEmpty { parts.append(.plain(plain)) }
        self.parts = parts
        self.trouble = trouble
    }

    func text(_ look: (String) -> Value) -> String {
        parts.map {
            switch $0 {
            case .plain(let s): s
            case .formula(let f, let style): style.map { s in Formula.write(f.value(look), as: s) } ?? f.value(look).text
            case .broken(let s): s
            }
        }.joined()
    }

    var names: Set<String> { parts.reduce(into: []) { if case .formula(let f, _) = $1 { $0.formUnion(f.names) } } }
}

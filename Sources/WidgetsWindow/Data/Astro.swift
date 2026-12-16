// Where the sun and the moon are, worked out here: no service needed.
import Foundation

enum Astro {
    private static let synodic = 29.530588853
    private static func days(_ d: Date) -> Double { d.timeIntervalSince1970 / 86400 + 2_440_587.5 - 2_451_545 }
    private static func rad(_ d: Double) -> Double { d * .pi / 180 }

    /// 0 new, 0.25 first quarter, 0.5 full, 0.75 last quarter. Good to about an hour.
    static func moonPhase(_ date: Date) -> Double {
        let d = days(date)
        // The moon's and the sun's place along the ecliptic, with their largest corrections.
        let m = rad(134.963 + 13.064993 * d), f = rad(93.272 + 13.229350 * d), s = rad(357.529 + 0.98560028 * d), e = rad(297.850 + 12.190749 * d)
        let moon = 218.316 + 13.176396 * d + 6.289 * sin(m) + 1.274 * sin(2 * e - m) + 0.658 * sin(2 * e) + 0.214 * sin(2 * m) - 0.186 * sin(s) - 0.114 * sin(2 * f)
        let sun = 280.459 + 0.98564736 * d + 1.915 * sin(s) + 0.020 * sin(2 * s)
        let p = (moon - sun).truncatingRemainder(dividingBy: 360) / 360
        return p < 0 ? p + 1 : p
    }

    /// How much of it is lit, 0...1.
    static func moonLight(_ date: Date) -> Double { (1 - cos(2 * .pi * moonPhase(date))) / 2 }

    static func moonName(_ date: Date) -> String {
        switch moonPhase(date) {
        case ..<0.02, 0.98...: "New moon"
        case ..<0.23: "Waxing crescent"
        case ..<0.27: "First quarter"
        case ..<0.48: "Waxing gibbous"
        case ..<0.52: "Full moon"
        case ..<0.73: "Waning gibbous"
        case ..<0.77: "Last quarter"
        default: "Waning crescent"
        }
    }

    /// The next time the moon gets to this phase.
    static func next(phase: Double, after date: Date) -> Date {
        func away(_ d: Date) -> Double { var x = moonPhase(d) - phase; if x > 0.5 { x -= 1 }; if x < -0.5 { x += 1 }; return x }
        var left = phase - moonPhase(date)
        if left <= 0.002 { left += 1 }
        var t = date.addingTimeInterval(left * synodic * 86400)
        for _ in 0..<6 { t.addTimeInterval(-away(t) * synodic * 86400) }
        return t
    }

    struct Sun: Equatable {
        let rise: Date?
        let down: Date?
        let noon: Date
    }

    /// Sunrise and sunset on a day at a place. Nil when it doesn't rise or set that day.
    static func sun(_ date: Date, lat: Double, lon: Double) -> Sun {
        // Noon at that place: the same day there, whatever the Mac's time zone.
        let n = (days(date) - 0.0009 + lon / 360).rounded()
        let j = n + 0.0009 - lon / 360
        let m = rad((357.5291 + 0.98560028 * j).truncatingRemainder(dividingBy: 360))
        let c = 1.9148 * sin(m) + 0.02 * sin(2 * m) + 0.0003 * sin(3 * m)
        let l = rad((m * 180 / .pi + c + 180 + 102.9372).truncatingRemainder(dividingBy: 360))
        let transit = j + 0.0053 * sin(m) - 0.0069 * sin(2 * l)
        let tilt = asin(sin(l) * sin(rad(23.4397)))
        let h = (sin(rad(-0.833)) - sin(rad(lat)) * sin(tilt)) / (cos(rad(lat)) * cos(tilt))
        func day(_ d: Double) -> Date { Date(timeIntervalSince1970: (d + 2_451_545 - 2_440_587.5) * 86400) }
        guard abs(h) <= 1 else { return Sun(rise: nil, down: nil, noon: day(transit)) }
        let w = acos(h) / (2 * .pi)
        return Sun(rise: day(transit - w), down: day(transit + w), noon: day(transit))
    }

    /// How high the sun is, in degrees.
    static func height(_ date: Date, lat: Double, lon: Double) -> Double {
        let d = days(date), g = rad(357.529 + 0.98560028 * d)
        let l = rad(280.459 + 0.98564736 * d + 1.915 * sin(g) + 0.020 * sin(2 * g)), e = rad(23.439 - 0.00000036 * d)
        let ra = atan2(cos(e) * sin(l), cos(l)), dec = asin(sin(e) * sin(l))
        let hour = rad((280.46061837 + 360.98564736629 * d + lon).truncatingRemainder(dividingBy: 360)) - ra
        return asin(sin(rad(lat)) * sin(dec) + cos(rad(lat)) * cos(dec) * cos(hour)) * 180 / .pi
    }
}

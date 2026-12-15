// One training session from AccessLink. No network here, as in PolarDay.
import Foundation

extension PolarDay {
    struct Zone: Equatable {
        /// 1 easiest ... 5 hardest.
        var index: Int
        var low: Int, high: Int
        var seconds: Int
    }

    struct Workout: Equatable, Identifiable {
        var id: String
        var sport: String
        var symbol: String
        var start: Date, end: Date
        /// In metres.
        var distance: Double?
        var calories: Int?
        var average: Int?, maximum: Int?
        var load: Int?
        /// How the load compares with what you usually do: "low", "very high".
        var loadLevel: String?
        var zones: [Zone]
        /// The session's own recording, one a minute.
        var beats: [Beat]

        var seconds: Int { Int(end.timeIntervalSince(start)) }
        var mainZone: Zone? { zones.max { $0.seconds < $1.seconds } }
        func zone(of bpm: Double) -> Zone? { zones.last { Double($0.low) <= bpm } }
        func contains(_ time: Date) -> Bool { start <= time && time <= end }
    }

    /// Polar spells the same names with "-" in some answers and "_" in others.
    private static func even(_ json: Any?) -> [String: Any] {
        Dictionary((json as? [String: Any] ?? [:]).map { ($0.key.replacingOccurrences(of: "-", with: "_"), $0.value) }, uniquingKeysWith: { a, _ in a })
    }

    static func workout(_ json: Any?, _ calendar: Calendar) -> Workout? {
        let w = even(json)
        guard let id = w["id"] as? String, let start = wallClock(w["start_time"], calendar), let length = seconds(w["duration"]), length >= 1 else { return nil }
        let code = (w["detailed_sport_info"] as? String) ?? (w["sport"] as? String) ?? "OTHER"
        let heart = even(w["heart_rate"]), pro = even(w["training_load_pro"])
        let zones = (w["heart_rate_zones"] as? [Any] ?? []).map(even).compactMap { z -> Zone? in
            guard let index = int(z["index"]), let low = int(z["lower_limit"]), let high = int(z["upper_limit"]) else { return nil }
            return Zone(index: index, low: low, high: high, seconds: Int(seconds(z["in_zone"]) ?? 0))
        }.sorted { $0.low < $1.low }
        func some(_ v: Any?) -> Int? { int(v).flatMap { $0 > 0 ? $0 : nil } }
        let level = (pro["cardio_load_interpretation"] as? String).flatMap { ["VERY_LOW", "LOW", "MEDIUM", "HIGH", "VERY_HIGH"].contains($0) ? $0 : nil }
        return Workout(id: id, sport: Sport.name(code), symbol: Sport.symbol(code), start: start, end: start.addingTimeInterval(length),
                       distance: number(w["distance"]).flatMap { $0 >= 10 ? $0 : nil }, calories: some(w["calories"]),
                       average: some(heart["average"]), maximum: some(heart["maximum"]),
                       load: some(pro["cardio_load"]) ?? some(w["training_load"]),
                       loadLevel: level?.lowercased().replacingOccurrences(of: "_", with: " "),
                       zones: zones, beats: recording(w["samples"], start))
    }

    /// The heart rate recording (sample type 0), which has a value every second or so. One a
    /// minute is all the strip can show; the minute with the peak keeps the peak.
    private static func recording(_ json: Any?, _ start: Date) -> [Beat] {
        guard let s = (json as? [Any] ?? []).map(even).first(where: { int($0["sample_type"]) == 0 }),
              let rate = number(s["recording_rate"]), rate > 0, let data = s["data"] as? String else { return [] }
        var minutes: [Int: [Double]] = [:]
        for (i, v) in data.split(separator: ",", omittingEmptySubsequences: false).enumerated() {
            // 0 and NULL: the sensor lost contact.
            if let bpm = Double(v.trimmingCharacters(in: .whitespaces)), bpm > 0 { minutes[Int(Double(i) * rate / 60), default: []].append(bpm) }
        }
        let peak = minutes.values.compactMap { $0.max() }.max()
        return minutes.sorted { $0.key < $1.key }.map { minute, v in
            Beat(time: start.addingTimeInterval(Double(minute) * 60 + 30), bpm: v.max() == peak ? peak! : v.reduce(0, +) / Double(v.count))
        }
    }

    /// "PT2H44M", "PT210.026S" in seconds.
    static func seconds(_ v: Any?) -> Double? {
        guard let s = v as? String, s.hasPrefix("P") else { return nil }
        var total = 0.0, digits = "", time = false
        for c in s.dropFirst() {
            switch c {
            case "T": time = true
            case "0"..."9", ".": digits.append(c)
            default:
                guard let n = Double(digits), let unit = [time ? "H" : "D": time ? 3600.0 : 86400, "M": 60, "S": 1][String(c)] else { return nil }
                total += n * unit
                digits = ""
            }
        }
        return digits.isEmpty ? total : nil
    }
}

/// Polar's sport codes, as "Trail running" and an icon.
enum Sport {
    /// Codes that don't read well as they are.
    private static let names = [
        "OTHER": "Workout", "OTHER_INDOOR": "Indoor workout", "OTHER_OUTDOOR": "Outdoor workout", "HIIT": "HIIT", "SUP": "Stand-up paddling",
        "AGILITY": "Dog agility", "AQUATICS": "Aqua fitness", "BODY_AND_MIND": "Body and mind", "CROSS_TRAINER": "Cross-trainer", "E_BIKE": "Electric biking",
        "FITNESS_STEP": "Step workout", "FREE_MULTISPORT": "Multisport", "FRISBEEGOLF": "Disc golf", "GRAVEL": "Gravel cycling", "GYMNASTICK": "Gymnastics",
        "MOBILITY_DYNAMIC": "Mobility", "MOBILITY_STATIC": "Mobility", "ORIENTEERING_MTB": "Bike orienteering", "ORIENTEERING_SKI": "Ski orienteering",
        "ROAD_BIKING": "Road cycling", "ROLLER_BLADING": "Roller skating", "SKIERG": "Ski machine", "TRACK_AND_FIELD_RUNNING": "Track running",
        "ULTRARUNNING_RUNNING": "Ultra running", "VERTICALSPORTS_OUTCLIMBING": "Outdoor climbing", "VERTICALSPORTS_WALLCLIMBING": "Indoor climbing",
        "WATERSPORTS_WATERSKI": "Water skiing", "XC_SKIING_CLASSIC": "Cross-country skiing", "XC_SKIING_FREESTYLE": "Cross-country skiing",
    ]
    private static let groups = ["WATERSPORTS_", "MOTORSPORTS_", "PARASPORTS_", "OFFROADDUATHLON_", "OFFROADTRIATHLON_", "DUATHLON_", "TRIATHLON_"]

    static func name(_ code: String) -> String {
        if let name = names[code] { return name }
        var code = code
        if let group = groups.first(where: { code.hasPrefix($0) }) { code.removeFirst(group.count) }
        if code.hasSuffix("_MARTIAL_ARTS"), code != "FITNESS_MARTIAL_ARTS" { code.removeLast("_MARTIAL_ARTS".count) }
        let words = code.replacingOccurrences(of: "_", with: " ").lowercased()
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// The first part found in the code wins, so the narrower ones come first.
    private static let symbols = [
        ("TREADMILL", "run"), ("WATER_RUNNING", "water.fitness"), ("INDOOR_CYCLING", "indoor.cycle"), ("SPINNING", "indoor.cycle"), ("LES_MILLS_RPM", "indoor.cycle"),
        ("LES_MILLS_SPRINT", "indoor.cycle"), ("LES_MILLS_TRIP", "indoor.cycle"), ("LES_MILLS_BODYPUMP", "strengthtraining.traditional"), ("LES_MILLS_GRIT", "highintensity.intervaltraining"),
        ("LES_MILLS_BODYCOMBAT", "kickboxing"), ("LES_MILLS_BODYBALANCE", "yoga"), ("LES_MILLS_BODYSTEP", "step.training"), ("LES_MILLS_CXWORKS", "core.training"),
        ("HIIT", "highintensity.intervaltraining"), ("CIRCUIT", "highintensity.intervaltraining"), ("BOOTCAMP", "highintensity.intervaltraining"),
        ("FUNCTIONAL", "cross.training"), ("FITNESS_RACING", "cross.training"), ("STRENGTH", "strengthtraining.traditional"), ("KETTLEBELL", "strengthtraining.traditional"),
        ("CALISTHENICS", "core.training"), ("CORE", "core.training"), ("JOGGING", "run"), ("RUNNING", "run"), ("ORIENTEERING_SKI", "skiing.crosscountry"), ("ORIENTEERING_MTB", "outdoor.cycle"),
        ("ORIENTEERING", "run"), ("SNOWSHOE", "hiking"), ("HIKING", "hiking"), ("RUCKING", "hiking"), ("WALKING", "walk"), ("CYCLING", "outdoor.cycle"), ("BIKING", "outdoor.cycle"),
        ("E_BIKE", "outdoor.cycle"), ("GRAVEL", "outdoor.cycle"), ("OPEN_WATER", "open.water.swim"), ("TRIATHLON_SWIMMING", "open.water.swim"), ("SWIMMING", "pool.swim"),
        ("AQUATICS", "water.fitness"), ("ROWING", "rower"), ("CANOEING", "rower"), ("KAYAKING", "rower"), ("SNOWBOARD", "snowboarding"), ("XC_SKIING", "skiing.crosscountry"),
        ("ROLLER_SKIING", "skiing.crosscountry"), ("SKIERG", "skiing.crosscountry"), ("BIATHLON", "skiing.crosscountry"), ("SKIING", "skiing.downhill"), ("SKATING", "skating"), ("ROLLER_BLADING", "skating"),
        ("YOGA", "yoga"), ("PILATES", "pilates"), ("BODY_AND_MIND", "mind.and.body"), ("STRETCHING", "flexibility"), ("MOBILITY", "flexibility"), ("TABLE_TENNIS", "table.tennis"),
        ("TENNIS", "tennis"), ("PADEL", "tennis"), ("PICKLEBALL", "tennis"), ("BADMINTON", "badminton"), ("SQUASH", "squash"), ("AMERICAN_FOOTBALL", "american.football"), ("SOCCER", "soccer"),
        ("FUTSAL", "soccer"), ("BASKETBALL", "basketball"), ("VOLLEYBALL", "volleyball"), ("HANDBALL", "handball"), ("HOCKEY", "hockey"), ("FLOORBALL", "hockey"), ("BASEBALL", "baseball"),
        ("RUGBY", "rugby"), ("CRICKET", "cricket"), ("GOLF", "golf"), ("KICKBOXING", "kickboxing"), ("BOXING", "boxing"), ("MARTIAL_ARTS", "martial.arts"), ("DANCING", "dance"),
        ("AEROBICS", "dance"), ("GYMNASTICK", "gymnastics"), ("JUMP_ROPE", "jumprope"), ("CROSS_TRAINER", "elliptical"), ("STAIR", "stair.stepper"), ("FITNESS_STEP", "step.training"),
        ("CLIMBING", "climbing"), ("SURFING", "surfing"), ("SAILING", "sailing"), ("RIDING", "equestrian.sports"), ("TROTTING", "equestrian.sports"),
    ]

    static func symbol(_ code: String) -> String { "figure." + (symbols.first { code.contains($0.0) }?.1 ?? "mixed.cardio") }
}

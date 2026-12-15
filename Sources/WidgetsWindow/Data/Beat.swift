// Finds the bass hits in music as it plays. It takes the sound block by block and keeps a few
// running numbers; the sound itself is thrown away.
import Foundation

struct Beat {
    /// How hard the bass pushes right now, 0 to 1.
    private(set) var push = 0.0

    private let rate: Double
    private var low1 = 0.0, low2 = 0.0, high = 0.0, last = 0.0
    private var fast = 0.0, slow = 0.0, peak = 0.0, loud = 0.0
    /// Since the last hit began: its highest push, the lowest since, and the time.
    private var top = 0.0, low = 0.0, since = 1.0, rising = false

    init(rate: Double) { self.rate = rate }

    /// `sample(i)` is mono. Returns how hard the bass hit, 0 to 1, if it did in this block.
    mutating func feed(_ count: Int, _ sample: (Int) -> Double) -> Double? {
        guard count > 0, rate > 0 else { return nil }
        // Roughly 28 to 110 Hz: kicks and bass lines, hardly any voice.
        let a = 1 - exp(-2 * .pi * 110 / rate), b = exp(-2 * .pi * 28 / rate)
        var bass = 0.0, all = 0.0
        for i in 0..<count {
            let s = sample(i)
            low1 += a * (s - low1)
            low2 += a * (low1 - low2)
            high = b * (high + low2 - last)
            last = low2
            bass += high * high
            all += s * s
        }
        let dt = Double(count) / rate
        let now = (bass / Double(count)).squareRoot(), total = (all / Double(count)).squareRoot()
        func ease(_ seconds: Double) -> Double { 1 - exp(-dt / seconds) }
        fast += (now - fast) * ease(now > fast ? 0.008 : 0.07)
        slow += (fast - slow) * ease(0.22)
        loud += (total - loud) * ease(total > loud ? 0.4 : 6)
        // Measured against the song itself, so Spotify's volume makes no difference. Music
        // with little bass in it doesn't count as bass, however long it goes on.
        peak = max(fast, peak * exp(-dt / 25), loud * 0.42, 0.0005)
        push = min(1, max(0, (fast - slow * 0.85) / peak) * 1.5)

        since += dt
        if rising {
            top = max(top, push)
            // It counts once it stops growing, or after a fiftieth of a second: waiting longer
            // would show.
            guard push < top || since >= 0.02 else { return nil }
            rising = false
            low = push
            return min(1, 0.25 + top * 0.85)
        }
        low = min(low, push)
        // The next one has to stand out from what the last one left.
        if push > 0.24, push > low + 0.16, since > 0.2 { (rising, top, since) = (true, push, 0) }
        return nil
    }
}

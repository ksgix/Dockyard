// Hears the bass in what Spotify plays, for the moving cover. macOS lets an app listen to
// another one's sound once you allow it ("System Audio Recording"). This listens to Spotify
// alone, only while the widgets are open and music plays, and keeps nothing but the
// few numbers in `Beat`. Without permission macOS hands over silence, and the cover stays still.
import AudioToolbox
import CoreAudio
import Foundation
import QuartzCore
import os

final class SpotifyEar: @unchecked Sendable {   // `state` has a lock, the rest stays on `queue`
    static let shared = SpotifyEar()

    /// How hard, 0 to 1, and when it's heard.
    typealias OnHit = @Sendable (_ strength: Double, _ time: Double) -> Void

    private struct State {
        var wanted = false
        var onHit: OnHit?
        /// Seconds until the sound is out of the speaker. Long with wireless headphones.
        var delay = 0.0
    }
    private let state = OSAllocatedUnfairLock(uncheckedState: State())
    /// Not the main thread: the first start waits until you've answered macOS's question.
    private let queue = DispatchQueue(label: "dockyard.ear", qos: .userInitiated)
    private let sound = DispatchQueue(label: "dockyard.ear.sound", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var tapped: [AudioObjectID] = []
    private var tap = AudioObjectID(kAudioObjectUnknown), device = AudioObjectID(kAudioObjectUnknown)
    private var reader: AudioDeviceIOProcID?

    func listen(onHit: @escaping OnHit) {
        let new = state.withLockUnchecked { s in
            defer { s.wanted = true; s.onHit = onHit }
            return !s.wanted
        }
        guard new else { return }
        queue.async { [self] in
            guard timer == nil else { return }
            // Spotify can start, quit or restart its audio while the window is open.
            let t = DispatchSource.makeTimerSource(queue: queue)
            if Demo.isOn { t.schedule(deadline: .now() + 1, repeating: 60.0 / 92, leeway: .milliseconds(1)) }
            else { t.schedule(deadline: .now(), repeating: 2, leeway: .milliseconds(300)) }
            t.setEventHandler { [weak self] in Demo.isOn ? self?.tell(0.9) : self?.check() }
            t.resume()
            timer = t
        }
    }

    func stop() {
        let was = state.withLockUnchecked { s in
            defer { s = State() }
            return s.wanted
        }
        guard was else { return }
        queue.async { [self] in
            guard !state.withLockUnchecked({ $0.wanted }) else { return }   // wanted again already
            timer?.cancel()
            timer = nil
            close()
        }
    }

    private func check() {
        guard #available(macOS 14.2, *), state.withLockUnchecked({ $0.wanted }) else { return }
        let found = Self.spotify()
        if found != tapped { close(); if !found.isEmpty { open(found) } }
        let delay = Self.outputDelay()
        state.withLockUnchecked { $0.delay = delay }
    }

    @available(macOS 14.2, *)
    private func open(_ processes: [AudioObjectID]) {
        tapped = processes
        let what = CATapDescription(monoMixdownOfProcesses: processes)
        what.name = "Widgets Window"
        what.isPrivate = true
        what.muteBehavior = .unmuted
        guard AudioHardwareCreateProcessTap(what, &tap) == noErr,
              let format: AudioStreamBasicDescription = Self.read(tap, kAudioTapPropertyFormat),
              format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32 else { close(keep: true); return }
        // A tap is read through a device of its own. It holds the tap only, so no microphone.
        let parts: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Widgets Window",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: what.uuid.uuidString]],
        ]
        guard AudioHardwareCreateAggregateDevice(parts as CFDictionary, &device) == noErr else { close(keep: true); return }
        let box = OSAllocatedUnfairLock(uncheckedState: Beat(rate: format.mSampleRate))
        let made = AudioDeviceCreateIOProcIDWithBlock(&reader, device, sound) { [weak self] _, input, _, _, _ in
            let buffer = input.pointee.mBuffers
            guard let self, let data = buffer.mData, buffer.mNumberChannels > 0 else { return }
            let step = Int(buffer.mNumberChannels), samples = data.assumingMemoryBound(to: Float.self)
            let hit = box.withLockUnchecked { beat in
                beat.feed(Int(buffer.mDataByteSize) / 4 / step) { Double(samples[$0 * step]) }
            }
            if let hit { self.tell(hit) }
        }
        guard made == noErr, AudioDeviceStart(device, reader) == noErr else { close(keep: true); return }
        // Closed while macOS was asking.
        if !state.withLockUnchecked({ $0.wanted }) { close() }
    }

    private func tell(_ hit: Double) {
        let (onHit, delay) = state.withLockUnchecked { ($0.wanted ? $0.onHit : nil, $0.delay) }
        onHit?(hit, CACurrentMediaTime() + delay)
    }

    /// `keep` remembers what didn't work, so it isn't tried again every two seconds.
    private func close(keep: Bool = false) {
        if device != kAudioObjectUnknown {
            if let reader { AudioDeviceStop(device, reader); AudioDeviceDestroyIOProcID(device, reader) }
            AudioHardwareDestroyAggregateDevice(device)
        }
        if #available(macOS 14.2, *), tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        (reader, device, tap) = (nil, AudioObjectID(kAudioObjectUnknown), AudioObjectID(kAudioObjectUnknown))
        if !keep { tapped = [] }
    }

    // MARK: Asking Core Audio

    /// Spotify and its helpers, once they've opened an audio device.
    @available(macOS 14.2, *)
    private static func spotify() -> [AudioObjectID] {
        list(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList).filter {
            (string($0, kAudioProcessPropertyBundleID) ?? "").hasPrefix("com.spotify.client")
        }.sorted()
    }

    private static func outputDelay() -> Double {
        guard let out: AudioObjectID = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice),
              let rate: Double = read(out, kAudioDevicePropertyNominalSampleRate), rate > 0 else { return 0 }
        let side = kAudioObjectPropertyScopeOutput
        var frames = [kAudioDevicePropertyLatency, kAudioDevicePropertySafetyOffset, kAudioDevicePropertyBufferFrameSize]
            .reduce(0) { $0 + Int((read(out, $1, side) as UInt32?) ?? 0) }
        if let stream = list(out, kAudioDevicePropertyStreams, side).first { frames += Int((read(stream, kAudioStreamPropertyLatency) as UInt32?) ?? 0) }
        // Finding a hit and answering it takes about a twentieth of a second.
        return min(0.5, max(0, Double(frames) / rate - 0.05))
    }

    private static func address(_ what: AudioObjectPropertySelector, _ side: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: what, mScope: side, mElement: kAudioObjectPropertyElementMain)
    }

    private static func read<T>(_ id: AudioObjectID, _ what: AudioObjectPropertySelector, _ side: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> T? {
        var a = address(what, side), size = UInt32(MemoryLayout<T>.size)
        let p = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { p.deallocate() }
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, p) == noErr ? p.pointee : nil
    }

    private static func string(_ id: AudioObjectID, _ what: AudioObjectPropertySelector) -> String? {
        let s: Unmanaged<CFString>?? = read(id, what)
        return s??.takeRetainedValue() as String?
    }

    private static func list(_ id: AudioObjectID, _ what: AudioObjectPropertySelector, _ side: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
        var a = address(what, side), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &ids) == noErr else { return [] }
        return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }
}

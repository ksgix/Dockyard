// The Mac's output volume, watched with Core Audio listeners (no polling), so the music
// card can show a little level meter when you turn the sound up or down.
import AudioToolbox
import CoreAudio
import Foundation

@MainActor
final class SystemVolume: ObservableObject {
    static let shared = SystemVolume()

    /// 0...1, as the volume keys set it.
    @Published private(set) var level: Float = 0
    @Published private(set) var muted = false
    /// Goes up by one each time the volume or mute changes (not on the first read).
    @Published private(set) var changes = 0

    private var device = AudioObjectID(kAudioObjectUnknown)
    private var listeners: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []

    private static var volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    private static var muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    private static var defaultDeviceAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    private init() {
        // Headphones plugged in or AirPods connected: follow the new output.
        listen(AudioObjectID(kAudioObjectSystemObject), Self.defaultDeviceAddress) { [weak self] in self?.bind() }
        bind()
    }

    private func bind() {
        for (object, address, block) in listeners where object == device {
            var a = address
            AudioObjectRemovePropertyListenerBlock(object, &a, DispatchQueue.main, block)
        }
        listeners.removeAll { $0.0 == device }

        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var a = Self.defaultDeviceAddress
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id) == noErr else { return }
        device = id
        read(announce: false)
        listen(id, Self.volumeAddress) { [weak self] in self?.read(announce: true) }
        listen(id, Self.muteAddress) { [weak self] in self?.read(announce: true) }
    }

    private func read(announce: Bool) {
        var v: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        var a = Self.volumeAddress
        let gotVolume = AudioObjectGetPropertyData(device, &a, 0, nil, &size, &v) == noErr
        var m: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        a = Self.muteAddress
        let gotMute = AudioObjectGetPropertyData(device, &a, 0, nil, &size, &m) == noErr
        let newLevel = gotVolume ? v : level
        let newMuted = gotMute ? m != 0 : muted
        guard abs(newLevel - level) > 0.001 || newMuted != muted || !announce else { return }
        level = newLevel
        muted = newMuted
        if announce { changes += 1 }
    }

    /// Debug aid (`--fake-volume-change`): shows the meter without touching the real volume.
    func fakeChange() { changes += 1 }

    private func listen(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, _ action: @escaping @MainActor () -> Void) {
        var a = address
        guard AudioObjectHasProperty(object, &a) else { return }
        let block: AudioObjectPropertyListenerBlock = { _, _ in MainActor.assumeIsolated { action() } }
        if AudioObjectAddPropertyListenerBlock(object, &a, DispatchQueue.main, block) == noErr {
            listeners.append((object, address, block))
        }
    }
}

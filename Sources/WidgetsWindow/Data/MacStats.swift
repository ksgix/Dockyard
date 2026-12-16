// What the Mac itself is doing: processor, graphics, memory, network, disk and programs. Read from
// the kernel, each part by itself and only while a widget on the open page shows it.
import AppKit
import CoreAudio
import IOKit

@MainActor
final class MacStats: ObservableObject {
    static let shared = MacStats()

    struct Drive: Identifiable, Equatable { var id: String, name: String, total: Double, free: Double }
    struct Busy: Identifiable, Equatable { var id: Int32, name: String, cpu: Double, memory: Double, bundle: String? }

    /// 0...1.
    @Published private(set) var cpu = 0.0
    @Published private(set) var cores: [Double] = []
    @Published private(set) var gpu: Double?
    @Published private(set) var memory = 0.0
    @Published private(set) var memoryUsed = 0.0
    /// Bytes a second.
    @Published private(set) var down = 0.0
    @Published private(set) var up = 0.0
    @Published private(set) var drives: [Drive] = []
    /// The busiest programs. Only read while something shows them.
    @Published private(set) var busy: [Busy] = []
    /// The last two minutes, oldest first.
    private(set) var past: [String: [Double]] = [:]

    let memoryTotal = Double(ProcessInfo.processInfo.physicalMemory)
    private var lastTicks: [(busy: UInt64, all: UInt64)] = []
    private var lastBytes: (down: UInt64, up: UInt64, at: Date)?
    private var lastTimes: [Int32: (time: UInt64, at: Date)] = [:]

    enum Part: String, CaseIterable { case cpu, gpu, memory, network, disk, busy }
    private var watches: [Part: Watch] = [:]
    /// What a widget keeps awake to see this part.
    func part(_ p: Part) -> Source {
        if let w = watches[p] { return w }
        let w = Watch(self, p)
        watches[p] = w
        return w
    }

    /// Reads one part, as often as it needs.
    @MainActor
    private final class Watch: Source {
        private unowned let mac: MacStats
        private let part: Part
        private var count = 0
        init(_ m: MacStats, _ p: Part) { mac = m; part = p }
        func opened() { count = 0; mac.begin(part) }
        func second() {
            let pace = switch part { case .cpu, .memory, .network: 1; case .gpu: 2; case .busy: 3; case .disk: 60 }
            if count % pace == 0 { mac.read(part) }
            count += 1
        }
        func reload() { if part == .disk { mac.read(part) } }
    }

    let sample: Bool
    init(sample: Bool = false) {
        self.sample = sample
        if sample { fill() }
    }

    private func begin(_ p: Part) {
        switch p {
        case .cpu: lastTicks = []
        case .network: lastBytes = nil
        case .busy: lastTimes = [:]
        default: break
        }
    }

    private func read(_ p: Part) {
        guard !sample else { return }
        func keep(_ k: String, _ v: Double) { past[k, default: []].append(v); if past[k]!.count > 120 { past[k]!.removeFirst() } }
        switch p {
        case .cpu: readProcessor(); keep("cpu", cpu)
        case .gpu: gpu = Self.graphics(); keep("gpu", gpu ?? 0); keep("gpu", gpu ?? 0)
        case .memory: readMemory(); keep("memory", memory)
        case .network: readNetwork(); keep("down", down); keep("up", up)
        case .disk: readDrives()
        case .busy: readPrograms()
        }
    }

    private func readProcessor() {
        var n: natural_t = 0, size: mach_msg_type_number_t = 0
        var info: processor_info_array_t?
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &n, &info, &size) == KERN_SUCCESS, let info else { return }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(size) * MemoryLayout<integer_t>.stride)) }
        let now: [(busy: UInt64, all: UInt64)] = (0..<Int(n)).map { c in
            let t = (0..<Int(CPU_STATE_MAX)).map { UInt64(UInt32(bitPattern: info[c * Int(CPU_STATE_MAX) + $0])) }
            let idle = t[Int(CPU_STATE_IDLE)], all = t.reduce(0, +)
            return (all - idle, all)
        }
        if lastTicks.count == now.count {
            cores = zip(now, lastTicks).map { a, b in a.all > b.all && a.busy >= b.busy ? min(1, Double(a.busy - b.busy) / Double(a.all - b.all)) : 0 }
            cpu = cores.isEmpty ? 0 : cores.reduce(0, +) / Double(cores.count)
        }
        lastTicks = now
    }

    /// The same sum as Activity Monitor's "Memory Used".
    private func readMemory() {
        var s = vm_statistics64(), size = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let ok = withUnsafeMutablePointer(to: &s) { p in p.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &size) } }
        guard ok == KERN_SUCCESS else { return }
        let page = Double(vm_kernel_page_size)
        let app = max(0, Double(s.internal_page_count) - Double(s.purgeable_count))
        memoryUsed = (app + Double(s.wire_count) + Double(s.compressor_page_count)) * page
        memory = min(1, memoryUsed / memoryTotal)
    }

    private func readNetwork() {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0], size = 0
        guard sysctl(&mib, 6, nil, &size, nil, 0) == 0, size > 0 else { return }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 6, &buffer, &size, nil, 0) == 0 else { return }
        var i = 0, inBytes: UInt64 = 0, outBytes: UInt64 = 0
        buffer.withUnsafeBytes { raw in
            while i + MemoryLayout<if_msghdr>.size <= size {
                let head = raw.loadUnaligned(fromByteOffset: i, as: if_msghdr.self)
                guard head.ifm_msglen > 0 else { break }
                if Int32(head.ifm_type) == RTM_IFINFO2, i + MemoryLayout<if_msghdr2>.size <= size {
                    let m = raw.loadUnaligned(fromByteOffset: i, as: if_msghdr2.self)
                    // Wi-Fi and cables. A VPN's traffic goes through those too and would count twice.
                    if m.ifm_data.ifi_type == UInt8(IFT_ETHER) { inBytes &+= m.ifm_data.ifi_ibytes; outBytes &+= m.ifm_data.ifi_obytes }
                }
                i += Int(head.ifm_msglen)
            }
        }
        let now = Date()
        if let l = lastBytes, inBytes >= l.down, outBytes >= l.up {
            let s = max(0.2, now.timeIntervalSince(l.at))
            down = Double(inBytes - l.down) / s
            up = Double(outBytes - l.up) / s
        }
        lastBytes = (inBytes, outBytes, now)
    }

    private static func graphics() -> Double? {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &it) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(it) }
        var most: Double?
        while case let s = IOIteratorNext(it), s != 0 {
            defer { IOObjectRelease(s) }
            if let d = IORegistryEntryCreateCFProperty(s, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any],
               let v = (d["Device Utilization %"] as? NSNumber)?.doubleValue { most = max(most ?? 0, v / 100) }
        }
        return most
    }

    private func readDrives() {
        let keys: Set<URLResourceKey> = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeIsLocalKey]
        DispatchQueue.global(qos: .utility).async {
            let all: [Drive] = (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: .skipHiddenVolumes) ?? []).compactMap { url in
                guard let v = try? url.resourceValues(forKeys: keys), v.volumeIsLocal == true, let total = v.volumeTotalCapacity, total > 2_000_000_000 else { return nil }
                let free = v.volumeAvailableCapacityForImportantUsage.flatMap { $0 > 0 ? Double($0) : nil } ?? Double(v.volumeAvailableCapacity ?? 0)
                return Drive(id: url.path, name: v.volumeName ?? url.lastPathComponent, total: Double(total), free: free)
            }
            DispatchQueue.main.async { if self.drives != all { self.drives = all } }
        }
    }

    /// Your own programs, grouped by app. The system's aren't readable without an administrator.
    private func readPrograms() {
        var ids = [Int32](repeating: 0, count: 4096)
        let n = Int(proc_listallpids(&ids, Int32(ids.count * MemoryLayout<Int32>.stride)))
        guard n > 0 else { return }
        let now = Date()
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        let tick = Double(base.numer) / Double(base.denom) / 1e9
        var times: [Int32: (UInt64, Date)] = [:]
        var groups: [String: Busy] = [:]
        for pid in ids.prefix(n) where pid > 0 {
            var u = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &u) { p in p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) } }
            guard ok == 0 else { continue }
            let time = u.ri_user_time + u.ri_system_time
            times[pid] = (time, now)
            var share = 0.0
            if let l = lastTimes[pid], time >= l.time { share = Double(time - l.time) * tick / max(0.5, now.timeIntervalSince(l.at)) }
            let memory = Double(u.ri_phys_footprint)
            guard share > 0.002 || memory > 80_000_000 else { continue }
            var path = [CChar](repeating: 0, count: 4096)
            guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { continue }
            let file = String(cString: path)
            // Helpers belong to the app they're inside.
            let app = file.range(of: ".app/").map { String(file[..<$0.lowerBound]) + ".app" }
            let key = app ?? file
            var g = groups[key] ?? Busy(id: pid, name: ((app ?? file) as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: ""), cpu: 0, memory: 0, bundle: app)
            g.cpu += share
            g.memory += memory
            groups[key] = g
        }
        lastTimes = times
        busy = Array(groups.values.sorted { $0.cpu != $1.cpu ? $0.cpu > $1.cpu : $0.memory > $1.memory }.prefix(12))
    }

    func quit(_ b: Busy) {
        guard let path = b.bundle else { return }
        NSWorkspace.shared.runningApplications.first { $0.bundleURL?.path == path }?.terminate()
    }

    private func fill() {
        cpu = 0.34; memory = 0.62; memoryUsed = memoryTotal * 0.62; gpu = 0.21
        cores = [0.62, 0.48, 0.2, 0.35, 0.71, 0.15, 0.28, 0.4]
        down = 4_800_000; up = 620_000
        drives = [Drive(id: "/", name: "Macintosh HD", total: 994e9, free: 412e9)]
        busy = [Busy(id: 1, name: "Safari", cpu: 0.42, memory: 2.1e9, bundle: "/Applications/Safari.app"), Busy(id: 2, name: "Music", cpu: 0.11, memory: 6e8, bundle: "/System/Applications/Music.app"),
                Busy(id: 3, name: "Mail", cpu: 0.06, memory: 4e8, bundle: "/System/Applications/Mail.app"), Busy(id: 4, name: "Notes", cpu: 0.02, memory: 2e8, bundle: "/System/Applications/Notes.app")]
        func wave(_ low: Double, _ high: Double, _ a: Double, _ b: Double) -> [Double] { (0..<120).map { i in let x = Double(i); return low + (high - low) * (0.5 + 0.3 * sin(x / a) + 0.2 * sin(x / b + 1)) } }
        past = ["cpu": wave(0.12, 0.6, 9, 3.1), "memory": wave(0.58, 0.66, 30, 11), "gpu": wave(0.05, 0.4, 13, 4), "down": wave(2e5, 7e6, 8, 2.7), "up": wave(5e4, 1e6, 7, 3.3)]
    }
}

enum Uptime {
    /// When the Mac started. `systemUptime` doesn't count the time it slept.
    static var started: Date {
        var t = timeval(), size = MemoryLayout<timeval>.stride
        sysctlbyname("kern.boottime", &t, &size, nil, 0)
        return Date(timeIntervalSince1970: Double(t.tv_sec))
    }
}

/// The volume of the speakers or headphones in use.
@MainActor
enum Speaker {
    private static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private static var device: AudioObjectID? {
        var id = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        var a = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id) == noErr && id != 0 ? id : nil
    }
    private static let main = AudioObjectPropertySelector(1_986_885_219)   // 'vmvc': the main volume, as in Control Centre

    /// 0...1, or nil when it can't be set, as with some displays.
    static var volume: Double? {
        get {
            guard let d = device else { return nil }
            var v = Float32(0), size = UInt32(4), a = address(main)
            return AudioObjectGetPropertyData(d, &a, 0, nil, &size, &v) == noErr ? Double(v) : nil
        }
        set {
            guard let d = device, let newValue else { return }
            var v = Float32(min(1, max(0, newValue))), a = address(main)
            AudioObjectSetPropertyData(d, &a, 0, nil, 4, &v)
            if v > 0, muted { muted = false }
        }
    }
    static var muted: Bool {
        get {
            guard let d = device else { return false }
            var v = UInt32(0), size = UInt32(4), a = address(kAudioDevicePropertyMute)
            return AudioObjectGetPropertyData(d, &a, 0, nil, &size, &v) == noErr && v != 0
        }
        set {
            guard let d = device else { return }
            var v = UInt32(newValue ? 1 : 0), a = address(kAudioDevicePropertyMute)
            AudioObjectSetPropertyData(d, &a, 0, nil, 4, &v)
        }
    }
    static var name: String {
        guard let d = device else { return "No speaker" }
        var s: Unmanaged<CFString>?, size = UInt32(MemoryLayout<CFString?>.size), a = address(kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal)
        return AudioObjectGetPropertyData(d, &a, 0, nil, &size, &s) == noErr ? (s?.takeRetainedValue() as String? ?? "Speakers") : "Speakers"
    }
}

/// Sizes and speeds in few letters: 412 GB, 4.8 MB/s.
enum Bytes {
    static func text(_ b: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var v = max(0, b), i = 0
        while v >= 999.5, i < units.count - 1 { v /= 1000; i += 1 }
        return (v < 9.95 && i > 1 ? String(format: "%.1f", v) : String(format: "%.0f", v)) + " " + units[i]
    }
    static func memory(_ b: Double) -> String { String(format: "%.1f GB", b / 1_073_741_824) }
}

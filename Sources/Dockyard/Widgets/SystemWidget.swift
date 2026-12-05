import SwiftUI
import IOKit.ps

@MainActor
final class SystemStore: ObservableObject {
    static let shared = SystemStore()

    @Published var cpu: Double = 0
    @Published var memUsed: Double = 0
    @Published var memTotal: Double = Double(ProcessInfo.processInfo.physicalMemory)
    @Published var battery: Int?
    @Published var charging = false
    @Published var diskFree: Int64 = 0
    @Published var diskTotal: Int64 = 0
    @Published var cpuHistory: [Double] = []

    private var prevTicks: (UInt32, UInt32, UInt32, UInt32)?
    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sample() }
        }
    }

    func sample() {
        sampleCPU()
        sampleMemory()
        sampleBattery()
        if let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]) {
            diskFree = v.volumeAvailableCapacityForImportantUsage ?? 0
            diskTotal = Int64(v.volumeTotalCapacity ?? 0)
        }
    }

    private func sampleCPU() {
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &load) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return }
        let t = load.cpu_ticks // (user, system, idle, nice)
        if let p = prevTicks {
            let user = Double(t.0 &- p.0), sys = Double(t.1 &- p.1), idle = Double(t.2 &- p.2), nice = Double(t.3 &- p.3)
            let total = user + sys + idle + nice
            if total > 0 {
                cpu = (user + sys + nice) / total
                cpuHistory.append(cpu)
                if cpuHistory.count > 60 { cpuHistory.removeFirst() }
            }
        }
        prevTicks = t
    }

    private func sampleMemory() {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return }
        let page = Double(vm_kernel_page_size)
        // Roughly Activity Monitor's "Memory Used": app memory + wired + compressed.
        let app = Double(stats.internal_page_count) - Double(stats.purgeable_count)
        memUsed = (app + Double(stats.wire_count) + Double(stats.compressor_page_count)) * page
    }

    private func sampleBattery() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
            battery = nil
            return
        }
        for src in list {
            guard let d = IOPSGetPowerSourceDescription(info, src)?.takeUnretainedValue() as? [String: Any],
                  let cur = d["Current Capacity"] as? Int, let max = d["Max Capacity"] as? Int, max > 0 else { continue }
            battery = Int(Double(cur) / Double(max) * 100)
            charging = (d["Is Charging"] as? Bool) ?? false || (d["Power Source State"] as? String) == "AC Power"
            return
        }
        battery = nil
    }
}

private struct MiniBar: View {
    let label: String
    let value: Double
    var body: some View {
        HStack(spacing: 4) {
            Text(label).font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary).frame(width: 22, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.12))
                    Capsule().fill(barColor).frame(width: g.size.width * min(1, max(0, value)))
                }
            }
            .frame(width: 34, height: 5)
        }
    }
    private var barColor: Color { value > 0.85 ? .red : value > 0.6 ? .orange : .green }
}

struct SystemWidget: View {
    @ObservedObject private var s = SystemStore.shared

    var body: some View {
        WidgetTile(title: "System") {
            VStack(alignment: .leading, spacing: 4) {
                MiniBar(label: "CPU", value: s.cpu)
                MiniBar(label: "MEM", value: s.memUsed / max(1, s.memTotal))
                if let b = s.battery { MiniBar(label: "BAT", value: Double(b) / 100) }
            }
        } detail: {
            SystemDetail()
        }
        .onAppear { s.start() }
    }
}

private struct SystemDetail: View {
    @ObservedObject private var s = SystemStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            row("CPU", "\(Int(s.cpu * 100))%", s.cpu)
            HStack(alignment: .bottom, spacing: 1) {
                ForEach(Array(s.cpuHistory.enumerated()), id: \.offset) { _, v in
                    Rectangle().fill(Color.green.opacity(0.7)).frame(height: max(1, 36 * v))
                }
            }
            .frame(height: 36, alignment: .bottom)
            row("Memory", "\(Fmt.bytes(Int64(s.memUsed))) of \(Fmt.bytes(Int64(s.memTotal)))", s.memUsed / max(1, s.memTotal))
            row("Disk", "\(ByteCountFormatter.string(fromByteCount: s.diskFree, countStyle: .file)) free",
                1 - Double(s.diskFree) / Double(max(1, s.diskTotal)))
            if let b = s.battery {
                row("Battery", "\(b)%\(s.charging ? " · charging" : "")", Double(b) / 100)
            }
            HStack {
                Text("Up \(Fmt.duration(ProcessInfo.processInfo.systemUptime))").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Activity Monitor") { Links.openApp("com.apple.ActivityMonitor") }.buttonStyle(.link)
            }
        }
    }

    private func row(_ label: String, _ value: String, _ fraction: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label).fontWeight(.medium)
                Spacer()
                Text(value).foregroundStyle(.secondary).monospacedDigit()
            }
            .font(.callout)
            ProgressView(value: min(1, max(0, fraction)))
                .tint(fraction > 0.85 ? .red : fraction > 0.6 ? .orange : .green)
        }
    }
}

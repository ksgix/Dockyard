import AppKit
import SwiftUI

// MARK: - Data

@MainActor
final class Stats: ObservableObject {
    @Published var now = Date()
    @Published var cpu: Double = 0
    @Published var memory: Double = 0
    @Published var history: [Double] = Array(repeating: 0, count: 40)
    private var prev: (UInt32, UInt32, UInt32, UInt32)?

    func tick() {
        now = Date()
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &load) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        if kr == KERN_SUCCESS {
            let t = load.cpu_ticks
            if let p = prev {
                let busy = Double(t.0 &- p.0) + Double(t.1 &- p.1) + Double(t.3 &- p.3)
                let total = busy + Double(t.2 &- p.2)
                if total > 0 { cpu = busy / total; history.append(cpu); history.removeFirst() }
            }
            prev = t
        }
        var vm = vm_statistics64()
        var vmCount = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let vr = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(vmCount)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &vmCount)
            }
        }
        if vr == KERN_SUCCESS {
            let page = Double(vm_kernel_page_size)
            let used = Double(vm.active_count + vm.wire_count + vm.compressor_page_count) * page
            memory = min(1, used / Double(ProcessInfo.processInfo.physicalMemory))
        }
    }
}

struct ClockWidget: View {
    @ObservedObject var stats: Stats
    let s: CGFloat
    var body: some View {
        WidgetCard(s: s) {
            HStack(alignment: .center, spacing: 8 * s) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(stats.now, format: .dateTime.weekday(.abbreviated))
                        .font(.system(size: 10 * s, weight: .heavy)).textCase(.uppercase).foregroundStyle(.red)
                    Text(stats.now, format: .dateTime.day())
                        .font(.system(size: 20 * s, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                }
                Spacer(minLength: 0)
                Text(stats.now, format: .dateTime.hour().minute())
                    .font(.system(size: 22 * s, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.5)
            }
        }
    }
}

struct SystemWidget: View {
    @ObservedObject var stats: Stats
    let s: CGFloat
    var body: some View {
        WidgetCard(s: s) {
            HStack(spacing: 8 * s) {
                gauge("CPU", stats.cpu, .green)
                HStack(alignment: .bottom, spacing: 1 * s) {
                    ForEach(Array(stats.history.suffix(20).enumerated()), id: \.offset) { _, v in
                        Capsule().fill(color(v)).frame(width: 2 * s, height: max(2 * s, 26 * s * v))
                    }
                }
                .frame(height: 26 * s, alignment: .bottom)
                gauge("MEM", stats.memory, .blue)
            }
        }
    }
    private func gauge(_ label: String, _ v: Double, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 1 * s) {
            Text(label).font(.system(size: 8 * s, weight: .heavy)).foregroundStyle(.white.opacity(0.5))
            Text("\(Int(v * 100))%").font(.system(size: 15 * s, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(.white).lineLimit(1).fixedSize()
        }
    }
    private func color(_ v: Double) -> Color { v > 0.8 ? .red : v > 0.5 ? .orange : .green }
}


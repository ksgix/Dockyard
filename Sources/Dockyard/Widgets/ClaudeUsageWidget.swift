import SwiftUI

/// Reads Claude Code's local session logs (~/.claude/projects/**/*.jsonl) and
/// summarises token usage: today, the current 5-hour block, and the last 7 days.
struct ClaudeEntry {
    let key: String
    let date: Date
    let model: String
    let input: Int
    let output: Int
    let cacheWrite: Int
    let cacheRead: Int
    var total: Int { input + output + cacheWrite + cacheRead }
}

struct ClaudeSnapshot {
    struct Day: Identifiable { let id: Date; let tokens: Int }
    struct ModelUsage: Identifiable { let id: String; let output: Int; let total: Int }

    var todayTotal = 0
    var todayOutput = 0
    var todayMessages = 0
    var blockStart: Date?
    var blockEnd: Date?
    var blockTotal = 0
    var blockOutput = 0
    var days: [Day] = []
    var models: [ModelUsage] = []
    var lastActivity: Date?
}

/// Incremental reader: remembers how far into each log it has read. Use from one queue only.
final class ClaudeLogReader {
    private struct FileState { var offset: UInt64; var entries: [ClaudeEntry] }
    private var files: [String: FileState] = [:]
    private let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private let isoPlain = ISO8601DateFormatter()
    private let needle = Data("\"usage\"".utf8)

    func scan(since cutoff: Date) -> [ClaudeEntry] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let roots = [
            home.appendingPathComponent(".claude/projects"),
            home.appendingPathComponent(".config/claude/projects"),
        ]
        var seen = Set<String>()
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]

        for root in roots {
            guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys) else { continue }
            for case let url as URL in en where url.pathExtension == "jsonl" {
                guard let vals = try? url.resourceValues(forKeys: Set(keys)),
                      let mod = vals.contentModificationDate, mod >= cutoff else { continue }
                let size = UInt64(vals.fileSize ?? 0)
                seen.insert(url.path)
                var state = files[url.path] ?? FileState(offset: 0, entries: [])
                if size < state.offset { state = FileState(offset: 0, entries: []) }
                if size > state.offset, let h = try? FileHandle(forReadingFrom: url) {
                    try? h.seek(toOffset: state.offset)
                    let data = (try? h.readToEnd()) ?? Data()
                    try? h.close()
                    if let lastNL = data.lastIndex(of: 0x0A) {
                        let chunk = data[data.startIndex...lastNL]
                        state.entries += parse(chunk)
                        state.offset += UInt64(chunk.count)
                    }
                }
                state.entries.removeAll { $0.date < cutoff }
                files[url.path] = state
            }
        }
        files = files.filter { seen.contains($0.key) }

        var dedup: [String: ClaudeEntry] = [:]
        for s in files.values { for e in s.entries { dedup[e.key] = e } }
        return dedup.values.sorted { $0.date < $1.date }
    }

    private func parse(_ data: Data) -> [ClaudeEntry] {
        var out: [ClaudeEntry] = []
        for line in data.split(separator: 0x0A) {
            guard line.range(of: needle) != nil,
                  let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let msg = obj["message"] as? [String: Any],
                  let usage = msg["usage"] as? [String: Any],
                  let ts = obj["timestamp"] as? String,
                  let date = iso.date(from: ts) ?? isoPlain.date(from: ts)
            else { continue }
            let model = msg["model"] as? String ?? "unknown"
            if model == "<synthetic>" { continue }
            let key = "\(msg["id"] as? String ?? UUID().uuidString)|\(obj["requestId"] as? String ?? "")"
            out.append(ClaudeEntry(
                key: key, date: date, model: model,
                input: usage["input_tokens"] as? Int ?? 0,
                output: usage["output_tokens"] as? Int ?? 0,
                cacheWrite: usage["cache_creation_input_tokens"] as? Int ?? 0,
                cacheRead: usage["cache_read_input_tokens"] as? Int ?? 0
            ))
        }
        return out
    }

    static func summarize(_ entries: [ClaudeEntry], now: Date = Date()) -> ClaudeSnapshot {
        var snap = ClaudeSnapshot()
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let blockLen: TimeInterval = 5 * 3600

        var perDay: [Date: Int] = [:]
        var perModel: [String: (Int, Int)] = [:]
        var blockStart: Date?
        var last: Date?
        var bTotal = 0, bOut = 0

        for e in entries {
            let day = cal.startOfDay(for: e.date)
            perDay[day, default: 0] += e.total
            if day == today {
                snap.todayTotal += e.total
                snap.todayOutput += e.output
                snap.todayMessages += 1
                let m = perModel[e.model] ?? (0, 0)
                perModel[e.model] = (m.0 + e.output, m.1 + e.total)
            }
            // 5-hour billing blocks: start at the hour of the first message, end 5h later.
            if let s = blockStart, let l = last,
               e.date < s.addingTimeInterval(blockLen), e.date.timeIntervalSince(l) < blockLen {
                bTotal += e.total
                bOut += e.output
            } else {
                blockStart = utc.dateInterval(of: .hour, for: e.date)?.start ?? e.date
                bTotal = e.total
                bOut = e.output
            }
            last = e.date
        }

        if let s = blockStart, let l = last, now < s.addingTimeInterval(blockLen), now.timeIntervalSince(l) < blockLen {
            snap.blockStart = s
            snap.blockEnd = s.addingTimeInterval(blockLen)
            snap.blockTotal = bTotal
            snap.blockOutput = bOut
        }
        snap.lastActivity = last
        snap.days = (0..<7).reversed().compactMap { offset in
            guard let d = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return ClaudeSnapshot.Day(id: d, tokens: perDay[d] ?? 0)
        }
        snap.models = perModel
            .map { ClaudeSnapshot.ModelUsage(id: $0.key, output: $0.value.0, total: $0.value.1) }
            .sorted { $0.total > $1.total }
        return snap
    }
}

@MainActor
final class ClaudeUsageStore: ObservableObject {
    static let shared = ClaudeUsageStore()

    @Published var snapshot = ClaudeSnapshot()
    @Published var loading = false

    private let reader = ClaudeLogReader()
    private let queue = DispatchQueue(label: "dockyard.claude-usage", qos: .utility)
    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        guard !loading else { return }
        loading = true
        let reader = self.reader
        queue.async {
            let cutoff = Calendar.current.date(byAdding: .day, value: -7, to: Calendar.current.startOfDay(for: Date()))!
            let snap = ClaudeLogReader.summarize(reader.scan(since: cutoff))
            DispatchQueue.main.async {
                self.snapshot = snap
                self.loading = false
            }
        }
    }
}

struct ClaudeUsageWidget: View {
    @ObservedObject private var u = ClaudeUsageStore.shared
    @ObservedObject private var store = ConfigStore.shared

    var body: some View {
        let s = u.snapshot
        let limit = store.config.claudeBlockTokenLimit
        WidgetTile(title: "Claude Usage") {
            HStack(spacing: 6) {
                ZStack {
                    if limit > 0 {
                        Circle().stroke(Color.primary.opacity(0.15), lineWidth: 3)
                        Circle()
                            .trim(from: 0, to: min(1, Double(s.blockTotal) / Double(limit)))
                            .stroke(Color.orange, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    Image(systemName: "sparkle").font(.system(size: limit > 0 ? 11 : 17, weight: .semibold))
                        .foregroundStyle(.orange)
                }
                .frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 0) {
                    Text(Fmt.tokens(s.blockStart != nil ? s.blockTotal : s.todayTotal))
                        .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    Text(resetText(s)).font(.system(size: 9)).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        } detail: {
            ClaudeDetail()
        }
        .onAppear { u.start() }
    }

    private func resetText(_ s: ClaudeSnapshot) -> String {
        if let end = s.blockEnd { return "↻ " + Fmt.duration(end.timeIntervalSinceNow) }
        return "today"
    }
}

private struct ClaudeDetail: View {
    @ObservedObject private var u = ClaudeUsageStore.shared
    @ObservedObject private var store = ConfigStore.shared

    var body: some View {
        let s = u.snapshot
        let limit = store.config.claudeBlockTokenLimit
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Current 5-hour block")
            if let start = s.blockStart, let end = s.blockEnd {
                HStack(alignment: .firstTextBaseline) {
                    Text(Fmt.tokens(s.blockTotal)).font(.system(size: 26, weight: .semibold)).monospacedDigit()
                    Text("tokens").foregroundStyle(.secondary)
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text("Resets in \(Fmt.duration(end.timeIntervalSinceNow))")
                        Text("Started \(start, format: .dateTime.hour().minute())").foregroundStyle(.secondary)
                    }
                    .font(.caption)
                }
                if limit > 0 {
                    ProgressView(value: min(Double(s.blockTotal), Double(limit)), total: Double(limit))
                        .tint(Double(s.blockTotal) / Double(limit) > 0.85 ? .red : .orange)
                    Text("\(Int(100 * Double(s.blockTotal) / Double(limit)))% of your \(Fmt.tokens(limit)) block budget")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("Output: \(Fmt.tokens(s.blockOutput))").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("No active block.").foregroundStyle(.secondary)
            }

            Divider()
            SectionLabel("Today")
            HStack {
                stat("Total", Fmt.tokens(s.todayTotal))
                stat("Output", Fmt.tokens(s.todayOutput))
                stat("Messages", "\(s.todayMessages)")
            }
            ForEach(s.models.prefix(4)) { m in
                HStack {
                    Text(m.id).font(.caption).lineLimit(1)
                    Spacer()
                    Text(Fmt.tokens(m.total)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
            }

            Divider()
            SectionLabel("Last 7 days")
            let maxTokens = max(1, s.days.map(\.tokens).max() ?? 1)
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(s.days) { d in
                    VStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Calendar.current.isDateInToday(d.id) ? Color.orange : Color.orange.opacity(0.45))
                            .frame(height: max(2, 60 * CGFloat(d.tokens) / CGFloat(maxTokens)))
                        Text(d.id, format: .dateTime.weekday(.narrow)).font(.caption2).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .help("\(Fmt.tokens(d.tokens)) tokens")
                }
            }
            .frame(height: 78)

            HStack {
                Text("From Claude Code's local logs").font(.caption2).foregroundStyle(.tertiary)
                Spacer()
                Button { u.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).disabled(u.loading)
            }
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading) {
            Text(value).font(.system(size: 16, weight: .semibold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

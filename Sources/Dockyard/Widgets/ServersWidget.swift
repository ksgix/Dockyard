import SwiftUI
import Network

/// Uptime checks: HTTP(S) status + latency, or tcp://host:port reachability.
@MainActor
final class ServerStore: ObservableObject {
    static let shared = ServerStore()

    struct Status {
        var ok: Bool?
        var code: Int?
        var latencyMs: Double?
        var error: String?
        var checked: Date?
    }

    @Published var statuses: [UUID: Status] = [:]
    private var timer: Timer?
    private let tcpQueue = DispatchQueue(label: "dockyard.tcp-check")

    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 8
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    var targets: [ServerTarget] { ConfigStore.shared.config.servers }
    var upCount: Int { targets.filter { statuses[$0.id]?.ok == true }.count }
    var downCount: Int { targets.filter { statuses[$0.id]?.ok == false }.count }

    func start() {
        guard timer == nil else { return }
        checkAll()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkAll() }
        }
    }

    func checkAll() {
        for t in targets {
            Task { await check(t) }
        }
    }

    func check(_ t: ServerTarget) async {
        let trimmed = t.url.trimmingCharacters(in: .whitespaces)
        var status = Status(checked: Date())
        if trimmed.hasPrefix("tcp://") {
            let rest = trimmed.dropFirst("tcp://".count)
            let parts = rest.split(separator: ":")
            guard parts.count == 2, let port = UInt16(parts[1]) else {
                status.ok = false
                status.error = "Use tcp://host:port"
                statuses[t.id] = status
                return
            }
            let (ok, ms, err) = await tcpCheck(host: String(parts[0]), port: port)
            status.ok = ok
            status.latencyMs = ms
            status.error = err
        } else {
            let urlString = trimmed.contains("://") ? trimmed : "https://" + trimmed
            guard let url = URL(string: urlString) else {
                status.ok = false
                status.error = "Invalid URL"
                statuses[t.id] = status
                return
            }
            let start = Date()
            do {
                let (_, resp) = try await session.data(from: url)
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                status.code = code
                status.ok = code > 0 && code < 400
                status.latencyMs = Date().timeIntervalSince(start) * 1000
            } catch {
                status.ok = false
                status.error = error.localizedDescription
            }
        }
        statuses[t.id] = status
    }

    private func tcpCheck(host: String, port: UInt16) async -> (Bool, Double?, String?) {
        let queue = tcpQueue
        return await withCheckedContinuation { cont in
            let conn = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
            let start = Date()
            var done = false
            let finish: (Bool, String?) -> Void = { ok, err in
                guard !done else { return }
                done = true
                conn.cancel()
                cont.resume(returning: (ok, ok ? Date().timeIntervalSince(start) * 1000 : nil, err))
            }
            conn.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(true, nil)
                case .failed(let e): finish(false, e.localizedDescription)
                case .waiting(let e): finish(false, e.localizedDescription)
                default: break
                }
            }
            conn.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 6) { finish(false, "Timed out") }
        }
    }
}

struct ServersWidget: View {
    @ObservedObject private var s = ServerStore.shared
    @ObservedObject private var store = ConfigStore.shared

    var body: some View {
        WidgetTile(title: "Servers", popoverWidth: 340) {
            HStack(spacing: 5) {
                Image(systemName: "server.rack").font(.system(size: 16, weight: .medium))
                if !store.config.servers.isEmpty {
                    VStack(spacing: 3) {
                        ForEach(store.config.servers.prefix(4)) { t in
                            Circle().fill(statusColor(s.statuses[t.id]?.ok)).frame(width: 6, height: 6)
                        }
                    }
                }
            }
        } detail: {
            ServersDetail()
        }
        .onAppear { s.start() }
        .onChange(of: store.config.servers) { _, _ in s.checkAll() }
    }
}

func statusColor(_ ok: Bool?) -> Color {
    switch ok {
    case true?: .green
    case false?: .red
    case nil: .gray
    }
}

private struct ServersDetail: View {
    @ObservedObject private var s = ServerStore.shared
    @ObservedObject private var store = ConfigStore.shared

    var body: some View {
        if store.config.servers.isEmpty {
            SetupHint(message: "Add servers to watch in Settings → Servers. Use an https:// URL or tcp://host:port.")
        } else {
            Text("\(s.upCount) up · \(s.downCount) down").font(.caption).foregroundStyle(.secondary)
            VStack(spacing: 8) {
                ForEach(store.config.servers) { t in
                    let st = s.statuses[t.id]
                    HStack(alignment: .top) {
                        Circle().fill(statusColor(st?.ok)).frame(width: 9, height: 9).padding(.top, 4)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(t.name.isEmpty ? t.url : t.name).fontWeight(.medium)
                            Text(st?.error ?? t.url).font(.caption).foregroundStyle(st?.error != nil ? .red : .secondary).lineLimit(2)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 1) {
                            if let ms = st?.latencyMs { Text("\(Int(ms)) ms").monospacedDigit() }
                            if let code = st?.code { Text("HTTP \(code)").font(.caption).foregroundStyle(.secondary) }
                        }
                        .font(.callout)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if !t.url.hasPrefix("tcp://") { Links.open(t.url.contains("://") ? t.url : "https://" + t.url) }
                    }
                }
            }
            HStack {
                Button("Edit…") { SettingsWindowController.shared.show(tab: .servers) }.buttonStyle(.link)
                Spacer()
                Button { s.checkAll() } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.borderless)
            }
        }
    }
}

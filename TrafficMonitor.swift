import Foundation

// MARK: - Dual-Engine Proxy Traffic Auditor (Clash /connections + macOS nettop fallback)

struct ClashConnectionSample: Sendable {
    let id: String
    let upload: Int64
    let download: Int64
    let chains: [String]
    let rule: String
    let processName: String
    let processPath: String
    let host: String
}

struct NettopProcessSample: Sendable {
    let key: String       // "ProcessName.PID"
    let processName: String
    let bytesIn: Int64
    let bytesOut: Int64
}

final class TrafficAccumulator: @unchecked Sendable {
    private struct AppBucket {
        var processPath: String = ""
        var uploadBytes: Int64 = 0
        var downloadBytes: Int64 = 0
        var lastDeltaUp: Int64 = 0
        var lastDeltaDown: Int64 = 0
        var activeConnections: Int = 0
        var topRule: String = ""
        var domains: [String: DomainBucket] = [:]
    }

    private struct DomainBucket {
        var uploadBytes: Int64 = 0
        var downloadBytes: Int64 = 0
        var lastRule: String = ""
        var lastChain: String = ""
        var activeCount: Int = 0
    }

    private var seenClashConns: [String: (up: Int64, down: Int64)] = [:]
    private var prevNettopCounters: [String: (inB: Int64, outB: Int64)] = [:]
    private var apps: [String: AppBucket] = [:]
    private var sessionProxyUp: Int64 = 0
    private var sessionProxyDown: Int64 = 0
    private var sessionDirectBytes: Int64 = 0
    private var lastSampleDate: Date? = nil
    private var lastEngineMode: TrafficEngineMode = .idle
    private var hasNettopBaseline: Bool = false

    func reset() {
        seenClashConns.removeAll()
        prevNettopCounters.removeAll()
        apps.removeAll()
        sessionProxyUp = 0
        sessionProxyDown = 0
        sessionDirectBytes = 0
        lastSampleDate = nil
        lastEngineMode = .idle
        hasNettopBaseline = false
    }

    // MARK: - Classification Helpers

    static func isDirectOrReject(chains: [String]) -> Bool {
        let nonEmpty = chains.map { $0.trimmingCharacters(in: .whitespaces).uppercased() }.filter { !$0.isEmpty }
        guard let outbound = nonEmpty.first else { return true }
        let directTags: Set<String> = ["DIRECT", "REJECT", "REJECT-DROP", "PASS", "COMPATIBLE"]
        return directTags.contains(outbound)
    }

    static func makeDirectProcessRule(processName: String) -> String {
        let clean = processName.trimmingCharacters(in: .whitespacesAndNewlines)
        return "- PROCESS-NAME,\(clean),DIRECT"
    }

    static func makeDirectDomainRule(host: String) -> String {
        let clean = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // Check IPv4 / IPv6
        if clean.contains(":") {
            return "- IP-CIDR6,\(clean)/128,DIRECT,no-resolve"
        }
        let ipv4Parts = clean.split(separator: ".")
        if ipv4Parts.count == 4 && ipv4Parts.allSatisfy({ Int($0) != nil }) {
            return "- IP-CIDR,\(clean)/32,DIRECT,no-resolve"
        }
        // Extract registrable suffix for cleaner rules (e.g. a.b.icloud.com -> icloud.com)
        if ipv4Parts.count >= 3 {
            let lastTwo = ipv4Parts.suffix(2).joined(separator: ".")
            let multiPartTLDs: Set<String> = ["co.uk", "com.cn", "net.cn", "org.cn", "co.jp", "com.hk", "com.tw", "com.sg", "com.au"]
            if multiPartTLDs.contains(lastTwo), ipv4Parts.count >= 3 {
                let lastThree = ipv4Parts.suffix(3).joined(separator: ".")
                return "- DOMAIN-SUFFIX,\(lastThree),DIRECT"
            }
            return "- DOMAIN-SUFFIX,\(lastTwo),DIRECT"
        }
        return "- DOMAIN-SUFFIX,\(clean),DIRECT"
    }

    // MARK: - Clash /connections Ingest (Proxy-Only Precision Mode)

    func ingestClashConnections(_ samples: [ClashConnectionSample], now: Date = Date(), lang: ResolvedLanguage = .zh) -> TrafficSnapshot {
        if lastEngineMode != .clashProxyOnly && lastEngineMode != .idle {
            reset()
        }
        let isFirstTick = (lastSampleDate == nil)
        let dt = lastSampleDate.map { max(0.5, now.timeIntervalSince($0)) } ?? 1.0
        lastSampleDate = now
        lastEngineMode = .clashProxyOnly

        // Reset per-tick transient fields
        for key in apps.keys {
            apps[key]?.lastDeltaUp = 0
            apps[key]?.lastDeltaDown = 0
            apps[key]?.activeConnections = 0
            if var doms = apps[key]?.domains {
                for dKey in doms.keys {
                    doms[dKey]?.activeCount = 0
                }
                apps[key]?.domains = doms
            }
        }

        var currentIds = Set<String>()
        var tickProxyUp: Int64 = 0
        var tickProxyDown: Int64 = 0
        var activeProxyCount = 0

        for conn in samples {
            currentIds.insert(conn.id)
            let prev = seenClashConns[conn.id] ?? (0, 0)
            let deltaUp = max(0, conn.upload - prev.up)
            let deltaDown = max(0, conn.download - prev.down)
            seenClashConns[conn.id] = (conn.upload, conn.download)

            if Self.isDirectOrReject(chains: conn.chains) {
                sessionDirectBytes += (deltaUp + deltaDown)
                continue
            }

            activeProxyCount += 1
            sessionProxyUp += deltaUp
            sessionProxyDown += deltaDown
            tickProxyUp += deltaUp
            tickProxyDown += deltaDown

            let appName = conn.processName.isEmpty
                ? (lang == .zh ? "未知进程" : "Unknown Process")
                : conn.processName
            var bucket = apps[appName] ?? AppBucket()
            if bucket.processPath.isEmpty && !conn.processPath.isEmpty {
                bucket.processPath = conn.processPath
            }
            bucket.uploadBytes += deltaUp
            bucket.downloadBytes += deltaDown
            bucket.lastDeltaUp += deltaUp
            bucket.lastDeltaDown += deltaDown
            bucket.activeConnections += 1
            if !conn.rule.isEmpty {
                bucket.topRule = conn.rule
            }

            if !conn.host.isEmpty {
                var dom = bucket.domains[conn.host] ?? DomainBucket()
                dom.uploadBytes += deltaUp
                dom.downloadBytes += deltaDown
                dom.activeCount += 1
                if !conn.rule.isEmpty { dom.lastRule = conn.rule }
                if let chain = conn.chains.first, !chain.isEmpty { dom.lastChain = chain }
                bucket.domains[conn.host] = dom
            }
            apps[appName] = bucket
        }

        // Prune closed connections (their bytes are already persisted in apps & session totals)
        seenClashConns = seenClashConns.filter { currentIds.contains($0.key) }

        let records: [TrafficAppRecord] = apps.map { name, bucket in
            let domRecords: [TrafficDomainRecord] = bucket.domains
                .map { host, d in
                    TrafficDomainRecord(
                        id: host,
                        host: host,
                        uploadBytes: d.uploadBytes,
                        downloadBytes: d.downloadBytes,
                        lastRule: d.lastRule,
                        lastChain: d.lastChain,
                        activeCount: d.activeCount
                    )
                }
                .sorted { $0.totalBytes > $1.totalBytes }
                .prefix(8)
                .map { $0 }

            return TrafficAppRecord(
                id: name,
                processName: name,
                processPath: bucket.processPath,
                uploadBytes: bucket.uploadBytes,
                downloadBytes: bucket.downloadBytes,
                uploadRateBps: isFirstTick ? 0 : Double(bucket.lastDeltaUp) / dt,
                downloadRateBps: isFirstTick ? 0 : Double(bucket.lastDeltaDown) / dt,
                activeConnections: bucket.activeConnections,
                topDomains: domRecords,
                topRule: bucket.topRule
            )
        }
        .filter { $0.totalBytes > 0 || $0.activeConnections > 0 }
        .sorted {
            if $0.totalBytes != $1.totalBytes { return $0.totalBytes > $1.totalBytes }
            return $0.activeConnections > $1.activeConnections
        }
        .prefix(30)
        .map { $0 }

        return TrafficSnapshot(
            timestamp: now,
            engineMode: .clashProxyOnly,
            sessionProxyUploadBytes: sessionProxyUp,
            sessionProxyDownloadBytes: sessionProxyDown,
            sessionDirectBytes: sessionDirectBytes,
            uploadRateBps: isFirstTick ? 0 : Double(tickProxyUp) / dt,
            downloadRateBps: isFirstTick ? 0 : Double(tickProxyDown) / dt,
            activeProxyConnections: activeProxyCount,
            apps: records,
            note: nil
        )
    }

    // MARK: - macOS nettop Ingest (Zero-Config System Fallback)

    func ingestNettopSamples(_ samples: [NettopProcessSample], now: Date = Date(), lang: ResolvedLanguage = .zh) -> TrafficSnapshot {
        if lastEngineMode != .systemNettop && lastEngineMode != .idle {
            reset()
        }
        let dt = lastSampleDate.map { max(0.5, now.timeIntervalSince($0)) } ?? 1.0
        lastSampleDate = now
        lastEngineMode = .systemNettop

        if !hasNettopBaseline {
            for s in samples {
                prevNettopCounters[s.key] = (s.bytesIn, s.bytesOut)
            }
            hasNettopBaseline = true
            return TrafficSnapshot(
                timestamp: now,
                engineMode: .systemNettop,
                sessionProxyUploadBytes: 0,
                sessionProxyDownloadBytes: 0,
                sessionDirectBytes: 0,
                uploadRateBps: 0,
                downloadRateBps: 0,
                activeProxyConnections: 0,
                apps: [],
                note: lang == .zh
                    ? "已建立系统流量基线，正在采集增量...（在偏好设置开启 Clash 外部控制可精准剔除直连流量）"
                    : "System baseline captured — measuring live deltas... (Enable Clash Controller in Preferences for proxy-only precision)"
            )
        }

        for key in apps.keys {
            apps[key]?.lastDeltaUp = 0
            apps[key]?.lastDeltaDown = 0
            apps[key]?.activeConnections = 0
        }

        var currentKeys = Set<String>()
        var tickUp: Int64 = 0
        var tickDown: Int64 = 0

        for s in samples {
            currentKeys.insert(s.key)
            let prev = prevNettopCounters[s.key]
            prevNettopCounters[s.key] = (s.bytesIn, s.bytesOut)

            let deltaIn: Int64
            let deltaOut: Int64
            if let p = prev {
                deltaIn = max(0, s.bytesIn - p.inB)
                deltaOut = max(0, s.bytesOut - p.outB)
            } else {
                // Newly spawned process since last tick
                deltaIn = max(0, s.bytesIn)
                deltaOut = max(0, s.bytesOut)
            }

            guard deltaIn > 0 || deltaOut > 0 else { continue }
            sessionProxyDown += deltaIn
            sessionProxyUp += deltaOut
            tickDown += deltaIn
            tickUp += deltaOut

            var bucket = apps[s.processName] ?? AppBucket()
            bucket.downloadBytes += deltaIn
            bucket.uploadBytes += deltaOut
            bucket.lastDeltaDown += deltaIn
            bucket.lastDeltaUp += deltaOut
            bucket.activeConnections += 1
            apps[s.processName] = bucket
        }

        prevNettopCounters = prevNettopCounters.filter { currentKeys.contains($0.key) }

        let records: [TrafficAppRecord] = apps.map { name, bucket in
            TrafficAppRecord(
                id: name,
                processName: name,
                processPath: "",
                uploadBytes: bucket.uploadBytes,
                downloadBytes: bucket.downloadBytes,
                uploadRateBps: Double(bucket.lastDeltaUp) / dt,
                downloadRateBps: Double(bucket.lastDeltaDown) / dt,
                activeConnections: bucket.activeConnections,
                topDomains: [],
                topRule: ""
            )
        }
        .filter { $0.totalBytes > 0 }
        .sorted { $0.totalBytes > $1.totalBytes }
        .prefix(30)
        .map { $0 }

        return TrafficSnapshot(
            timestamp: now,
            engineMode: .systemNettop,
            sessionProxyUploadBytes: sessionProxyUp,
            sessionProxyDownloadBytes: sessionProxyDown,
            sessionDirectBytes: 0,
            uploadRateBps: Double(tickUp) / dt,
            downloadRateBps: Double(tickDown) / dt,
            activeProxyConnections: records.count,
            apps: records,
            note: lang == .zh
                ? "当前为系统全机流量兜底统计（含直连）。在偏好设置启用 Clash 外部控制后可精准剔除 DIRECT，只算梯子消耗。"
                : "Showing system-wide deltas via nettop (includes DIRECT). Enable Clash Controller in Preferences for proxy-only accounting."
        )
    }

    // MARK: - Parsers (Pure Static Functions for Easy Unit Testing)

    static func parseClashConnectionsJSON(_ jsonString: String) -> [ClashConnectionSample]? {
        guard let data = jsonString.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = root["connections"] as? [[String: Any]] else {
            return nil
        }

        var result: [ClashConnectionSample] = []
        result.reserveCapacity(list.count)
        for item in list {
            guard let id = item["id"] as? String else { continue }
            let upload = (item["upload"] as? NSNumber)?.int64Value ?? 0
            let download = (item["download"] as? NSNumber)?.int64Value ?? 0
            let chains = item["chains"] as? [String] ?? []
            let ruleName = item["rule"] as? String ?? ""
            let rulePayload = item["rulePayload"] as? String ?? ""
            let ruleDisplay = rulePayload.isEmpty ? ruleName : "\(ruleName)(\(rulePayload))"

            let meta = item["metadata"] as? [String: Any] ?? [:]
            let rawProc = (meta["process"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let procPath = (meta["processPath"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let procName: String
            if !rawProc.isEmpty {
                procName = rawProc
            } else if !procPath.isEmpty {
                procName = URL(fileURLWithPath: procPath).lastPathComponent
            } else {
                procName = ""
            }

            let rawHost = (meta["host"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let destIP = (meta["destinationIP"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let host = !rawHost.isEmpty ? rawHost : destIP

            result.append(ClashConnectionSample(
                id: id,
                upload: upload,
                download: download,
                chains: chains,
                rule: ruleDisplay,
                processName: procName,
                processPath: procPath,
                host: host
            ))
        }
        return result
    }

    static func parseNettopCSV(_ csv: String) -> [NettopProcessSample] {
        var result: [NettopProcessSample] = []
        for rawLine in csv.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix(",") else { continue }
            let cols = line.split(separator: ",", omittingEmptySubsequences: false)
            guard cols.count >= 3 else { continue }
            let procPid = String(cols[0])
            guard let dotIdx = procPid.lastIndex(of: ".") else { continue }
            let procName = String(procPid[..<dotIdx]).trimmingCharacters(in: .whitespaces)
            guard !procName.isEmpty else { continue }
            let bytesIn = Int64(cols[1].trimmingCharacters(in: .whitespaces)) ?? 0
            let bytesOut = Int64(cols[2].trimmingCharacters(in: .whitespaces)) ?? 0
            result.append(NettopProcessSample(
                key: procPid,
                processName: procName,
                bytesIn: bytesIn,
                bytesOut: bytesOut
            ))
        }
        return result
    }
}

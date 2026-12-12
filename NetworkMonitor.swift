import Foundation
import Combine
import AppKit

@MainActor
final class NetworkMonitor: ObservableObject {
    @Published var snapshot: NetworkSnapshot?
    @Published var history: [LatencySample] = []
    @Published var logs: [ProbeLogEntry] = []
    @Published var isChecking: Bool = false
    @Published var copiedIP: Bool = false
    @Published var codexProcessCount: Int = 0
    @Published var isQuittingCodex: Bool = false
    @Published var codexQuitFeedback: String? = nil

    @Published var refreshInterval: Int = 300 {
        didSet {
            UserDefaults.standard.set(refreshInterval, forKey: "netguard.refreshInterval")
            restartTimer()
        }
    }
    @Published var stealthMode: Bool = true {
        didSet {
            UserDefaults.standard.set(stealthMode, forKey: "netguard.stealthMode")
        }
    }
    @Published var baselineIP: String {
        didSet { UserDefaults.standard.set(baselineIP, forKey: "netguard.baselineIP") }
    }
    @Published var baselineLoc: String {
        didSet { UserDefaults.standard.set(baselineLoc, forKey: "netguard.baselineLoc") }
    }
    @Published var launchAtLogin: Bool = false {
        didSet {
            guard !isInitializing else { return }
            Self.setLaunchAtLogin(enabled: launchAtLogin)
        }
    }
    @Published var alertSoundOnDanger: Bool = true {
        didSet { UserDefaults.standard.set(alertSoundOnDanger, forKey: "netguard.alertSound") }
    }
    @Published var hudOpacity: Double = 0.95 {
        didSet { UserDefaults.standard.set(hudOpacity, forKey: "netguard.hudOpacity") }
    }
    @Published var hudAlwaysOnTop: Bool = true {
        didSet { UserDefaults.standard.set(hudAlwaysOnTop, forKey: "netguard.hudAlwaysOnTop") }
    }
    @Published var consoleSelectedTab: Int = 0

    private var isInitializing = true
    private var ipIntelCache: [String: IPIntelligence] = [:]
    private var lastFullWS: EndpointProbe?
    private var lastFullStatus: OpenAIStatusProbe?
    private var recentIPs: [String] = []
    private var ipChanges: Int = 0
    private var lastObservedIP: String?
    private var lastObservedLoc: String?
    private var lastRiskLevel: RiskLevel?
    private var timer: Timer?

    nonisolated private static let unsupportedRegions: Set<String> = [
        "CN", "HK", "MO", "RU", "BY", "KP", "IR", "SY", "CU", "VE", "AF"
    ]

    nonisolated private static let hostingKeywords: [String] = [
        "linode", "akamai connected cloud", "digitalocean", "vultr", "choopa",
        "hetzner", "ovh", "amazon", "aws", "google cloud", "google llc",
        "microsoft corporation", "azure", "oracle", "alibaba", "aliyun",
        "tencent", "cyberjet", "cyberverse", "hurricane electric", "datacamp",
        "m247", "leaseweb", "contabo", "dmit", "racknerd", "hostinger",
        "bandwagon", "it7", "zenlayer", "cloudflare", "scaleway", "upcloud",
        "kamatera", "quadranet", "colocrossing", "psychz", "sharktech", "cogent",
        "hosting", "datacenter", "data center", "cloud", "vps", "server", "proxy", "vpn"
    ]

    nonisolated static var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/com.netguard.monitor.plist")
    }

    init() {
        self.baselineIP = UserDefaults.standard.string(forKey: "netguard.baselineIP") ?? ""
        self.baselineLoc = UserDefaults.standard.string(forKey: "netguard.baselineLoc") ?? ""

        if UserDefaults.standard.object(forKey: "netguard.refreshInterval") != nil {
            let saved = UserDefaults.standard.integer(forKey: "netguard.refreshInterval")
            if [0, 10, 15, 30, 60, 300, 600, 1800].contains(saved) {
                self.refreshInterval = saved
            }
        }
        if UserDefaults.standard.object(forKey: "netguard.stealthMode") != nil {
            self.stealthMode = UserDefaults.standard.bool(forKey: "netguard.stealthMode")
        }
        if UserDefaults.standard.object(forKey: "netguard.alertSound") != nil {
            self.alertSoundOnDanger = UserDefaults.standard.bool(forKey: "netguard.alertSound")
        }
        if UserDefaults.standard.object(forKey: "netguard.hudOpacity") != nil {
            let op = UserDefaults.standard.double(forKey: "netguard.hudOpacity")
            if op >= 0.45 && op <= 1.0 {
                self.hudOpacity = op
            }
        }
        if UserDefaults.standard.object(forKey: "netguard.hudAlwaysOnTop") != nil {
            self.hudAlwaysOnTop = UserDefaults.standard.bool(forKey: "netguard.hudAlwaysOnTop")
        }
        self.launchAtLogin = FileManager.default.fileExists(atPath: Self.launchAgentURL.path)
        self.isInitializing = false

        restartTimer()
        Task { await checkNow(forceFull: false) }
    }

    // MARK: - Launch at Login (macOS LaunchAgent)

    nonisolated static func setLaunchAtLogin(enabled: Bool) {
        let fm = FileManager.default
        let url = launchAgentURL
        if enabled {
            let dir = url.deletingLastPathComponent()
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let fallbackExec = fm.homeDirectoryForCurrentUser
                .appendingPathComponent("Desktop/网络哨兵.app/Contents/MacOS/NetGuard").path
            let execPath = Bundle.main.executablePath ?? fallbackExec
            let plist: [String: Any] = [
                "Label": "com.netguard.monitor",
                "ProgramArguments": [execPath],
                "RunAtLoad": true,
                "KeepAlive": false
            ]
            if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
                try? data.write(to: url)
            }
        } else {
            try? fm.removeItem(at: url)
        }
    }

    func restartTimer() {
        timer?.invalidate()
        timer = nil
        guard refreshInterval > 0 else { return }
        timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(refreshInterval), repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.checkNow(forceFull: false)
            }
        }
    }

    func lockCurrentIPAsBaseline() {
        guard let snap = snapshot, snap.chatgptTrace.ok, !snap.chatgptTrace.ip.isEmpty else { return }
        baselineIP = snap.chatgptTrace.ip
        baselineLoc = snap.chatgptTrace.loc
        ipChanges = 0
        recentIPs = [snap.chatgptTrace.ip]
        recomputeRiskForCurrentSnapshot()
    }

    func clearBaseline() {
        baselineIP = ""
        baselineLoc = ""
        ipChanges = 0
        recomputeRiskForCurrentSnapshot()
    }

    func clearLogs() {
        logs.removeAll()
        history.removeAll()
    }

    // MARK: - Safe Quit Codex / ChatGPT

    func refreshCodexStatus() async {
        let count = await Task.detached(priority: .userInitiated) {
            Self.countCodexProcesses()
        }.value
        self.codexProcessCount = count
    }

    func safeQuitCodex() async {
        guard !isQuittingCodex else { return }
        isQuittingCodex = true
        codexQuitFeedback = "正在优雅退出 ChatGPT / Codex..."

        let beforeCount = await Task.detached(priority: .userInitiated) {
            Self.countCodexProcesses()
        }.value

        if beforeCount == 0 {
            await Task.detached(priority: .userInitiated) {
                Self.cleanupStaleCodexLocks()
            }.value
            self.codexProcessCount = 0
            self.isQuittingCodex = false
            self.codexQuitFeedback = "已完全退出（0 个后台进程），可放心切网"
            scheduleFeedbackClear()
            return
        }

        // Step 1: Graceful AppleScript quit
        await Task.detached(priority: .userInitiated) {
            _ = Self.runShell("/usr/bin/osascript", ["-e", "tell application \"ChatGPT\" to quit"], timeout: 4.0)
        }.value
        try? await Task.sleep(nanoseconds: 1_500_000_000)

        // Step 2: SIGTERM remaining helper processes
        let afterGraceful = await Task.detached(priority: .userInitiated) { () -> Int in
            let pids = Self.findCodexPIDs()
            for pid in pids {
                _ = Self.runShell("/bin/kill", ["-TERM", "\(pid)"], timeout: 2.0)
            }
            return pids.count
        }.value
        if afterGraceful > 0 {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
        }

        // Step 3: SIGKILL stubborn survivors + clean locks
        let afterCount = await Task.detached(priority: .userInitiated) { () -> Int in
            let pids = Self.findCodexPIDs()
            for pid in pids {
                _ = Self.runShell("/bin/kill", ["-KILL", "\(pid)"], timeout: 2.0)
            }
            if !pids.isEmpty {
                usleep(400_000)
            }
            let remaining = Self.countCodexProcesses()
            if remaining == 0 {
                Self.cleanupStaleCodexLocks()
            }
            return remaining
        }.value

        self.codexProcessCount = afterCount
        self.isQuittingCodex = false

        if afterCount == 0 {
            self.codexQuitFeedback = "已安全清理 \(beforeCount) 个进程，可放心切网"
            NSSound(named: NSSound.Name("Glass"))?.play()
        } else {
            self.codexQuitFeedback = "仍有 \(afterCount) 个进程未退出，请重试"
        }
        scheduleFeedbackClear()
    }

    private func scheduleFeedbackClear() {
        let currentMsg = self.codexQuitFeedback
        DispatchQueue.main.asyncAfter(deadline: .now() + 6.0) { [weak self] in
            Task { @MainActor [weak self] in
                if self?.codexQuitFeedback == currentMsg {
                    self?.codexQuitFeedback = nil
                }
            }
        }
    }

    nonisolated static func findCodexPIDs() -> [Int32] {
        let myPid = ProcessInfo.processInfo.processIdentifier
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let patterns = [
            "/Applications/ChatGPT.app/",
            "\(home)/.codex/computer-use/"
        ]
        var pids = Set<Int32>()
        for pat in patterns {
            let (code, out) = runShell("/usr/bin/pgrep", ["-f", pat], timeout: 2.0)
            if code == 0 {
                for line in out.components(separatedBy: .newlines) {
                    if let p = Int32(line.trimmingCharacters(in: .whitespaces)), p != myPid {
                        pids.insert(p)
                    }
                }
            }
        }
        let (c2, out2) = runShell("/usr/bin/pgrep", ["-x", "codex"], timeout: 2.0)
        if c2 == 0 {
            for line in out2.components(separatedBy: .newlines) {
                if let p = Int32(line.trimmingCharacters(in: .whitespaces)), p != myPid {
                    pids.insert(p)
                }
            }
        }
        return Array(pids)
    }

    nonisolated static func countCodexProcesses() -> Int {
        findCodexPIDs().count
    }

    nonisolated static func cleanupStaleCodexLocks() {
        let fm = FileManager.default
        let base = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Codex")
        for name in ["SingletonLock", "SingletonCookie", "SingletonSocket"] {
            try? fm.removeItem(at: base.appendingPathComponent(name))
        }
    }

    // MARK: - Recompute & Probe

    private func recomputeRiskForCurrentSnapshot() {
        guard let s = snapshot else { return }
        let (score, level, findings, drift) = Self.evaluateRisk(
            probeMode: s.probeMode,
            proxy: s.proxy,
            chatgpt: s.chatgptTrace,
            general: s.generalTrace,
            ws: s.wsProbe,
            status: s.openaiStatus,
            ipIntel: s.ipIntel,
            baselineIP: baselineIP,
            baselineLoc: baselineLoc,
            ipChangeCount: ipChanges,
            crossCountryJump: false
        )
        snapshot = NetworkSnapshot(
            timestamp: s.timestamp,
            probeMode: s.probeMode,
            proxy: s.proxy,
            chatgptTrace: s.chatgptTrace,
            generalTrace: s.generalTrace,
            wsProbe: s.wsProbe,
            openaiStatus: s.openaiStatus,
            ipIntel: s.ipIntel,
            riskScore: score,
            riskLevel: level,
            findings: findings,
            ipChangedFromBaseline: drift,
            ipChangeCount: ipChanges
        )
    }

    func checkNow(forceFull: Bool = true) async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }

        let useStealth = stealthMode && !forceFull
        let activeMode: ProbeMode = useStealth ? .stealth : .full
        let currentBaselineIP = baselineIP
        let cachedIntel = ipIntelCache
        let cachedWS = lastFullWS
        let cachedStatus = lastFullStatus

        let result = await Task.detached(priority: .userInitiated) {
            let proxy = Self.detectLocalProxy()
            let proxyArg = proxy.proxyAddress
            let codexCount = Self.countCodexProcesses()

            if useStealth {
                // Stealth mode: ONLY query Cloudflare edge (zero OpenAI domain hits!)
                let gen = await Self.probeTrace(url: "https://www.cloudflare.com/cdn-cgi/trace", proxy: proxyArg)
                let primaryIP = gen.ip
                let intel: IPIntelligence
                if !primaryIP.isEmpty, let hit = cachedIntel[primaryIP], hit.ok {
                    intel = hit
                } else if !primaryIP.isEmpty {
                    intel = await Self.probeIPIntelligence(ip: primaryIP, proxy: proxyArg)
                } else {
                    intel = .empty
                }
                let ws = cachedWS ?? EndpointProbe(ok: true, httpCode: 0, tlsSeconds: 0, ttfbSeconds: 0, totalSeconds: 0, errorMessage: nil)
                let st = cachedStatus ?? OpenAIStatusProbe(ok: false, indicator: "stealth", description: "静默模式未探测")
                return (proxy, gen, gen, ws, st, intel, codexCount)
            } else {
                // Full probe: Cloudflare + ChatGPT trace + WS + OpenAI status + IP ASN intel
                async let cgTask = Self.probeTrace(url: "https://chatgpt.com/cdn-cgi/trace", proxy: proxyArg)
                async let genTask = Self.probeTrace(url: "https://www.cloudflare.com/cdn-cgi/trace", proxy: proxyArg)
                async let wsTask = Self.probeEndpoint(url: "https://ws.chatgpt.com/", proxy: proxyArg)
                async let statusTask = Self.probeOpenAIStatus(proxy: proxyArg)

                let (cg, gen, ws, status) = await (cgTask, genTask, wsTask, statusTask)
                let primaryIP = cg.ok && !cg.ip.isEmpty ? cg.ip : gen.ip
                let intel: IPIntelligence
                if !primaryIP.isEmpty, let hit = cachedIntel[primaryIP], hit.ok {
                    intel = hit
                } else if !primaryIP.isEmpty {
                    intel = await Self.probeIPIntelligence(ip: primaryIP, proxy: proxyArg)
                } else {
                    intel = .empty
                }
                return (proxy, cg, gen, ws, status, intel, codexCount)
            }
        }.value

        let (proxy, cg, gen, ws, status, intel, codexCount) = result
        self.codexProcessCount = codexCount
        if intel.ok && !intel.ip.isEmpty {
            self.ipIntelCache[intel.ip] = intel
        }
        if activeMode == .full {
            self.lastFullWS = ws
            self.lastFullStatus = status
        }

        var crossCountryJump = false
        var ipJustChanged = false
        if cg.ok && !cg.ip.isEmpty {
            if let prev = lastObservedIP, prev != cg.ip {
                ipChanges += 1
                ipJustChanged = true
                if let prevLoc = lastObservedLoc, !prevLoc.isEmpty, prevLoc != cg.loc {
                    crossCountryJump = true
                }
            }
            lastObservedIP = cg.ip
            lastObservedLoc = cg.loc
            recentIPs.append(cg.ip)
            if recentIPs.count > 20 { recentIPs.removeFirst() }

            if currentBaselineIP.isEmpty && !cg.isIPv6 && !Self.unsupportedRegions.contains(cg.loc) {
                baselineIP = cg.ip
                baselineLoc = cg.loc
            }
        }

        let (score, level, findings, drift) = Self.evaluateRisk(
            probeMode: activeMode,
            proxy: proxy,
            chatgpt: cg,
            general: gen,
            ws: ws,
            status: status,
            ipIntel: intel,
            baselineIP: baselineIP,
            baselineLoc: baselineLoc,
            ipChangeCount: ipChanges,
            crossCountryJump: crossCountryJump
        )

        if alertSoundOnDanger && (level == .danger && lastRiskLevel != .danger || ipJustChanged) {
            NSSound(named: NSSound.Name("Basso"))?.play()
        }
        lastRiskLevel = level

        let now = Date()
        let snap = NetworkSnapshot(
            timestamp: now,
            probeMode: activeMode,
            proxy: proxy,
            chatgptTrace: cg,
            generalTrace: gen,
            wsProbe: ws,
            openaiStatus: status,
            ipIntel: intel,
            riskScore: score,
            riskLevel: level,
            findings: findings,
            ipChangedFromBaseline: drift,
            ipChangeCount: ipChanges
        )
        self.snapshot = snap

        let sample = LatencySample(
            timestamp: now,
            ttfbMs: cg.ok ? cg.ttfbSeconds * 1000.0 : 0,
            ok: cg.ok
        )
        history.append(sample)
        if history.count > 30 { history.removeFirst() }

        let logEntry = ProbeLogEntry(
            timestamp: now,
            probeMode: activeMode,
            ip: cg.ok ? cg.ip : "不可达",
            loc: cg.ok ? cg.loc : "--",
            colo: cg.ok ? cg.colo : "--",
            isIPv6: cg.isIPv6,
            ipCategory: intel.category,
            asnLabel: intel.ok ? intel.shortOrgLabel : "--",
            chatgptTtfbMs: cg.ok ? cg.ttfbSeconds * 1000.0 : 0,
            wsTtfbMs: (activeMode == .full && ws.ok) ? ws.ttfbSeconds * 1000.0 : 0,
            proxyMode: proxy.modeLabel,
            riskScore: score,
            riskLevel: level,
            ok: cg.ok,
            summary: findings.first?.title ?? "正常"
        )
        logs.insert(logEntry, at: 0)
        if logs.count > 60 { logs.removeLast() }
    }

    // MARK: - Risk Engine

    nonisolated static func evaluateRisk(
        probeMode: ProbeMode = .full,
        proxy: LocalProxyState,
        chatgpt: TraceProbe,
        general: TraceProbe,
        ws: EndpointProbe,
        status: OpenAIStatusProbe,
        ipIntel: IPIntelligence = .empty,
        baselineIP: String,
        baselineLoc: String,
        ipChangeCount: Int,
        crossCountryJump: Bool
    ) -> (Int, RiskLevel, [RiskFinding], Bool) {
        var score = 0
        var findings: [RiskFinding] = []
        var drift = false

        if !chatgpt.ok {
            score += 75
            findings.append(RiskFinding(
                level: .danger,
                title: probeMode == .stealth ? "无法连接外网检测节点" : "无法连接 chatgpt.com",
                detail: chatgpt.errorMessage ?? "请求超时或被拦截，请检查代理节点"
            ))
        } else {
            if unsupportedRegions.contains(chatgpt.loc.uppercased()) || chatgpt.loc.isEmpty {
                score += 75
                findings.append(RiskFinding(
                    level: .danger,
                    title: "出口地区不受 OpenAI 支持 (\(chatgpt.loc.isEmpty ? "未知" : chatgpt.loc))",
                    detail: "当前出口可能触发封号或拒绝服务，请立即切换至美/日/台/新节点"
                ))
            }

            if chatgpt.isIPv6 {
                if chatgpt.isHETunnel {
                    score += 65
                    findings.append(RiskFinding(
                        level: .danger,
                        title: "检测到 HE 免费 IPv6 隧道出口",
                        detail: "2001:470:: 段极易触发 OpenAI 风控降级或无限思考"
                    ))
                } else {
                    score += 45
                    findings.append(RiskFinding(
                        level: .danger,
                        title: "出口为 IPv6",
                        detail: "机场共享/随机 IPv6 极易触发风控，建议关闭 IPv6 使用固定 IPv4"
                    ))
                }
            }

            if ipIntel.ok {
                switch ipIntel.category {
                case .proxy:
                    score += 40
                    findings.append(RiskFinding(
                        level: .danger,
                        title: "出口为高危代理/机场段 IP (\(ipIntel.shortOrgLabel))",
                        detail: "IP 情报库标记为已知 Proxy/VPN 段，极易触发 AI 降智或验证"
                    ))
                case .hosting:
                    score += 25
                    findings.append(RiskFinding(
                        level: .caution,
                        title: "出口为商业机房 / VPS IP (\(ipIntel.shortOrgLabel))",
                        detail: "非住宅 ISP 宽带段，共享人数较多时易被风控，建议换原生家宽"
                    ))
                case .residential, .mobile, .unknown:
                    break
                }
            }

            if !baselineIP.isEmpty && chatgpt.ip != baselineIP {
                drift = true
                if !baselineLoc.isEmpty && chatgpt.loc != baselineLoc {
                    score += 60
                    findings.append(RiskFinding(
                        level: .danger,
                        title: "跨国 IP 漂移 (\(baselineLoc) → \(chatgpt.loc))",
                        detail: "已偏离基准 IP \(baselineIP)，跨区切换极易触发风控"
                    ))
                } else {
                    score += 35
                    findings.append(RiskFinding(
                        level: .caution,
                        title: "出口 IP 偏离基准",
                        detail: "基准 \(baselineIP) → 当前 \(chatgpt.ip)"
                    ))
                }
            }

            if ipChangeCount >= 2 || crossCountryJump {
                score += 35
                findings.append(RiskFinding(
                    level: .danger,
                    title: "出口 IP 频繁跳变 (已变动 \(ipChangeCount) 次)",
                    detail: "会话中反复换 IP 会导致风控或回复中断"
                ))
            }

            if probeMode == .full && general.ok && !general.ip.isEmpty && general.ip != chatgpt.ip {
                let sameCountry = general.loc == chatgpt.loc
                score += sameCountry ? 20 : 40
                findings.append(RiskFinding(
                    level: sameCountry ? .caution : .danger,
                    title: "OpenAI 流量被单独分流",
                    detail: "普通出口 \(general.ip) (\(general.loc)) ≠ ChatGPT 出口 \(chatgpt.ip) (\(chatgpt.loc))"
                ))
            }

            if chatgpt.ttfbSeconds >= 4.5 {
                score += 30
                findings.append(RiskFinding(
                    level: .danger,
                    title: String(format: "建连严重卡顿 (%.2fs)", chatgpt.ttfbSeconds),
                    detail: "疑似触发 DNS 5 秒超时或节点严重丢包，客户端易断流"
                ))
            } else if chatgpt.ttfbSeconds >= 1.8 {
                score += 15
                findings.append(RiskFinding(
                    level: .caution,
                    title: String(format: "网络延迟偏高 (%.2fs)", chatgpt.ttfbSeconds),
                    detail: "晚高峰轻微拥堵，回复可能略慢"
                ))
            }
        }

        if !proxy.tunActive && !proxy.httpEnabled && !proxy.socksEnabled {
            score += 55
            findings.append(RiskFinding(
                level: .danger,
                title: "未检测到代理或 TUN",
                detail: "当前处于本地直连状态，请先开启 Clash / 代理软件"
            ))
        } else if !proxy.tunActive {
            score += 12
            findings.append(RiskFinding(
                level: .caution,
                title: "仅开启系统代理，未开 TUN",
                detail: "部分桌面端子进程可能绕过系统代理，建议配合 TUN"
            ))
        }

        if probeMode == .full {
            if !ws.ok {
                score += 20
                findings.append(RiskFinding(
                    level: .caution,
                    title: "ws.chatgpt.com 流式通道异常",
                    detail: ws.errorMessage ?? "流式推送不可达，回复可能卡在正在思考"
                ))
            } else if ws.ttfbSeconds >= 3.0 {
                score += 12
                findings.append(RiskFinding(
                    level: .caution,
                    title: String(format: "流式通道延迟偏高 (%.2fs)", ws.ttfbSeconds),
                    detail: "ws.chatgpt.com 响应较慢"
                ))
            }

            if status.ok && status.indicator != "none" {
                score += 20
                findings.append(RiskFinding(
                    level: .caution,
                    title: "OpenAI 官方服务波动",
                    detail: status.description
                ))
            }
        }

        let clamped = min(100, max(0, score))
        let level: RiskLevel
        if clamped >= 60 {
            level = .danger
        } else if clamped >= 26 {
            level = .caution
        } else {
            level = .safe
        }

        if findings.isEmpty {
            let intelTag = ipIntel.ok ? "\(ipIntel.category.badgeText) (\(ipIntel.asn))" : "IPv4"
            let modeNote = probeMode == .stealth ? "静默巡检零 OpenAI 触达" : "无分流劫持"
            findings.append(RiskFinding(
                level: .safe,
                title: "环境纯净且稳定",
                detail: "固定 \(chatgpt.loc) \(intelTag)、TUN 正常、\(modeNote)、延迟良好"
            ))
        }

        return (clamped, level, findings, drift)
    }

    // MARK: - IP ASN / Residential Intelligence

    nonisolated static func classifyIPCategory(isHosting: Bool, isProxy: Bool, isMobile: Bool, text: String) -> IPNetworkCategory {
        if isProxy { return .proxy }
        let lower = text.lowercased()
        if isHosting || hostingKeywords.contains(where: { lower.contains($0) }) {
            return .hosting
        }
        if isMobile { return .mobile }
        return .residential
    }

    nonisolated static func probeIPIntelligence(ip: String, proxy: String?) async -> IPIntelligence {
        // Primary: ip-api.com (provides ASN, ISP, hosting, proxy, mobile flags for free)
        var args = ["-sS", "--max-time", "6"]
        if let proxy = proxy {
            args.append(contentsOf: ["-x", proxy])
        }
        args.append("http://ip-api.com/json/\(ip)?fields=status,countryCode,regionName,city,isp,org,as,asname,hosting,proxy,mobile")

        let (code, out) = runShell("/usr/bin/curl", args, timeout: 7.5)
        if code == 0,
           let data = out.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           (json["status"] as? String) == "success" {
            let asField = json["as"] as? String ?? ""
            let parts = asField.split(separator: " ", maxSplits: 1)
            let asn = parts.first.map(String.init) ?? ""
            let asOrg = parts.count > 1 ? String(parts[1]) : (json["org"] as? String ?? "")
            let isp = json["isp"] as? String ?? ""
            let city = json["city"] as? String ?? ""
            let region = json["regionName"] as? String ?? ""
            let cc = json["countryCode"] as? String ?? ""
            let isHosting = json["hosting"] as? Bool ?? false
            let isProxy = json["proxy"] as? Bool ?? false
            let isMobile = json["mobile"] as? Bool ?? false
            let combinedText = "\(asField) \(isp) \(json["org"] as? String ?? "")"
            let cat = classifyIPCategory(isHosting: isHosting, isProxy: isProxy, isMobile: isMobile, text: combinedText)

            return IPIntelligence(
                ok: true, ip: ip, asn: asn, asOrg: asOrg, isp: isp,
                city: city, region: region, countryCode: cc,
                isHosting: isHosting, isProxy: isProxy, isMobile: isMobile,
                category: cat
            )
        }

        // Fallback: ipinfo.io
        var fbArgs = ["-sS", "--max-time", "6"]
        if let proxy = proxy {
            fbArgs.append(contentsOf: ["-x", proxy])
        }
        fbArgs.append("https://ipinfo.io/\(ip)/json")

        let (fbCode, fbOut) = runShell("/usr/bin/curl", fbArgs, timeout: 7.5)
        if fbCode == 0,
           let data = fbOut.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let orgField = json["org"] as? String ?? ""
            let parts = orgField.split(separator: " ", maxSplits: 1)
            let asn = parts.first.map(String.init) ?? ""
            let asOrg = parts.count > 1 ? String(parts[1]) : orgField
            let city = json["city"] as? String ?? ""
            let region = json["region"] as? String ?? ""
            let cc = json["country"] as? String ?? ""
            let cat = classifyIPCategory(isHosting: false, isProxy: false, isMobile: false, text: orgField)

            return IPIntelligence(
                ok: !orgField.isEmpty, ip: ip, asn: asn, asOrg: asOrg, isp: asOrg,
                city: city, region: region, countryCode: cc,
                isHosting: cat == .hosting, isProxy: cat == .proxy, isMobile: false,
                category: orgField.isEmpty ? .unknown : cat
            )
        }

        return .empty
    }

    // MARK: - System & Network Probes

    nonisolated static func runShell(_ launchPath: String, _ args: [String], timeout: TimeInterval = 9.0) -> (Int32, String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: launchPath)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()

        do {
            try proc.run()
        } catch {
            return (-1, error.localizedDescription)
        }

        let deadline = Date().addingTimeInterval(timeout)
        while proc.isRunning && Date() < deadline {
            usleep(30_000)
        }
        if proc.isRunning {
            proc.terminate()
            return (-2, "timeout")
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let out = String(data: data, encoding: .utf8) ?? ""
        return (proc.terminationStatus, out)
    }

    nonisolated static func detectLocalProxy() -> LocalProxyState {
        let (_, proxyOut) = runShell("/usr/sbin/scutil", ["--proxy"], timeout: 3.0)
        var httpEnabled = false
        var httpHost = "127.0.0.1"
        var httpPort = 0
        var socksEnabled = false
        var socksPort = 0

        for line in proxyOut.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("HTTPEnable") {
                httpEnabled = trimmed.hasSuffix("1")
            } else if trimmed.hasPrefix("HTTPProxy") {
                httpHost = trimmed.components(separatedBy: ":").last?.trimmingCharacters(in: .whitespaces) ?? "127.0.0.1"
            } else if trimmed.hasPrefix("HTTPPort") {
                httpPort = Int(trimmed.components(separatedBy: ":").last?.trimmingCharacters(in: .whitespaces) ?? "") ?? 0
            } else if trimmed.hasPrefix("SOCKSEnable") {
                socksEnabled = trimmed.hasSuffix("1")
            } else if trimmed.hasPrefix("SOCKSPort") {
                socksPort = Int(trimmed.components(separatedBy: ":").last?.trimmingCharacters(in: .whitespaces) ?? "") ?? 0
            }
        }

        let (_, ifOut) = runShell("/sbin/ifconfig", [], timeout: 3.0)
        var tunActive = false
        var tunIf: String? = nil
        var currentIf = ""
        for line in ifOut.components(separatedBy: .newlines) {
            if !line.hasPrefix("\t") && !line.hasPrefix(" "), let idx = line.firstIndex(of: ":") {
                currentIf = String(line[..<idx])
            } else if currentIf.hasPrefix("utun") && line.contains("inet 198.18.") {
                tunActive = true
                tunIf = currentIf
                break
            }
        }

        return LocalProxyState(
            httpEnabled: httpEnabled,
            httpHost: httpHost,
            httpPort: httpPort,
            socksEnabled: socksEnabled,
            socksPort: socksPort,
            tunActive: tunActive,
            tunInterface: tunIf
        )
    }

    nonisolated static func probeTrace(url: String, proxy: String?) async -> TraceProbe {
        var args = ["-sS", "--max-time", "7", "-w", "\n__METRICS__ %{time_appconnect} %{time_starttransfer} %{time_total}"]
        if let proxy = proxy {
            args.append(contentsOf: ["-x", proxy])
        }
        args.append(url)

        let (code, out) = runShell("/usr/bin/curl", args, timeout: 8.5)
        guard code == 0 else {
            return TraceProbe(ok: false, ip: "", loc: "", colo: "", httpVersion: "", tlsSeconds: 0, ttfbSeconds: 0, totalSeconds: 0, errorMessage: code == -2 ? "连接超时 (>7s)" : "请求失败 (code \(code))")
        }

        var kv: [String: String] = [:]
        var tls = 0.0, ttfb = 0.0, total = 0.0
        for line in out.components(separatedBy: .newlines) {
            if line.hasPrefix("__METRICS__ ") {
                let parts = line.replacingOccurrences(of: "__METRICS__ ", with: "").split(separator: " ")
                if parts.count >= 3 {
                    tls = Double(parts[0]) ?? 0
                    ttfb = Double(parts[1]) ?? 0
                    total = Double(parts[2]) ?? 0
                }
            } else if let eq = line.firstIndex(of: "=") {
                let k = String(line[..<eq]).trimmingCharacters(in: .whitespaces)
                let v = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
                kv[k] = v
            }
        }

        let ip = kv["ip"] ?? ""
        guard !ip.isEmpty else {
            return TraceProbe(ok: false, ip: "", loc: "", colo: "", httpVersion: "", tlsSeconds: tls, ttfbSeconds: ttfb, totalSeconds: total, errorMessage: "未解析到出口 IP")
        }

        return TraceProbe(
            ok: true,
            ip: ip,
            loc: kv["loc"] ?? "",
            colo: kv["colo"] ?? "",
            httpVersion: kv["http"] ?? "",
            tlsSeconds: tls,
            ttfbSeconds: ttfb,
            totalSeconds: total,
            errorMessage: nil
        )
    }

    nonisolated static func probeEndpoint(url: String, proxy: String?) async -> EndpointProbe {
        var args = ["-sS", "-o", "/dev/null", "--max-time", "7", "-w", "%{http_code} %{time_appconnect} %{time_starttransfer} %{time_total}"]
        if let proxy = proxy {
            args.append(contentsOf: ["-x", proxy])
        }
        args.append(url)

        let (code, out) = runShell("/usr/bin/curl", args, timeout: 8.5)
        let parts = out.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ")
        guard code == 0, parts.count >= 4 else {
            return EndpointProbe(ok: false, httpCode: 0, tlsSeconds: 0, ttfbSeconds: 0, totalSeconds: 0, errorMessage: "连接超时或失败")
        }
        let httpCode = Int(parts[0]) ?? 0
        let tls = Double(parts[1]) ?? 0
        let ttfb = Double(parts[2]) ?? 0
        let total = Double(parts[3]) ?? 0
        return EndpointProbe(ok: httpCode > 0, httpCode: httpCode, tlsSeconds: tls, ttfbSeconds: ttfb, totalSeconds: total, errorMessage: httpCode > 0 ? nil : "无响应")
    }

    nonisolated static func probeOpenAIStatus(proxy: String?) async -> OpenAIStatusProbe {
        var args = ["-sS", "--max-time", "6"]
        if let proxy = proxy {
            args.append(contentsOf: ["-x", proxy])
        }
        args.append("https://status.openai.com/api/v2/status.json")

        let (code, out) = runShell("/usr/bin/curl", args, timeout: 7.5)
        guard code == 0,
              let data = out.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let statusObj = json["status"] as? [String: Any] else {
            return OpenAIStatusProbe(ok: false, indicator: "unknown", description: "状态页不可达")
        }
        let indicator = statusObj["indicator"] as? String ?? "unknown"
        let desc = statusObj["description"] as? String ?? "未知"
        return OpenAIStatusProbe(ok: true, indicator: indicator, description: desc)
    }
}

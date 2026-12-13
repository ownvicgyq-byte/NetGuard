import Foundation
import Combine
import AppKit
import UserNotifications

// MARK: - Safe Native macOS Notification Bridge

final class NetGuardNotificationBridge: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = NetGuardNotificationBridge()
    private var isAvailable: Bool = false

    func setupIfBundledApp() {
        guard Bundle.main.bundleURL.pathExtension == "app",
              Bundle.main.bundleIdentifier != nil else {
            isAvailable = false
            return
        }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        isAvailable = true
    }

    func post(title: String, body: String, sound: Bool) {
        guard isAvailable else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if sound {
            content.sound = .default
        }
        let request = UNNotificationRequest(
            identifier: "netguard.\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}

// MARK: - Main Network Monitor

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

    @Published var updateState: UpdateCheckState = .idle
    @Published var isDetectingClash: Bool = false
    @Published var clashDetectFeedback: String? = nil

    // Traffic Audit (v1.3)
    @Published var trafficSnapshot: TrafficSnapshot?
    @Published var isSamplingTraffic: Bool = false
    @Published var expandedTrafficAppID: String? = nil
    @Published var trafficCopiedFeedback: String? = nil

    @Published var trafficMonitoringEnabled: Bool = true {
        didSet {
            UserDefaults.standard.set(trafficMonitoringEnabled, forKey: "netguard.trafficEnabled")
            guard !isInitializing else { return }
            restartTrafficTimer()
        }
    }
    @Published var showHudTrafficStrip: Bool = true {
        didSet { UserDefaults.standard.set(showHudTrafficStrip, forKey: "netguard.showHudTrafficStrip") }
    }
    @Published var trafficAlertThresholdMB: Int = 100 {
        didSet { UserDefaults.standard.set(trafficAlertThresholdMB, forKey: "netguard.trafficAlertThresholdMB") }
    }

    @Published var language: AppLanguage = .system {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: "netguard.language")
            guard !isInitializing else { return }
            recomputeRiskForCurrentSnapshot()
        }
    }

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
    @Published var enableSystemNotifications: Bool = true {
        didSet { UserDefaults.standard.set(enableSystemNotifications, forKey: "netguard.systemNotifications") }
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
    @Published var clashEnabled: Bool = false {
        didSet {
            UserDefaults.standard.set(clashEnabled, forKey: "netguard.clashEnabled")
            guard !isInitializing else { return }
            if trafficMonitoringEnabled {
                Task { await sampleTrafficNow() }
            }
        }
    }
    @Published var clashEndpoint: String = "http://127.0.0.1:9097" {
        didSet { UserDefaults.standard.set(clashEndpoint, forKey: "netguard.clashEndpoint") }
    }
    @Published var clashSecret: String = "" {
        didSet { UserDefaults.standard.set(clashSecret, forKey: "netguard.clashSecret") }
    }
    @Published var consoleSelectedTab: Int = 0 {
        didSet {
            guard !isInitializing else { return }
            restartTrafficTimer()
            if consoleSelectedTab == 1 && trafficMonitoringEnabled {
                Task { await sampleTrafficNow() }
            }
        }
    }

    var resolvedLanguage: ResolvedLanguage { language.resolved }
    var l10n: L10n { L10n(lang: resolvedLanguage) }

    nonisolated static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.3.0"
    }

    private var isInitializing = true
    private var isConsoleVisible = false
    private let trafficAccumulator = TrafficAccumulator()
    private var alertedTrafficApps = Set<String>()
    private var trafficTimer: Timer?
    private var ipIntelCache: [String: IPIntelligence] = [:]
    private var lastFullWS: EndpointProbe?
    private var lastFullStatus: OpenAIStatusProbe?
    private var recentIPs: [String] = []
    private var ipChanges: Int = 0
    private var lastObservedIP: String?
    private var lastObservedLoc: String?
    private var lastRiskLevel: RiskLevel?
    private var lastNotifiedKey: String?
    private var lastNotifiedAt: Date?
    private var timer: Timer?

    nonisolated private static let unsupportedRegions: Set<String> = [
        "CN", "HK", "MO", "RU", "BY", "KP", "IR", "SY", "CU", "VE", "AF"
    ]

    nonisolated private static let domesticDNSServers: Set<String> = [
        "114.114.114.114", "114.114.115.115",
        "223.5.5.5", "223.6.6.6",
        "119.29.29.29", "182.254.116.116",
        "180.76.76.76", "1.2.4.8", "210.2.4.8"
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

    init(startAutomatically: Bool = true) {
        self.baselineIP = UserDefaults.standard.string(forKey: "netguard.baselineIP") ?? ""
        self.baselineLoc = UserDefaults.standard.string(forKey: "netguard.baselineLoc") ?? ""

        if let rawLang = UserDefaults.standard.string(forKey: "netguard.language"),
           let parsed = AppLanguage(rawValue: rawLang) {
            self.language = parsed
        }
        if UserDefaults.standard.object(forKey: "netguard.refreshInterval") != nil {
            let saved = UserDefaults.standard.integer(forKey: "netguard.refreshInterval")
            if [0, 10, 15, 30, 60, 300, 600, 1800].contains(saved) {
                self.refreshInterval = saved
            }
        }
        if UserDefaults.standard.object(forKey: "netguard.stealthMode") != nil {
            self.stealthMode = UserDefaults.standard.bool(forKey: "netguard.stealthMode")
        }
        if UserDefaults.standard.object(forKey: "netguard.systemNotifications") != nil {
            self.enableSystemNotifications = UserDefaults.standard.bool(forKey: "netguard.systemNotifications")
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
        if UserDefaults.standard.object(forKey: "netguard.clashEnabled") != nil {
            self.clashEnabled = UserDefaults.standard.bool(forKey: "netguard.clashEnabled")
        }
        if let savedEndpoint = UserDefaults.standard.string(forKey: "netguard.clashEndpoint"), !savedEndpoint.isEmpty {
            self.clashEndpoint = savedEndpoint
        }
        if let savedSecret = UserDefaults.standard.string(forKey: "netguard.clashSecret") {
            self.clashSecret = savedSecret
        }
        if UserDefaults.standard.object(forKey: "netguard.trafficEnabled") != nil {
            self.trafficMonitoringEnabled = UserDefaults.standard.bool(forKey: "netguard.trafficEnabled")
        }
        if UserDefaults.standard.object(forKey: "netguard.showHudTrafficStrip") != nil {
            self.showHudTrafficStrip = UserDefaults.standard.bool(forKey: "netguard.showHudTrafficStrip")
        }
        if UserDefaults.standard.object(forKey: "netguard.trafficAlertThresholdMB") != nil {
            let mb = UserDefaults.standard.integer(forKey: "netguard.trafficAlertThresholdMB")
            if [0, 50, 100, 300, 500].contains(mb) {
                self.trafficAlertThresholdMB = mb
            }
        }

        self.launchAtLogin = FileManager.default.fileExists(atPath: Self.launchAgentURL.path)
        self.isInitializing = false

        if startAutomatically {
            NetGuardNotificationBridge.shared.setupIfBundledApp()
            restartTimer()
            restartTrafficTimer()
            Task { await checkNow(forceFull: false) }
            if trafficMonitoringEnabled {
                Task { await sampleTrafficNow() }
            }
        }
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

    // MARK: - Traffic Audit Scheduler, Alerts & Rule Copy (v1.3)

    func setConsoleVisible(_ visible: Bool) {
        isConsoleVisible = visible
        restartTrafficTimer()
        if visible && consoleSelectedTab == 1 && trafficMonitoringEnabled {
            Task { await sampleTrafficNow() }
        }
    }

    func restartTrafficTimer() {
        trafficTimer?.invalidate()
        trafficTimer = nil
        guard trafficMonitoringEnabled else { return }
        let interval: TimeInterval = (isConsoleVisible && consoleSelectedTab == 1) ? 3.0 : 8.0
        trafficTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.sampleTrafficNow()
            }
        }
    }

    func resetTrafficSession() {
        trafficAccumulator.reset()
        alertedTrafficApps.removeAll()
        expandedTrafficAppID = nil
        trafficSnapshot = nil
        if trafficMonitoringEnabled {
            Task { await sampleTrafficNow() }
        }
    }

    func copyDirectProcessRule(_ processName: String) {
        let rule = TrafficAccumulator.makeDirectProcessRule(processName: processName)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(rule, forType: .string)
        trafficCopiedFeedback = l10n("已复制直连规则：\(rule)", "Copied DIRECT rule: \(rule)")
        scheduleTrafficFeedbackClear()
    }

    func copyDirectDomainRule(_ host: String) {
        let rule = TrafficAccumulator.makeDirectDomainRule(host: host)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(rule, forType: .string)
        trafficCopiedFeedback = l10n("已复制域名直连规则：\(rule)", "Copied domain rule: \(rule)")
        scheduleTrafficFeedbackClear()
    }

    private func scheduleTrafficFeedbackClear() {
        let current = trafficCopiedFeedback
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
            Task { @MainActor [weak self] in
                if self?.trafficCopiedFeedback == current {
                    self?.trafficCopiedFeedback = nil
                }
            }
        }
    }

    func sampleTrafficNow() async {
        guard !isSamplingTraffic else { return }
        isSamplingTraffic = true
        defer { isSamplingTraffic = false }

        let useClash = clashEnabled
        let ep = clashEndpoint
        let sec = clashSecret
        let lang = resolvedLanguage
        let acc = trafficAccumulator
        let prevMode = trafficSnapshot?.engineMode

        let snap = await Task.detached(priority: .utility) { () -> TrafficSnapshot in
            if useClash {
                let (status, body) = Self.clashRequest(endpoint: ep, path: "/connections", secret: sec)
                if status == 200, let conns = TrafficAccumulator.parseClashConnectionsJSON(body) {
                    return acc.ingestClashConnections(conns, now: Date(), lang: lang)
                }
            }
            // Fallback: macOS built-in nettop (zero-config, no sudo)
            let (code, out) = Self.runShell("/usr/bin/nettop", ["-P", "-L", "1", "-J", "bytes_in,bytes_out", "-n"], timeout: 4.0)
            if code == 0 {
                let rows = TrafficAccumulator.parseNettopCSV(out)
                return acc.ingestNettopSamples(rows, now: Date(), lang: lang)
            }
            return TrafficSnapshot(
                timestamp: Date(),
                engineMode: .idle,
                sessionProxyUploadBytes: 0,
                sessionProxyDownloadBytes: 0,
                sessionDirectBytes: 0,
                uploadRateBps: 0,
                downloadRateBps: 0,
                activeProxyConnections: 0,
                apps: [],
                note: lang == .zh ? "流量采样暂时不可用" : "Traffic sampling temporarily unavailable"
            )
        }.value

        self.trafficSnapshot = snap
        checkTrafficQuotaAlerts(snap)

        // If nettop just captured its initial baseline (apps empty), schedule a quick follow-up tick in 2s
        if snap.engineMode == .systemNettop && snap.apps.isEmpty && prevMode != .systemNettop {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                Task { @MainActor [weak self] in
                    await self?.sampleTrafficNow()
                }
            }
        }
    }

    private func checkTrafficQuotaAlerts(_ snap: TrafficSnapshot) {
        guard enableSystemNotifications, trafficAlertThresholdMB > 0 else { return }
        let thresholdBytes = Int64(trafficAlertThresholdMB) * 1024 * 1024
        let L = self.l10n
        let scopeTag = snap.engineMode == .clashProxyOnly
            ? L("梯子代理流量", "proxy traffic")
            : L("系统流量", "system traffic")

        for app in snap.apps {
            guard app.totalBytes >= thresholdBytes, !alertedTrafficApps.contains(app.id) else { continue }
            alertedTrafficApps.insert(app.id)
            NetGuardNotificationBridge.shared.post(
                title: L("⚠️ \(app.processName) 耗流超标 (\(ngFormatBytes(app.totalBytes)))", "⚠️ High Traffic: \(app.processName) (\(ngFormatBytes(app.totalBytes)))"),
                body: L("本会话已消耗超过 \(trafficAlertThresholdMB) MB \(scopeTag)，可在控制台「流量审计」查看详情或复制 DIRECT 规则（绝不自动关闭进程）。", "Exceeded \(trafficAlertThresholdMB) MB of \(scopeTag). Inspect in Traffic Audit or copy a DIRECT rule (processes are never auto-killed)."),
                sound: alertSoundOnDanger
            )
        }
    }

    // MARK: - One-Click Check for Updates (GitHub Releases)

    func checkForUpdates() async {
        guard updateState != .checking else { return }
        updateState = .checking
        let current = Self.appVersion
        let lang = resolvedLanguage

        let result = await Task.detached(priority: .userInitiated) { () -> UpdateCheckState in
            let proxy = Self.detectLocalProxy().proxyAddress
            var args = ["-sS", "--max-time", "8", "-H", "Accept: application/vnd.github+json", "-H", "User-Agent: NetGuard/\(current)"]
            if let proxy = proxy {
                args.append(contentsOf: ["-x", proxy])
            }
            args.append("https://api.github.com/repos/ownvicgyq-byte/NetGuard/releases/latest")

            let (code, out) = Self.runShell("/usr/bin/curl", args, timeout: 9.5)
            guard code == 0,
                  let data = out.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tagName = json["tag_name"] as? String else {
                let msg = lang == .zh ? "无法连接 GitHub Releases，请检查网络" : "Failed to reach GitHub Releases"
                return .failed(msg)
            }
            let htmlURL = json["html_url"] as? String ?? "https://github.com/ownvicgyq-byte/NetGuard/releases/latest"
            if Self.isNewerVersion(latest: tagName, current: current) {
                return .updateAvailable(latest: tagName, url: htmlURL)
            } else {
                return .upToDate(current: current)
            }
        }.value

        self.updateState = result

        if case .updateAvailable(let latest, _) = result, enableSystemNotifications {
            let L = self.l10n
            NetGuardNotificationBridge.shared.post(
                title: L("网络哨兵发现新版本 \(latest)", "NetGuard Update Available (\(latest))"),
                body: L("打开控制台「偏好设置」即可前往下载最新 .dmg 安装包。", "Open Console Preferences to download the latest .dmg release."),
                sound: false
            )
        }
    }

    func openReleaseDownloadPage() {
        let urlString: String
        if case .updateAvailable(_, let url) = updateState {
            urlString = url
        } else {
            urlString = "https://github.com/ownvicgyq-byte/NetGuard/releases/latest"
        }
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }

    nonisolated static func isNewerVersion(latest: String, current: String) -> Bool {
        func parse(_ raw: String) -> [Int] {
            let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
                .split(separator: "-").first.map(String.init) ?? ""
            return cleaned.split(separator: ".").map { Int($0) ?? 0 }
        }
        let a = parse(latest)
        let b = parse(current)
        let count = max(a.count, b.count)
        for i in 0..<count {
            let va = i < a.count ? a[i] : 0
            let vb = i < b.count ? b[i] : 0
            if va != vb { return va > vb }
        }
        return false
    }

    // MARK: - Clash / Mihomo Read-Only Auto-Detection & Probe

    func autoDetectClashController() async {
        guard !isDetectingClash else { return }
        isDetectingClash = true
        let L = self.l10n
        clashDetectFeedback = L("正在扫描本机 Clash / Mihomo 控制器...", "Scanning local Clash / Mihomo controllers...")
        let currentSecret = clashSecret

        let detected = await Task.detached(priority: .userInitiated) { () -> (String?, String) in
            let tempSock = NSTemporaryDirectory() + "verge-mihomo.sock"
            var candidates: [String] = []
            for sock in [tempSock, "/tmp/verge/verge-mihomo.sock", "/tmp/clash-verge-service.sock"] {
                if FileManager.default.fileExists(atPath: sock) {
                    candidates.append("unix://\(sock)")
                }
            }
            candidates.append(contentsOf: [
                "http://127.0.0.1:9097",
                "http://127.0.0.1:9090",
                "http://127.0.0.1:9099",
                "http://127.0.0.1:20123",
                "http://127.0.0.1:16990"
            ])

            for ep in candidates {
                let (status, _) = Self.clashRequest(endpoint: ep, path: "/version", secret: currentSecret)
                if status == 200 {
                    return (ep, "ok")
                } else if status == 401 {
                    return (ep, "auth")
                }
            }
            return (nil, "none")
        }.value

        isDetectingClash = false
        if let ep = detected.0 {
            clashEndpoint = ep
            clashEnabled = true
            if detected.1 == "ok" {
                clashDetectFeedback = L("已连接本机控制器：\(ep)", "Connected to controller: \(ep)")
                await checkNow(forceFull: false)
            } else {
                clashDetectFeedback = L("发现控制器 \(ep)，请填写 Secret 密钥", "Found \(ep) — please enter Bearer Secret")
            }
        } else {
            clashDetectFeedback = L("未发现运行中的 External Controller（可在 Clash 设置中开启 127.0.0.1:9097）", "No local External Controller found (enable e.g. 127.0.0.1:9097 in Clash)")
        }
    }

    nonisolated static func clashRequest(endpoint: String, path: String, secret: String) -> (Int, String) {
        let trimmed = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (0, "") }

        var args = ["-sS", "--max-time", "2", "-w", "\n__HTTP__%{http_code}"]
        if !secret.isEmpty {
            args.append(contentsOf: ["-H", "Authorization: Bearer \(secret)"])
        }
        if trimmed.hasPrefix("unix://") {
            let sockPath = String(trimmed.dropFirst("unix://".count))
            guard FileManager.default.fileExists(atPath: sockPath) else { return (0, "") }
            args.append(contentsOf: ["--unix-socket", sockPath, "http://localhost\(path)"])
        } else {
            let base = trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") ? trimmed : "http://\(trimmed)"
            let normalized = base.hasSuffix("/") ? String(base.dropLast()) : base
            args.append("\(normalized)\(path)")
        }

        let (code, out) = runShell("/usr/bin/curl", args, timeout: 3.0)
        guard code == 0 else { return (0, "") }
        if let range = out.range(of: "\n__HTTP__", options: .backwards) {
            let body = String(out[..<range.lowerBound])
            let statusStr = String(out[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            return (Int(statusStr) ?? 0, body)
        }
        return (0, out)
    }

    nonisolated static func resolveClashActiveNode(proxies: [String: Any], mode: String) -> (group: String, node: String, nodeType: String) {
        func follow(_ start: String) -> (String, String) {
            var current = start
            var visited = Set<String>()
            var lastType = ""
            for _ in 0..<8 {
                guard !visited.contains(current),
                      let entry = proxies[current] as? [String: Any] else { break }
                visited.insert(current)
                lastType = entry["type"] as? String ?? lastType
                if let next = entry["now"] as? String, !next.isEmpty, next != current {
                    current = next
                } else {
                    break
                }
            }
            return (current, lastType)
        }

        if mode.lowercased() == "direct" {
            return ("DIRECT", "DIRECT", "Direct")
        }
        if mode.lowercased() == "global", proxies["GLOBAL"] != nil {
            let (leaf, kind) = follow("GLOBAL")
            return ("GLOBAL", leaf, kind)
        }

        // Priority order for Rule mode: OpenAI/AI groups -> main Proxy selector -> first Selector
        let priorityTokens = ["openai", "chatgpt", "ai", "proxy", "节点选择", "代理", "选择节点", "select", "manual", "auto"]
        let selectableTypes: Set<String> = ["Selector", "URLTest", "Fallback", "LoadBalance"]

        var candidates: [(name: String, type: String)] = []
        for (name, val) in proxies {
            guard name != "GLOBAL",
                  let dict = val as? [String: Any],
                  let type = dict["type"] as? String,
                  selectableTypes.contains(type),
                  let now = dict["now"] as? String, !now.isEmpty else { continue }
            candidates.append((name, type))
        }

        for token in priorityTokens {
            if let hit = candidates.first(where: { $0.name.lowercased().contains(token) }) {
                let (leaf, kind) = follow(hit.name)
                return (hit.name, leaf, kind)
            }
        }
        if let firstSelector = candidates.first(where: { $0.type == "Selector" }) ?? candidates.first {
            let (leaf, kind) = follow(firstSelector.name)
            return (firstSelector.name, leaf, kind)
        }
        return ("", "", "")
    }

    nonisolated static func probeClashController(endpoint: String, secret: String, lang: ResolvedLanguage) -> ClashProxyInfo {
        let label = endpoint
            .replacingOccurrences(of: "http://", with: "")
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "unix://", with: "")

        let (cfgStatus, cfgBody) = clashRequest(endpoint: endpoint, path: "/configs", secret: secret)
        if cfgStatus == 401 {
            return ClashProxyInfo(
                connected: false, controllerLabel: label, mode: "", activeGroup: "", activeNode: "",
                nodeType: "", tunEnabled: nil, enhancedMode: "",
                errorMessage: lang == .zh ? "认证失败 (需填写 Secret)" : "Unauthorized (Secret required)"
            )
        }
        guard cfgStatus == 200,
              let cfgData = cfgBody.data(using: .utf8),
              let cfgJson = try? JSONSerialization.jsonObject(with: cfgData) as? [String: Any] else {
            return ClashProxyInfo(
                connected: false, controllerLabel: label, mode: "", activeGroup: "", activeNode: "",
                nodeType: "", tunEnabled: nil, enhancedMode: "",
                errorMessage: lang == .zh ? "控制器未响应" : "Controller unreachable"
            )
        }

        let mode = cfgJson["mode"] as? String ?? "rule"
        let tunDict = cfgJson["tun"] as? [String: Any]
        let tunEnabled = tunDict?["enable"] as? Bool
        let enhancedMode = cfgJson["enhanced-mode"] as? String ?? ""

        let (pxStatus, pxBody) = clashRequest(endpoint: endpoint, path: "/proxies", secret: secret)
        var group = ""
        var node = ""
        var nodeType = ""
        if pxStatus == 200,
           let pxData = pxBody.data(using: .utf8),
           let pxJson = try? JSONSerialization.jsonObject(with: pxData) as? [String: Any],
           let proxies = pxJson["proxies"] as? [String: Any] {
            let resolved = resolveClashActiveNode(proxies: proxies, mode: mode)
            group = resolved.group
            node = resolved.node
            nodeType = resolved.nodeType
        }

        return ClashProxyInfo(
            connected: true,
            controllerLabel: label,
            mode: mode,
            activeGroup: group,
            activeNode: node,
            nodeType: nodeType,
            tunEnabled: tunEnabled,
            enhancedMode: enhancedMode,
            errorMessage: nil
        )
    }

    // MARK: - Safe Quit Codex / ChatGPT (STRICTLY MANUAL — NEVER CALLED BY ALERTS)

    func refreshCodexStatus() async {
        let count = await Task.detached(priority: .userInitiated) {
            Self.countCodexProcesses()
        }.value
        self.codexProcessCount = count
    }

    func safeQuitCodex() async {
        guard !isQuittingCodex else { return }
        isQuittingCodex = true
        let L = self.l10n
        codexQuitFeedback = L("正在优雅退出 ChatGPT / Codex...", "Gracefully quitting ChatGPT / Codex...")

        let beforeCount = await Task.detached(priority: .userInitiated) {
            Self.countCodexProcesses()
        }.value

        if beforeCount == 0 {
            await Task.detached(priority: .userInitiated) {
                Self.cleanupStaleCodexLocks()
            }.value
            self.codexProcessCount = 0
            self.isQuittingCodex = false
            self.codexQuitFeedback = L("已完全退出（0 个后台进程），可放心切网", "Fully exited (0 background processes) — safe to switch nodes")
            scheduleFeedbackClear()
            return
        }

        await Task.detached(priority: .userInitiated) {
            _ = Self.runShell("/usr/bin/osascript", ["-e", "tell application \"ChatGPT\" to quit"], timeout: 4.0)
        }.value
        try? await Task.sleep(nanoseconds: 1_500_000_000)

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
            self.codexQuitFeedback = L("已安全清理 \(beforeCount) 个进程，可放心切网", "Safely terminated \(beforeCount) processes — safe to switch nodes")
            NSSound(named: NSSound.Name("Glass"))?.play()
        } else {
            self.codexQuitFeedback = L("仍有 \(afterCount) 个进程未退出，请重试", "\(afterCount) processes still active — please retry")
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
            dnsHealth: s.consistency.dnsHealth,
            baselineIP: baselineIP,
            baselineLoc: baselineLoc,
            ipChangeCount: ipChanges,
            crossCountryJump: false,
            lang: resolvedLanguage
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
            consistency: s.consistency,
            clashInfo: s.clashInfo,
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
        let useClash = clashEnabled
        let clashEP = clashEndpoint
        let clashSec = clashSecret
        let activeLang = resolvedLanguage

        let result = await Task.detached(priority: .userInitiated) {
            let proxy = Self.detectLocalProxy()
            let dnsHealth = Self.detectDNSHealth()
            let proxyArg = proxy.proxyAddress
            let codexCount = Self.countCodexProcesses()
            let clashInfo: ClashProxyInfo? = useClash
                ? Self.probeClashController(endpoint: clashEP, secret: clashSec, lang: activeLang)
                : nil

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
                let st = cachedStatus ?? OpenAIStatusProbe(
                    ok: false,
                    indicator: "stealth",
                    description: activeLang == .zh ? "静默模式未探测" : "Skipped in Stealth Mode"
                )
                return (proxy, dnsHealth, clashInfo, gen, gen, ws, st, intel, codexCount)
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
                return (proxy, dnsHealth, clashInfo, cg, gen, ws, status, intel, codexCount)
            }
        }.value

        let (proxy, dnsHealth, clashInfo, cg, gen, ws, status, intel, codexCount) = result
        self.codexProcessCount = codexCount
        if intel.ok && !intel.ip.isEmpty {
            self.ipIntelCache[intel.ip] = intel
        }
        if activeMode == .full {
            self.lastFullWS = ws
            self.lastFullStatus = status
        }

        let prevIP = lastObservedIP
        let prevLoc = lastObservedLoc
        var crossCountryJump = false
        var ipJustChanged = false
        if cg.ok && !cg.ip.isEmpty {
            if let prev = lastObservedIP, prev != cg.ip {
                ipChanges += 1
                ipJustChanged = true
                if let pLoc = lastObservedLoc, !pLoc.isEmpty, pLoc != cg.loc {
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

        let consistency = Self.evaluateConsistency(
            exitCountry: cg.ok ? cg.loc : intel.countryCode,
            exitTimezone: intel.timezone,
            dnsHealth: dnsHealth
        )

        let (score, level, findings, drift) = Self.evaluateRisk(
            probeMode: activeMode,
            proxy: proxy,
            chatgpt: cg,
            general: gen,
            ws: ws,
            status: status,
            ipIntel: intel,
            dnsHealth: dnsHealth,
            baselineIP: baselineIP,
            baselineLoc: baselineLoc,
            ipChangeCount: ipChanges,
            crossCountryJump: crossCountryJump,
            lang: resolvedLanguage
        )

        // Non-destructive alerts ONLY (sound + native macOS notification; NEVER auto-kills Codex/processes!)
        let enteredDanger = (level == .danger && lastRiskLevel != .danger)
        if alertSoundOnDanger && (enteredDanger || ipJustChanged) {
            NSSound(named: NSSound.Name("Basso"))?.play()
        }
        dispatchNativeAlertIfNeeded(
            level: level,
            score: score,
            enteredDanger: enteredDanger,
            ipJustChanged: ipJustChanged,
            crossCountryJump: crossCountryJump,
            prevIP: prevIP,
            prevLoc: prevLoc,
            currentTrace: cg,
            intel: intel,
            topFinding: findings.first
        )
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
            consistency: consistency,
            clashInfo: clashInfo,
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
            ip: cg.ok ? cg.ip : l10n("不可达", "Unreachable"),
            loc: cg.ok ? cg.loc : "--",
            colo: cg.ok ? cg.colo : "--",
            isIPv6: cg.isIPv6,
            ipCategory: intel.category,
            asnLabel: intel.ok ? intel.shortOrgLabel(resolvedLanguage) : "--",
            chatgptTtfbMs: cg.ok ? cg.ttfbSeconds * 1000.0 : 0,
            wsTtfbMs: (activeMode == .full && ws.ok) ? ws.ttfbSeconds * 1000.0 : 0,
            proxyMode: proxy.modeLabel(resolvedLanguage),
            riskScore: score,
            riskLevel: level,
            ok: cg.ok,
            summary: findings.first?.title ?? l10n("正常", "Healthy")
        )
        logs.insert(logEntry, at: 0)
        if logs.count > 60 { logs.removeLast() }
    }

    private func dispatchNativeAlertIfNeeded(
        level: RiskLevel,
        score: Int,
        enteredDanger: Bool,
        ipJustChanged: Bool,
        crossCountryJump: Bool,
        prevIP: String?,
        prevLoc: String?,
        currentTrace: TraceProbe,
        intel: IPIntelligence,
        topFinding: RiskFinding?
    ) {
        guard enableSystemNotifications else { return }
        let L = self.l10n
        var alertKey: String?
        var title = ""
        var body = ""

        if enteredDanger {
            alertKey = "danger|\(currentTrace.ip)|\(topFinding?.title ?? "")"
            title = L("🔴 网络哨兵高危预警 (\(score)分)", "🔴 NetGuard High-Risk Alert (\(score)/100)")
            body = topFinding.map { "\($0.title) — \($0.detail)" }
                ?? L("当前网络风控风险较高，请检查节点（不会自动关闭你的进程）。", "Elevated risk detected — please inspect your proxy node.")
        } else if crossCountryJump, let pLoc = prevLoc {
            alertKey = "jump|\(pLoc)->\(currentTrace.loc)|\(currentTrace.ip)"
            title = L("🟡 检测到跨国 IP 漂移 (\(pLoc) → \(currentTrace.loc))", "🟡 Cross-Country IP Drift (\(pLoc) → \(currentTrace.loc))")
            body = L("出口已切换至 \(currentTrace.ip) (\(intel.ok ? intel.category.badgeText(.zh) : "IP"))，请留意节点稳定性。", "Exit switched to \(currentTrace.ip) (\(intel.ok ? intel.category.badgeText(.en) : "IP")).")
        } else if ipJustChanged, let prev = prevIP {
            alertKey = "ip|\(prev)->\(currentTrace.ip)"
            let downgrade = intel.ok && (intel.category == .hosting || intel.category == .proxy)
            title = downgrade
                ? L("🟡 出口 IP 变更且降级为\(intel.category.badgeText(.zh))", "🟡 Exit IP Changed to \(intel.category.badgeText(.en))")
                : L("🔔 出口 IP 发生变动", "🔔 Exit IP Changed")
            body = "\(prev) → \(currentTrace.ip) (\(currentTrace.loc))"
        }

        guard let key = alertKey else { return }
        if lastNotifiedKey == key, let at = lastNotifiedAt, Date().timeIntervalSince(at) < 300 {
            return
        }
        lastNotifiedKey = key
        lastNotifiedAt = Date()
        NetGuardNotificationBridge.shared.post(title: title, body: body, sound: alertSoundOnDanger)
    }

    // MARK: - Consistency & DNS Health

    nonisolated static func detectDNSHealth() -> DNSHealthState {
        let (code, out) = runShell("/usr/sbin/scutil", ["--dns"], timeout: 3.0)
        guard code == 0 else { return .empty }

        var servers: [String] = []
        var inFirstResolver = false
        for rawLine in out.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("resolver #1") {
                inFirstResolver = true
                continue
            }
            if inFirstResolver && line.hasPrefix("resolver #") {
                break
            }
            if inFirstResolver && line.hasPrefix("nameserver[") {
                if let colon = line.firstIndex(of: ":") {
                    let ip = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                    if !ip.isEmpty { servers.append(ip) }
                }
            }
        }

        let isFakeIP = servers.contains { $0.hasPrefix("198.18.") || $0 == "127.0.0.1" || $0 == "::1" }
        let hasDomestic = servers.contains { domesticDNSServers.contains($0) }
        return DNSHealthState(primaryServers: servers, isFakeIP: isFakeIP, hasDomesticDNS: hasDomestic)
    }

    nonisolated static func evaluateConsistency(
        exitCountry: String,
        exitTimezone: String,
        dnsHealth: DNSHealthState
    ) -> EnvironmentConsistency {
        let localTZ = TimeZone.current
        var diffHours: Double? = nil
        if !exitTimezone.isEmpty, let exitTZ = TimeZone(identifier: exitTimezone) {
            let secDiff = localTZ.secondsFromGMT() - exitTZ.secondsFromGMT()
            diffHours = Double(secDiff) / 3600.0
        }
        return EnvironmentConsistency(
            localTimezone: localTZ.identifier,
            exitTimezone: exitTimezone,
            timezoneOffsetDiffHours: diffHours,
            localRegion: Locale.current.region?.identifier ?? "",
            exitCountry: exitCountry,
            dnsHealth: dnsHealth
        )
    }

    // MARK: - Risk Engine (Bilingual)

    nonisolated static func evaluateRisk(
        probeMode: ProbeMode = .full,
        proxy: LocalProxyState,
        chatgpt: TraceProbe,
        general: TraceProbe,
        ws: EndpointProbe,
        status: OpenAIStatusProbe,
        ipIntel: IPIntelligence = .empty,
        dnsHealth: DNSHealthState = .empty,
        baselineIP: String,
        baselineLoc: String,
        ipChangeCount: Int,
        crossCountryJump: Bool,
        lang: ResolvedLanguage = .zh
    ) -> (Int, RiskLevel, [RiskFinding], Bool) {
        let L = L10n(lang: lang)
        var score = 0
        var findings: [RiskFinding] = []
        var drift = false

        if !chatgpt.ok {
            score += 75
            findings.append(RiskFinding(
                level: .danger,
                title: probeMode == .stealth
                    ? L("无法连接外网检测节点", "Cannot reach external probe endpoint")
                    : L("无法连接 chatgpt.com", "Cannot reach chatgpt.com"),
                detail: chatgpt.errorMessage ?? L("请求超时或被拦截，请检查代理节点", "Request timed out or blocked — check your proxy node")
            ))
        } else {
            if unsupportedRegions.contains(chatgpt.loc.uppercased()) || chatgpt.loc.isEmpty {
                let locLabel = chatgpt.loc.isEmpty ? L("未知", "Unknown") : chatgpt.loc
                score += 75
                findings.append(RiskFinding(
                    level: .danger,
                    title: L("出口地区不受 OpenAI 支持 (\(locLabel))", "Unsupported OpenAI region (\(locLabel))"),
                    detail: L("当前出口可能触发封号或拒绝服务，请立即切换至美/日/台/新节点", "This region may trigger account restrictions — switch to US/JP/TW/SG")
                ))
            }

            if chatgpt.isIPv6 {
                if chatgpt.isHETunnel {
                    score += 65
                    findings.append(RiskFinding(
                        level: .danger,
                        title: L("检测到 HE 免费 IPv6 隧道出口", "HE free IPv6 tunnel exit detected"),
                        detail: L("2001:470:: 段极易触发 OpenAI 风控降级或无限思考", "2001:470:: subnets frequently trigger OpenAI throttling or infinite stalls")
                    ))
                } else {
                    score += 45
                    findings.append(RiskFinding(
                        level: .danger,
                        title: L("出口为 IPv6", "IPv6 exit detected"),
                        detail: L("机场共享/随机 IPv6 极易触发风控，建议关闭 IPv6 使用固定 IPv4", "Shared/rotating IPv6 pools carry high risk — prefer static IPv4")
                    ))
                }
            }

            if ipIntel.ok {
                switch ipIntel.category {
                case .proxy:
                    score += 40
                    findings.append(RiskFinding(
                        level: .danger,
                        title: L("出口为高危代理/机场段 IP (\(ipIntel.shortOrgLabel(lang)))", "High-risk proxy/VPN subnet (\(ipIntel.shortOrgLabel(lang)))"),
                        detail: L("IP 情报库标记为已知 Proxy/VPN 段，极易触发 AI 降智或验证", "Flagged as a known proxy/VPN range — high chance of verification or throttling")
                    ))
                case .hosting:
                    score += 25
                    findings.append(RiskFinding(
                        level: .caution,
                        title: L("出口为商业机房 / VPS IP (\(ipIntel.shortOrgLabel(lang)))", "Datacenter / VPS IP (\(ipIntel.shortOrgLabel(lang)))"),
                        detail: L("非住宅 ISP 宽带段，共享人数较多时易被风控，建议换原生家宽", "Non-residential datacenter ASN — consider a static residential ISP IP")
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
                        title: L("跨国 IP 漂移 (\(baselineLoc) → \(chatgpt.loc))", "Cross-country IP drift (\(baselineLoc) → \(chatgpt.loc))"),
                        detail: L("已偏离基准 IP \(baselineIP)，跨区切换极易触发风控", "Diverged from pinned IP \(baselineIP) across countries")
                    ))
                } else {
                    score += 35
                    findings.append(RiskFinding(
                        level: .caution,
                        title: L("出口 IP 偏离基准", "Exit IP deviated from baseline"),
                        detail: L("基准 \(baselineIP) → 当前 \(chatgpt.ip)", "Baseline \(baselineIP) → Current \(chatgpt.ip)")
                    ))
                }
            }

            if ipChangeCount >= 2 || crossCountryJump {
                score += 35
                findings.append(RiskFinding(
                    level: .danger,
                    title: L("出口 IP 频繁跳变 (已变动 \(ipChangeCount) 次)", "Frequent IP rotation (\(ipChangeCount) changes)"),
                    detail: L("会话中反复换 IP 会导致风控或回复中断", "Rapid IP changes mid-session can cause stalls or risk flags")
                ))
            }

            if probeMode == .full && general.ok && !general.ip.isEmpty && general.ip != chatgpt.ip {
                let sameCountry = general.loc == chatgpt.loc
                score += sameCountry ? 20 : 40
                findings.append(RiskFinding(
                    level: sameCountry ? .caution : .danger,
                    title: L("OpenAI 流量被单独分流", "OpenAI traffic split-routed"),
                    detail: L("普通出口 \(general.ip) (\(general.loc)) ≠ ChatGPT 出口 \(chatgpt.ip) (\(chatgpt.loc))", "General \(general.ip) (\(general.loc)) ≠ ChatGPT \(chatgpt.ip) (\(chatgpt.loc))")
                ))
            }

            if chatgpt.dnsSeconds >= 1.5 {
                score += 18
                findings.append(RiskFinding(
                    level: .caution,
                    title: String(format: L("DNS 解析严重缓慢 (%.2fs)", "Slow DNS resolution (%.2fs)"), chatgpt.dnsSeconds),
                    detail: L("疑似代理 DNS 规则回退超时，建议检查 Clash DNS 复写与 Fake-IP", "Likely proxy DNS fallback timeout — check Clash DNS / Fake-IP config")
                ))
            }

            if chatgpt.ttfbSeconds >= 4.5 {
                score += 30
                findings.append(RiskFinding(
                    level: .danger,
                    title: String(format: L("建连严重卡顿 (%.2fs)", "Severe connection stall (%.2fs)"), chatgpt.ttfbSeconds),
                    detail: L("疑似触发 DNS 5 秒超时或节点严重丢包，客户端易断流", "Likely 5s DNS timeout or severe packet loss — client may disconnect")
                ))
            } else if chatgpt.ttfbSeconds >= 1.8 {
                score += 15
                findings.append(RiskFinding(
                    level: .caution,
                    title: String(format: L("网络延迟偏高 (%.2fs)", "Elevated latency (%.2fs)"), chatgpt.ttfbSeconds),
                    detail: L("晚高峰轻微拥堵，回复可能略慢", "Moderate congestion — responses may feel slower")
                ))
            }
        }

        if !proxy.tunActive && !proxy.httpEnabled && !proxy.socksEnabled {
            score += 55
            findings.append(RiskFinding(
                level: .danger,
                title: L("未检测到代理或 TUN", "No proxy or TUN detected"),
                detail: L("当前处于本地直连状态，请先开启 Clash / 代理软件", "Traffic appears direct — enable Clash or your proxy client")
            ))
        } else if !proxy.tunActive {
            score += 12
            findings.append(RiskFinding(
                level: .caution,
                title: L("仅开启系统代理，未开 TUN", "System proxy only (TUN inactive)"),
                detail: L("部分桌面端子进程可能绕过系统代理，建议配合 TUN", "Some desktop child processes ignore system proxy — enable TUN")
            ))
            if dnsHealth.hasDomesticDNS {
                score += 10
                findings.append(RiskFinding(
                    level: .caution,
                    title: L("系统 DNS 指向国内节点 (\(dnsHealth.primaryDisplay))", "Domestic system DNS (\(dnsHealth.primaryDisplay))"),
                    detail: L("未开启 TUN 接管时，直连子进程可能产生本地 DNS 泄露", "Without TUN, unproxied helpers may leak DNS queries locally")
                ))
            }
        }

        if probeMode == .full {
            if !ws.ok {
                score += 20
                findings.append(RiskFinding(
                    level: .caution,
                    title: L("ws.chatgpt.com 流式通道异常", "ws.chatgpt.com streaming endpoint unreachable"),
                    detail: ws.errorMessage ?? L("流式推送不可达，回复可能卡在正在思考", "Streaming channel failed — replies may stall at Thinking")
                ))
            } else if ws.ttfbSeconds >= 3.0 {
                score += 12
                findings.append(RiskFinding(
                    level: .caution,
                    title: String(format: L("流式通道延迟偏高 (%.2fs)", "High streaming latency (%.2fs)"), ws.ttfbSeconds),
                    detail: L("ws.chatgpt.com 响应较慢", "ws.chatgpt.com responded slowly")
                ))
            }

            if status.ok && status.indicator != "none" {
                score += 20
                findings.append(RiskFinding(
                    level: .caution,
                    title: L("OpenAI 官方服务波动", "OpenAI service degradation"),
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
            let intelTag = ipIntel.ok ? "\(ipIntel.category.badgeText(lang)) (\(ipIntel.asn))" : "IPv4"
            let modeNote = probeMode == .stealth
                ? L("静默巡检零 OpenAI 触达", "Stealth mode: zero OpenAI hits")
                : L("无分流劫持", "no split-tunnel hijack")
            findings.append(RiskFinding(
                level: .safe,
                title: L("环境纯净且稳定", "Environment clean & stable"),
                detail: L("固定 \(chatgpt.loc) \(intelTag)、TUN 正常、\(modeNote)、延迟良好", "Stable \(chatgpt.loc) \(intelTag), TUN active, \(modeNote), healthy latency")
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
        var args = ["-sS", "--max-time", "6"]
        if let proxy = proxy {
            args.append(contentsOf: ["-x", proxy])
        }
        args.append("http://ip-api.com/json/\(ip)?fields=status,countryCode,regionName,city,timezone,isp,org,as,asname,hosting,proxy,mobile")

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
            let tz = json["timezone"] as? String ?? ""
            let isHosting = json["hosting"] as? Bool ?? false
            let isProxy = json["proxy"] as? Bool ?? false
            let isMobile = json["mobile"] as? Bool ?? false
            let combinedText = "\(asField) \(isp) \(json["org"] as? String ?? "")"
            let cat = classifyIPCategory(isHosting: isHosting, isProxy: isProxy, isMobile: isMobile, text: combinedText)

            return IPIntelligence(
                ok: true, ip: ip, asn: asn, asOrg: asOrg, isp: isp,
                city: city, region: region, countryCode: cc, timezone: tz,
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
            let tz = json["timezone"] as? String ?? ""
            let cat = classifyIPCategory(isHosting: false, isProxy: false, isMobile: false, text: orgField)

            return IPIntelligence(
                ok: !orgField.isEmpty, ip: ip, asn: asn, asOrg: asOrg, isp: asOrg,
                city: city, region: region, countryCode: cc, timezone: tz,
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
        var args = ["-sS", "--max-time", "7", "-w", "\n__METRICS__ %{time_namelookup} %{time_connect} %{time_appconnect} %{time_starttransfer} %{time_total}"]
        if let proxy = proxy {
            args.append(contentsOf: ["-x", proxy])
        }
        args.append(url)

        let (code, out) = runShell("/usr/bin/curl", args, timeout: 8.5)
        guard code == 0 else {
            return TraceProbe(ok: false, ip: "", loc: "", colo: "", httpVersion: "", dnsSeconds: 0, connectSeconds: 0, tlsSeconds: 0, ttfbSeconds: 0, totalSeconds: 0, errorMessage: code == -2 ? "Timeout (>7s)" : "Failed (code \(code))")
        }

        var kv: [String: String] = [:]
        var dns = 0.0, conn = 0.0, tls = 0.0, ttfb = 0.0, total = 0.0
        for line in out.components(separatedBy: .newlines) {
            if line.hasPrefix("__METRICS__ ") {
                let parts = line.replacingOccurrences(of: "__METRICS__ ", with: "").split(separator: " ")
                if parts.count >= 5 {
                    dns = Double(parts[0]) ?? 0
                    conn = Double(parts[1]) ?? 0
                    tls = Double(parts[2]) ?? 0
                    ttfb = Double(parts[3]) ?? 0
                    total = Double(parts[4]) ?? 0
                }
            } else if let eq = line.firstIndex(of: "=") {
                let k = String(line[..<eq]).trimmingCharacters(in: .whitespaces)
                let v = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
                kv[k] = v
            }
        }

        let ip = kv["ip"] ?? ""
        guard !ip.isEmpty else {
            return TraceProbe(ok: false, ip: "", loc: "", colo: "", httpVersion: "", dnsSeconds: dns, connectSeconds: conn, tlsSeconds: tls, ttfbSeconds: ttfb, totalSeconds: total, errorMessage: "No IP parsed")
        }

        return TraceProbe(
            ok: true,
            ip: ip,
            loc: kv["loc"] ?? "",
            colo: kv["colo"] ?? "",
            httpVersion: kv["http"] ?? "",
            dnsSeconds: dns,
            connectSeconds: conn,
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
            return EndpointProbe(ok: false, httpCode: 0, tlsSeconds: 0, ttfbSeconds: 0, totalSeconds: 0, errorMessage: "Timeout or failed")
        }
        let httpCode = Int(parts[0]) ?? 0
        let tls = Double(parts[1]) ?? 0
        let ttfb = Double(parts[2]) ?? 0
        let total = Double(parts[3]) ?? 0
        return EndpointProbe(ok: httpCode > 0, httpCode: httpCode, tlsSeconds: tls, ttfbSeconds: ttfb, totalSeconds: total, errorMessage: httpCode > 0 ? nil : "No response")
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
            return OpenAIStatusProbe(ok: false, indicator: "unknown", description: "Unreachable")
        }
        let indicator = statusObj["indicator"] as? String ?? "unknown"
        let desc = statusObj["description"] as? String ?? "Unknown"
        return OpenAIStatusProbe(ok: true, indicator: indicator, description: desc)
    }
}

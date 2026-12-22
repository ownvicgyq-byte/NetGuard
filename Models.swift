import Foundation
import SwiftUI

enum RiskLevel: String, Sendable {
    case safe = "安全"
    case caution = "注意"
    case danger = "高危"

    func label(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .safe: return lang == .zh ? "安全" : "Safe"
        case .caution: return lang == .zh ? "注意" : "Caution"
        case .danger: return lang == .zh ? "高危" : "High Risk"
        }
    }

    var color: Color {
        switch self {
        case .safe: return Color(red: 0.20, green: 0.83, blue: 0.60)     // Refined Emerald #34D399
        case .caution: return Color(red: 0.98, green: 0.75, blue: 0.15)  // Refined Amber #FBBF24
        case .danger: return Color(red: 0.98, green: 0.44, blue: 0.52)   // Refined Coral #FB7185
        }
    }

    var menuEmoji: String {
        switch self {
        case .safe: return "🟢"
        case .caution: return "🟡"
        case .danger: return "🔴"
        }
    }

    func subtitle(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .safe:
            return lang == .zh
                ? "线路纯净稳定，可放心使用 ChatGPT / Codex"
                : "Clean & stable exit route for ChatGPT / Codex"
        case .caution:
            return lang == .zh
                ? "存在轻微波动或配置提示，建议留意"
                : "Minor latency or config notice — worth checking"
        case .danger:
            return lang == .zh
                ? "风控风险较高，建议暂停操作并检查节点"
                : "Elevated risk detected — inspect your proxy node"
        }
    }

    var subtitle: String { subtitle(.zh) }
}

enum IPNetworkCategory: String, Sendable {
    case residential = "住宅/家宽"
    case mobile = "移动蜂窝"
    case hosting = "商业机房"
    case proxy = "代理/机场段"
    case unknown = "属性未知"

    func badgeText(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .residential: return lang == .zh ? "家宽/ISP" : "Residential"
        case .mobile: return lang == .zh ? "蜂窝网络" : "Mobile"
        case .hosting: return lang == .zh ? "商业机房" : "Datacenter"
        case .proxy: return lang == .zh ? "高危代理" : "Proxy/VPN"
        case .unknown: return lang == .zh ? "属性未知" : "Unknown"
        }
    }

    var badgeText: String { badgeText(.zh) }

    var color: Color {
        switch self {
        case .residential, .mobile: return RiskLevel.safe.color
        case .hosting: return RiskLevel.caution.color
        case .proxy: return RiskLevel.danger.color
        case .unknown: return .gray
        }
    }
}

struct IPIntelligence: Sendable {
    let ok: Bool
    let ip: String
    let asn: String
    let asOrg: String
    let isp: String
    let city: String
    let region: String
    let countryCode: String
    let timezone: String
    let isHosting: Bool
    let isProxy: Bool
    let isMobile: Bool
    let category: IPNetworkCategory

    init(
        ok: Bool, ip: String, asn: String, asOrg: String, isp: String,
        city: String, region: String, countryCode: String,
        timezone: String = "",
        isHosting: Bool, isProxy: Bool, isMobile: Bool,
        category: IPNetworkCategory
    ) {
        self.ok = ok
        self.ip = ip
        self.asn = asn
        self.asOrg = asOrg
        self.isp = isp
        self.city = city
        self.region = region
        self.countryCode = countryCode
        self.timezone = timezone
        self.isHosting = isHosting
        self.isProxy = isProxy
        self.isMobile = isMobile
        self.category = category
    }

    func shortOrgLabel(_ lang: ResolvedLanguage = .zh) -> String {
        let base = !asOrg.isEmpty ? asOrg : isp
        if !asn.isEmpty && !base.isEmpty {
            return "\(asn) · \(base)"
        }
        if !base.isEmpty { return base }
        if !asn.isEmpty { return asn }
        return lang == .zh ? "未知运营商" : "Unknown ISP"
    }

    var shortOrgLabel: String { shortOrgLabel(.zh) }

    var locationLabel: String {
        let parts = [city, region].filter { !$0.isEmpty }
        return parts.joined(separator: ", ")
    }

    static let empty = IPIntelligence(
        ok: false, ip: "", asn: "", asOrg: "", isp: "",
        city: "", region: "", countryCode: "", timezone: "",
        isHosting: false, isProxy: false, isMobile: false,
        category: .unknown
    )
}

enum ProbeMode: String, Sendable {
    case full = "全量检测"
    case stealth = "静默巡检"

    func shortLabel(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .full: return lang == .zh ? "全量" : "Full"
        case .stealth: return lang == .zh ? "静默" : "Stealth"
        }
    }
}

struct RiskFinding: Identifiable, Sendable {
    let id = UUID()
    let level: RiskLevel
    let title: String
    let detail: String
}

struct LocalProxyState: Sendable {
    let httpEnabled: Bool
    let httpHost: String
    let httpPort: Int
    let socksEnabled: Bool
    let socksPort: Int
    let tunActive: Bool
    let tunInterface: String?

    var proxyAddress: String? {
        if httpEnabled && httpPort > 0 {
            return "http://\(httpHost.isEmpty ? "127.0.0.1" : httpHost):\(httpPort)"
        }
        if socksEnabled && socksPort > 0 {
            return "socks5h://127.0.0.1:\(socksPort)"
        }
        return nil
    }

    func modeLabel(_ lang: ResolvedLanguage = .zh) -> String {
        if tunActive && httpEnabled {
            return "TUN + \(httpPort)"
        } else if tunActive {
            return "TUN (\(tunInterface ?? "utun"))"
        } else if httpEnabled {
            return lang == .zh ? "系统代理 \(httpPort)" : "Sys Proxy \(httpPort)"
        } else if socksEnabled {
            return "SOCKS \(socksPort)"
        } else {
            return lang == .zh ? "直连 (无代理)" : "Direct (No Proxy)"
        }
    }

    var modeLabel: String { modeLabel(.zh) }
}

struct DNSHealthState: Sendable {
    let primaryServers: [String]
    let isFakeIP: Bool
    let hasDomesticDNS: Bool

    var primaryDisplay: String {
        primaryServers.first ?? "--"
    }

    func statusLabel(_ lang: ResolvedLanguage, tunActive: Bool) -> String {
        if isFakeIP {
            return lang == .zh ? "Fake-IP / 本地代理接管" : "Fake-IP / Local Proxy DNS"
        }
        if hasDomesticDNS {
            if tunActive {
                return lang == .zh ? "国内 DNS (TUN 已接管)" : "Domestic DNS (TUN Active)"
            }
            return lang == .zh ? "国内 DNS (未开 TUN 易泄露)" : "Domestic DNS (Leak Risk)"
        }
        if primaryServers.isEmpty {
            return lang == .zh ? "未检测到系统 DNS" : "No System DNS Detected"
        }
        return lang == .zh ? "标准 DNS (\(primaryDisplay))" : "Standard DNS (\(primaryDisplay))"
    }

    static let empty = DNSHealthState(primaryServers: [], isFakeIP: false, hasDomesticDNS: false)
}

struct EnvironmentConsistency: Sendable {
    let localTimezone: String
    let exitTimezone: String
    let timezoneOffsetDiffHours: Double?
    let localRegion: String
    let exitCountry: String
    let dnsHealth: DNSHealthState

    var isTimezoneMatched: Bool {
        guard let diff = timezoneOffsetDiffHours else { return true }
        return abs(diff) <= 1.0
    }

    static let empty = EnvironmentConsistency(
        localTimezone: TimeZone.current.identifier,
        exitTimezone: "",
        timezoneOffsetDiffHours: nil,
        localRegion: Locale.current.region?.identifier ?? "",
        exitCountry: "",
        dnsHealth: .empty
    )
}

struct ClashProxyInfo: Sendable {
    let connected: Bool
    let controllerLabel: String
    let mode: String
    let activeGroup: String
    let activeNode: String
    let nodeType: String
    let tunEnabled: Bool?
    let enhancedMode: String
    let errorMessage: String?

    var modeBadge: String {
        switch mode.lowercased() {
        case "rule": return "Rule"
        case "global": return "Global"
        case "direct": return "Direct"
        default: return mode.isEmpty ? "--" : mode.capitalized
        }
    }

    var shortNodeDisplay: String {
        if !activeNode.isEmpty { return activeNode }
        if !activeGroup.isEmpty { return activeGroup }
        return "--"
    }
}

enum UpdateCheckState: Equatable, Sendable {
    case idle
    case checking
    case upToDate(current: String)
    case updateAvailable(latest: String, url: String)
    case failed(String)
}

struct TraceProbe: Sendable {
    let ok: Bool
    let ip: String
    let loc: String
    let colo: String
    let httpVersion: String
    let dnsSeconds: Double
    let connectSeconds: Double
    let tlsSeconds: Double
    let ttfbSeconds: Double
    let totalSeconds: Double
    let errorMessage: String?

    init(
        ok: Bool, ip: String, loc: String, colo: String, httpVersion: String,
        dnsSeconds: Double = 0, connectSeconds: Double = 0,
        tlsSeconds: Double, ttfbSeconds: Double, totalSeconds: Double,
        errorMessage: String?
    ) {
        self.ok = ok
        self.ip = ip
        self.loc = loc
        self.colo = colo
        self.httpVersion = httpVersion
        self.dnsSeconds = dnsSeconds
        self.connectSeconds = connectSeconds
        self.tlsSeconds = tlsSeconds
        self.ttfbSeconds = ttfbSeconds
        self.totalSeconds = totalSeconds
        self.errorMessage = errorMessage
    }

    var isIPv6: Bool { ip.contains(":") }
    var isHETunnel: Bool { ip.lowercased().hasPrefix("2001:470:") }

    // Segmented stage durations in milliseconds
    var dnsMs: Double { max(0, dnsSeconds * 1000.0) }
    var tcpMs: Double {
        let raw = connectSeconds > 0 ? max(0, connectSeconds - dnsSeconds) : 0
        return raw * 1000.0
    }
    var tlsStageMs: Double {
        let base = connectSeconds > 0 ? connectSeconds : dnsSeconds
        return max(0, tlsSeconds - base) * 1000.0
    }
    var serverWaitMs: Double {
        return max(0, ttfbSeconds - tlsSeconds) * 1000.0
    }
}

struct EndpointProbe: Sendable {
    let ok: Bool
    let httpCode: Int
    let tlsSeconds: Double
    let ttfbSeconds: Double
    let totalSeconds: Double
    let errorMessage: String?
}

struct OpenAIStatusProbe: Sendable {
    let ok: Bool
    let indicator: String
    let description: String
}

struct LatencySample: Identifiable, Sendable {
    let id = UUID()
    let timestamp: Date
    let ttfbMs: Double
    let ok: Bool
}

struct ProbeLogEntry: Identifiable, Sendable {
    let id = UUID()
    let timestamp: Date
    let probeMode: ProbeMode
    let ip: String
    let loc: String
    let colo: String
    let isIPv6: Bool
    let ipCategory: IPNetworkCategory
    let asnLabel: String
    let chatgptTtfbMs: Double
    let wsTtfbMs: Double
    let proxyMode: String
    let riskScore: Int
    let riskLevel: RiskLevel
    let ok: Bool
    let summary: String
}

struct NetworkSnapshot: Sendable {
    let timestamp: Date
    let probeMode: ProbeMode
    let proxy: LocalProxyState
    let chatgptTrace: TraceProbe
    let generalTrace: TraceProbe
    let wsProbe: EndpointProbe
    let openaiStatus: OpenAIStatusProbe
    let ipIntel: IPIntelligence
    let consistency: EnvironmentConsistency
    let clashInfo: ClashProxyInfo?
    let riskScore: Int
    let riskLevel: RiskLevel
    let findings: [RiskFinding]
    let ipChangedFromBaseline: Bool
    let ipChangeCount: Int
}

// MARK: - Traffic Audit Models (v1.3)

enum TrafficEngineMode: String, Sendable {
    case clashProxyOnly
    case systemNettop
    case idle

    func label(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .clashProxyOnly: return lang == .zh ? "Clash 代理精算" : "Clash Proxy-Only"
        case .systemNettop: return lang == .zh ? "系统全机兜底 (nettop)" : "System Fallback (nettop)"
        case .idle: return lang == .zh ? "等待采样" : "Idle"
        }
    }

    func shortTag(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .clashProxyOnly: return lang == .zh ? "梯子" : "Proxy"
        case .systemNettop: return lang == .zh ? "全机" : "Sys"
        case .idle: return "--"
        }
    }
}

struct TrafficDomainRecord: Identifiable, Sendable {
    let id: String
    let host: String
    let uploadBytes: Int64
    let downloadBytes: Int64
    let lastRule: String
    let lastChain: String
    let activeCount: Int

    var totalBytes: Int64 { uploadBytes + downloadBytes }
}

struct TrafficAppRecord: Identifiable, Sendable {
    let id: String
    let processName: String
    let processPath: String
    let uploadBytes: Int64
    let downloadBytes: Int64
    let uploadRateBps: Double
    let downloadRateBps: Double
    let activeConnections: Int
    let topDomains: [TrafficDomainRecord]
    let topRule: String

    var totalBytes: Int64 { uploadBytes + downloadBytes }
    var totalRateBps: Double { uploadRateBps + downloadRateBps }
}

struct TrafficSnapshot: Sendable {
    let timestamp: Date
    let engineMode: TrafficEngineMode
    let sessionProxyUploadBytes: Int64
    let sessionProxyDownloadBytes: Int64
    let sessionDirectBytes: Int64
    let uploadRateBps: Double
    let downloadRateBps: Double
    let activeProxyConnections: Int
    let apps: [TrafficAppRecord]
    let note: String?

    var sessionProxyTotalBytes: Int64 { sessionProxyUploadBytes + sessionProxyDownloadBytes }
    var totalRateBps: Double { uploadRateBps + downloadRateBps }
}

func ngFormatBytes(_ bytes: Int64) -> String {
    let v = Double(max(0, bytes))
    if v < 1024 { return "\(max(0, bytes)) B" }
    if v < 1024 * 1024 { return String(format: "%.1f KB", v / 1024.0) }
    if v < 1024 * 1024 * 1024 { return String(format: "%.1f MB", v / (1024.0 * 1024.0)) }
    return String(format: "%.2f GB", v / (1024.0 * 1024.0 * 1024.0))
}

func ngFormatRate(_ bps: Double) -> String {
    let v = max(0, bps)
    if v < 1024 { return String(format: "%.0f B/s", v) }
    if v < 1024 * 1024 { return String(format: "%.1f KB/s", v / 1024.0) }
    return String(format: "%.2f MB/s", v / (1024.0 * 1024.0))
}

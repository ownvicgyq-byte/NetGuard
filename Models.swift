import Foundation
import SwiftUI

enum RiskLevel: String, Sendable {
    case safe = "安全"
    case caution = "注意"
    case danger = "高危"

    var color: Color {
        switch self {
        case .safe: return Color(red: 0.18, green: 0.82, blue: 0.45)
        case .caution: return Color(red: 0.98, green: 0.72, blue: 0.18)
        case .danger: return Color(red: 0.96, green: 0.28, blue: 0.32)
        }
    }

    var menuEmoji: String {
        switch self {
        case .safe: return "🟢"
        case .caution: return "🟡"
        case .danger: return "🔴"
        }
    }

    var subtitle: String {
        switch self {
        case .safe: return "线路纯净稳定，可放心使用 ChatGPT / Codex"
        case .caution: return "存在轻微波动或配置提示，建议留意"
        case .danger: return "风控风险较高，建议暂停操作并检查节点"
        }
    }
}

enum IPNetworkCategory: String, Sendable {
    case residential = "住宅/家宽"
    case mobile = "移动蜂窝"
    case hosting = "商业机房"
    case proxy = "代理/机场段"
    case unknown = "属性未知"

    var badgeText: String {
        switch self {
        case .residential: return "家宽/ISP"
        case .mobile: return "蜂窝网络"
        case .hosting: return "商业机房"
        case .proxy: return "高危代理"
        case .unknown: return "属性未知"
        }
    }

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
    let asn: String        // e.g. "AS7922"
    let asOrg: String      // e.g. "Comcast Cable Communications, LLC"
    let isp: String
    let city: String
    let region: String
    let countryCode: String
    let isHosting: Bool
    let isProxy: Bool
    let isMobile: Bool
    let category: IPNetworkCategory

    var shortOrgLabel: String {
        let base = !asOrg.isEmpty ? asOrg : isp
        if !asn.isEmpty && !base.isEmpty {
            return "\(asn) · \(base)"
        }
        if !base.isEmpty { return base }
        if !asn.isEmpty { return asn }
        return "未知运营商"
    }

    var locationLabel: String {
        let parts = [city, region].filter { !$0.isEmpty }
        return parts.joined(separator: ", ")
    }

    static let empty = IPIntelligence(
        ok: false, ip: "", asn: "", asOrg: "", isp: "",
        city: "", region: "", countryCode: "",
        isHosting: false, isProxy: false, isMobile: false,
        category: .unknown
    )
}

enum ProbeMode: String, Sendable {
    case full = "全量检测"
    case stealth = "静默巡检"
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

    var modeLabel: String {
        if tunActive && httpEnabled {
            return "TUN + \(httpPort)"
        } else if tunActive {
            return "TUN (\(tunInterface ?? "utun"))"
        } else if httpEnabled {
            return "系统代理 \(httpPort)"
        } else if socksEnabled {
            return "SOCKS \(socksPort)"
        } else {
            return "直连 (无代理)"
        }
    }
}

struct TraceProbe: Sendable {
    let ok: Bool
    let ip: String
    let loc: String
    let colo: String
    let httpVersion: String
    let tlsSeconds: Double
    let ttfbSeconds: Double
    let totalSeconds: Double
    let errorMessage: String?

    var isIPv6: Bool { ip.contains(":") }
    var isHETunnel: Bool { ip.lowercased().hasPrefix("2001:470:") }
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
    let riskScore: Int
    let riskLevel: RiskLevel
    let findings: [RiskFinding]
    let ipChangedFromBaseline: Bool
    let ipChangeCount: Int
}

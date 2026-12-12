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
    let ip: String
    let loc: String
    let colo: String
    let isIPv6: Bool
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
    let proxy: LocalProxyState
    let chatgptTrace: TraceProbe
    let generalTrace: TraceProbe
    let wsProbe: EndpointProbe
    let openaiStatus: OpenAIStatusProbe
    let riskScore: Int
    let riskLevel: RiskLevel
    let findings: [RiskFinding]
    let ipChangedFromBaseline: Bool
    let ipChangeCount: Int
}

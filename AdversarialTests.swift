import Foundation

@main
struct AdversarialTestRunner {
    static func main() {
        let goodProxy = LocalProxyState(httpEnabled: true, httpHost: "127.0.0.1", httpPort: 7897, socksEnabled: true, socksPort: 7897, tunActive: true, tunInterface: "utun6")
        let noTunProxy = LocalProxyState(httpEnabled: true, httpHost: "127.0.0.1", httpPort: 7890, socksEnabled: true, socksPort: 7890, tunActive: false, tunInterface: nil)
        let directProxy = LocalProxyState(httpEnabled: false, httpHost: "", httpPort: 0, socksEnabled: false, socksPort: 0, tunActive: false, tunInterface: nil)

        let goodUS = TraceProbe(ok: true, ip: "198.51.100.10", loc: "US", colo: "EWR", httpVersion: "http/2", tlsSeconds: 0.55, ttfbSeconds: 0.75, totalSeconds: 0.76, errorMessage: nil)
        let goodWS = EndpointProbe(ok: true, httpCode: 404, tlsSeconds: 0.65, ttfbSeconds: 0.90, totalSeconds: 0.91, errorMessage: nil)
        let goodStatus = OpenAIStatusProbe(ok: true, indicator: "none", description: "All Systems Operational")

        struct Case {
            let name: String
            let proxy: LocalProxyState
            let cg: TraceProbe
            let gen: TraceProbe
            let ws: EndpointProbe
            let status: OpenAIStatusProbe
            let baseIP: String
            let baseLoc: String
            let changes: Int
            let crossJump: Bool
            let expectLevel: RiskLevel
        }

        let cases: [Case] = [
            Case(
                name: "1. 健康基线 (TUN + 固定美国IPv4 + 0.75s)",
                proxy: goodProxy, cg: goodUS, gen: goodUS, ws: goodWS, status: goodStatus,
                baseIP: "198.51.100.10", baseLoc: "US", changes: 0, crossJump: false, expectLevel: .safe
            ),
            Case(
                name: "2. 仅系统代理无TUN (eztz场景)",
                proxy: noTunProxy, cg: goodUS, gen: goodUS, ws: goodWS, status: goodStatus,
                baseIP: "198.51.100.10", baseLoc: "US", changes: 0, crossJump: false, expectLevel: .safe
            ),
            Case(
                name: "3. 未开代理直连中国大陆 (CN)",
                proxy: directProxy,
                cg: TraceProbe(ok: true, ip: "114.80.1.1", loc: "CN", colo: "SHA", httpVersion: "http/2", tlsSeconds: 0.1, ttfbSeconds: 0.15, totalSeconds: 0.16, errorMessage: nil),
                gen: TraceProbe(ok: true, ip: "114.80.1.1", loc: "CN", colo: "SHA", httpVersion: "http/2", tlsSeconds: 0.1, ttfbSeconds: 0.15, totalSeconds: 0.16, errorMessage: nil),
                ws: EndpointProbe(ok: false, httpCode: 0, tlsSeconds: 0, ttfbSeconds: 0, totalSeconds: 0, errorMessage: "连接超时"),
                status: goodStatus, baseIP: "198.51.100.10", baseLoc: "US", changes: 1, crossJump: true, expectLevel: .danger
            ),
            Case(
                name: "4. 老机场 HE 免费 IPv6 隧道 (2001:470::) + 分流劫持",
                proxy: goodProxy,
                cg: TraceProbe(ok: true, ip: "2001:470:bbd6:6e20:5175:5892:ee71:185e", loc: "US", colo: "DFW", httpVersion: "http/2", tlsSeconds: 1.2, ttfbSeconds: 1.89, totalSeconds: 1.9, errorMessage: nil),
                gen: TraceProbe(ok: true, ip: "203.0.113.10", loc: "US", colo: "SJC", httpVersion: "http/2", tlsSeconds: 0.8, ttfbSeconds: 1.2, totalSeconds: 1.2, errorMessage: nil),
                ws: goodWS, status: goodStatus,
                baseIP: "198.51.100.10", baseLoc: "US", changes: 2, crossJump: false, expectLevel: .danger
            ),
            Case(
                name: "5. 台湾节点被劫持到新加坡随机 IPv6 (2a13:edc0::)",
                proxy: goodProxy,
                cg: TraceProbe(ok: true, ip: "2a13:edc0:26:cac9:11c2:b1a6:c400:b7d6", loc: "SG", colo: "SIN", httpVersion: "http/2", tlsSeconds: 2.4, ttfbSeconds: 2.67, totalSeconds: 2.68, errorMessage: nil),
                gen: TraceProbe(ok: true, ip: "203.0.113.20", loc: "TW", colo: "TPE", httpVersion: "http/2", tlsSeconds: 0.4, ttfbSeconds: 0.6, totalSeconds: 0.6, errorMessage: nil),
                ws: goodWS, status: goodStatus,
                baseIP: "198.51.100.10", baseLoc: "US", changes: 3, crossJump: true, expectLevel: .danger
            ),
            Case(
                name: "6. Clash DNS 5秒超时卡顿 (TTFB 6.38s + WS 6.18s)",
                proxy: goodProxy,
                cg: TraceProbe(ok: true, ip: "198.51.100.10", loc: "US", colo: "EWR", httpVersion: "http/2", tlsSeconds: 6.11, ttfbSeconds: 6.38, totalSeconds: 6.38, errorMessage: nil),
                gen: goodUS,
                ws: EndpointProbe(ok: true, httpCode: 404, tlsSeconds: 5.9, ttfbSeconds: 6.18, totalSeconds: 6.18, errorMessage: nil),
                status: goodStatus, baseIP: "198.51.100.10", baseLoc: "US", changes: 0, crossJump: false, expectLevel: .caution
            ),
            Case(
                name: "7. 节点断连 / ChatGPT 彻底超时",
                proxy: goodProxy,
                cg: TraceProbe(ok: false, ip: "", loc: "", colo: "", httpVersion: "", tlsSeconds: 0, ttfbSeconds: 0, totalSeconds: 0, errorMessage: "连接超时 (>7s)"),
                gen: goodUS,
                ws: EndpointProbe(ok: false, httpCode: 0, tlsSeconds: 0, ttfbSeconds: 0, totalSeconds: 0, errorMessage: "连接超时"),
                status: goodStatus, baseIP: "198.51.100.10", baseLoc: "US", changes: 0, crossJump: false, expectLevel: .danger
            ),
            Case(
                name: "8. 同国静默换 IP (偏离基准 IP)",
                proxy: goodProxy,
                cg: TraceProbe(ok: true, ip: "198.51.100.200", loc: "US", colo: "EWR", httpVersion: "http/2", tlsSeconds: 0.5, ttfbSeconds: 0.7, totalSeconds: 0.7, errorMessage: nil),
                gen: TraceProbe(ok: true, ip: "198.51.100.200", loc: "US", colo: "EWR", httpVersion: "http/2", tlsSeconds: 0.5, ttfbSeconds: 0.7, totalSeconds: 0.7, errorMessage: nil),
                ws: goodWS, status: goodStatus,
                baseIP: "198.51.100.10", baseLoc: "US", changes: 1, crossJump: false, expectLevel: .caution
            ),
            Case(
                name: "9. 出口误切香港 (HK 不支持地区)",
                proxy: goodProxy,
                cg: TraceProbe(ok: true, ip: "45.120.1.10", loc: "HK", colo: "HKG", httpVersion: "http/2", tlsSeconds: 0.2, ttfbSeconds: 0.3, totalSeconds: 0.3, errorMessage: nil),
                gen: TraceProbe(ok: true, ip: "45.120.1.10", loc: "HK", colo: "HKG", httpVersion: "http/2", tlsSeconds: 0.2, ttfbSeconds: 0.3, totalSeconds: 0.3, errorMessage: nil),
                ws: goodWS, status: goodStatus,
                baseIP: "198.51.100.10", baseLoc: "US", changes: 1, crossJump: true, expectLevel: .danger
            ),
        ]

        var passed = 0
        for c in cases {
            let (score, level, findings, _) = NetworkMonitor.evaluateRisk(
                proxy: c.proxy, chatgpt: c.cg, general: c.gen, ws: c.ws, status: c.status,
                baselineIP: c.baseIP, baselineLoc: c.baseLoc, ipChangeCount: c.changes, crossCountryJump: c.crossJump
            )
            let ok = (level == c.expectLevel)
            if ok { passed += 1 }
            let titles = findings.map { $0.title }.joined(separator: " | ")
            print("\(ok ? "PASS" : "FAIL") | \(c.name) => \(level.menuEmoji) \(level.rawValue) (\(score)分) | \(titles)")
        }
        print("\nSUMMARY: \(passed)/\(cases.count) passed")
    }
}

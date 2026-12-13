import Foundation

@main
struct AdversarialTestRunner {
    static func main() {
        let goodProxy = LocalProxyState(httpEnabled: true, httpHost: "127.0.0.1", httpPort: 7897, socksEnabled: true, socksPort: 7897, tunActive: true, tunInterface: "utun6")
        let noTunProxy = LocalProxyState(httpEnabled: true, httpHost: "127.0.0.1", httpPort: 7890, socksEnabled: true, socksPort: 7890, tunActive: false, tunInterface: nil)
        let directProxy = LocalProxyState(httpEnabled: false, httpHost: "", httpPort: 0, socksEnabled: false, socksPort: 0, tunActive: false, tunInterface: nil)

        let goodUS = TraceProbe(ok: true, ip: "198.51.100.10", loc: "US", colo: "EWR", httpVersion: "http/2", dnsSeconds: 0.04, connectSeconds: 0.20, tlsSeconds: 0.55, ttfbSeconds: 0.75, totalSeconds: 0.76, errorMessage: nil)
        let goodWS = EndpointProbe(ok: true, httpCode: 404, tlsSeconds: 0.65, ttfbSeconds: 0.90, totalSeconds: 0.91, errorMessage: nil)
        let goodStatus = OpenAIStatusProbe(ok: true, indicator: "none", description: "All Systems Operational")

        let cleanDNS = DNSHealthState(primaryServers: ["198.18.0.2"], isFakeIP: true, hasDomesticDNS: false)
        let domesticDNS = DNSHealthState(primaryServers: ["114.114.114.114"], isFakeIP: false, hasDomesticDNS: true)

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
            let intel: IPIntelligence
            let dns: DNSHealthState
            let mode: ProbeMode
            let lang: ResolvedLanguage
            let expectLevel: RiskLevel
            let mustContain: String?
        }

        let residentialUS = IPIntelligence(ok: true, ip: "198.51.100.10", asn: "AS7922", asOrg: "Comcast Cable Communications", isp: "Comcast", city: "Houston", region: "Texas", countryCode: "US", timezone: "America/Chicago", isHosting: false, isProxy: false, isMobile: false, category: .residential)
        let hostingVPS = IPIntelligence(ok: true, ip: "203.0.113.10", asn: "AS63949", asOrg: "Akamai Connected Cloud", isp: "Linode", city: "Singapore", region: "SG", countryCode: "SG", timezone: "Asia/Singapore", isHosting: true, isProxy: false, isMobile: false, category: .hosting)
        let proxyAirport = IPIntelligence(ok: true, ip: "203.0.113.55", asn: "AS216245", asOrg: "Cyberjet Pte. Ltd.", isp: "Cyberjet", city: "Singapore", region: "SG", countryCode: "SG", timezone: "Asia/Singapore", isHosting: true, isProxy: true, isMobile: false, category: .proxy)

        let cases: [Case] = [
            Case(
                name: "1. 健康基线 (TUN + 固定美国住宅IPv4 + 0.75s)",
                proxy: goodProxy, cg: goodUS, gen: goodUS, ws: goodWS, status: goodStatus,
                baseIP: "198.51.100.10", baseLoc: "US", changes: 0, crossJump: false, intel: residentialUS, dns: cleanDNS, mode: .full, lang: .zh, expectLevel: .safe, mustContain: nil
            ),
            Case(
                name: "2. 仅系统代理无TUN",
                proxy: noTunProxy, cg: goodUS, gen: goodUS, ws: goodWS, status: goodStatus,
                baseIP: "198.51.100.10", baseLoc: "US", changes: 0, crossJump: false, intel: residentialUS, dns: cleanDNS, mode: .full, lang: .zh, expectLevel: .safe, mustContain: nil
            ),
            Case(
                name: "3. 未开代理直连中国大陆 (CN)",
                proxy: directProxy,
                cg: TraceProbe(ok: true, ip: "114.80.1.1", loc: "CN", colo: "SHA", httpVersion: "http/2", tlsSeconds: 0.1, ttfbSeconds: 0.15, totalSeconds: 0.16, errorMessage: nil),
                gen: TraceProbe(ok: true, ip: "114.80.1.1", loc: "CN", colo: "SHA", httpVersion: "http/2", tlsSeconds: 0.1, ttfbSeconds: 0.15, totalSeconds: 0.16, errorMessage: nil),
                ws: EndpointProbe(ok: false, httpCode: 0, tlsSeconds: 0, ttfbSeconds: 0, totalSeconds: 0, errorMessage: "连接超时"),
                status: goodStatus, baseIP: "198.51.100.10", baseLoc: "US", changes: 1, crossJump: true, intel: .empty, dns: domesticDNS, mode: .full, lang: .zh, expectLevel: .danger, mustContain: nil
            ),
            Case(
                name: "4. 老机场 HE 免费 IPv6 隧道 (2001:470::) + 分流劫持",
                proxy: goodProxy,
                cg: TraceProbe(ok: true, ip: "2001:470:bbd6:6e20:5175:5892:ee71:185e", loc: "US", colo: "DFW", httpVersion: "http/2", tlsSeconds: 1.2, ttfbSeconds: 1.89, totalSeconds: 1.9, errorMessage: nil),
                gen: TraceProbe(ok: true, ip: "203.0.113.10", loc: "US", colo: "SJC", httpVersion: "http/2", tlsSeconds: 0.8, ttfbSeconds: 1.2, totalSeconds: 1.2, errorMessage: nil),
                ws: goodWS, status: goodStatus,
                baseIP: "198.51.100.10", baseLoc: "US", changes: 2, crossJump: false, intel: proxyAirport, dns: cleanDNS, mode: .full, lang: .zh, expectLevel: .danger, mustContain: nil
            ),
            Case(
                name: "5. 台湾节点被劫持到新加坡随机 IPv6 (2a13:edc0::)",
                proxy: goodProxy,
                cg: TraceProbe(ok: true, ip: "2a13:edc0:26:cac9:11c2:b1a6:c400:b7d6", loc: "SG", colo: "SIN", httpVersion: "http/2", tlsSeconds: 2.4, ttfbSeconds: 2.67, totalSeconds: 2.68, errorMessage: nil),
                gen: TraceProbe(ok: true, ip: "203.0.113.20", loc: "TW", colo: "TPE", httpVersion: "http/2", tlsSeconds: 0.4, ttfbSeconds: 0.6, totalSeconds: 0.6, errorMessage: nil),
                ws: goodWS, status: goodStatus,
                baseIP: "198.51.100.10", baseLoc: "US", changes: 3, crossJump: true, intel: proxyAirport, dns: cleanDNS, mode: .full, lang: .zh, expectLevel: .danger, mustContain: nil
            ),
            Case(
                name: "6. Clash DNS 5秒超时卡顿 (DNS 5.05s + TTFB 6.38s)",
                proxy: goodProxy,
                cg: TraceProbe(ok: true, ip: "198.51.100.10", loc: "US", colo: "EWR", httpVersion: "http/2", dnsSeconds: 5.05, connectSeconds: 5.4, tlsSeconds: 6.11, ttfbSeconds: 6.38, totalSeconds: 6.38, errorMessage: nil),
                gen: goodUS,
                ws: EndpointProbe(ok: true, httpCode: 404, tlsSeconds: 5.9, ttfbSeconds: 6.18, totalSeconds: 6.18, errorMessage: nil),
                status: goodStatus, baseIP: "198.51.100.10", baseLoc: "US", changes: 0, crossJump: false, intel: residentialUS, dns: cleanDNS, mode: .full, lang: .zh, expectLevel: .danger, mustContain: "DNS 解析严重缓慢"
            ),
            Case(
                name: "7. 节点断连 / ChatGPT 彻底超时",
                proxy: goodProxy,
                cg: TraceProbe(ok: false, ip: "", loc: "", colo: "", httpVersion: "", tlsSeconds: 0, ttfbSeconds: 0, totalSeconds: 0, errorMessage: "Timeout (>7s)"),
                gen: goodUS,
                ws: EndpointProbe(ok: false, httpCode: 0, tlsSeconds: 0, ttfbSeconds: 0, totalSeconds: 0, errorMessage: "Timeout"),
                status: goodStatus, baseIP: "198.51.100.10", baseLoc: "US", changes: 0, crossJump: false, intel: .empty, dns: cleanDNS, mode: .full, lang: .zh, expectLevel: .danger, mustContain: nil
            ),
            Case(
                name: "8. 同国静默换 IP (偏离基准 IP)",
                proxy: goodProxy,
                cg: TraceProbe(ok: true, ip: "198.51.100.200", loc: "US", colo: "EWR", httpVersion: "http/2", tlsSeconds: 0.5, ttfbSeconds: 0.7, totalSeconds: 0.7, errorMessage: nil),
                gen: TraceProbe(ok: true, ip: "198.51.100.200", loc: "US", colo: "EWR", httpVersion: "http/2", tlsSeconds: 0.5, ttfbSeconds: 0.7, totalSeconds: 0.7, errorMessage: nil),
                ws: goodWS, status: goodStatus,
                baseIP: "198.51.100.10", baseLoc: "US", changes: 1, crossJump: false, intel: residentialUS, dns: cleanDNS, mode: .full, lang: .zh, expectLevel: .caution, mustContain: nil
            ),
            Case(
                name: "9. 出口误切香港 (HK 不支持地区)",
                proxy: goodProxy,
                cg: TraceProbe(ok: true, ip: "45.120.1.10", loc: "HK", colo: "HKG", httpVersion: "http/2", tlsSeconds: 0.2, ttfbSeconds: 0.3, totalSeconds: 0.3, errorMessage: nil),
                gen: TraceProbe(ok: true, ip: "45.120.1.10", loc: "HK", colo: "HKG", httpVersion: "http/2", tlsSeconds: 0.2, ttfbSeconds: 0.3, totalSeconds: 0.3, errorMessage: nil),
                ws: goodWS, status: goodStatus,
                baseIP: "198.51.100.10", baseLoc: "US", changes: 1, crossJump: true, intel: hostingVPS, dns: cleanDNS, mode: .full, lang: .zh, expectLevel: .danger, mustContain: nil
            ),
            Case(
                name: "10. 商业机房 VPS (Linode) + 高延迟",
                proxy: goodProxy,
                cg: TraceProbe(ok: true, ip: "203.0.113.10", loc: "SG", colo: "SIN", httpVersion: "http/2", tlsSeconds: 1.5, ttfbSeconds: 2.0, totalSeconds: 2.0, errorMessage: nil),
                gen: TraceProbe(ok: true, ip: "203.0.113.10", loc: "SG", colo: "SIN", httpVersion: "http/2", tlsSeconds: 1.5, ttfbSeconds: 2.0, totalSeconds: 2.0, errorMessage: nil),
                ws: goodWS, status: goodStatus,
                baseIP: "203.0.113.10", baseLoc: "SG", changes: 0, crossJump: false, intel: hostingVPS, dns: cleanDNS, mode: .full, lang: .zh, expectLevel: .caution, mustContain: nil
            ),
            Case(
                name: "11. 隐蔽静默巡检模式 (零 OpenAI 触达 + 住宅家宽)",
                proxy: goodProxy, cg: goodUS, gen: goodUS,
                ws: EndpointProbe(ok: false, httpCode: 0, tlsSeconds: 0, ttfbSeconds: 0, totalSeconds: 0, errorMessage: nil),
                status: OpenAIStatusProbe(ok: false, indicator: "stealth", description: "Skipped"),
                baseIP: "198.51.100.10", baseLoc: "US", changes: 0, crossJump: false, intel: residentialUS, dns: cleanDNS, mode: .stealth, lang: .zh, expectLevel: .safe, mustContain: nil
            ),
            Case(
                name: "12. 仅系统代理 + 国内系统 DNS (114.114.114.114) 泄露提示",
                proxy: noTunProxy, cg: goodUS, gen: goodUS, ws: goodWS, status: goodStatus,
                baseIP: "198.51.100.10", baseLoc: "US", changes: 0, crossJump: false, intel: residentialUS, dns: domesticDNS, mode: .full, lang: .zh, expectLevel: .safe, mustContain: "系统 DNS 指向国内节点"
            ),
            Case(
                name: "13. English UI Localization Output (Datacenter VPS)",
                proxy: goodProxy,
                cg: TraceProbe(ok: true, ip: "203.0.113.10", loc: "SG", colo: "SIN", httpVersion: "http/2", dnsSeconds: 0.05, connectSeconds: 0.2, tlsSeconds: 1.5, ttfbSeconds: 2.0, totalSeconds: 2.0, errorMessage: nil),
                gen: TraceProbe(ok: true, ip: "203.0.113.10", loc: "SG", colo: "SIN", httpVersion: "http/2", tlsSeconds: 1.5, ttfbSeconds: 2.0, totalSeconds: 2.0, errorMessage: nil),
                ws: goodWS, status: goodStatus,
                baseIP: "203.0.113.10", baseLoc: "SG", changes: 0, crossJump: false, intel: hostingVPS, dns: cleanDNS, mode: .full, lang: .en, expectLevel: .caution, mustContain: "Datacenter / VPS IP"
            ),
        ]

        var passed = 0
        var total = cases.count

        for c in cases {
            let (score, level, findings, _) = NetworkMonitor.evaluateRisk(
                probeMode: c.mode,
                proxy: c.proxy, chatgpt: c.cg, general: c.gen, ws: c.ws, status: c.status,
                ipIntel: c.intel, dnsHealth: c.dns,
                baselineIP: c.baseIP, baselineLoc: c.baseLoc, ipChangeCount: c.changes, crossCountryJump: c.crossJump,
                lang: c.lang
            )
            let titles = findings.map { $0.title }.joined(separator: " | ")
            let textMatch = c.mustContain.map { titles.contains($0) } ?? true
            let ok = (level == c.expectLevel) && textMatch
            if ok { passed += 1 }
            print("\(ok ? "PASS" : "FAIL") | \(c.name) => \(level.menuEmoji) \(level.label(c.lang)) (\(score)) | \(titles)")
        }

        // Case 14: Semantic Version Comparison
        total += 1
        let semverOK = NetworkMonitor.isNewerVersion(latest: "v1.2.0", current: "1.1.0")
            && !NetworkMonitor.isNewerVersion(latest: "v1.2.0", current: "1.2.0")
            && !NetworkMonitor.isNewerVersion(latest: "v1.1.9", current: "1.2.0")
            && NetworkMonitor.isNewerVersion(latest: "v2.0.0", current: "1.9.9")
        if semverOK { passed += 1 }
        print("\(semverOK ? "PASS" : "FAIL") | 14. SemVer 更新版本比对 (v1.2.0 > 1.1.0, v1.2.0 == 1.2.0)")

        // Case 15: Clash Recursive Proxy Chain Resolution
        total += 1
        let mockProxies: [String: Any] = [
            "OpenAI": ["type": "Selector", "now": "US-Auto"],
            "US-Auto": ["type": "URLTest", "now": "US-Residential-01"],
            "US-Residential-01": ["type": "VLESS"],
            "GLOBAL": ["type": "Selector", "now": "OpenAI"]
        ]
        let resolved = NetworkMonitor.resolveClashActiveNode(proxies: mockProxies, mode: "rule")
        let clashOK = resolved.group == "OpenAI" && resolved.node == "US-Residential-01" && resolved.nodeType == "VLESS"
        if clashOK { passed += 1 }
        print("\(clashOK ? "PASS" : "FAIL") | 15. Clash 代理链递归解析 (OpenAI -> US-Auto -> US-Residential-01 [VLESS]) => \(resolved.group) -> \(resolved.node) [\(resolved.nodeType)]")

        // Case 16: Clash /connections JSON Parsing & DIRECT Exclusion
        total += 1
        let mockConnJSON = """
        {
          "connections": [
            {"id":"c1","upload":1000,"download":50000,"chains":["US-Residential-01","OpenAI"],"rule":"DOMAIN-SUFFIX","rulePayload":"chatgpt.com","metadata":{"process":"ChatGPT","processPath":"/Applications/ChatGPT.app","host":"chatgpt.com"}},
            {"id":"c2","upload":2000,"download":800000,"chains":["DIRECT","国内直连"],"rule":"GEOIP","rulePayload":"CN","metadata":{"process":"WeChat","processPath":"/Applications/WeChat.app","host":"weixin.qq.com"}},
            {"id":"c3","upload":500,"download":120000,"chains":["US-Residential-01","PROXY"],"rule":"MATCH","rulePayload":"","metadata":{"process":"nsurlsessiond","processPath":"","host":"cvws.icloud-content.com"}}
          ]
        }
        """
        let acc = TrafficAccumulator()
        let t0 = Date()
        let parsedConns = TrafficAccumulator.parseClashConnectionsJSON(mockConnJSON) ?? []
        let s1 = acc.ingestClashConnections(parsedConns, now: t0, lang: .zh)
        let c16OK = parsedConns.count == 3
            && s1.sessionProxyTotalBytes == (1000 + 50000 + 500 + 120000)
            && s1.sessionDirectBytes == (2000 + 800000)
            && s1.apps.count == 2
            && s1.apps.first?.processName == "nsurlsessiond"
        if c16OK { passed += 1 }
        print("\(c16OK ? "PASS" : "FAIL") | 16. Clash /connections 代理精算与 DIRECT 剔除 => 梯子 \(ngFormatBytes(s1.sessionProxyTotalBytes)) | 已剔除 DIRECT \(ngFormatBytes(s1.sessionDirectBytes))")

        // Case 17: Multi-Tick Delta Accumulation Across Closed Connections (No Double-Count / No Lost Bytes)
        total += 1
        let tick2Conns = [
            // c1 stayed open and grew by +500 up, +10000 down; c3 closed (should keep its 120500 bytes!)
            ClashConnectionSample(id: "c1", upload: 1500, download: 60000, chains: ["US-Residential-01"], rule: "DOMAIN-SUFFIX(chatgpt.com)", processName: "ChatGPT", processPath: "", host: "chatgpt.com")
        ]
        let s2 = acc.ingestClashConnections(tick2Conns, now: t0.addingTimeInterval(2.0), lang: .zh)
        let c17OK = s2.sessionProxyTotalBytes == (1500 + 60000 + 500 + 120000)
            && s2.apps.count == 2
            && abs(s2.downloadRateBps - 5000.0) < 1.0
        if c17OK { passed += 1 }
        print("\(c17OK ? "PASS" : "FAIL") | 17. 多周期连接差值累计与短连接防漏算 => 累计 \(s2.sessionProxyTotalBytes) B, 速率 \(ngFormatRate(s2.downloadRateBps))")

        // Case 18: macOS nettop CSV Parsing & Multi-PID Delta Aggregation
        total += 1
        let netAcc = TrafficAccumulator()
        let csv1 = ",bytes_in,bytes_out,\nChrome.100,500000,10000,\nChrome.101,300000,5000,\nWeChat.200,100000,2000,\n"
        let csv2 = ",bytes_in,bytes_out,\nChrome.100,650000,15000,\nChrome.101,350000,5000,\nWeChat.200,100000,2000,\n"
        _ = netAcc.ingestNettopSamples(TrafficAccumulator.parseNettopCSV(csv1), now: t0, lang: .zh)
        let ns2 = netAcc.ingestNettopSamples(TrafficAccumulator.parseNettopCSV(csv2), now: t0.addingTimeInterval(2.0), lang: .zh)
        let c18OK = ns2.engineMode == .systemNettop
            && ns2.apps.count == 1
            && ns2.apps.first?.processName == "Chrome"
            && ns2.apps.first?.downloadBytes == 200_000
            && ns2.apps.first?.uploadBytes == 5_000
        if c18OK { passed += 1 }
        print("\(c18OK ? "PASS" : "FAIL") | 18. macOS nettop CSV 解析与多 PID 增量聚合 => \(ns2.apps.first?.processName ?? "none") ↓\(ns2.apps.first?.downloadBytes ?? 0) B")

        // Case 19: Clash DIRECT Rule Generator
        total += 1
        let r1 = TrafficAccumulator.makeDirectProcessRule(processName: "nsurlsessiond")
        let r2 = TrafficAccumulator.makeDirectDomainRule(host: "cvws.icloud-content.com")
        let r3 = TrafficAccumulator.makeDirectDomainRule(host: "1.2.3.4")
        let r4 = TrafficAccumulator.makeDirectDomainRule(host: "2001:db8::1")
        let c19OK = r1 == "- PROCESS-NAME,nsurlsessiond,DIRECT"
            && r2 == "- DOMAIN-SUFFIX,icloud-content.com,DIRECT"
            && r3 == "- IP-CIDR,1.2.3.4/32,DIRECT,no-resolve"
            && r4 == "- IP-CIDR6,2001:db8::1/128,DIRECT,no-resolve"
        if c19OK { passed += 1 }
        print("\(c19OK ? "PASS" : "FAIL") | 19. Clash DIRECT 规则生成器 => \(r1) | \(r2)")

        print("\nSUMMARY: \(passed)/\(total) passed")
        if passed != total {
            exit(1)
        }
    }
}

using NetGuard.Core;

var goodProxy = new LocalProxyState(true, "127.0.0.1", 7897, true, 7897, true, "Meta");
var noTunProxy = new LocalProxyState(true, "127.0.0.1", 7890, true, 7890, false, null);
var directProxy = new LocalProxyState(false, "", 0, false, 0, false, null);

var goodUS = new TraceProbe(true, "198.51.100.10", "US", "EWR", "http/2", 0.04, 0.20, 0.55, 0.75, 0.76, null);
var goodWS = new EndpointProbe(true, 404, 0.65, 0.90, 0.91, null);
var goodStatus = new OpenAIStatusProbe(true, "none", "All Systems Operational");

var cleanDns = new DNSHealthState(new[] { "198.18.0.2" }, true, false);
var domesticDns = new DNSHealthState(new[] { "114.114.114.114" }, false, true);

var residentialUS = new IPIntelligence(true, "198.51.100.10", "AS7922", "Comcast Cable Communications", "Comcast", "Houston", "Texas", "US", "America/Chicago", false, false, false, IPNetworkCategory.Residential);
var hostingVPS = new IPIntelligence(true, "203.0.113.10", "AS63949", "Akamai Connected Cloud", "Linode", "Singapore", "SG", "SG", "Asia/Singapore", true, false, false, IPNetworkCategory.Hosting);
var proxyAirport = new IPIntelligence(true, "203.0.113.55", "AS216245", "Cyberjet Pte. Ltd.", "Cyberjet", "Singapore", "SG", "SG", "Asia/Singapore", true, true, false, IPNetworkCategory.Proxy);

var cases = new (string Name, LocalProxyState Proxy, TraceProbe Cg, TraceProbe Gen, EndpointProbe Ws, OpenAIStatusProbe Status, string BaseIP, string BaseLoc, int Changes, bool CrossJump, IPIntelligence Intel, DNSHealthState Dns, ProbeMode Mode, ResolvedLanguage Lang, RiskLevel Expect, string? MustContain)[]
{
    ("1. 健康基线 (TUN + 固定美国住宅IPv4 + 0.75s)", goodProxy, goodUS, goodUS, goodWS, goodStatus, "198.51.100.10", "US", 0, false, residentialUS, cleanDns, ProbeMode.Full, ResolvedLanguage.Zh, RiskLevel.Safe, null),
    ("2. 仅系统代理无TUN", noTunProxy, goodUS, goodUS, goodWS, goodStatus, "198.51.100.10", "US", 0, false, residentialUS, cleanDns, ProbeMode.Full, ResolvedLanguage.Zh, RiskLevel.Safe, null),
    ("3. 未开代理直连中国大陆 (CN)", directProxy,
        new TraceProbe(true, "114.80.1.1", "CN", "SHA", "http/2", 0.01, 0.05, 0.1, 0.15, 0.16, null),
        new TraceProbe(true, "114.80.1.1", "CN", "SHA", "http/2", 0.01, 0.05, 0.1, 0.15, 0.16, null),
        new EndpointProbe(false, 0, 0, 0, 0, "连接超时"), goodStatus, "198.51.100.10", "US", 1, true, IPIntelligence.Empty, domesticDns, ProbeMode.Full, ResolvedLanguage.Zh, RiskLevel.Danger, null),
    ("4. 老机场 HE 免费 IPv6 隧道 (2001:470::) + 分流劫持", goodProxy,
        new TraceProbe(true, "2001:470:bbd6:6e20:5175:5892:ee71:185e", "US", "DFW", "http/2", 0.1, 0.5, 1.2, 1.89, 1.9, null),
        new TraceProbe(true, "203.0.113.10", "US", "SJC", "http/2", 0.1, 0.4, 0.8, 1.2, 1.2, null),
        goodWS, goodStatus, "198.51.100.10", "US", 2, false, proxyAirport, cleanDns, ProbeMode.Full, ResolvedLanguage.Zh, RiskLevel.Danger, null),
    ("5. 台湾节点被劫持到新加坡随机 IPv6 (2a13:edc0::)", goodProxy,
        new TraceProbe(true, "2a13:edc0:26:cac9:11c2:b1a6:c400:b7d6", "SG", "SIN", "http/2", 0.1, 0.8, 2.4, 2.67, 2.68, null),
        new TraceProbe(true, "203.0.113.20", "TW", "TPE", "http/2", 0.05, 0.2, 0.4, 0.6, 0.6, null),
        goodWS, goodStatus, "198.51.100.10", "US", 3, true, proxyAirport, cleanDns, ProbeMode.Full, ResolvedLanguage.Zh, RiskLevel.Danger, null),
    ("6. Clash DNS 5秒超时卡顿 (DNS 5.05s + TTFB 6.38s)", goodProxy,
        new TraceProbe(true, "198.51.100.10", "US", "EWR", "http/2", 5.05, 5.4, 6.11, 6.38, 6.38, null),
        goodUS, new EndpointProbe(true, 404, 5.9, 6.18, 6.18, null), goodStatus, "198.51.100.10", "US", 0, false, residentialUS, cleanDns, ProbeMode.Full, ResolvedLanguage.Zh, RiskLevel.Danger, "DNS 解析严重缓慢"),
    ("7. 节点断连 / ChatGPT 彻底超时", goodProxy,
        new TraceProbe(false, "", "", "", "", 0, 0, 0, 0, 0, "Timeout (>7s)"),
        goodUS, new EndpointProbe(false, 0, 0, 0, 0, "Timeout"), goodStatus, "198.51.100.10", "US", 0, false, IPIntelligence.Empty, cleanDns, ProbeMode.Full, ResolvedLanguage.Zh, RiskLevel.Danger, null),
    ("8. 同国静默换 IP (偏离基准 IP)", goodProxy,
        new TraceProbe(true, "198.51.100.200", "US", "EWR", "http/2", 0.04, 0.2, 0.5, 0.7, 0.7, null),
        new TraceProbe(true, "198.51.100.200", "US", "EWR", "http/2", 0.04, 0.2, 0.5, 0.7, 0.7, null),
        goodWS, goodStatus, "198.51.100.10", "US", 1, false, residentialUS, cleanDns, ProbeMode.Full, ResolvedLanguage.Zh, RiskLevel.Caution, null),
    ("9. 出口误切香港 (HK 不支持地区)", goodProxy,
        new TraceProbe(true, "45.120.1.10", "HK", "HKG", "http/2", 0.02, 0.1, 0.2, 0.3, 0.3, null),
        new TraceProbe(true, "45.120.1.10", "HK", "HKG", "http/2", 0.02, 0.1, 0.2, 0.3, 0.3, null),
        goodWS, goodStatus, "198.51.100.10", "US", 1, true, hostingVPS, cleanDns, ProbeMode.Full, ResolvedLanguage.Zh, RiskLevel.Danger, null),
    ("10. 商业机房 VPS (Linode) + 高延迟", goodProxy,
        new TraceProbe(true, "203.0.113.10", "SG", "SIN", "http/2", 0.05, 0.4, 1.5, 2.0, 2.0, null),
        new TraceProbe(true, "203.0.113.10", "SG", "SIN", "http/2", 0.05, 0.4, 1.5, 2.0, 2.0, null),
        goodWS, goodStatus, "203.0.113.10", "SG", 0, false, hostingVPS, cleanDns, ProbeMode.Full, ResolvedLanguage.Zh, RiskLevel.Caution, null),
    ("11. 隐蔽静默巡检模式 (零 OpenAI 触达 + 住宅家宽)", goodProxy, goodUS, goodUS,
        new EndpointProbe(false, 0, 0, 0, 0, null), new OpenAIStatusProbe(false, "stealth", "Skipped"),
        "198.51.100.10", "US", 0, false, residentialUS, cleanDns, ProbeMode.Stealth, ResolvedLanguage.Zh, RiskLevel.Safe, null),
    ("12. 仅系统代理 + 国内系统 DNS (114.114.114.114) 泄露提示", noTunProxy, goodUS, goodUS, goodWS, goodStatus,
        "198.51.100.10", "US", 0, false, residentialUS, domesticDns, ProbeMode.Full, ResolvedLanguage.Zh, RiskLevel.Safe, "系统 DNS 指向国内节点"),
    ("13. English UI Localization Output (Datacenter VPS)", goodProxy,
        new TraceProbe(true, "203.0.113.10", "SG", "SIN", "http/2", 0.05, 0.2, 1.5, 2.0, 2.0, null),
        new TraceProbe(true, "203.0.113.10", "SG", "SIN", "http/2", 0.05, 0.2, 1.5, 2.0, 2.0, null),
        goodWS, goodStatus, "203.0.113.10", "SG", 0, false, hostingVPS, cleanDns, ProbeMode.Full, ResolvedLanguage.En, RiskLevel.Caution, "Datacenter / VPS IP")
};

int passed = 0;
int total = cases.Length;

foreach (var c in cases)
{
    var (score, level, findings, _) = RiskEngine.EvaluateRisk(
        c.Mode, c.Proxy, c.Cg, c.Gen, c.Ws, c.Status, c.Intel, c.Dns,
        c.BaseIP, c.BaseLoc, c.Changes, c.CrossJump, c.Lang);
    var titles = string.Join(" | ", findings.Select(f => f.Title));
    var textOk = c.MustContain is null || titles.Contains(c.MustContain, StringComparison.Ordinal);
    var ok = level == c.Expect && textOk;
    if (ok) passed++;
    Console.WriteLine($"{(ok ? "PASS" : "FAIL")} | {c.Name} => {level.MenuEmoji()} {level.Label(c.Lang)} ({score}) | {titles}");
}

// Case 14: SemVer comparison
total++;
var semverOk = RiskEngine.IsNewerVersion("v2.0.0", "1.3.0")
    && !RiskEngine.IsNewerVersion("v2.0.0", "2.0.0")
    && !RiskEngine.IsNewerVersion("v1.9.9", "2.0.0")
    && RiskEngine.IsNewerVersion("v2.1.0", "2.0.0");
if (semverOk) passed++;
Console.WriteLine($"{(semverOk ? "PASS" : "FAIL")} | 14. SemVer 更新版本比对");

// Case 15: Clash recursive proxy chain resolution
total++;
var mockProxies = new Dictionary<string, (string Type, string? Now)>
{
    ["OpenAI"] = ("Selector", "US-Auto"),
    ["US-Auto"] = ("URLTest", "US-Residential-01"),
    ["US-Residential-01"] = ("VLESS", null),
    ["GLOBAL"] = ("Selector", "OpenAI")
};
var resolved = ClashClient.ResolveActiveNode(mockProxies, "rule");
var clashOk = resolved.Group == "OpenAI" && resolved.Node == "US-Residential-01" && resolved.NodeType == "VLESS";
if (clashOk) passed++;
Console.WriteLine($"{(clashOk ? "PASS" : "FAIL")} | 15. Clash 代理链递归解析 => {resolved.Group} -> {resolved.Node} [{resolved.NodeType}]");

// Case 16: Clash /connections proxy-only accounting & DIRECT exclusion
total++;
const string mockConnJson = """
{
  "connections": [
    {"id":"c1","upload":1000,"download":50000,"chains":["US-Residential-01","OpenAI"],"rule":"DOMAIN-SUFFIX","rulePayload":"chatgpt.com","metadata":{"process":"ChatGPT.exe","processPath":"C:\\Program Files\\ChatGPT\\ChatGPT.exe","host":"chatgpt.com"}},
    {"id":"c2","upload":2000,"download":800000,"chains":["DIRECT","国内直连"],"rule":"GEOIP","rulePayload":"CN","metadata":{"process":"WeChat.exe","processPath":"","host":"weixin.qq.com"}},
    {"id":"c3","upload":500,"download":120000,"chains":["US-Residential-01","PROXY"],"rule":"MATCH","rulePayload":"","metadata":{"process":"svchost.exe","processPath":"","host":"download.windowsupdate.com"}}
  ]
}
""";
var auditor = new TrafficAuditor();
var t0 = DateTime.UtcNow;
var parsed = TrafficAuditor.ParseClashConnectionsJson(mockConnJson) ?? new List<ClashConnectionSample>();
var s1 = auditor.IngestClashConnections(parsed, t0, ResolvedLanguage.Zh);
var c16Ok = parsed.Count == 3
    && s1.SessionProxyTotalBytes == (1000 + 50000 + 500 + 120000)
    && s1.SessionDirectBytes == (2000 + 800000)
    && s1.Apps.Count == 2
    && s1.Apps[0].ProcessName == "svchost.exe";
if (c16Ok) passed++;
Console.WriteLine($"{(c16Ok ? "PASS" : "FAIL")} | 16. Clash /connections 代理精算与 DIRECT 剔除 => 梯子 {NetGuardFormat.Bytes(s1.SessionProxyTotalBytes)} | DIRECT {NetGuardFormat.Bytes(s1.SessionDirectBytes)}");

// Case 17: Multi-tick delta accumulation across closed connections
total++;
var tick2 = new List<ClashConnectionSample>
{
    new("c1", 1500, 60000, new[] { "US-Residential-01" }, "DOMAIN-SUFFIX(chatgpt.com)", "ChatGPT.exe", "", "chatgpt.com")
};
var s2 = auditor.IngestClashConnections(tick2, t0.AddSeconds(2), ResolvedLanguage.Zh);
var c17Ok = s2.SessionProxyTotalBytes == (1500 + 60000 + 500 + 120000)
    && s2.Apps.Count == 2
    && Math.Abs(s2.DownloadRateBps - 5000.0) < 1.0;
if (c17Ok) passed++;
Console.WriteLine($"{(c17Ok ? "PASS" : "FAIL")} | 17. 多周期连接差值累计与短连接防漏算 => {s2.SessionProxyTotalBytes} B");

// Case 18: Windows fallback delta aggregation across multiple PIDs
total++;
var fbAuditor = new TrafficAuditor();
var fb1 = new List<FallbackProcessSample>
{
    new("chrome.100", "chrome.exe", 500_000, 10_000, 3),
    new("chrome.101", "chrome.exe", 300_000, 5_000, 2)
};
var fb2 = new List<FallbackProcessSample>
{
    new("chrome.100", "chrome.exe", 650_000, 15_000, 3),
    new("chrome.101", "chrome.exe", 350_000, 5_000, 2)
};
_ = fbAuditor.IngestFallbackSamples(fb1, 0, 0, t0, ResolvedLanguage.Zh);
var fSnap = fbAuditor.IngestFallbackSamples(fb2, 200_000, 5_000, t0.AddSeconds(2), ResolvedLanguage.Zh);
var c18Ok = fSnap.EngineMode == TrafficEngineMode.WindowsFallback
    && fSnap.Apps.Count == 1
    && fSnap.Apps[0].ProcessName == "chrome.exe"
    && fSnap.Apps[0].DownloadBytes == 200_000
    && fSnap.Apps[0].UploadBytes == 5_000;
if (c18Ok) passed++;
Console.WriteLine($"{(c18Ok ? "PASS" : "FAIL")} | 18. Windows 兜底多 PID 增量聚合 => {fSnap.Apps[0].ProcessName} ↓{fSnap.Apps[0].DownloadBytes} B");

// Case 19: Clash DIRECT rule generator
total++;
var r1 = TrafficAuditor.MakeDirectProcessRule("svchost.exe");
var r2 = TrafficAuditor.MakeDirectDomainRule("download.windowsupdate.com");
var r3 = TrafficAuditor.MakeDirectDomainRule("1.2.3.4");
var r4 = TrafficAuditor.MakeDirectDomainRule("2001:db8::1");
var c19Ok = r1 == "- PROCESS-NAME,svchost.exe,DIRECT"
    && r2 == "- DOMAIN-SUFFIX,windowsupdate.com,DIRECT"
    && r3 == "- IP-CIDR,1.2.3.4/32,DIRECT,no-resolve"
    && r4 == "- IP-CIDR6,2001:db8::1/128,DIRECT,no-resolve";
if (c19Ok) passed++;
Console.WriteLine($"{(c19Ok ? "PASS" : "FAIL")} | 19. Clash DIRECT 规则生成器 => {r1} | {r2}");

Console.WriteLine($"\nSUMMARY: {passed}/{total} passed");
return passed == total ? 0 : 1;

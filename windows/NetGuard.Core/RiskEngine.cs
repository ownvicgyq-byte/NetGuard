namespace NetGuard.Core;

public static class RiskEngine
{
    public static readonly HashSet<string> UnsupportedRegions = new(StringComparer.OrdinalIgnoreCase)
    {
        "CN", "HK", "MO", "RU", "BY", "KP", "IR", "SY", "CU", "VE", "AF"
    };

    public static readonly HashSet<string> DomesticDnsServers = new(StringComparer.OrdinalIgnoreCase)
    {
        "114.114.114.114", "114.114.115.115",
        "223.5.5.5", "223.6.6.6",
        "119.29.29.29", "182.254.116.116",
        "180.76.76.76", "1.2.4.8", "210.2.4.8"
    };

    private static readonly string[] HostingKeywords =
    {
        "linode", "akamai connected cloud", "digitalocean", "vultr", "choopa",
        "hetzner", "ovh", "amazon", "aws", "google cloud", "google llc",
        "microsoft corporation", "azure", "oracle", "alibaba", "aliyun",
        "tencent", "cyberjet", "cyberverse", "hurricane electric", "datacamp",
        "m247", "leaseweb", "contabo", "dmit", "racknerd", "hostinger",
        "bandwagon", "it7", "zenlayer", "cloudflare", "scaleway", "upcloud",
        "kamatera", "quadranet", "colocrossing", "psychz", "sharktech", "cogent",
        "hosting", "datacenter", "data center", "cloud", "vps", "server", "proxy", "vpn"
    };

    public static IPNetworkCategory ClassifyIPCategory(bool isHosting, bool isProxy, bool isMobile, string text)
    {
        if (isProxy) return IPNetworkCategory.Proxy;
        var lower = text.ToLowerInvariant();
        if (isHosting || HostingKeywords.Any(lower.Contains))
            return IPNetworkCategory.Hosting;
        if (isMobile) return IPNetworkCategory.Mobile;
        return IPNetworkCategory.Residential;
    }

    public static bool IsNewerVersion(string latest, string current)
    {
        static int[] Parse(string raw)
        {
            var cleaned = raw.Trim().TrimStart('v', 'V').Split('-')[0];
            return cleaned.Split('.', StringSplitOptions.RemoveEmptyEntries)
                .Select(s => int.TryParse(s, out var n) ? n : 0)
                .ToArray();
        }

        var a = Parse(latest);
        var b = Parse(current);
        var count = Math.Max(a.Length, b.Length);
        for (int i = 0; i < count; i++)
        {
            var va = i < a.Length ? a[i] : 0;
            var vb = i < b.Length ? b[i] : 0;
            if (va != vb) return va > vb;
        }
        return false;
    }

    public static EnvironmentConsistency EvaluateConsistency(
        string exitCountry,
        string exitTimezone,
        DNSHealthState dnsHealth)
    {
        var localTz = TimeZoneInfo.Local;
        double? diffHours = null;
        if (!string.IsNullOrWhiteSpace(exitTimezone))
        {
            try
            {
                // .NET 8 natively supports IANA timezone IDs (e.g. America/Chicago) on Windows!
                var exitTz = TimeZoneInfo.FindSystemTimeZoneById(exitTimezone);
                var nowUtc = DateTime.UtcNow;
                diffHours = (localTz.GetUtcOffset(nowUtc) - exitTz.GetUtcOffset(nowUtc)).TotalHours;
            }
            catch
            {
                diffHours = null;
            }
        }
        return new EnvironmentConsistency(localTz.Id, exitTimezone, diffHours, exitCountry, dnsHealth);
    }

    public static (int Score, RiskLevel Level, List<RiskFinding> Findings, bool Drift) EvaluateRisk(
        ProbeMode probeMode,
        LocalProxyState proxy,
        TraceProbe chatgpt,
        TraceProbe general,
        EndpointProbe ws,
        OpenAIStatusProbe status,
        IPIntelligence ipIntel,
        DNSHealthState dnsHealth,
        string baselineIP,
        string baselineLoc,
        int ipChangeCount,
        bool crossCountryJump,
        ResolvedLanguage lang = ResolvedLanguage.Zh)
    {
        var L = new L10n(lang);
        int score = 0;
        var findings = new List<RiskFinding>();
        bool drift = false;

        if (!chatgpt.Ok)
        {
            score += 75;
            findings.Add(new RiskFinding(
                RiskLevel.Danger,
                probeMode == ProbeMode.Stealth
                    ? L.T("无法连接外网检测节点", "Cannot reach external probe endpoint")
                    : L.T("无法连接 chatgpt.com", "Cannot reach chatgpt.com"),
                chatgpt.ErrorMessage ?? L.T("请求超时或被拦截，请检查代理节点", "Request timed out or blocked — check your proxy node")
            ));
        }
        else
        {
            if (string.IsNullOrWhiteSpace(chatgpt.Loc) || UnsupportedRegions.Contains(chatgpt.Loc))
            {
                var locLabel = string.IsNullOrWhiteSpace(chatgpt.Loc) ? L.T("未知", "Unknown") : chatgpt.Loc;
                score += 75;
                findings.Add(new RiskFinding(
                    RiskLevel.Danger,
                    L.T($"出口地区不受 OpenAI 支持 ({locLabel})", $"Unsupported OpenAI region ({locLabel})"),
                    L.T("当前出口可能触发封号或拒绝服务，请立即切换至美/日/台/新节点", "This region may trigger account restrictions — switch to US/JP/TW/SG")
                ));
            }

            if (chatgpt.IsIPv6)
            {
                if (chatgpt.IsHETunnel)
                {
                    score += 65;
                    findings.Add(new RiskFinding(
                        RiskLevel.Danger,
                        L.T("检测到 HE 免费 IPv6 隧道出口", "HE free IPv6 tunnel exit detected"),
                        L.T("2001:470:: 段极易触发 OpenAI 风控降级或无限思考", "2001:470:: subnets frequently trigger OpenAI throttling or infinite stalls")
                    ));
                }
                else
                {
                    score += 45;
                    findings.Add(new RiskFinding(
                        RiskLevel.Danger,
                        L.T("出口为 IPv6", "IPv6 exit detected"),
                        L.T("机场共享/随机 IPv6 极易触发风控，建议关闭 IPv6 使用固定 IPv4", "Shared/rotating IPv6 pools carry high risk — prefer static IPv4")
                    ));
                }
            }

            if (ipIntel.Ok)
            {
                if (ipIntel.Category == IPNetworkCategory.Proxy)
                {
                    score += 40;
                    findings.Add(new RiskFinding(
                        RiskLevel.Danger,
                        L.T($"出口为高危代理/机场段 IP ({ipIntel.ShortOrgLabel(lang)})", $"High-risk proxy/VPN subnet ({ipIntel.ShortOrgLabel(lang)})"),
                        L.T("IP 情报库标记为已知 Proxy/VPN 段，极易触发 AI 降智或验证", "Flagged as a known proxy/VPN range — high chance of verification or throttling")
                    ));
                }
                else if (ipIntel.Category == IPNetworkCategory.Hosting)
                {
                    score += 25;
                    findings.Add(new RiskFinding(
                        RiskLevel.Caution,
                        L.T($"出口为商业机房 / VPS IP ({ipIntel.ShortOrgLabel(lang)})", $"Datacenter / VPS IP ({ipIntel.ShortOrgLabel(lang)})"),
                        L.T("非住宅 ISP 宽带段，共享人数较多时易被风控，建议换原生家宽", "Non-residential datacenter ASN — consider a static residential ISP IP")
                    ));
                }
            }

            if (!string.IsNullOrWhiteSpace(baselineIP) && !string.Equals(chatgpt.Ip, baselineIP, StringComparison.OrdinalIgnoreCase))
            {
                drift = true;
                if (!string.IsNullOrWhiteSpace(baselineLoc) && !string.Equals(chatgpt.Loc, baselineLoc, StringComparison.OrdinalIgnoreCase))
                {
                    score += 60;
                    findings.Add(new RiskFinding(
                        RiskLevel.Danger,
                        L.T($"跨国 IP 漂移 ({baselineLoc} → {chatgpt.Loc})", $"Cross-country IP drift ({baselineLoc} → {chatgpt.Loc})"),
                        L.T($"已偏离基准 IP {baselineIP}，跨区切换极易触发风控", $"Diverged from pinned IP {baselineIP} across countries")
                    ));
                }
                else
                {
                    score += 35;
                    findings.Add(new RiskFinding(
                        RiskLevel.Caution,
                        L.T("出口 IP 偏离基准", "Exit IP deviated from baseline"),
                        L.T($"基准 {baselineIP} → 当前 {chatgpt.Ip}", $"Baseline {baselineIP} → Current {chatgpt.Ip}")
                    ));
                }
            }

            if (ipChangeCount >= 2 || crossCountryJump)
            {
                score += 35;
                findings.Add(new RiskFinding(
                    RiskLevel.Danger,
                    L.T($"出口 IP 频繁跳变 (已变动 {ipChangeCount} 次)", $"Frequent IP rotation ({ipChangeCount} changes)"),
                    L.T("会话中反复换 IP 会导致风控或回复中断", "Rapid IP changes mid-session can cause stalls or risk flags")
                ));
            }

            if (probeMode == ProbeMode.Full && general.Ok && !string.IsNullOrWhiteSpace(general.Ip) &&
                !string.Equals(general.Ip, chatgpt.Ip, StringComparison.OrdinalIgnoreCase))
            {
                var sameCountry = string.Equals(general.Loc, chatgpt.Loc, StringComparison.OrdinalIgnoreCase);
                score += sameCountry ? 20 : 40;
                findings.Add(new RiskFinding(
                    sameCountry ? RiskLevel.Caution : RiskLevel.Danger,
                    L.T("OpenAI 流量被单独分流", "OpenAI traffic split-routed"),
                    L.T($"普通出口 {general.Ip} ({general.Loc}) ≠ ChatGPT 出口 {chatgpt.Ip} ({chatgpt.Loc})",
                        $"General {general.Ip} ({general.Loc}) ≠ ChatGPT {chatgpt.Ip} ({chatgpt.Loc})")
                ));
            }

            if (chatgpt.DnsSeconds >= 1.5)
            {
                score += 18;
                findings.Add(new RiskFinding(
                    RiskLevel.Caution,
                    L.T($"DNS 解析严重缓慢 ({chatgpt.DnsSeconds:0.00}s)", $"Slow DNS resolution ({chatgpt.DnsSeconds:0.00}s)"),
                    L.T("疑似代理 DNS 规则回退超时，建议检查 Clash DNS 复写与 Fake-IP", "Likely proxy DNS fallback timeout — check Clash DNS / Fake-IP config")
                ));
            }

            if (chatgpt.TtfbSeconds >= 4.5)
            {
                score += 30;
                findings.Add(new RiskFinding(
                    RiskLevel.Danger,
                    L.T($"建连严重卡顿 ({chatgpt.TtfbSeconds:0.00}s)", $"Severe connection stall ({chatgpt.TtfbSeconds:0.00}s)"),
                    L.T("疑似触发 DNS 5 秒超时或节点严重丢包，客户端易断流", "Likely 5s DNS timeout or severe packet loss — client may disconnect")
                ));
            }
            else if (chatgpt.TtfbSeconds >= 1.8)
            {
                score += 15;
                findings.Add(new RiskFinding(
                    RiskLevel.Caution,
                    L.T($"网络延迟偏高 ({chatgpt.TtfbSeconds:0.00}s)", $"Elevated latency ({chatgpt.TtfbSeconds:0.00}s)"),
                    L.T("晚高峰轻微拥堵，回复可能略慢", "Moderate congestion — responses may feel slower")
                ));
            }
        }

        if (!proxy.TunActive && !proxy.HttpEnabled && !proxy.SocksEnabled)
        {
            score += 55;
            findings.Add(new RiskFinding(
                RiskLevel.Danger,
                L.T("未检测到代理或 TUN", "No proxy or TUN detected"),
                L.T("当前处于本地直连状态，请先开启 Clash / 代理软件", "Traffic appears direct — enable Clash or your proxy client")
            ));
        }
        else if (!proxy.TunActive)
        {
            score += 12;
            findings.Add(new RiskFinding(
                RiskLevel.Caution,
                L.T("仅开启系统代理，未开 TUN", "System proxy only (TUN inactive)"),
                L.T("部分桌面端子进程可能绕过系统代理，建议配合 TUN", "Some desktop child processes ignore system proxy — enable TUN")
            ));
            if (dnsHealth.HasDomesticDNS)
            {
                score += 10;
                findings.Add(new RiskFinding(
                    RiskLevel.Caution,
                    L.T($"系统 DNS 指向国内节点 ({dnsHealth.PrimaryDisplay})", $"Domestic system DNS ({dnsHealth.PrimaryDisplay})"),
                    L.T("未开启 TUN 接管时，直连子进程可能产生本地 DNS 泄露", "Without TUN, unproxied helpers may leak DNS queries locally")
                ));
            }
        }

        if (probeMode == ProbeMode.Full)
        {
            if (!ws.Ok)
            {
                score += 20;
                findings.Add(new RiskFinding(
                    RiskLevel.Caution,
                    L.T("ws.chatgpt.com 流式通道异常", "ws.chatgpt.com streaming endpoint unreachable"),
                    ws.ErrorMessage ?? L.T("流式推送不可达，回复可能卡在正在思考", "Streaming channel failed — replies may stall at Thinking")
                ));
            }
            else if (ws.TtfbSeconds >= 3.0)
            {
                score += 12;
                findings.Add(new RiskFinding(
                    RiskLevel.Caution,
                    L.T($"流式通道延迟偏高 ({ws.TtfbSeconds:0.00}s)", $"High streaming latency ({ws.TtfbSeconds:0.00}s)"),
                    L.T("ws.chatgpt.com 响应较慢", "ws.chatgpt.com responded slowly")
                ));
            }

            if (status.Ok && !string.Equals(status.Indicator, "none", StringComparison.OrdinalIgnoreCase))
            {
                score += 20;
                findings.Add(new RiskFinding(
                    RiskLevel.Caution,
                    L.T("OpenAI 官方服务波动", "OpenAI service degradation"),
                    status.Description
                ));
            }
        }

        var clamped = Math.Clamp(score, 0, 100);
        var level = clamped >= 60 ? RiskLevel.Danger : clamped >= 26 ? RiskLevel.Caution : RiskLevel.Safe;

        if (findings.Count == 0)
        {
            var intelTag = ipIntel.Ok ? $"{ipIntel.Category.BadgeText(lang)} ({ipIntel.Asn})" : "IPv4";
            var modeNote = probeMode == ProbeMode.Stealth
                ? L.T("静默巡检零 OpenAI 触达", "Stealth mode: zero OpenAI hits")
                : L.T("无分流劫持", "no split-tunnel hijack");
            findings.Add(new RiskFinding(
                RiskLevel.Safe,
                L.T("环境纯净且稳定", "Environment clean & stable"),
                L.T($"固定 {chatgpt.Loc} {intelTag}、TUN 正常、{modeNote}、延迟良好",
                    $"Stable {chatgpt.Loc} {intelTag}, TUN active, {modeNote}, healthy latency")
            ));
        }

        return (clamped, level, findings, drift);
    }
}

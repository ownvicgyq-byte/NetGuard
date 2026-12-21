namespace NetGuard.Core;

public enum RiskLevel
{
    Safe,
    Caution,
    Danger
}

public static class RiskLevelExtensions
{
    public static string Label(this RiskLevel level, ResolvedLanguage lang) => level switch
    {
        RiskLevel.Safe => lang == ResolvedLanguage.Zh ? "安全" : "Safe",
        RiskLevel.Caution => lang == ResolvedLanguage.Zh ? "注意" : "Caution",
        RiskLevel.Danger => lang == ResolvedLanguage.Zh ? "高危" : "High Risk",
        _ => "Unknown"
    };

    public static string MenuEmoji(this RiskLevel level) => level switch
    {
        RiskLevel.Safe => "🟢",
        RiskLevel.Caution => "🟡",
        RiskLevel.Danger => "🔴",
        _ => "⚪"
    };

    public static string HexColor(this RiskLevel level) => level switch
    {
        RiskLevel.Safe => "#2ED173",
        RiskLevel.Caution => "#FAB82E",
        RiskLevel.Danger => "#F54752",
        _ => "#8A94A6"
    };

    public static string Subtitle(this RiskLevel level, ResolvedLanguage lang) => level switch
    {
        RiskLevel.Safe => lang == ResolvedLanguage.Zh
            ? "线路纯净稳定，可放心使用 ChatGPT / Codex"
            : "Clean & stable exit route for ChatGPT / Codex",
        RiskLevel.Caution => lang == ResolvedLanguage.Zh
            ? "存在轻微波动或配置提示，建议留意"
            : "Minor latency or config notice — worth checking",
        RiskLevel.Danger => lang == ResolvedLanguage.Zh
            ? "风控风险较高，建议暂停操作并检查节点"
            : "Elevated risk detected — inspect your proxy node",
        _ => ""
    };
}

public enum IPNetworkCategory
{
    Residential,
    Mobile,
    Hosting,
    Proxy,
    Unknown
}

public static class IPNetworkCategoryExtensions
{
    public static string BadgeText(this IPNetworkCategory cat, ResolvedLanguage lang) => cat switch
    {
        IPNetworkCategory.Residential => lang == ResolvedLanguage.Zh ? "家宽/ISP" : "Residential",
        IPNetworkCategory.Mobile => lang == ResolvedLanguage.Zh ? "蜂窝网络" : "Mobile",
        IPNetworkCategory.Hosting => lang == ResolvedLanguage.Zh ? "商业机房" : "Datacenter",
        IPNetworkCategory.Proxy => lang == ResolvedLanguage.Zh ? "高危代理" : "Proxy/VPN",
        _ => lang == ResolvedLanguage.Zh ? "属性未知" : "Unknown"
    };

    public static string HexColor(this IPNetworkCategory cat) => cat switch
    {
        IPNetworkCategory.Residential or IPNetworkCategory.Mobile => "#2ED173",
        IPNetworkCategory.Hosting => "#FAB82E",
        IPNetworkCategory.Proxy => "#F54752",
        _ => "#8A94A6"
    };
}

public sealed record IPIntelligence(
    bool Ok,
    string Ip,
    string Asn,
    string AsOrg,
    string Isp,
    string City,
    string Region,
    string CountryCode,
    string Timezone,
    bool IsHosting,
    bool IsProxy,
    bool IsMobile,
    IPNetworkCategory Category
)
{
    public static readonly IPIntelligence Empty = new(
        false, "", "", "", "", "", "", "", "", false, false, false, IPNetworkCategory.Unknown
    );

    public string ShortOrgLabel(ResolvedLanguage lang = ResolvedLanguage.Zh)
    {
        var baseName = !string.IsNullOrWhiteSpace(AsOrg) ? AsOrg : Isp;
        if (!string.IsNullOrWhiteSpace(Asn) && !string.IsNullOrWhiteSpace(baseName))
            return $"{Asn} · {baseName}";
        if (!string.IsNullOrWhiteSpace(baseName)) return baseName;
        if (!string.IsNullOrWhiteSpace(Asn)) return Asn;
        return lang == ResolvedLanguage.Zh ? "未知运营商" : "Unknown ISP";
    }

    public string LocationLabel =>
        string.Join(", ", new[] { City, Region }.Where(s => !string.IsNullOrWhiteSpace(s)));
}

public enum ProbeMode
{
    Full,
    Stealth
}

public static class ProbeModeExtensions
{
    public static string ShortLabel(this ProbeMode mode, ResolvedLanguage lang) => mode switch
    {
        ProbeMode.Full => lang == ResolvedLanguage.Zh ? "全量" : "Full",
        ProbeMode.Stealth => lang == ResolvedLanguage.Zh ? "静默" : "Stealth",
        _ => "--"
    };
}

public sealed record RiskFinding(RiskLevel Level, string Title, string Detail);

public sealed record LocalProxyState(
    bool HttpEnabled,
    string HttpHost,
    int HttpPort,
    bool SocksEnabled,
    int SocksPort,
    bool TunActive,
    string? TunInterface
)
{
    public string? ProxyAddress
    {
        get
        {
            if (HttpEnabled && HttpPort > 0)
            {
                var h = string.IsNullOrWhiteSpace(HttpHost) ? "127.0.0.1" : HttpHost;
                return $"http://{h}:{HttpPort}";
            }
            if (SocksEnabled && SocksPort > 0)
            {
                return $"socks5://127.0.0.1:{SocksPort}";
            }
            return null;
        }
    }

    public string ModeLabel(ResolvedLanguage lang = ResolvedLanguage.Zh)
    {
        if (TunActive && HttpEnabled) return $"TUN + {HttpPort}";
        if (TunActive) return $"TUN ({TunInterface ?? "Wintun"})";
        if (HttpEnabled) return lang == ResolvedLanguage.Zh ? $"系统代理 {HttpPort}" : $"Sys Proxy {HttpPort}";
        if (SocksEnabled) return $"SOCKS {SocksPort}";
        return lang == ResolvedLanguage.Zh ? "直连 (无代理)" : "Direct (No Proxy)";
    }
}

public sealed record DNSHealthState(
    IReadOnlyList<string> PrimaryServers,
    bool IsFakeIP,
    bool HasDomesticDNS
)
{
    public static readonly DNSHealthState Empty = new(Array.Empty<string>(), false, false);

    public string PrimaryDisplay => PrimaryServers.Count > 0 ? PrimaryServers[0] : "--";

    public string StatusLabel(ResolvedLanguage lang, bool tunActive)
    {
        if (IsFakeIP)
            return lang == ResolvedLanguage.Zh ? "Fake-IP / 本地代理接管" : "Fake-IP / Local Proxy DNS";
        if (HasDomesticDNS)
        {
            if (tunActive)
                return lang == ResolvedLanguage.Zh ? "国内 DNS (TUN 已接管)" : "Domestic DNS (TUN Active)";
            return lang == ResolvedLanguage.Zh ? "国内 DNS (未开 TUN 易泄露)" : "Domestic DNS (Leak Risk)";
        }
        if (PrimaryServers.Count == 0)
            return lang == ResolvedLanguage.Zh ? "未检测到系统 DNS" : "No System DNS Detected";
        return lang == ResolvedLanguage.Zh ? $"标准 DNS ({PrimaryDisplay})" : $"Standard DNS ({PrimaryDisplay})";
    }
}

public sealed record EnvironmentConsistency(
    string LocalTimezone,
    string ExitTimezone,
    double? TimezoneOffsetDiffHours,
    string ExitCountry,
    DNSHealthState DnsHealth
)
{
    public static readonly EnvironmentConsistency Empty = new(
        TimeZoneInfo.Local.Id, "", null, "", DNSHealthState.Empty
    );

    public bool IsTimezoneMatched => !TimezoneOffsetDiffHours.HasValue || Math.Abs(TimezoneOffsetDiffHours.Value) <= 1.0;
}

public sealed record ClashProxyInfo(
    bool Connected,
    string ControllerLabel,
    string Mode,
    string ActiveGroup,
    string ActiveNode,
    string NodeType,
    bool? TunEnabled,
    string EnhancedMode,
    string? ErrorMessage
)
{
    public string ModeBadge => Mode.ToLowerInvariant() switch
    {
        "rule" => "Rule",
        "global" => "Global",
        "direct" => "Direct",
        "" => "--",
        _ => char.ToUpperInvariant(Mode[0]) + Mode[1..]
    };

    public string ShortNodeDisplay =>
        !string.IsNullOrWhiteSpace(ActiveNode) ? ActiveNode :
        !string.IsNullOrWhiteSpace(ActiveGroup) ? ActiveGroup : "--";
}

public sealed record TraceProbe(
    bool Ok,
    string Ip,
    string Loc,
    string Colo,
    string HttpVersion,
    double DnsSeconds,
    double ConnectSeconds,
    double TlsSeconds,
    double TtfbSeconds,
    double TotalSeconds,
    string? ErrorMessage
)
{
    public bool IsIPv6 => Ip.Contains(':');
    public bool IsHETunnel => Ip.StartsWith("2001:470:", StringComparison.OrdinalIgnoreCase);

    public double DnsMs => Math.Max(0, DnsSeconds * 1000.0);
    public double TcpMs => Math.Max(0, ConnectSeconds > 0 ? ConnectSeconds - DnsSeconds : 0) * 1000.0;
    public double TlsStageMs => Math.Max(0, TlsSeconds - (ConnectSeconds > 0 ? ConnectSeconds : DnsSeconds)) * 1000.0;
    public double ServerWaitMs => Math.Max(0, TtfbSeconds - TlsSeconds) * 1000.0;
}

public sealed record EndpointProbe(
    bool Ok,
    int HttpCode,
    double TlsSeconds,
    double TtfbSeconds,
    double TotalSeconds,
    string? ErrorMessage
);

public sealed record OpenAIStatusProbe(bool Ok, string Indicator, string Description);

public sealed record LatencySample(DateTime Timestamp, double TtfbMs, bool Ok);

public sealed record ProbeLogEntry(
    DateTime Timestamp,
    ProbeMode ProbeMode,
    string Ip,
    string Loc,
    string Colo,
    bool IsIPv6,
    IPNetworkCategory IpCategory,
    string AsnLabel,
    double ChatgptTtfbMs,
    double WsTtfbMs,
    string ProxyMode,
    int RiskScore,
    RiskLevel RiskLevel,
    bool Ok,
    string Summary
);

public sealed record NetworkSnapshot(
    DateTime Timestamp,
    ProbeMode ProbeMode,
    LocalProxyState Proxy,
    TraceProbe ChatgptTrace,
    TraceProbe GeneralTrace,
    EndpointProbe WsProbe,
    OpenAIStatusProbe OpenaiStatus,
    IPIntelligence IpIntel,
    EnvironmentConsistency Consistency,
    ClashProxyInfo? ClashInfo,
    int RiskScore,
    RiskLevel RiskLevel,
    IReadOnlyList<RiskFinding> Findings,
    bool IpChangedFromBaseline,
    int IpChangeCount
);

// MARK: - Traffic Audit Models

public enum TrafficEngineMode
{
    ClashProxyOnly,
    WindowsFallback,
    Idle
}

public static class TrafficEngineModeExtensions
{
    public static string Label(this TrafficEngineMode mode, ResolvedLanguage lang) => mode switch
    {
        TrafficEngineMode.ClashProxyOnly => lang == ResolvedLanguage.Zh ? "Clash 代理精算" : "Clash Proxy-Only",
        TrafficEngineMode.WindowsFallback => lang == ResolvedLanguage.Zh ? "系统兜底 (本机网卡)" : "System Fallback (NIC)",
        _ => lang == ResolvedLanguage.Zh ? "等待采样" : "Idle"
    };

    public static string ShortTag(this TrafficEngineMode mode, ResolvedLanguage lang) => mode switch
    {
        TrafficEngineMode.ClashProxyOnly => lang == ResolvedLanguage.Zh ? "梯子" : "Proxy",
        TrafficEngineMode.WindowsFallback => lang == ResolvedLanguage.Zh ? "全机" : "Sys",
        _ => "--"
    };
}

public sealed record TrafficDomainRecord(
    string Host,
    long UploadBytes,
    long DownloadBytes,
    string LastRule,
    string LastChain,
    int ActiveCount
)
{
    public long TotalBytes => UploadBytes + DownloadBytes;
}

public sealed record TrafficAppRecord(
    string ProcessName,
    string ProcessPath,
    long UploadBytes,
    long DownloadBytes,
    double UploadRateBps,
    double DownloadRateBps,
    int ActiveConnections,
    IReadOnlyList<TrafficDomainRecord> TopDomains,
    string TopRule
)
{
    public long TotalBytes => UploadBytes + DownloadBytes;
    public double TotalRateBps => UploadRateBps + DownloadRateBps;
}

public sealed record TrafficSnapshot(
    DateTime Timestamp,
    TrafficEngineMode EngineMode,
    long SessionProxyUploadBytes,
    long SessionProxyDownloadBytes,
    long SessionDirectBytes,
    double UploadRateBps,
    double DownloadRateBps,
    int ActiveProxyConnections,
    IReadOnlyList<TrafficAppRecord> Apps,
    string? Note
)
{
    public long SessionProxyTotalBytes => SessionProxyUploadBytes + SessionProxyDownloadBytes;
    public double TotalRateBps => UploadRateBps + DownloadRateBps;
}

public enum UpdateCheckStatus
{
    Idle,
    Checking,
    UpToDate,
    UpdateAvailable,
    Failed
}

public sealed record UpdateCheckResult(
    UpdateCheckStatus Status,
    string CurrentVersion,
    string? LatestTag = null,
    string? ReleaseUrl = null,
    string? ErrorMessage = null
);

public static class NetGuardFormat
{
    public static string ShortIP(string ip)
    {
        if (string.IsNullOrEmpty(ip) || ip.Length <= 16) return ip;
        return $"{ip[..11]}…{ip[^4..]}";
    }

    public static string Latency(double seconds)
    {
        if (seconds < 1.0) return $"{seconds * 1000.0:0}ms";
        return $"{seconds:0.00}s";
    }

    public static string Interval(int seconds, ResolvedLanguage lang)
    {
        if (seconds <= 0) return lang == ResolvedLanguage.Zh ? "手动" : "Manual";
        if (seconds < 60) return lang == ResolvedLanguage.Zh ? $"{seconds}秒" : $"{seconds}s";
        return lang == ResolvedLanguage.Zh ? $"{seconds / 60}分钟" : $"{seconds / 60}m";
    }

    public static string LatencyHexColor(double seconds)
    {
        if (seconds < 1.2) return RiskLevel.Safe.HexColor();
        if (seconds < 2.8) return RiskLevel.Caution.HexColor();
        return RiskLevel.Danger.HexColor();
    }

    public static string Bytes(long bytes)
    {
        var v = Math.Max(0, (double)bytes);
        if (v < 1024) return $"{Math.Max(0, bytes)} B";
        if (v < 1024 * 1024) return $"{v / 1024.0:0.0} KB";
        if (v < 1024 * 1024 * 1024) return $"{v / (1024.0 * 1024.0):0.0} MB";
        return $"{v / (1024.0 * 1024.0 * 1024.0):0.00} GB";
    }

    public static string Rate(double bps)
    {
        var v = Math.Max(0, bps);
        if (v < 1024) return $"{v:0} B/s";
        if (v < 1024 * 1024) return $"{v / 1024.0:0.0} KB/s";
        return $"{v / (1024.0 * 1024.0):0.00} MB/s";
    }
}

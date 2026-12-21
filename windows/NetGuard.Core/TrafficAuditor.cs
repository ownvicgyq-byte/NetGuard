using System.Text.Json;

namespace NetGuard.Core;

public sealed record ClashConnectionSample(
    string Id,
    long Upload,
    long Download,
    IReadOnlyList<string> Chains,
    string Rule,
    string ProcessName,
    string ProcessPath,
    string Host
);

public sealed record FallbackProcessSample(
    string Key,
    string ProcessName,
    long BytesIn,
    long BytesOut,
    int ActiveConnections
);

public sealed class TrafficAuditor
{
    private sealed class DomainBucket
    {
        public long UploadBytes;
        public long DownloadBytes;
        public string LastRule = "";
        public string LastChain = "";
        public int ActiveCount;
    }

    private sealed class AppBucket
    {
        public string ProcessPath = "";
        public long UploadBytes;
        public long DownloadBytes;
        public long LastDeltaUp;
        public long LastDeltaDown;
        public int ActiveConnections;
        public string TopRule = "";
        public readonly Dictionary<string, DomainBucket> Domains = new(StringComparer.OrdinalIgnoreCase);
    }

    private readonly object _sync = new();
    private readonly Dictionary<string, (long Up, long Down)> _seenClashConns = new(StringComparer.Ordinal);
    private readonly Dictionary<string, (long InB, long OutB)> _prevFallbackCounters = new(StringComparer.Ordinal);
    private readonly Dictionary<string, AppBucket> _apps = new(StringComparer.OrdinalIgnoreCase);

    private long _sessionProxyUp;
    private long _sessionProxyDown;
    private long _sessionDirectBytes;
    private DateTime? _lastSampleTime;
    private TrafficEngineMode _lastMode = TrafficEngineMode.Idle;
    private bool _hasFallbackBaseline;

    public void Reset()
    {
        lock (_sync)
        {
            _seenClashConns.Clear();
            _prevFallbackCounters.Clear();
            _apps.Clear();
            _sessionProxyUp = 0;
            _sessionProxyDown = 0;
            _sessionDirectBytes = 0;
            _lastSampleTime = null;
            _lastMode = TrafficEngineMode.Idle;
            _hasFallbackBaseline = false;
        }
    }

    public static bool IsDirectOrReject(IReadOnlyList<string> chains)
    {
        var outbound = chains
            .Select(c => c.Trim().ToUpperInvariant())
            .FirstOrDefault(c => !string.IsNullOrEmpty(c));
        if (string.IsNullOrEmpty(outbound)) return true;
        return outbound is "DIRECT" or "REJECT" or "REJECT-DROP" or "PASS" or "COMPATIBLE";
    }

    public static string MakeDirectProcessRule(string processName)
    {
        var clean = processName.Trim();
        return $"- PROCESS-NAME,{clean},DIRECT";
    }

    public static string MakeDirectDomainRule(string host)
    {
        var clean = host.Trim().ToLowerInvariant();
        if (clean.Contains(':'))
            return $"- IP-CIDR6,{clean}/128,DIRECT,no-resolve";

        var parts = clean.Split('.', StringSplitOptions.RemoveEmptyEntries);
        if (parts.Length == 4 && parts.All(p => int.TryParse(p, out _)))
            return $"- IP-CIDR,{clean}/32,DIRECT,no-resolve";

        if (parts.Length >= 3)
        {
            var lastTwo = $"{parts[^2]}.{parts[^1]}";
            var multiPartTlds = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
            {
                "co.uk", "com.cn", "net.cn", "org.cn", "co.jp", "com.hk", "com.tw", "com.sg", "com.au"
            };
            if (multiPartTlds.Contains(lastTwo))
                return $"- DOMAIN-SUFFIX,{parts[^3]}.{lastTwo},DIRECT";
            return $"- DOMAIN-SUFFIX,{lastTwo},DIRECT";
        }
        return $"- DOMAIN-SUFFIX,{clean},DIRECT";
    }

    public TrafficSnapshot IngestClashConnections(
        IReadOnlyList<ClashConnectionSample> samples,
        DateTime now,
        ResolvedLanguage lang = ResolvedLanguage.Zh)
    {
        lock (_sync)
        {
            if (_lastMode != TrafficEngineMode.ClashProxyOnly && _lastMode != TrafficEngineMode.Idle)
                Reset();

            var isFirstTick = !_lastSampleTime.HasValue;
            var dt = _lastSampleTime.HasValue ? Math.Max(0.5, (now - _lastSampleTime.Value).TotalSeconds) : 1.0;
            _lastSampleTime = now;
            _lastMode = TrafficEngineMode.ClashProxyOnly;

            foreach (var app in _apps.Values)
            {
                app.LastDeltaUp = 0;
                app.LastDeltaDown = 0;
                app.ActiveConnections = 0;
                foreach (var d in app.Domains.Values) d.ActiveCount = 0;
            }

            var currentIds = new HashSet<string>(StringComparer.Ordinal);
            long tickProxyUp = 0, tickProxyDown = 0;
            int activeProxyCount = 0;

            foreach (var conn in samples)
            {
                currentIds.Add(conn.Id);
                _seenClashConns.TryGetValue(conn.Id, out var prev);
                var deltaUp = Math.Max(0, conn.Upload - prev.Up);
                var deltaDown = Math.Max(0, conn.Download - prev.Down);
                _seenClashConns[conn.Id] = (conn.Upload, conn.Download);

                if (IsDirectOrReject(conn.Chains))
                {
                    _sessionDirectBytes += deltaUp + deltaDown;
                    continue;
                }

                activeProxyCount++;
                _sessionProxyUp += deltaUp;
                _sessionProxyDown += deltaDown;
                tickProxyUp += deltaUp;
                tickProxyDown += deltaDown;

                var appName = string.IsNullOrWhiteSpace(conn.ProcessName)
                    ? (lang == ResolvedLanguage.Zh ? "未知进程" : "Unknown Process")
                    : conn.ProcessName;

                if (!_apps.TryGetValue(appName, out var bucket))
                {
                    bucket = new AppBucket();
                    _apps[appName] = bucket;
                }
                if (string.IsNullOrEmpty(bucket.ProcessPath) && !string.IsNullOrEmpty(conn.ProcessPath))
                    bucket.ProcessPath = conn.ProcessPath;

                bucket.UploadBytes += deltaUp;
                bucket.DownloadBytes += deltaDown;
                bucket.LastDeltaUp += deltaUp;
                bucket.LastDeltaDown += deltaDown;
                bucket.ActiveConnections++;
                if (!string.IsNullOrEmpty(conn.Rule)) bucket.TopRule = conn.Rule;

                if (!string.IsNullOrWhiteSpace(conn.Host))
                {
                    if (!bucket.Domains.TryGetValue(conn.Host, out var dom))
                    {
                        dom = new DomainBucket();
                        bucket.Domains[conn.Host] = dom;
                    }
                    dom.UploadBytes += deltaUp;
                    dom.DownloadBytes += deltaDown;
                    dom.ActiveCount++;
                    if (!string.IsNullOrEmpty(conn.Rule)) dom.LastRule = conn.Rule;
                    if (conn.Chains.Count > 0 && !string.IsNullOrEmpty(conn.Chains[0]))
                        dom.LastChain = conn.Chains[0];
                }
            }

            foreach (var staleId in _seenClashConns.Keys.Where(id => !currentIds.Contains(id)).ToList())
                _seenClashConns.Remove(staleId);

            var appRecords = _apps
                .Select(kv =>
                {
                    var b = kv.Value;
                    var doms = b.Domains
                        .Select(d => new TrafficDomainRecord(
                            d.Key, d.Value.UploadBytes, d.Value.DownloadBytes,
                            d.Value.LastRule, d.Value.LastChain, d.Value.ActiveCount))
                        .OrderByDescending(d => d.TotalBytes)
                        .Take(8)
                        .ToList();

                    return new TrafficAppRecord(
                        kv.Key, b.ProcessPath, b.UploadBytes, b.DownloadBytes,
                        isFirstTick ? 0 : b.LastDeltaUp / dt,
                        isFirstTick ? 0 : b.LastDeltaDown / dt,
                        b.ActiveConnections, doms, b.TopRule
                    );
                })
                .Where(r => r.TotalBytes > 0 || r.ActiveConnections > 0)
                .OrderByDescending(r => r.TotalBytes)
                .ThenByDescending(r => r.ActiveConnections)
                .Take(30)
                .ToList();

            return new TrafficSnapshot(
                now,
                TrafficEngineMode.ClashProxyOnly,
                _sessionProxyUp,
                _sessionProxyDown,
                _sessionDirectBytes,
                isFirstTick ? 0 : tickProxyUp / dt,
                isFirstTick ? 0 : tickProxyDown / dt,
                activeProxyCount,
                appRecords,
                null
            );
        }
    }

    public TrafficSnapshot IngestFallbackSamples(
        IReadOnlyList<FallbackProcessSample> samples,
        long nicDeltaDown,
        long nicDeltaUp,
        DateTime now,
        ResolvedLanguage lang = ResolvedLanguage.Zh)
    {
        lock (_sync)
        {
            if (_lastMode != TrafficEngineMode.WindowsFallback && _lastMode != TrafficEngineMode.Idle)
                Reset();

            var dt = _lastSampleTime.HasValue ? Math.Max(0.5, (now - _lastSampleTime.Value).TotalSeconds) : 1.0;
            _lastSampleTime = now;
            _lastMode = TrafficEngineMode.WindowsFallback;

            if (!_hasFallbackBaseline)
            {
                foreach (var s in samples)
                    _prevFallbackCounters[s.Key] = (s.BytesIn, s.BytesOut);
                _hasFallbackBaseline = true;
                return new TrafficSnapshot(
                    now, TrafficEngineMode.WindowsFallback, 0, 0, 0, 0, 0,
                    samples.Sum(s => s.ActiveConnections),
                    Array.Empty<TrafficAppRecord>(),
                    lang == ResolvedLanguage.Zh
                        ? "已建立系统流量基线，正在采集增量...（在偏好设置开启 Clash 外部控制可精准剔除 DIRECT 直连）"
                        : "System baseline captured — measuring live deltas... (Enable Clash Controller in Preferences for proxy-only precision)"
                );
            }

            foreach (var app in _apps.Values)
            {
                app.LastDeltaUp = 0;
                app.LastDeltaDown = 0;
                app.ActiveConnections = 0;
            }

            var currentKeys = new HashSet<string>(StringComparer.Ordinal);
            long tickUp = 0, tickDown = 0;

            foreach (var s in samples)
            {
                currentKeys.Add(s.Key);
                var hadPrev = _prevFallbackCounters.TryGetValue(s.Key, out var prev);
                _prevFallbackCounters[s.Key] = (s.BytesIn, s.BytesOut);

                var deltaIn = hadPrev ? Math.Max(0, s.BytesIn - prev.InB) : Math.Max(0, s.BytesIn);
                var deltaOut = hadPrev ? Math.Max(0, s.BytesOut - prev.OutB) : Math.Max(0, s.BytesOut);

                if (deltaIn == 0 && deltaOut == 0 && s.ActiveConnections == 0) continue;

                tickDown += deltaIn;
                tickUp += deltaOut;

                if (!_apps.TryGetValue(s.ProcessName, out var bucket))
                {
                    bucket = new AppBucket();
                    _apps[s.ProcessName] = bucket;
                }
                bucket.DownloadBytes += deltaIn;
                bucket.UploadBytes += deltaOut;
                bucket.LastDeltaDown += deltaIn;
                bucket.LastDeltaUp += deltaOut;
                bucket.ActiveConnections += s.ActiveConnections;
            }

            foreach (var stale in _prevFallbackCounters.Keys.Where(k => !currentKeys.Contains(k)).ToList())
                _prevFallbackCounters.Remove(stale);

            var totalDownTick = nicDeltaDown > 0 ? nicDeltaDown : tickDown;
            var totalUpTick = nicDeltaUp > 0 ? nicDeltaUp : tickUp;
            _sessionProxyDown += totalDownTick;
            _sessionProxyUp += totalUpTick;

            var records = _apps
                .Select(kv => new TrafficAppRecord(
                    kv.Key, "", kv.Value.UploadBytes, kv.Value.DownloadBytes,
                    kv.Value.LastDeltaUp / dt, kv.Value.LastDeltaDown / dt,
                    kv.Value.ActiveConnections, Array.Empty<TrafficDomainRecord>(), ""
                ))
                .Where(r => r.TotalBytes > 0 || r.ActiveConnections > 0)
                .OrderByDescending(r => r.TotalBytes)
                .ThenByDescending(r => r.ActiveConnections)
                .Take(30)
                .ToList();

            return new TrafficSnapshot(
                now,
                TrafficEngineMode.WindowsFallback,
                _sessionProxyUp,
                _sessionProxyDown,
                0,
                totalUpTick / dt,
                totalDownTick / dt,
                records.Sum(r => r.ActiveConnections),
                records,
                lang == ResolvedLanguage.Zh
                    ? "当前为 Windows 网卡兜底统计（含直连）。在偏好设置启用 Clash 外部控制后可精准剔除 DIRECT，只算梯子消耗。"
                    : "Showing Windows system fallback (includes DIRECT). Enable Clash Controller in Preferences for proxy-only accounting."
            );
        }
    }

    public static List<ClashConnectionSample>? ParseClashConnectionsJson(string json)
    {
        try
        {
            using var doc = JsonDocument.Parse(json);
            if (!doc.RootElement.TryGetProperty("connections", out var arr) || arr.ValueKind != JsonValueKind.Array)
                return null;

            var list = new List<ClashConnectionSample>();
            foreach (var item in arr.EnumerateArray())
            {
                if (!item.TryGetProperty("id", out var idProp)) continue;
                var id = idProp.GetString() ?? "";
                if (string.IsNullOrEmpty(id)) continue;

                long upload = item.TryGetProperty("upload", out var uProp) && uProp.TryGetInt64(out var u) ? u : 0;
                long download = item.TryGetProperty("download", out var dProp) && dProp.TryGetInt64(out var d) ? d : 0;

                var chains = new List<string>();
                if (item.TryGetProperty("chains", out var cProp) && cProp.ValueKind == JsonValueKind.Array)
                {
                    foreach (var c in cProp.EnumerateArray())
                    {
                        var cs = c.GetString();
                        if (!string.IsNullOrEmpty(cs)) chains.Add(cs);
                    }
                }

                var ruleName = item.TryGetProperty("rule", out var rProp) ? rProp.GetString() ?? "" : "";
                var rulePayload = item.TryGetProperty("rulePayload", out var rpProp) ? rpProp.GetString() ?? "" : "";
                var ruleDisplay = string.IsNullOrEmpty(rulePayload) ? ruleName : $"{ruleName}({rulePayload})";

                string procName = "", procPath = "", host = "";
                if (item.TryGetProperty("metadata", out var meta) && meta.ValueKind == JsonValueKind.Object)
                {
                    var rawProc = meta.TryGetProperty("process", out var pProp) ? (pProp.GetString() ?? "").Trim() : "";
                    procPath = meta.TryGetProperty("processPath", out var ppProp) ? (ppProp.GetString() ?? "").Trim() : "";
                    procName = !string.IsNullOrEmpty(rawProc)
                        ? rawProc
                        : (!string.IsNullOrEmpty(procPath) ? Path.GetFileName(procPath) : "");

                    var rawHost = meta.TryGetProperty("host", out var hProp) ? (hProp.GetString() ?? "").Trim() : "";
                    var destIp = meta.TryGetProperty("destinationIP", out var ipProp) ? (ipProp.GetString() ?? "").Trim() : "";
                    host = !string.IsNullOrEmpty(rawHost) ? rawHost : destIp;
                }

                list.Add(new ClashConnectionSample(id, upload, download, chains, ruleDisplay, procName, procPath, host));
            }
            return list;
        }
        catch
        {
            return null;
        }
    }
}

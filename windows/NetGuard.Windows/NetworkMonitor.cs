using System.ComponentModel;
using System.Diagnostics;
using System.Media;
using System.Runtime.CompilerServices;
using System.Windows;
using System.Windows.Threading;
using NetGuard.Core;

namespace NetGuard.Windows;

public sealed class NetworkMonitor : INotifyPropertyChanged
{
    public const string AppVersion = "2.1.0";

    public event PropertyChangedEventHandler? PropertyChanged;
    public event Action<string, string, bool>? NotificationRequested;
    public event Action? StateChanged;

    public AppSettings Settings { get; }
    private readonly TrafficAuditor _trafficAuditor = new();
    private readonly Dictionary<string, IPIntelligence> _ipIntelCache = new(StringComparer.OrdinalIgnoreCase);
    private readonly HashSet<string> _alertedTrafficApps = new(StringComparer.OrdinalIgnoreCase);
    private readonly DispatcherTimer _probeTimer;
    private readonly DispatcherTimer _trafficTimer;

    private EndpointProbe? _lastFullWs;
    private OpenAIStatusProbe? _lastFullStatus;
    private string? _lastObservedIp;
    private string? _lastObservedLoc;
    private RiskLevel? _lastRiskLevel;
    private string? _lastNotifiedKey;
    private DateTime? _lastNotifiedAt;
    private int _ipChanges;
    private bool _isConsoleVisible;
    private int _consoleSelectedTab;

    public NetworkSnapshot? Snapshot { get; private set; }
    public TrafficSnapshot? TrafficSnapshot { get; private set; }
    public List<LatencySample> History { get; } = new();
    public List<ProbeLogEntry> Logs { get; } = new();

    public bool IsChecking { get; private set; }
    public bool IsSamplingTraffic { get; private set; }
    public bool IsQuittingCodex { get; private set; }
    public bool IsDetectingClash { get; private set; }
    public int CodexProcessCount { get; private set; }
    public string? CodexQuitFeedback { get; private set; }
    public string? ClashDetectFeedback { get; private set; }
    public string? TrafficCopiedFeedback { get; private set; }
    public string? ExpandedTrafficAppId { get; set; }
    public UpdateCheckResult UpdateState { get; private set; } = new(UpdateCheckStatus.Idle, AppVersion);

    public ResolvedLanguage ResolvedLang => Settings.Language.Resolve();
    public L10n L => new(ResolvedLang);

    public int ConsoleSelectedTab
    {
        get => _consoleSelectedTab;
        set
        {
            if (_consoleSelectedTab == value) return;
            _consoleSelectedTab = value;
            OnPropertyChanged();
            RestartTrafficTimer();
            if (value == 1 && Settings.TrafficMonitoringEnabled)
                _ = SampleTrafficNowAsync();
        }
    }

    public bool LaunchAtLogin
    {
        get => WindowsSystemProbe.IsLaunchAtLoginEnabled();
        set
        {
            WindowsSystemProbe.SetLaunchAtLogin(value);
            OnPropertyChanged();
            NotifyAll();
        }
    }

    public NetworkMonitor()
    {
        Settings = AppSettings.Load();

        _probeTimer = new DispatcherTimer();
        _probeTimer.Tick += (_, _) => _ = CheckNowAsync(forceFull: false);

        _trafficTimer = new DispatcherTimer();
        _trafficTimer.Tick += (_, _) => _ = SampleTrafficNowAsync();

        RestartProbeTimer();
        RestartTrafficTimer();

        _ = CheckNowAsync(forceFull: false);
        if (Settings.TrafficMonitoringEnabled)
            _ = SampleTrafficNowAsync();
    }

    public void NotifyAll()
    {
        OnPropertyChanged(string.Empty);
        StateChanged?.Invoke();
    }

    private void OnPropertyChanged([CallerMemberName] string? name = null) =>
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));

    public void SetLanguage(AppLanguage lang)
    {
        Settings.Language = lang;
        Settings.Save();
        RecomputeRiskForCurrentSnapshot();
        NotifyAll();
    }

    public void SetRefreshInterval(int seconds)
    {
        Settings.RefreshInterval = seconds;
        Settings.Save();
        RestartProbeTimer();
        NotifyAll();
    }

    public void SetStealthMode(bool enabled)
    {
        Settings.StealthMode = enabled;
        Settings.Save();
        NotifyAll();
    }

    public void SetClashEnabled(bool enabled)
    {
        Settings.ClashEnabled = enabled;
        Settings.Save();
        NotifyAll();
        if (Settings.TrafficMonitoringEnabled)
            _ = SampleTrafficNowAsync();
    }

    public void SetTrafficMonitoringEnabled(bool enabled)
    {
        Settings.TrafficMonitoringEnabled = enabled;
        Settings.Save();
        RestartTrafficTimer();
        NotifyAll();
    }

    public void SetConsoleVisible(bool visible)
    {
        _isConsoleVisible = visible;
        RestartTrafficTimer();
        if (visible && _consoleSelectedTab == 1 && Settings.TrafficMonitoringEnabled)
            _ = SampleTrafficNowAsync();
    }

    public void RestartProbeTimer()
    {
        _probeTimer.Stop();
        if (Settings.RefreshInterval > 0)
        {
            _probeTimer.Interval = TimeSpan.FromSeconds(Settings.RefreshInterval);
            _probeTimer.Start();
        }
    }

    public void RestartTrafficTimer()
    {
        _trafficTimer.Stop();
        if (!Settings.TrafficMonitoringEnabled) return;
        var sec = (_isConsoleVisible && _consoleSelectedTab == 1) ? 3 : 8;
        _trafficTimer.Interval = TimeSpan.FromSeconds(sec);
        _trafficTimer.Start();
    }

    public void LockCurrentIPAsBaseline()
    {
        if (Snapshot is null || !Snapshot.ChatgptTrace.Ok || string.IsNullOrEmpty(Snapshot.ChatgptTrace.Ip))
            return;
        Settings.BaselineIP = Snapshot.ChatgptTrace.Ip;
        Settings.BaselineLoc = Snapshot.ChatgptTrace.Loc;
        Settings.Save();
        _ipChanges = 0;
        RecomputeRiskForCurrentSnapshot();
        NotifyAll();
    }

    public void ClearBaseline()
    {
        Settings.BaselineIP = "";
        Settings.BaselineLoc = "";
        Settings.Save();
        _ipChanges = 0;
        RecomputeRiskForCurrentSnapshot();
        NotifyAll();
    }

    public void ClearLogs()
    {
        Logs.Clear();
        History.Clear();
        NotifyAll();
    }

    public void ResetTrafficSession()
    {
        _trafficAuditor.Reset();
        WindowsSystemProbe.ResetNicBaseline();
        _alertedTrafficApps.Clear();
        ExpandedTrafficAppId = null;
        TrafficSnapshot = null;
        NotifyAll();
        if (Settings.TrafficMonitoringEnabled)
            _ = SampleTrafficNowAsync();
    }

    public void CopyDirectProcessRule(string processName)
    {
        var rule = TrafficAuditor.MakeDirectProcessRule(processName);
        try { Clipboard.SetText(rule); } catch { }
        TrafficCopiedFeedback = L.T($"已复制直连规则：{rule}", $"Copied DIRECT rule: {rule}");
        NotifyAll();
        ClearFeedbackLater(TrafficCopiedFeedback, () => TrafficCopiedFeedback = null);
    }

    public void CopyDirectDomainRule(string host)
    {
        var rule = TrafficAuditor.MakeDirectDomainRule(host);
        try { Clipboard.SetText(rule); } catch { }
        TrafficCopiedFeedback = L.T($"已复制域名直连规则：{rule}", $"Copied domain rule: {rule}");
        NotifyAll();
        ClearFeedbackLater(TrafficCopiedFeedback, () => TrafficCopiedFeedback = null);
    }

    private void ClearFeedbackLater(string? captured, Action clearAction)
    {
        var timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(4.5) };
        timer.Tick += (_, _) =>
        {
            timer.Stop();
            if (TrafficCopiedFeedback == captured || CodexQuitFeedback == captured)
            {
                clearAction();
                NotifyAll();
            }
        };
        timer.Start();
    }

    // MARK: - One-Click Check for Updates

    public async Task CheckForUpdatesAsync()
    {
        if (UpdateState.Status == UpdateCheckStatus.Checking) return;
        UpdateState = new UpdateCheckResult(UpdateCheckStatus.Checking, AppVersion);
        NotifyAll();

        var lang = ResolvedLang;
        var result = await Task.Run(async () =>
        {
            var proxy = WindowsSystemProbe.DetectLocalProxy().ProxyAddress;
            return await WindowsSystemProbe.CheckForUpdatesAsync(AppVersion, proxy, lang);
        });

        UpdateState = result;
        NotifyAll();

        if (result.Status == UpdateCheckStatus.UpdateAvailable && Settings.EnableSystemNotifications)
        {
            NotificationRequested?.Invoke(
                L.T($"网络哨兵发现新版本 {result.LatestTag}", $"NetGuard Update Available ({result.LatestTag})"),
                L.T("打开控制台「偏好设置」即可前往下载最新 Windows 安装包。", "Open Console Preferences to download the latest Windows release."),
                false
            );
        }
    }

    public void OpenReleaseDownloadPage()
    {
        var url = UpdateState.ReleaseUrl ?? "https://github.com/ownvicgyq-byte/NetGuard/releases/latest";
        try { Process.Start(new ProcessStartInfo(url) { UseShellExecute = true }); } catch { }
    }

    // MARK: - Clash Auto-Detect

    public async Task AutoDetectClashAsync()
    {
        if (IsDetectingClash) return;
        IsDetectingClash = true;
        ClashDetectFeedback = L.T("正在扫描本机 Clash / Mihomo 控制器...", "Scanning local Clash / Mihomo controllers...");
        NotifyAll();

        var secret = Settings.ClashSecret;
        var (ep, status) = await Task.Run(() => ClashClient.AutoDetectAsync(secret));

        IsDetectingClash = false;
        if (!string.IsNullOrEmpty(ep))
        {
            Settings.ClashEndpoint = ep;
            Settings.ClashEnabled = true;
            Settings.Save();
            if (status == "ok")
            {
                ClashDetectFeedback = L.T($"已连接本机控制器：{ep}", $"Connected to controller: {ep}");
                NotifyAll();
                await CheckNowAsync(forceFull: false);
                if (Settings.TrafficMonitoringEnabled) await SampleTrafficNowAsync();
                return;
            }
            ClashDetectFeedback = L.T($"发现控制器 {ep}，请填写 Secret 密钥", $"Found {ep} — please enter Bearer Secret");
        }
        else
        {
            ClashDetectFeedback = L.T("未发现运行中的 External Controller（可在 Clash 设置开启 127.0.0.1:9097）", "No local External Controller found (enable 127.0.0.1:9097 in Clash)");
        }
        NotifyAll();
    }

    // MARK: - Safe Quit ChatGPT / Codex (STRICTLY MANUAL — NEVER CALLED BY ALERTS)

    public async Task SafeQuitCodexAsync()
    {
        if (IsQuittingCodex) return;
        IsQuittingCodex = true;
        CodexQuitFeedback = L.T("正在优雅退出 ChatGPT / Codex...", "Gracefully quitting ChatGPT / Codex...");
        NotifyAll();

        var (before, remaining) = await Task.Run(async () =>
        {
            var procs = WindowsSystemProbe.FindCodexProcesses();
            var initial = procs.Count;
            if (initial == 0)
            {
                WindowsSystemProbe.CleanupStaleCodexLocks();
                return (0, 0);
            }

            // Step 1: Graceful window close
            foreach (var p in procs)
            {
                try { p.CloseMainWindow(); } catch { }
                p.Dispose();
            }
            await Task.Delay(1500);

            // Step 2: Clean up stubborn survivors
            var survivors = WindowsSystemProbe.FindCodexProcesses();
            foreach (var p in survivors)
            {
                try { p.Kill(entireProcessTree: true); } catch { }
                p.Dispose();
            }
            if (survivors.Count > 0) await Task.Delay(500);

            var after = WindowsSystemProbe.CountCodexProcesses();
            if (after == 0) WindowsSystemProbe.CleanupStaleCodexLocks();
            return (initial, after);
        });

        CodexProcessCount = remaining;
        IsQuittingCodex = false;

        if (before == 0)
        {
            CodexQuitFeedback = L.T("已完全退出（0 个后台进程），可放心切网", "Fully exited (0 background processes) — safe to switch nodes");
        }
        else if (remaining == 0)
        {
            CodexQuitFeedback = L.T($"已安全清理 {before} 个进程，可放心切网", $"Safely terminated {before} processes — safe to switch nodes");
            try { SystemSounds.Asterisk.Play(); } catch { }
        }
        else
        {
            CodexQuitFeedback = L.T($"仍有 {remaining} 个进程未退出，请重试", $"{remaining} processes still active — please retry");
        }
        NotifyAll();
        ClearFeedbackLater(CodexQuitFeedback, () => CodexQuitFeedback = null);
    }

    // MARK: - Main Network Probe

    private void RecomputeRiskForCurrentSnapshot()
    {
        if (Snapshot is null) return;
        var s = Snapshot;
        var (score, level, findings, drift) = RiskEngine.EvaluateRisk(
            s.ProbeMode, s.Proxy, s.ChatgptTrace, s.GeneralTrace, s.WsProbe, s.OpenaiStatus,
            s.IpIntel, s.Consistency.DnsHealth, Settings.BaselineIP, Settings.BaselineLoc,
            _ipChanges, false, ResolvedLang);

        Snapshot = s with
        {
            RiskScore = score,
            RiskLevel = level,
            Findings = findings,
            IpChangedFromBaseline = drift,
            IpChangeCount = _ipChanges
        };
    }

    public async Task CheckNowAsync(bool forceFull = true)
    {
        if (IsChecking) return;
        IsChecking = true;
        NotifyAll();

        try
        {
            var useStealth = Settings.StealthMode && !forceFull;
            var activeMode = useStealth ? ProbeMode.Stealth : ProbeMode.Full;
            var useClash = Settings.ClashEnabled;
            var clashEp = Settings.ClashEndpoint;
            var clashSec = Settings.ClashSecret;
            var lang = ResolvedLang;
            var cachedIntel = new Dictionary<string, IPIntelligence>(_ipIntelCache, StringComparer.OrdinalIgnoreCase);
            var cachedWs = _lastFullWs;
            var cachedStatus = _lastFullStatus;

            var probed = await Task.Run(async () =>
            {
                var proxy = WindowsSystemProbe.DetectLocalProxy();
                var dnsHealth = WindowsSystemProbe.DetectDnsHealth();
                var proxyArg = proxy.ProxyAddress;
                var codexCount = WindowsSystemProbe.CountCodexProcesses();
                var clashInfo = useClash ? await ClashClient.ProbeAsync(clashEp, clashSec, lang) : null;

                if (useStealth)
                {
                    var gen = await WindowsSystemProbe.ProbeTraceAsync("https://www.cloudflare.com/cdn-cgi/trace", proxyArg);
                    IPIntelligence intel;
                    if (!string.IsNullOrEmpty(gen.Ip) && cachedIntel.TryGetValue(gen.Ip, out var hit) && hit.Ok)
                        intel = hit;
                    else if (!string.IsNullOrEmpty(gen.Ip))
                        intel = await WindowsSystemProbe.ProbeIPIntelligenceAsync(gen.Ip, proxyArg);
                    else
                        intel = IPIntelligence.Empty;

                    var ws = cachedWs ?? new EndpointProbe(true, 0, 0, 0, 0, null);
                    var st = cachedStatus ?? new OpenAIStatusProbe(false, "stealth", lang == ResolvedLanguage.Zh ? "静默模式未探测" : "Skipped in Stealth Mode");
                    return (proxy, dnsHealth, clashInfo, cg: gen, gen, ws, st, intel, codexCount);
                }
                else
                {
                    var cgTask = WindowsSystemProbe.ProbeTraceAsync("https://chatgpt.com/cdn-cgi/trace", proxyArg);
                    var genTask = WindowsSystemProbe.ProbeTraceAsync("https://www.cloudflare.com/cdn-cgi/trace", proxyArg);
                    var wsTask = WindowsSystemProbe.ProbeEndpointAsync("https://ws.chatgpt.com/", proxyArg);
                    var stTask = WindowsSystemProbe.ProbeOpenAIStatusAsync(proxyArg);
                    await Task.WhenAll(cgTask, genTask, wsTask, stTask);

                    var cg = cgTask.Result;
                    var gen = genTask.Result;
                    var ws = wsTask.Result;
                    var st = stTask.Result;
                    var primaryIp = cg.Ok && !string.IsNullOrEmpty(cg.Ip) ? cg.Ip : gen.Ip;

                    IPIntelligence intel;
                    if (!string.IsNullOrEmpty(primaryIp) && cachedIntel.TryGetValue(primaryIp, out var hit) && hit.Ok)
                        intel = hit;
                    else if (!string.IsNullOrEmpty(primaryIp))
                        intel = await WindowsSystemProbe.ProbeIPIntelligenceAsync(primaryIp, proxyArg);
                    else
                        intel = IPIntelligence.Empty;

                    return (proxy, dnsHealth, clashInfo, cg, gen, ws, st, intel, codexCount);
                }
            });

            CodexProcessCount = probed.codexCount;
            if (probed.intel.Ok && !string.IsNullOrEmpty(probed.intel.Ip))
                _ipIntelCache[probed.intel.Ip] = probed.intel;
            if (activeMode == ProbeMode.Full)
            {
                _lastFullWs = probed.ws;
                _lastFullStatus = probed.st;
            }

            var prevIp = _lastObservedIp;
            var prevLoc = _lastObservedLoc;
            bool crossJump = false, ipChanged = false;

            if (probed.cg.Ok && !string.IsNullOrEmpty(probed.cg.Ip))
            {
                if (!string.IsNullOrEmpty(_lastObservedIp) && _lastObservedIp != probed.cg.Ip)
                {
                    _ipChanges++;
                    ipChanged = true;
                    if (!string.IsNullOrEmpty(_lastObservedLoc) && _lastObservedLoc != probed.cg.Loc)
                        crossJump = true;
                }
                _lastObservedIp = probed.cg.Ip;
                _lastObservedLoc = probed.cg.Loc;

                if (string.IsNullOrEmpty(Settings.BaselineIP) && !probed.cg.IsIPv6 && !RiskEngine.UnsupportedRegions.Contains(probed.cg.Loc))
                {
                    Settings.BaselineIP = probed.cg.Ip;
                    Settings.BaselineLoc = probed.cg.Loc;
                    Settings.Save();
                }
            }

            var consistency = RiskEngine.EvaluateConsistency(
                probed.cg.Ok ? probed.cg.Loc : probed.intel.CountryCode,
                probed.intel.Timezone,
                probed.dnsHealth
            );

            var (score, level, findings, drift) = RiskEngine.EvaluateRisk(
                activeMode, probed.proxy, probed.cg, probed.gen, probed.ws, probed.st,
                probed.intel, probed.dnsHealth, Settings.BaselineIP, Settings.BaselineLoc,
                _ipChanges, crossJump, ResolvedLang
            );

            // Non-destructive alerts ONLY (NEVER auto-kills Codex or any process!)
            var enteredDanger = level == RiskLevel.Danger && _lastRiskLevel != RiskLevel.Danger;
            if (Settings.AlertSoundOnDanger && (enteredDanger || ipChanged))
            {
                try { SystemSounds.Hand.Play(); } catch { }
            }
            DispatchNativeAlert(level, score, enteredDanger, ipChanged, crossJump, prevIp, prevLoc, probed.cg, probed.intel, findings.FirstOrDefault());
            _lastRiskLevel = level;

            var now = DateTime.Now;
            Snapshot = new NetworkSnapshot(
                now, activeMode, probed.proxy, probed.cg, probed.gen, probed.ws, probed.st,
                probed.intel, consistency, probed.clashInfo, score, level, findings, drift, _ipChanges
            );

            History.Add(new LatencySample(now, probed.cg.Ok ? probed.cg.TtfbSeconds * 1000.0 : 0, probed.cg.Ok));
            if (History.Count > 30) History.RemoveAt(0);

            Logs.Insert(0, new ProbeLogEntry(
                now, activeMode,
                probed.cg.Ok ? probed.cg.Ip : L.T("不可达", "Unreachable"),
                probed.cg.Ok ? probed.cg.Loc : "--",
                probed.cg.Ok ? probed.cg.Colo : "--",
                probed.cg.IsIPv6,
                probed.intel.Category,
                probed.intel.Ok ? probed.intel.ShortOrgLabel(ResolvedLang) : "--",
                probed.cg.Ok ? probed.cg.TtfbSeconds * 1000.0 : 0,
                (activeMode == ProbeMode.Full && probed.ws.Ok) ? probed.ws.TtfbSeconds * 1000.0 : 0,
                probed.proxy.ModeLabel(ResolvedLang),
                score, level, probed.cg.Ok,
                findings.FirstOrDefault()?.Title ?? L.T("正常", "Healthy")
            ));
            if (Logs.Count > 60) Logs.RemoveAt(Logs.Count - 1);
        }
        finally
        {
            IsChecking = false;
            NotifyAll();
        }
    }

    private void DispatchNativeAlert(
        RiskLevel level, int score, bool enteredDanger, bool ipChanged, bool crossJump,
        string? prevIp, string? prevLoc, TraceProbe trace, IPIntelligence intel, RiskFinding? topFinding)
    {
        if (!Settings.EnableSystemNotifications) return;

        string? key = null;
        string title = "", body = "";

        if (enteredDanger)
        {
            key = $"danger|{trace.Ip}|{topFinding?.Title}";
            title = L.T($"网络哨兵高危预警 ({score}分)", $"NetGuard High-Risk Alert ({score}/100)");
            body = topFinding is not null
                ? $"{topFinding.Title} — {topFinding.Detail}"
                : L.T("当前网络风控风险较高，请检查节点（绝不自动关闭进程）。", "Elevated risk detected — inspect your node.");
        }
        else if (crossJump && !string.IsNullOrEmpty(prevLoc))
        {
            key = $"jump|{prevLoc}->{trace.Loc}|{trace.Ip}";
            title = L.T($"检测到跨国 IP 漂移 ({prevLoc} → {trace.Loc})", $"Cross-Country IP Drift ({prevLoc} → {trace.Loc})");
            body = L.T($"出口已切换至 {trace.Ip} ({intel.Category.BadgeText(ResolvedLang)})", $"Exit switched to {trace.Ip} ({intel.Category.BadgeText(ResolvedLang)})");
        }
        else if (ipChanged && !string.IsNullOrEmpty(prevIp))
        {
            key = $"ip|{prevIp}->{trace.Ip}";
            var downgraded = intel.Ok && intel.Category is IPNetworkCategory.Hosting or IPNetworkCategory.Proxy;
            title = downgraded
                ? L.T($"出口 IP 变更且降级为{intel.Category.BadgeText(ResolvedLang)}", $"Exit IP Downgraded to {intel.Category.BadgeText(ResolvedLang)}")
                : L.T("出口 IP 发生变动", "Exit IP Changed");
            body = $"{prevIp} → {trace.Ip} ({trace.Loc})";
        }

        if (key is null) return;
        if (_lastNotifiedKey == key && _lastNotifiedAt.HasValue && (DateTime.Now - _lastNotifiedAt.Value).TotalSeconds < 300)
            return;

        _lastNotifiedKey = key;
        _lastNotifiedAt = DateTime.Now;
        NotificationRequested?.Invoke(title, body, level == RiskLevel.Danger);
    }

    // MARK: - Dual-Engine Traffic Sampling

    public async Task SampleTrafficNowAsync()
    {
        if (IsSamplingTraffic) return;
        IsSamplingTraffic = true;

        try
        {
            var useClash = Settings.ClashEnabled;
            var ep = Settings.ClashEndpoint;
            var sec = Settings.ClashSecret;
            var lang = ResolvedLang;
            var prevMode = TrafficSnapshot?.EngineMode;

            var snap = await Task.Run(async () =>
            {
                if (useClash)
                {
                    var (status, body) = await ClashClient.RequestAsync(ep, "/connections", sec);
                    if (status == 200)
                    {
                        var conns = TrafficAuditor.ParseClashConnectionsJson(body);
                        if (conns is not null)
                            return _trafficAuditor.IngestClashConnections(conns, DateTime.Now, lang);
                    }
                }

                var (samples, nicDown, nicUp) = WindowsSystemProbe.SampleWindowsFallbackTraffic();
                return _trafficAuditor.IngestFallbackSamples(samples, nicDown, nicUp, DateTime.Now, lang);
            });

            TrafficSnapshot = snap;
            CheckTrafficQuotaAlerts(snap);
            NotifyAll();

            // Schedule a quick 2s follow-up after initial Windows baseline capture
            if (snap.EngineMode == TrafficEngineMode.WindowsFallback && snap.Apps.Count == 0 && prevMode != TrafficEngineMode.WindowsFallback)
            {
                var quick = new DispatcherTimer { Interval = TimeSpan.FromSeconds(2) };
                quick.Tick += (_, _) => { quick.Stop(); _ = SampleTrafficNowAsync(); };
                quick.Start();
            }
        }
        finally
        {
            IsSamplingTraffic = false;
        }
    }

    private void CheckTrafficQuotaAlerts(TrafficSnapshot snap)
    {
        if (!Settings.EnableSystemNotifications || Settings.TrafficAlertThresholdMB <= 0) return;
        long threshold = (long)Settings.TrafficAlertThresholdMB * 1024 * 1024;
        var scopeTag = snap.EngineMode == TrafficEngineMode.ClashProxyOnly
            ? L.T("梯子代理流量", "proxy traffic")
            : L.T("系统流量", "system traffic");

        foreach (var app in snap.Apps)
        {
            if (app.TotalBytes < threshold || !_alertedTrafficApps.Add(app.ProcessName)) continue;
            NotificationRequested?.Invoke(
                L.T($"{app.ProcessName} 耗流超标 ({NetGuardFormat.Bytes(app.TotalBytes)})", $"High Traffic: {app.ProcessName} ({NetGuardFormat.Bytes(app.TotalBytes)})"),
                L.T($"本会话已消耗超过 {Settings.TrafficAlertThresholdMB} MB {scopeTag}，可在控制台「流量审计」复制 DIRECT 规则（绝不自动关闭进程）。",
                    $"Exceeded {Settings.TrafficAlertThresholdMB} MB of {scopeTag}. Copy a DIRECT rule in Traffic Audit (processes are never auto-killed)."),
                true
            );
        }
    }
}

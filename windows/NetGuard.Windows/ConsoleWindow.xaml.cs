using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using NetGuard.Core;

namespace NetGuard.Windows;

public partial class ConsoleWindow : Window
{
    private readonly NetworkMonitor _monitor;
    private readonly Action _onHudSettingsChanged;
    private readonly Action _onResetHudPosition;
    private readonly Action _onQuitApp;

    public ConsoleWindow(
        NetworkMonitor monitor,
        Action onHudSettingsChanged,
        Action onResetHudPosition,
        Action onQuitApp)
    {
        InitializeComponent();
        _monitor = monitor;
        _onHudSettingsChanged = onHudSettingsChanged;
        _onResetHudPosition = onResetHudPosition;
        _onQuitApp = onQuitApp;

        Closing += (_, e) =>
        {
            e.Cancel = true;
            Hide();
            _monitor.SetConsoleVisible(false);
        };

        _monitor.StateChanged += () => Dispatcher.Invoke(() =>
        {
            if (IsVisible) Render();
        });
        Render();
    }

    public void ShowAndFocus(int? tabIndex = null)
    {
        if (tabIndex.HasValue)
            _monitor.ConsoleSelectedTab = tabIndex.Value;
        Show();
        if (WindowState == WindowState.Minimized)
            WindowState = WindowState.Normal;
        Activate();
        _monitor.SetConsoleVisible(true);
        Render();
    }

    public void Render()
    {
        var L = _monitor.L;
        var lang = _monitor.ResolvedLang;
        Title = L.T("网络哨兵 · 控制台", "NetGuard Console");

        var mainGrid = new Grid();
        mainGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(184) });
        mainGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(0.8) });
        mainGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

        // Left Sleek Sidebar (Linear / OrbStack Aesthetic)
        var riskHex = _monitor.Snapshot?.RiskLevel.HexColor() ?? "#6B758A";
        var sideDock = new DockPanel { LastChildFill = true };

        // Top Brand
        var brandRow = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(16, 18, 14, 18), VerticalAlignment = VerticalAlignment.Center };
        var shieldBadge = new Border
        {
            Width = 26, Height = 26,
            CornerRadius = new CornerRadius(7),
            Background = UiHelpers.BrushFromHex("#34D399", 40),
            BorderBrush = UiHelpers.WhiteAlpha(0.14),
            BorderThickness = new Thickness(0.6),
            Child = UiHelpers.Txt("🛡", 12, FontWeights.SemiBold, UiHelpers.BrushFromHex("#34D399"))
        };
        ((TextBlock)shieldBadge.Child).HorizontalAlignment = HorizontalAlignment.Center;
        ((TextBlock)shieldBadge.Child).VerticalAlignment = VerticalAlignment.Center;
        brandRow.Children.Add(shieldBadge);
        var brandTxtStack = new StackPanel { Margin = new Thickness(9, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center };
        brandTxtStack.Children.Add(UiHelpers.Txt(L.T("网络哨兵", "NetGuard"), 13, FontWeights.SemiBold));
        brandTxtStack.Children.Add(UiHelpers.Txt($"v{NetworkMonitor.AppVersion}", 9.5, fg: UiHelpers.WhiteAlpha(0.42), mono: true));
        brandRow.Children.Add(brandTxtStack);
        DockPanel.SetDock(brandRow, Dock.Top);
        sideDock.Children.Add(brandRow);

        // Bottom Live Status + Full Check Button
        var sideBottom = new StackPanel { Margin = new Thickness(12) };
        if (_monitor.Snapshot is { } sideSnap)
        {
            var miniRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            miniRow.Children.Add(UiHelpers.CreateStatusDot(riskHex, 7));
            var miniTxt = new StackPanel { Margin = new Thickness(7, 0, 0, 0) };
            miniTxt.Children.Add(UiHelpers.Txt($"{sideSnap.RiskLevel.Label(lang)} · {sideSnap.RiskScore}", 11, FontWeights.SemiBold, UiHelpers.BrushFromHex(riskHex), mono: true));
            miniTxt.Children.Add(UiHelpers.Txt(
                sideSnap.ChatgptTrace.Ok ? $"{sideSnap.ChatgptTrace.Loc} · {NetGuardFormat.Latency(sideSnap.ChatgptTrace.TtfbSeconds)}" : L.T("离线", "Offline"),
                9.5, fg: UiHelpers.WhiteAlpha(0.46), mono: true));
            miniRow.Children.Add(miniTxt);
            var miniCard = UiHelpers.CreateCard(miniRow, 8, new Thickness(9), 0.038);
            miniCard.Margin = new Thickness(0, 0, 0, 8);
            sideBottom.Children.Add(miniCard);
        }
        var fullBtn = UiHelpers.CreateActionButton(
            _monitor.IsChecking ? L.T("正在探测…", "Probing…") : L.T("↻ 立即全量检测", "↻ Full Check"),
            () => _ = _monitor.CheckNowAsync(true),
            fontSize: 11,
            padding: new Thickness(10, 7, 10, 7),
            isEnabled: !_monitor.IsChecking);
        fullBtn.HorizontalAlignment = HorizontalAlignment.Stretch;
        sideBottom.Children.Add(fullBtn);
        DockPanel.SetDock(sideBottom, Dock.Bottom);
        sideDock.Children.Add(sideBottom);

        // Navigation Items
        var navList = new StackPanel { Margin = new Thickness(10, 0, 10, 0) };
        var tabDefs = new[]
        {
            (0, "◉", L.T("实时监控", "Overview")),
            (1, "⇅", L.T("流量审计", "Traffic Audit")),
            (2, "≡", L.T($"检测记录 ({_monitor.Logs.Count})", $"Logs ({_monitor.Logs.Count})")),
            (3, "⚙", L.T("偏好设置", "Preferences"))
        };
        foreach (var (idx, icon, label) in tabDefs)
        {
            var selected = _monitor.ConsoleSelectedTab == idx;
            var itemBtn = UiHelpers.CreateActionButton(
                $"{icon}   {label}",
                () => { _monitor.ConsoleSelectedTab = idx; Render(); },
                accentHex: null,
                solid: false,
                fontSize: 11.5,
                padding: new Thickness(10, 7, 10, 7));
            itemBtn.HorizontalContentAlignment = HorizontalAlignment.Left;
            itemBtn.Background = selected ? UiHelpers.WhiteAlpha(0.09) : Brushes.Transparent;
            itemBtn.BorderThickness = new Thickness(0);
            itemBtn.Foreground = selected ? Brushes.White : UiHelpers.WhiteAlpha(0.62);
            itemBtn.Margin = new Thickness(0, 0, 0, 3);
            navList.Children.Add(itemBtn);
        }
        sideDock.Children.Add(navList);

        var sideBorder = new Border
        {
            Background = UiHelpers.BrushFromHex("#0B0D11"),
            Child = sideDock
        };
        Grid.SetColumn(sideBorder, 0);
        mainGrid.Children.Add(sideBorder);

        var vDiv = UiHelpers.HairlineV();
        Grid.SetColumn(vDiv, 1);
        mainGrid.Children.Add(vDiv);

        UIElement body = _monitor.ConsoleSelectedTab switch
        {
            0 => BuildOverviewTab(),
            1 => BuildTrafficTab(),
            2 => BuildLogsTab(),
            _ => BuildSettingsTab()
        };
        Grid.SetColumn(body, 2);
        mainGrid.Children.Add(body);

        RootGrid.Children.Clear();
        RootGrid.Children.Add(mainGrid);
    }

    // MARK: - Tab 0: Overview + Deep Diagnostics

    private UIElement BuildOverviewTab()
    {
        var L = _monitor.L;
        var lang = _monitor.ResolvedLang;
        var stack = new StackPanel { Margin = new Thickness(18) };

        if (_monitor.Snapshot is not { } snap)
        {
            var loading = UiHelpers.Txt(L.T("正在进行首次全链路网络探测...", "Running initial network diagnostics..."), 13, fg: UiHelpers.WhiteAlpha(0.7));
            loading.HorizontalAlignment = HorizontalAlignment.Center;
            loading.Margin = new Thickness(0, 120, 0, 0);
            stack.Children.Add(loading);
            return new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Content = stack };
        }

        var riskHex = snap.RiskLevel.HexColor();

        // Hero Row: Risk Score + Exit IP Card
        var heroGrid = new Grid { Margin = new Thickness(0, 0, 0, 12) };
        heroGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(160) });
        heroGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(12) });
        heroGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

        var gaugeStack = new StackPanel { HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
        var ring = new Border
        {
            Width = 88, Height = 88,
            CornerRadius = new CornerRadius(44),
            BorderBrush = UiHelpers.BrushFromHex(riskHex),
            BorderThickness = new Thickness(7),
            Background = UiHelpers.BrushFromHex(riskHex, 24),
            Child = new StackPanel
            {
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                Children =
                {
                    UiHelpers.Txt($"{snap.RiskScore}", 24, FontWeights.ExtraBold, UiHelpers.BrushFromHex(riskHex), mono: true),
                    UiHelpers.Txt(snap.RiskLevel.Label(lang), 11, FontWeights.Bold, UiHelpers.BrushFromHex(riskHex))
                }
            }
        };
        ((StackPanel)ring.Child).Children[0].SetValue(FrameworkElement.HorizontalAlignmentProperty, HorizontalAlignment.Center);
        ((StackPanel)ring.Child).Children[1].SetValue(FrameworkElement.HorizontalAlignmentProperty, HorizontalAlignment.Center);
        gaugeStack.Children.Add(ring);
        var gLbl = UiHelpers.Txt(L.T("危险度评分 (0-100)", "Risk Score (0–100)"), 10, fg: UiHelpers.WhiteAlpha(0.55));
        gLbl.HorizontalAlignment = HorizontalAlignment.Center;
        gLbl.Margin = new Thickness(0, 8, 0, 0);
        gaugeStack.Children.Add(gLbl);
        var gaugeCard = UiHelpers.CreateCard(gaugeStack, 12, new Thickness(12));
        Grid.SetColumn(gaugeCard, 0);
        heroGrid.Children.Add(gaugeCard);

        // Exit IP Summary Card
        var ipStack = new StackPanel();
        var topRow = new DockPanel { Margin = new Thickness(0, 0, 0, 6) };
        var modeTitle = UiHelpers.Txt(
            snap.ProbeMode == ProbeMode.Stealth ? L.T("实时出口 (静默巡检)", "Live Exit (Stealth)") : L.T("ChatGPT 实时出口 (全量)", "ChatGPT Live Exit (Full)"),
            11, FontWeights.SemiBold, UiHelpers.WhiteAlpha(0.6));
        DockPanel.SetDock(modeTitle, Dock.Left);
        topRow.Children.Add(modeTitle);

        var pills = new StackPanel { Orientation = Orientation.Horizontal };
        if (snap.IpIntel.Ok)
        {
            var p = UiHelpers.CreatePill(snap.IpIntel.Category.BadgeText(lang), snap.IpIntel.Category.HexColor(), 10);
            p.Margin = new Thickness(0, 0, 5, 0);
            pills.Children.Add(p);
        }
        if (snap.ChatgptTrace.Ok)
        {
            var v = UiHelpers.CreatePill(snap.ChatgptTrace.IsIPv6 ? L.T("IPv6 高危", "IPv6 Risk") : L.T("固定 IPv4", "IPv4"),
                snap.ChatgptTrace.IsIPv6 ? RiskLevel.Danger.HexColor() : RiskLevel.Safe.HexColor(), 10);
            v.Margin = new Thickness(0, 0, 5, 0);
            pills.Children.Add(v);
            pills.Children.Add(UiHelpers.CreatePill($"{snap.ChatgptTrace.Loc} · {snap.ChatgptTrace.Colo}", "#22D3EE", 10));
        }
        DockPanel.SetDock(pills, Dock.Right);
        topRow.Children.Add(pills);
        ipStack.Children.Add(topRow);

        var ipLine = new DockPanel { Margin = new Thickness(0, 0, 0, 6) };
        var ipLeft = new StackPanel();
        ipLeft.Children.Add(UiHelpers.Txt(
            snap.ChatgptTrace.Ok ? snap.ChatgptTrace.Ip : L.T("无法连接", "Unreachable"),
            20, FontWeights.Bold,
            snap.ChatgptTrace.Ok ? Brushes.White : UiHelpers.BrushFromHex(RiskLevel.Danger.HexColor()), mono: true));
        if (snap.IpIntel.Ok)
        {
            var locStr = string.IsNullOrEmpty(snap.IpIntel.LocationLabel) ? "" : $" · {snap.IpIntel.LocationLabel}";
            ipLeft.Children.Add(UiHelpers.Txt($"{snap.IpIntel.ShortOrgLabel(lang)}{locStr}", 11, fg: UiHelpers.BrushFromHex(snap.IpIntel.Category.HexColor()), mono: true));
        }
        DockPanel.SetDock(ipLeft, Dock.Left);
        ipLine.Children.Add(ipLeft);

        var pinBtn = UiHelpers.CreateActionButton(L.T("🔒 设为安全基准", "🔒 Pin Baseline"), _monitor.LockCurrentIPAsBaseline, fontSize: 11, padding: new Thickness(10, 5, 10, 5));
        pinBtn.VerticalAlignment = VerticalAlignment.Center;
        DockPanel.SetDock(pinBtn, Dock.Right);
        ipLine.Children.Add(pinBtn);
        ipStack.Children.Add(ipLine);

        if (snap.ClashInfo is { } clash)
        {
            var cRow = new StackPanel { Orientation = Orientation.Horizontal };
            if (clash.Connected)
            {
                cRow.Children.Add(UiHelpers.Txt(L.T("⚡ Clash 当前节点：", "⚡ Clash Active Node: "), 11, fg: UiHelpers.WhiteAlpha(0.68)));
                var nTxt = UiHelpers.Txt(clash.ShortNodeDisplay, 11, FontWeights.Bold, Brushes.White, mono: true);
                nTxt.Margin = new Thickness(0, 0, 6, 0);
                cRow.Children.Add(nTxt);
                if (!string.IsNullOrEmpty(clash.NodeType))
                {
                    var tp = UiHelpers.CreatePill(clash.NodeType, "#818CF8", 9.5);
                    tp.Margin = new Thickness(0, 0, 5, 0);
                    cRow.Children.Add(tp);
                }
                cRow.Children.Add(UiHelpers.CreatePill(clash.ModeBadge, "#A855F7", 9.5));
            }
            else
            {
                cRow.Children.Add(UiHelpers.Txt($"⚠ Clash: {clash.ErrorMessage ?? L.T("未连接", "Disconnected")}", 11, fg: UiHelpers.BrushFromHex(RiskLevel.Caution.HexColor())));
            }
            ipStack.Children.Add(new Border
            {
                Background = UiHelpers.BrushFromHex("#A855F7", clash.Connected ? (byte)36 : (byte)16),
                CornerRadius = new CornerRadius(7),
                Padding = new Thickness(8, 5, 8, 5),
                Margin = new Thickness(0, 0, 0, 8),
                Child = cRow
            });
        }

        ipStack.Children.Add(new Border { Height = 1, Background = UiHelpers.WhiteAlpha(0.08), Margin = new Thickness(0, 2, 0, 8) });

        var bottomRow = new DockPanel();
        var bLeft = new StackPanel();
        bLeft.Children.Add(UiHelpers.Txt(
            snap.ProbeMode == ProbeMode.Stealth ? L.T("隐蔽静默模式状态", "Stealth Mode Status") : L.T("普通流量出口 (Cloudflare)", "General Exit (Cloudflare)"),
            10, fg: UiHelpers.WhiteAlpha(0.5)));
        bLeft.Children.Add(UiHelpers.Txt(
            snap.ProbeMode == ProbeMode.Stealth
                ? L.T("定时巡检零 OpenAI 触达（点右上角可全量检测）", "Zero OpenAI hits on scheduled checks")
                : (snap.GeneralTrace.Ok ? $"{snap.GeneralTrace.Ip} ({snap.GeneralTrace.Loc})" : L.T("检测失败", "Probe failed")),
            11, FontWeights.Medium, snap.ProbeMode == ProbeMode.Stealth ? UiHelpers.BrushFromHex("#67E8F9") : UiHelpers.WhiteAlpha(0.88), mono: true));
        DockPanel.SetDock(bLeft, Dock.Left);
        bottomRow.Children.Add(bLeft);

        var bRight = new StackPanel { HorizontalAlignment = HorizontalAlignment.Right };
        var brTitle = UiHelpers.Txt(L.T("已锁定安全基准 IP", "Pinned Safe Baseline"), 10, fg: UiHelpers.WhiteAlpha(0.5));
        brTitle.HorizontalAlignment = HorizontalAlignment.Right;
        bRight.Children.Add(brTitle);
        var brVal = UiHelpers.Txt(
            string.IsNullOrEmpty(_monitor.Settings.BaselineIP) ? L.T("未设置", "Not set") : $"{_monitor.Settings.BaselineIP} ({_monitor.Settings.BaselineLoc})",
            11.5, FontWeights.Medium, UiHelpers.BrushFromHex(snap.IpChangedFromBaseline ? RiskLevel.Danger.HexColor() : RiskLevel.Safe.HexColor()), mono: true);
        brVal.HorizontalAlignment = HorizontalAlignment.Right;
        bRight.Children.Add(brVal);
        DockPanel.SetDock(bRight, Dock.Right);
        bottomRow.Children.Add(bRight);
        ipStack.Children.Add(bottomRow);

        var ipCard = UiHelpers.CreateCard(ipStack, 12, new Thickness(14));
        Grid.SetColumn(ipCard, 2);
        heroGrid.Children.Add(ipCard);
        stack.Children.Add(heroGrid);

        // 4 Metrics Row
        var mGrid = new UniformGrid { Columns = 4, Margin = new Thickness(0, 0, 0, 12) };
        mGrid.Children.Add(BuildStatCard(
            snap.ProbeMode == ProbeMode.Stealth ? L.T("外网响应 (CF)", "Edge Latency (CF)") : L.T("ChatGPT 响应", "ChatGPT Latency"),
            snap.ChatgptTrace.Ok ? NetGuardFormat.Latency(snap.ChatgptTrace.TtfbSeconds) : L.T("超时", "Timeout"),
            snap.ChatgptTrace.Ok ? $"TLS {snap.ChatgptTrace.TlsSeconds:0.00}s · {snap.ChatgptTrace.HttpVersion}" : L.T("无法建连", "Failed"),
            snap.ChatgptTrace.Ok ? NetGuardFormat.LatencyHexColor(snap.ChatgptTrace.TtfbSeconds) : RiskLevel.Danger.HexColor(),
            new Thickness(0, 0, 5, 0)));

        var wsStealth = snap.ProbeMode == ProbeMode.Stealth && snap.WsProbe.HttpCode == 0;
        mGrid.Children.Add(BuildStatCard(
            L.T("流式通道 WS", "Streaming WS"),
            wsStealth ? L.T("静默跳过", "Stealth") : (snap.WsProbe.Ok ? NetGuardFormat.Latency(snap.WsProbe.TtfbSeconds) : L.T("异常", "Error")),
            wsStealth ? L.T("全量检测时测试", "Probed on Full Check") : (snap.WsProbe.Ok ? $"TLS {snap.WsProbe.TlsSeconds:0.00}s · HTTP {snap.WsProbe.HttpCode}" : "ws.chatgpt.com"),
            wsStealth ? "#22D3EE" : (snap.WsProbe.Ok ? NetGuardFormat.LatencyHexColor(snap.WsProbe.TtfbSeconds) : RiskLevel.Danger.HexColor()),
            new Thickness(5, 0, 5, 0)));

        mGrid.Children.Add(BuildStatCard(
            L.T("本地代理模式", "Local Proxy"),
            snap.Proxy.ModeLabel(lang),
            snap.Proxy.TunActive ? L.T("TUN 虚拟网卡已接管", "TUN virtual NIC active") : L.T("仅系统代理 / 直连", "System proxy / Direct"),
            snap.Proxy.TunActive ? RiskLevel.Safe.HexColor() : (snap.Proxy.HttpEnabled ? RiskLevel.Caution.HexColor() : RiskLevel.Danger.HexColor()),
            new Thickness(5, 0, 5, 0)));

        var stStealth = snap.OpenaiStatus.Indicator == "stealth";
        mGrid.Children.Add(BuildStatCard(
            L.T("OpenAI 官方服务", "OpenAI Status"),
            stStealth ? L.T("静默跳过", "Stealth") : (snap.OpenaiStatus.Ok ? (snap.OpenaiStatus.Indicator == "none" ? L.T("运行正常", "Operational") : L.T("服务波动", "Degraded")) : L.T("未获取", "Unknown")),
            snap.OpenaiStatus.Description,
            stStealth ? "#22D3EE" : (snap.OpenaiStatus.Ok ? (snap.OpenaiStatus.Indicator == "none" ? RiskLevel.Safe.HexColor() : RiskLevel.Caution.HexColor()) : "#8A94A6"),
            new Thickness(5, 0, 0, 0)));
        stack.Children.Add(mGrid);

        // Deep Network Health & Consistency Card
        stack.Children.Add(BuildDeepDiagnosticsCard(snap));

        // Codex Manual Safe Quit Strip
        var running = _monitor.CodexProcessCount > 0;
        var codexDock = new DockPanel();
        var codexLeft = new StackPanel();
        var cHead = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 3) };
        var cTitle = UiHelpers.Txt(L.T("ChatGPT / Codex 进程状态", "ChatGPT / Codex Processes"), 12, FontWeights.Bold);
        cTitle.Margin = new Thickness(0, 0, 8, 0);
        cHead.Children.Add(cTitle);
        cHead.Children.Add(UiHelpers.CreatePill(
            running ? L.T($"运行中 · {_monitor.CodexProcessCount} 个进程", $"Running · {_monitor.CodexProcessCount} proc") : L.T("已安全退出 · 0 进程", "Exited · 0 proc"),
            running ? RiskLevel.Caution.HexColor() : RiskLevel.Safe.HexColor(), 9.5));
        codexLeft.Children.Add(cHead);
        codexLeft.Children.Add(UiHelpers.Txt(
            _monitor.CodexQuitFeedback ?? (running
                ? L.T("仅支持手动点击退出：切节点前可一键安全清理（警报绝不自动强杀）", "Manual only: safely quit helpers before switching nodes (alerts never auto-kill)")
                : L.T("后台已无任何 ChatGPT / Codex 进程，当前可放心切换或关闭代理", "Zero ChatGPT / Codex processes running — safe to switch nodes")),
            11, fg: UiHelpers.WhiteAlpha(0.65)));
        DockPanel.SetDock(codexLeft, Dock.Left);
        codexDock.Children.Add(codexLeft);

        var safeQuitBtn = UiHelpers.CreateActionButton(
            _monitor.IsQuittingCodex ? L.T("正在安全退出...", "Quitting...") : L.T("⏻ 一键安全完全退出 Codex", "⏻ Safe Quit Codex"),
            () => _ = _monitor.SafeQuitCodexAsync(),
            accentHex: running ? RiskLevel.Danger.HexColor() : null,
            solid: running,
            fontSize: 11.5,
            padding: new Thickness(12, 7, 12, 7),
            isEnabled: !_monitor.IsQuittingCodex);
        safeQuitBtn.VerticalAlignment = VerticalAlignment.Center;
        DockPanel.SetDock(safeQuitBtn, Dock.Right);
        codexDock.Children.Add(safeQuitBtn);
        var codexCard = UiHelpers.CreateCard(codexDock, 12, new Thickness(14));
        codexCard.Margin = new Thickness(0, 0, 0, 12);
        stack.Children.Add(codexCard);

        // Latency Trend
        var trendStack = new StackPanel();
        var trHead = new DockPanel { Margin = new Thickness(0, 0, 0, 6) };
        var trLbl = UiHelpers.Txt(L.T($"延迟趋势 (最近 {_monitor.History.Count} 次)", $"Latency Trend (Last {_monitor.History.Count} Probes)"), 12, FontWeights.SemiBold, UiHelpers.WhiteAlpha(0.85));
        DockPanel.SetDock(trLbl, Dock.Left);
        trHead.Children.Add(trLbl);
        var valid = _monitor.History.Where(h => h.Ok).Select(h => h.TtfbMs).ToList();
        if (valid.Count > 0)
        {
            var statTxt = UiHelpers.Txt(
                L.T($"均值 {valid.Average():0} ms · 峰值 {valid.Max():0} ms · 会话 IP 变动 {snap.IpChangeCount} 次", $"Avg {valid.Average():0} ms · Peak {valid.Max():0} ms · {snap.IpChangeCount} IP swaps"),
                11, fg: UiHelpers.WhiteAlpha(0.65), mono: true);
            DockPanel.SetDock(statTxt, Dock.Right);
            trHead.Children.Add(statTxt);
        }
        trendStack.Children.Add(trHead);
        trendStack.Children.Add(UiHelpers.CreateSparkline(_monitor.History, riskHex, 710, 56));
        var trendCard = UiHelpers.CreateCard(trendStack, 12, new Thickness(14));
        trendCard.Margin = new Thickness(0, 0, 0, 12);
        stack.Children.Add(trendCard);

        // Risk Diagnostics
        var diagStack = new StackPanel();
        var dHead = UiHelpers.Txt(L.T("风险诊断明细", "Diagnostic Breakdown"), 12, FontWeights.SemiBold, UiHelpers.WhiteAlpha(0.85));
        dHead.Margin = new Thickness(0, 0, 0, 8);
        diagStack.Children.Add(dHead);
        foreach (var f in snap.Findings)
        {
            var row = new DockPanel();
            var pill = UiHelpers.CreatePill(f.Level.Label(lang), f.Level.HexColor(), 10);
            pill.VerticalAlignment = VerticalAlignment.Top;
            pill.Margin = new Thickness(0, 0, 10, 0);
            DockPanel.SetDock(pill, Dock.Left);
            row.Children.Add(pill);

            var fText = new StackPanel();
            fText.Children.Add(UiHelpers.Txt(f.Title, 12, FontWeights.SemiBold));
            var d = UiHelpers.Txt(f.Detail, 11, fg: UiHelpers.WhiteAlpha(0.65));
            d.TextWrapping = TextWrapping.Wrap;
            fText.Children.Add(d);
            row.Children.Add(fText);

            var itemCard = UiHelpers.CreateCard(row, 8, new Thickness(10), 0.04);
            itemCard.Margin = new Thickness(0, 0, 0, 6);
            diagStack.Children.Add(itemCard);
        }
        stack.Children.Add(UiHelpers.CreateCard(diagStack, 12, new Thickness(14)));

        return new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Content = stack };
    }

    private UIElement BuildDeepDiagnosticsCard(NetworkSnapshot snap)
    {
        var L = _monitor.L;
        var lang = _monitor.ResolvedLang;
        var trace = snap.ChatgptTrace;
        var cons = snap.Consistency;

        var sp = new StackPanel();
        var head = new DockPanel { Margin = new Thickness(0, 0, 0, 8) };
        var hLeft = UiHelpers.Txt(L.T("深度网络体检 · 耗时拆解与环境一致性", "Deep Diagnostics · Timing Breakdown & Consistency"), 12, FontWeights.SemiBold, UiHelpers.WhiteAlpha(0.88));
        DockPanel.SetDock(hLeft, Dock.Left);
        head.Children.Add(hLeft);
        if (trace.Ok)
        {
            var hRight = UiHelpers.Txt($"TTFB {trace.TtfbSeconds * 1000:0} ms", 11, FontWeights.Bold, UiHelpers.BrushFromHex(NetGuardFormat.LatencyHexColor(trace.TtfbSeconds)), mono: true);
            DockPanel.SetDock(hRight, Dock.Right);
            head.Children.Add(hRight);
        }
        sp.Children.Add(head);

        if (trace.Ok)
        {
            var dnsMs = trace.DnsMs;
            var tcpMs = trace.TcpMs;
            var tlsMs = trace.TlsStageMs;
            var waitMs = trace.ServerWaitMs;
            var total = Math.Max(dnsMs + tcpMs + tlsMs + waitMs, 1.0);

            var barGrid = new Grid { Height = 8, Margin = new Thickness(0, 0, 0, 7) };
            barGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(Math.Max(0.03, dnsMs / total), GridUnitType.Star) });
            barGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(Math.Max(0.03, tcpMs / total), GridUnitType.Star) });
            barGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(Math.Max(0.03, tlsMs / total), GridUnitType.Star) });
            barGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(Math.Max(0.03, waitMs / total), GridUnitType.Star) });

            void AddSeg(int col, string hex)
            {
                var b = new Border { Background = UiHelpers.BrushFromHex(hex), CornerRadius = new CornerRadius(3), Margin = new Thickness(1, 0, 1, 0) };
                Grid.SetColumn(b, col);
                barGrid.Children.Add(b);
            }
            AddSeg(0, "#22D3EE");
            AddSeg(1, "#3B82F6");
            AddSeg(2, "#A855F7");
            AddSeg(3, "#2ED173");
            sp.Children.Add(barGrid);

            var legend = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 10) };
            void AddLeg(string hex, string label, double ms)
            {
                legend.Children.Add(new System.Windows.Shapes.Ellipse { Width = 6, Height = 6, Fill = UiHelpers.BrushFromHex(hex), Margin = new Thickness(0, 0, 5, 0) });
                var t = UiHelpers.Txt($"{label} {ms:0}ms", 10, fg: UiHelpers.WhiteAlpha(0.76), mono: true);
                t.Margin = new Thickness(0, 0, 14, 0);
                legend.Children.Add(t);
            }
            AddLeg("#22D3EE", "DNS", dnsMs);
            AddLeg("#3B82F6", "TCP", tcpMs);
            AddLeg("#A855F7", "TLS", tlsMs);
            AddLeg("#2ED173", L.T("首包等待", "Server Wait"), waitMs);
            sp.Children.Add(legend);
        }

        sp.Children.Add(new Border { Height = 1, Background = UiHelpers.WhiteAlpha(0.08), Margin = new Thickness(0, 0, 0, 9) });

        var cGrid = new UniformGrid { Columns = 2 };

        // Timezone Consistency
        var tzStack = new StackPanel { Margin = new Thickness(0, 0, 10, 0) };
        var tzHead = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 3) };
        var tzLbl = UiHelpers.Txt(L.T("出口时区一致性", "Timezone Consistency"), 10.5, FontWeights.SemiBold, UiHelpers.WhiteAlpha(0.62));
        tzLbl.Margin = new Thickness(0, 0, 6, 0);
        tzHead.Children.Add(tzLbl);
        if (cons.TimezoneOffsetDiffHours.HasValue)
        {
            var absH = Math.Abs(cons.TimezoneOffsetDiffHours.Value);
            tzHead.Children.Add(UiHelpers.CreatePill(
                absH <= 1.0 ? L.T("一致", "Match") : L.T($"时差 {absH:0}h", $"Δ {absH:0}h"),
                absH <= 1.0 ? RiskLevel.Safe.HexColor() : RiskLevel.Caution.HexColor(), 9));
        }
        tzStack.Children.Add(tzHead);
        tzStack.Children.Add(UiHelpers.Txt($"{cons.LocalTimezone}  ↔  {(string.IsNullOrEmpty(cons.ExitTimezone) ? "--" : cons.ExitTimezone)}", 11, fg: UiHelpers.WhiteAlpha(0.88), mono: true));
        cGrid.Children.Add(tzStack);

        // System DNS Health
        var dnsStack = new StackPanel { Margin = new Thickness(10, 0, 0, 0) };
        var dnsHead = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 3) };
        var dnsLbl = UiHelpers.Txt(L.T("系统 DNS 状态", "System DNS Health"), 10.5, FontWeights.SemiBold, UiHelpers.WhiteAlpha(0.62));
        dnsLbl.Margin = new Thickness(0, 0, 6, 0);
        dnsHead.Children.Add(dnsLbl);
        if (cons.DnsHealth.IsFakeIP)
            dnsHead.Children.Add(UiHelpers.CreatePill("Fake-IP", RiskLevel.Safe.HexColor(), 9));
        dnsStack.Children.Add(dnsHead);
        dnsStack.Children.Add(UiHelpers.Txt(cons.DnsHealth.StatusLabel(lang, snap.Proxy.TunActive), 11, fg: UiHelpers.WhiteAlpha(0.88), mono: true));
        cGrid.Children.Add(dnsStack);

        sp.Children.Add(cGrid);
        var card = UiHelpers.CreateCard(sp, 12, new Thickness(14));
        card.Margin = new Thickness(0, 0, 0, 12);
        return card;
    }

    // MARK: - Tab 1: Dual-Engine Proxy Traffic Audit

    private UIElement BuildTrafficTab()
    {
        var L = _monitor.L;
        var lang = _monitor.ResolvedLang;
        var stack = new StackPanel { Margin = new Thickness(18) };

        if (_monitor.TrafficSnapshot is not { } ts)
        {
            var msg = UiHelpers.Txt(L.T("正在初始化流量审计引擎...", "Initializing traffic audit engine..."), 13, fg: UiHelpers.WhiteAlpha(0.7));
            msg.HorizontalAlignment = HorizontalAlignment.Center;
            msg.Margin = new Thickness(0, 120, 0, 0);
            stack.Children.Add(msg);
            return new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Content = stack };
        }

        var isClash = ts.EngineMode == TrafficEngineMode.ClashProxyOnly;

        // Top 3 Summary Cards
        var sumGrid = new UniformGrid { Columns = 3, Margin = new Thickness(0, 0, 0, 12) };
        sumGrid.Children.Add(BuildStatCard(
            isClash ? L.T("本次会话梯子总消耗", "Session Proxy Traffic") : L.T("本次会话系统增量", "Session System Delta"),
            NetGuardFormat.Bytes(ts.SessionProxyTotalBytes),
            $"↓ {NetGuardFormat.Bytes(ts.SessionProxyDownloadBytes)} · ↑ {NetGuardFormat.Bytes(ts.SessionProxyUploadBytes)}",
            isClash ? RiskLevel.Safe.HexColor() : "#22D3EE",
            new Thickness(0, 0, 6, 0)));

        sumGrid.Children.Add(BuildStatCard(
            L.T("当前实时速率", "Live Throughput"),
            $"↓ {NetGuardFormat.Rate(ts.DownloadRateBps)}",
            $"↑ {NetGuardFormat.Rate(ts.UploadRateBps)} · {ts.ActiveProxyConnections} {L.T("活跃连接", "active")}",
            "#22D3EE",
            new Thickness(6, 0, 6, 0)));

        var engStack = new StackPanel();
        engStack.Children.Add(UiHelpers.Txt(L.T("流量审计引擎", "Audit Engine"), 10, FontWeights.Medium, UiHelpers.WhiteAlpha(0.55)));
        var engVal = UiHelpers.Txt(ts.EngineMode.Label(lang), 13.5, FontWeights.Bold, UiHelpers.BrushFromHex(isClash ? RiskLevel.Safe.HexColor() : RiskLevel.Caution.HexColor()));
        engVal.Margin = new Thickness(0, 3, 0, 3);
        engStack.Children.Add(engVal);
        if (isClash)
        {
            engStack.Children.Add(UiHelpers.Txt(L.T($"已剔除 DIRECT 直连：{NetGuardFormat.Bytes(ts.SessionDirectBytes)}", $"Excluded DIRECT: {NetGuardFormat.Bytes(ts.SessionDirectBytes)}"), 10, fg: UiHelpers.WhiteAlpha(0.6), mono: true));
        }
        else
        {
            var goBtn = UiHelpers.CreateActionButton(L.T("开启 Clash 精算 →", "Enable Clash Precision →"), () => { _monitor.ConsoleSelectedTab = 3; Render(); }, accentHex: "#A855F7", fontSize: 10, padding: new Thickness(7, 2, 7, 2));
            goBtn.HorizontalAlignment = HorizontalAlignment.Left;
            engStack.Children.Add(goBtn);
        }
        var engCard = UiHelpers.CreateCard(engStack, 11, new Thickness(12));
        engCard.Margin = new Thickness(6, 0, 0, 0);
        sumGrid.Children.Add(engCard);
        stack.Children.Add(sumGrid);

        // Action Bar / Toast
        var bar = new DockPanel { Margin = new Thickness(0, 0, 0, 12) };
        var barRight = new StackPanel { Orientation = Orientation.Horizontal };
        var refBtn = UiHelpers.CreateActionButton(L.T("↻ 刷新", "↻ Refresh"), () => _ = _monitor.SampleTrafficNowAsync(), fontSize: 11, padding: new Thickness(10, 4, 10, 4), isEnabled: !_monitor.IsSamplingTraffic);
        refBtn.Margin = new Thickness(0, 0, 6, 0);
        barRight.Children.Add(refBtn);
        barRight.Children.Add(UiHelpers.CreateActionButton(L.T("重置统计", "Reset"), _monitor.ResetTrafficSession, fontSize: 11, padding: new Thickness(10, 4, 10, 4)));
        DockPanel.SetDock(barRight, Dock.Right);
        bar.Children.Add(barRight);

        if (!string.IsNullOrEmpty(_monitor.TrafficCopiedFeedback))
        {
            var toast = new Border
            {
                Background = UiHelpers.BrushFromHex(RiskLevel.Safe.HexColor(), 42),
                CornerRadius = new CornerRadius(7),
                Padding = new Thickness(10, 5, 10, 5),
                Margin = new Thickness(0, 0, 10, 0),
                Child = UiHelpers.Txt($"✓ {_monitor.TrafficCopiedFeedback}", 11, FontWeights.Medium, Brushes.White, mono: true)
            };
            bar.Children.Add(toast);
        }
        else
        {
            var note = UiHelpers.Txt(
                ts.Note ?? L.T("仅统计经过代理节点的流量，点击应用可展开具体域名并一键复制 DIRECT 排除规则。", "Counting proxy-node bytes only. Expand an app to inspect domains or copy a DIRECT rule."),
                11, fg: UiHelpers.WhiteAlpha(0.68));
            note.TextWrapping = TextWrapping.Wrap;
            note.VerticalAlignment = VerticalAlignment.Center;
            note.Margin = new Thickness(0, 0, 10, 0);
            bar.Children.Add(note);
        }
        stack.Children.Add(bar);

        // Per-App Leaderboard
        var lbStack = new StackPanel();
        var lbHead = new DockPanel { Margin = new Thickness(0, 0, 0, 8) };
        var lbTitle = UiHelpers.Txt(
            isClash ? L.T($"应用梯子流量消耗排行 (Top {ts.Apps.Count})", $"Top Proxy Consumers ({ts.Apps.Count} Apps)")
                    : L.T($"应用系统流量增量排行 (Top {ts.Apps.Count})", $"Top System Traffic Deltas ({ts.Apps.Count} Apps)"),
            12, FontWeights.SemiBold, UiHelpers.WhiteAlpha(0.85));
        DockPanel.SetDock(lbTitle, Dock.Left);
        lbHead.Children.Add(lbTitle);
        if (_monitor.Settings.TrafficAlertThresholdMB > 0)
        {
            var th = UiHelpers.Txt(L.T($"单应用超额提醒阈值：{_monitor.Settings.TrafficAlertThresholdMB} MB", $"Alert threshold: {_monitor.Settings.TrafficAlertThresholdMB} MB/app"), 10, fg: UiHelpers.WhiteAlpha(0.5), mono: true);
            DockPanel.SetDock(th, Dock.Right);
            lbHead.Children.Add(th);
        }
        lbStack.Children.Add(lbHead);

        if (ts.Apps.Count == 0)
        {
            var empty = UiHelpers.Txt(L.T("暂无应用流量记录，请稍候片刻或点击右上角刷新", "No active traffic deltas yet — wait a moment or click Refresh"), 12, fg: UiHelpers.WhiteAlpha(0.55));
            empty.HorizontalAlignment = HorizontalAlignment.Center;
            empty.Margin = new Thickness(0, 48, 0, 48);
            lbStack.Children.Add(empty);
        }
        else
        {
            var maxBytes = Math.Max(1.0, ts.Apps[0].TotalBytes);
            long thresholdBytes = (long)_monitor.Settings.TrafficAlertThresholdMB * 1024 * 1024;

            for (int i = 0; i < ts.Apps.Count; i++)
            {
                var app = ts.Apps[i];
                var overLimit = _monitor.Settings.TrafficAlertThresholdMB > 0 && app.TotalBytes >= thresholdBytes;
                var expanded = _monitor.ExpandedTrafficAppId == app.ProcessName;
                var ratio = Math.Min(1.0, app.TotalBytes / maxBytes);

                var appOuter = new StackPanel();
                var row = new DockPanel();

                var rightBtns = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                var bytesStack = new StackPanel { Width = 86, Margin = new Thickness(6, 0, 8, 0), VerticalAlignment = VerticalAlignment.Center };
                var bTot = UiHelpers.Txt(NetGuardFormat.Bytes(app.TotalBytes), 11.5, FontWeights.Bold, overLimit ? UiHelpers.BrushFromHex(RiskLevel.Danger.HexColor()) : Brushes.White, mono: true);
                bTot.HorizontalAlignment = HorizontalAlignment.Right;
                bytesStack.Children.Add(bTot);
                var bRate = UiHelpers.Txt(app.TotalRateBps > 0 ? $"↓{NetGuardFormat.Rate(app.DownloadRateBps)}" : $"↑{NetGuardFormat.Bytes(app.UploadBytes)}", 9.5, fg: UiHelpers.BrushFromHex("#22D3EE"), mono: true);
                bRate.HorizontalAlignment = HorizontalAlignment.Right;
                bytesStack.Children.Add(bRate);
                rightBtns.Children.Add(bytesStack);

                if (app.TopDomains.Count > 0)
                {
                    var domBtn = UiHelpers.CreateActionButton(
                        L.T($"域名({app.TopDomains.Count}) {(expanded ? "▴" : "▾")}", $"Hosts({app.TopDomains.Count}) {(expanded ? "▴" : "▾")}"),
                        () => { _monitor.ExpandedTrafficAppId = expanded ? null : app.ProcessName; Render(); },
                        fontSize: 10, padding: new Thickness(7, 3, 7, 3));
                    domBtn.Margin = new Thickness(0, 0, 5, 0);
                    rightBtns.Children.Add(domBtn);
                }

                var directBtn = UiHelpers.CreateActionButton(
                    L.T("⧉ 直连规则", "⧉ DIRECT"),
                    () => _monitor.CopyDirectProcessRule(app.ProcessName),
                    accentHex: "#22D3EE", fontSize: 10, padding: new Thickness(7, 3, 7, 3));
                directBtn.ToolTip = L.T("复制 Clash PROCESS-NAME DIRECT 规则到剪贴板", "Copy Clash PROCESS-NAME DIRECT rule");
                rightBtns.Children.Add(directBtn);
                DockPanel.SetDock(rightBtns, Dock.Right);
                row.Children.Add(rightBtns);

                var rank = UiHelpers.Txt($"#{i + 1}", 10.5, FontWeights.Bold, i < 3 ? UiHelpers.BrushFromHex(RiskLevel.Caution.HexColor()) : UiHelpers.WhiteAlpha(0.45), mono: true);
                rank.Width = 28;
                rank.VerticalAlignment = VerticalAlignment.Center;
                DockPanel.SetDock(rank, Dock.Left);
                row.Children.Add(rank);

                var mid = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
                var titleLine = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 4) };
                var pName = UiHelpers.Txt(app.ProcessName, 12, FontWeights.Bold, overLimit ? UiHelpers.BrushFromHex(RiskLevel.Danger.HexColor()) : Brushes.White);
                pName.Margin = new Thickness(0, 0, 6, 0);
                titleLine.Children.Add(pName);
                if (overLimit)
                {
                    var hi = UiHelpers.CreatePill(L.T("超额", "High"), RiskLevel.Danger.HexColor(), 9);
                    hi.Margin = new Thickness(0, 0, 6, 0);
                    titleLine.Children.Add(hi);
                }
                if (app.ActiveConnections > 0)
                {
                    var cTxt = UiHelpers.Txt($"{app.ActiveConnections} {L.T("连接", "conn")}", 9.5, fg: UiHelpers.WhiteAlpha(0.5), mono: true);
                    cTxt.VerticalAlignment = VerticalAlignment.Center;
                    cTxt.Margin = new Thickness(0, 0, 6, 0);
                    titleLine.Children.Add(cTxt);
                }
                if (!string.IsNullOrEmpty(app.TopRule))
                {
                    var rTxt = UiHelpers.Txt(app.TopRule, 9.5, fg: UiHelpers.BrushFromHex("#C084FC"), mono: true);
                    rTxt.VerticalAlignment = VerticalAlignment.Center;
                    titleLine.Children.Add(rTxt);
                }
                mid.Children.Add(titleLine);

                var progBg = new Grid { Height = 5 };
                progBg.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(Math.Max(0.02, ratio), GridUnitType.Star) });
                progBg.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(Math.Max(0.001, 1.0 - ratio), GridUnitType.Star) });
                var bgBar = new Border { Background = UiHelpers.WhiteAlpha(0.08), CornerRadius = new CornerRadius(2.5) };
                Grid.SetColumnSpan(bgBar, 2);
                progBg.Children.Add(bgBar);
                var fgBar = new Border { Background = UiHelpers.BrushFromHex(overLimit ? RiskLevel.Danger.HexColor() : (isClash ? RiskLevel.Safe.HexColor() : "#22D3EE")), CornerRadius = new CornerRadius(2.5) };
                Grid.SetColumn(fgBar, 0);
                progBg.Children.Add(fgBar);
                mid.Children.Add(progBg);

                row.Children.Add(mid);
                appOuter.Children.Add(row);

                if (expanded && app.TopDomains.Count > 0)
                {
                    var domList = new StackPanel { Margin = new Thickness(28, 7, 0, 0) };
                    foreach (var dom in app.TopDomains)
                    {
                        var dRow = new DockPanel();
                        var dRight = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                        var dBytes = UiHelpers.Txt(NetGuardFormat.Bytes(dom.TotalBytes), 10, FontWeights.SemiBold, UiHelpers.WhiteAlpha(0.82), mono: true);
                        dBytes.VerticalAlignment = VerticalAlignment.Center;
                        dBytes.Margin = new Thickness(0, 0, 8, 0);
                        dRight.Children.Add(dBytes);
                        dRight.Children.Add(UiHelpers.CreateActionButton(
                            L.T("复制域名直连", "Copy Host"),
                            () => _monitor.CopyDirectDomainRule(dom.Host),
                            accentHex: "#22D3EE", fontSize: 9.5, padding: new Thickness(6, 2, 6, 2)));
                        DockPanel.SetDock(dRight, Dock.Right);
                        dRow.Children.Add(dRight);

                        var dLeft = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                        var hostTxt = UiHelpers.Txt(dom.Host, 10.5, fg: UiHelpers.WhiteAlpha(0.9), mono: true);
                        hostTxt.Margin = new Thickness(0, 0, 6, 0);
                        dLeft.Children.Add(hostTxt);
                        if (!string.IsNullOrEmpty(dom.LastRule))
                        {
                            var rp = UiHelpers.CreatePill(dom.LastRule, "#A855F7", 8.5);
                            rp.Margin = new Thickness(0, 0, 6, 0);
                            dLeft.Children.Add(rp);
                        }
                        if (!string.IsNullOrEmpty(dom.LastChain))
                            dLeft.Children.Add(UiHelpers.Txt(dom.LastChain, 9.5, fg: UiHelpers.WhiteAlpha(0.5), mono: true));
                        dRow.Children.Add(dLeft);

                        domList.Children.Add(new Border
                        {
                            Background = UiHelpers.DarkAlpha(0, 0, 0, 0.28),
                            CornerRadius = new CornerRadius(6),
                            Padding = new Thickness(8, 4, 8, 4),
                            Margin = new Thickness(0, 0, 0, 4),
                            Child = dRow
                        });
                    }
                    appOuter.Children.Add(domList);
                }

                var rowCard = UiHelpers.CreateCard(appOuter, 9, new Thickness(10), 0.04);
                rowCard.Margin = new Thickness(0, 0, 0, 6);
                lbStack.Children.Add(rowCard);
            }
        }

        stack.Children.Add(UiHelpers.CreateCard(lbStack, 12, new Thickness(14)));
        return new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Content = stack };
    }

    // MARK: - Tab 2: Probe Logs

    private UIElement BuildLogsTab()
    {
        var L = _monitor.L;
        var lang = _monitor.ResolvedLang;
        var grid = new Grid();
        grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        grid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });

        var topDock = new DockPanel { Margin = new Thickness(18, 10, 18, 10) };
        var logTitle = UiHelpers.Txt(L.T("实时探测记录 (保留最近 60 条)", "Live Probe Logs (Latest 60 Entries)"), 12, FontWeights.SemiBold, UiHelpers.WhiteAlpha(0.8));
        DockPanel.SetDock(logTitle, Dock.Left);
        topDock.Children.Add(logTitle);
        var clearBtn = UiHelpers.CreateActionButton(L.T("清空记录", "Clear Logs"), _monitor.ClearLogs, fontSize: 11, padding: new Thickness(10, 4, 10, 4));
        DockPanel.SetDock(clearBtn, Dock.Right);
        topDock.Children.Add(clearBtn);
        Grid.SetRow(topDock, 0);
        grid.Children.Add(topDock);

        Grid MakeRow(string c0, string c1, string c2, string c3, string c4, string c5, string c6, bool header, ProbeLogEntry? entry = null)
        {
            var g = new Grid();
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(64) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(50) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(78) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(140) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(80) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(62) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            void Put(int col, UIElement el) { Grid.SetColumn(el, col); g.Children.Add(el); }
            var fg = header ? UiHelpers.WhiteAlpha(0.55) : UiHelpers.WhiteAlpha(0.85);
            var wt = header ? FontWeights.SemiBold : FontWeights.Normal;
            var sz = header ? 11.0 : 10.5;

            Put(0, UiHelpers.Txt(c0, sz, wt, header ? fg : UiHelpers.WhiteAlpha(0.65), mono: !header));
            Put(1, UiHelpers.Txt(c1, sz, header ? wt : FontWeights.SemiBold, entry?.ProbeMode == ProbeMode.Stealth ? UiHelpers.BrushFromHex("#22D3EE") : fg));
            Put(2, header
                ? UiHelpers.Txt(c2, sz, wt, fg)
                : UiHelpers.CreatePill(c2, entry!.RiskLevel.HexColor(), 9.5));
            Put(3, UiHelpers.Txt(c3, sz, wt, entry?.IsIPv6 == true ? UiHelpers.BrushFromHex(RiskLevel.Danger.HexColor()) : fg, mono: !header));
            Put(4, UiHelpers.Txt(c4, sz, header ? wt : FontWeights.SemiBold, entry is not null ? UiHelpers.BrushFromHex(entry.IpCategory.HexColor()) : fg));
            var latTxt = UiHelpers.Txt(c5, sz, wt, entry is not null ? UiHelpers.BrushFromHex(entry.Ok ? NetGuardFormat.LatencyHexColor(entry.ChatgptTtfbMs / 1000.0) : RiskLevel.Danger.HexColor()) : fg, mono: !header);
            latTxt.HorizontalAlignment = HorizontalAlignment.Right;
            latTxt.Margin = new Thickness(0, 0, 10, 0);
            Put(5, latTxt);
            Put(6, UiHelpers.Txt(c6, sz, wt, fg));
            return g;
        }

        var hdr = new Border
        {
            Background = UiHelpers.WhiteAlpha(0.04),
            Padding = new Thickness(18, 7, 18, 7),
            Child = MakeRow(L.T("时间", "Time"), L.T("模式", "Mode"), L.T("风险", "Risk"), L.T("出口 IP", "Exit IP"), L.T("属性", "Type"), L.T("延迟", "TTFB"), L.T("诊断摘要", "Summary"), true)
        };
        Grid.SetRow(hdr, 1);
        grid.Children.Add(hdr);

        var rows = new StackPanel();
        foreach (var e in _monitor.Logs)
        {
            rows.Children.Add(new Border
            {
                Background = UiHelpers.WhiteAlpha(0.02),
                BorderBrush = UiHelpers.WhiteAlpha(0.04),
                BorderThickness = new Thickness(0, 0, 0, 1),
                Padding = new Thickness(18, 7, 18, 7),
                Child = MakeRow(
                    e.Timestamp.ToString("HH:mm:ss"),
                    e.ProbeMode.ShortLabel(lang),
                    $"{e.RiskLevel.Label(lang)} {e.RiskScore}",
                    $"{NetGuardFormat.ShortIP(e.Ip)} ({e.Loc})",
                    e.IpCategory.BadgeText(lang),
                    e.Ok ? $"{e.ChatgptTtfbMs:0}ms" : L.T("超时", "Timeout"),
                    e.Summary,
                    false, e)
            });
        }
        var scroll = new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Content = rows };
        Grid.SetRow(scroll, 2);
        grid.Children.Add(scroll);
        return grid;
    }

    // MARK: - Tab 3: Preferences

    private UIElement BuildSettingsTab()
    {
        var L = _monitor.L;
        var lang = _monitor.ResolvedLang;
        var stack = new StackPanel { Margin = new Thickness(18) };

        // 1. Language, Startup & Notifications
        var sec1 = new StackPanel();
        var langRow = new DockPanel { Margin = new Thickness(0, 0, 0, 8) };
        var lLbl = UiHelpers.Txt(L.T("界面语言 / Interface Language", "Interface Language / 界面语言"), 12.5);
        lLbl.VerticalAlignment = VerticalAlignment.Center;
        DockPanel.SetDock(lLbl, Dock.Left);
        langRow.Children.Add(lLbl);

        var langBtns = new StackPanel { Orientation = Orientation.Horizontal };
        foreach (var opt in new[] { AppLanguage.System, AppLanguage.ZhHans, AppLanguage.En })
        {
            var sel = _monitor.Settings.Language == opt;
            var b = UiHelpers.CreateActionButton(opt.PickerTitle(lang), () => _monitor.SetLanguage(opt), accentHex: sel ? "#3B82F6" : null, solid: sel, fontSize: 11, padding: new Thickness(10, 4, 10, 4));
            b.Margin = new Thickness(4, 0, 0, 0);
            langBtns.Children.Add(b);
        }
        DockPanel.SetDock(langBtns, Dock.Right);
        langRow.Children.Add(langBtns);
        sec1.Children.Add(langRow);

        sec1.Children.Add(MakeToggle(L.T("开机自动启动「网络哨兵」(Windows 启动注册表)", "Launch NetGuard at Windows login"), _monitor.LaunchAtLogin, v => _monitor.LaunchAtLogin = v));
        sec1.Children.Add(MakeToggle(L.T("启用 Windows 原生系统通知（高危预警 / IP 漂移 / 降级机房）", "Enable Windows Native Notifications (High Risk / IP Drift / Downgrade)"), _monitor.Settings.EnableSystemNotifications, v => { _monitor.Settings.EnableSystemNotifications = v; _monitor.Settings.Save(); }));
        var safetyNote = UiHelpers.Txt(L.T("安全声明：系统通知仅作提醒，绝不会因警报自动关闭你的 Codex / ChatGPT 或任何系统进程。", "Safety guarantee: alerts only notify and NEVER auto-terminate Codex, ChatGPT, or any system process."), 10.5, fg: UiHelpers.BrushFromHex("#67E8F9"));
        safetyNote.Margin = new Thickness(24, 0, 0, 8);
        safetyNote.TextWrapping = TextWrapping.Wrap;
        sec1.Children.Add(safetyNote);
        sec1.Children.Add(MakeToggle(L.T("高危或出口 IP 变动时播放提示音", "Play alert sound on High Risk or exit IP change"), _monitor.Settings.AlertSoundOnDanger, v => { _monitor.Settings.AlertSoundOnDanger = v; _monitor.Settings.Save(); }));
        stack.Children.Add(BuildSection(L.T("语言、启动与原生通知", "Language, Startup & Native Notifications"), sec1));

        // 2. Clash / Mihomo Integration
        var sec2 = new StackPanel();
        sec2.Children.Add(MakeToggle(L.T("启用 Clash / Mihomo 节点名称与代理流量精算联动", "Enable Clash / Mihomo Active Node & Proxy-Only Traffic Audit"), _monitor.Settings.ClashEnabled, _monitor.SetClashEnabled));

        var epRow = new DockPanel { Margin = new Thickness(0, 4, 0, 6) };
        var epLbl = UiHelpers.Txt(L.T("控制器地址", "Controller"), 12, fg: UiHelpers.WhiteAlpha(0.75));
        epLbl.Width = 80;
        epLbl.VerticalAlignment = VerticalAlignment.Center;
        DockPanel.SetDock(epLbl, Dock.Left);
        epRow.Children.Add(epLbl);

        var autoBtn = UiHelpers.CreateActionButton(_monitor.IsDetectingClash ? L.T("扫描中...", "Scanning...") : L.T("自动探测", "Auto-Detect"), () => _ = _monitor.AutoDetectClashAsync(), accentHex: "#A855F7", fontSize: 11, padding: new Thickness(10, 4, 10, 4), isEnabled: !_monitor.IsDetectingClash);
        autoBtn.Margin = new Thickness(8, 0, 0, 0);
        DockPanel.SetDock(autoBtn, Dock.Right);
        epRow.Children.Add(autoBtn);

        var epBox = MakeTextBox(_monitor.Settings.ClashEndpoint, v => { _monitor.Settings.ClashEndpoint = v; _monitor.Settings.Save(); });
        epRow.Children.Add(epBox);
        sec2.Children.Add(epRow);

        var secRow = new DockPanel { Margin = new Thickness(0, 0, 0, 6) };
        var secLbl = UiHelpers.Txt("Secret", 12, fg: UiHelpers.WhiteAlpha(0.75));
        secLbl.Width = 80;
        secLbl.VerticalAlignment = VerticalAlignment.Center;
        DockPanel.SetDock(secLbl, Dock.Left);
        secRow.Children.Add(secLbl);
        var secBox = MakeTextBox(_monitor.Settings.ClashSecret, v => { _monitor.Settings.ClashSecret = v; _monitor.Settings.Save(); });
        secRow.Children.Add(secBox);
        sec2.Children.Add(secRow);

        var clashNote = UiHelpers.Txt(
            _monitor.ClashDetectFeedback ?? L.T("例如 http://127.0.0.1:9097（支持 Clash Verge Rev / Mihomo Party / Clash Nyanpasu），仅只读查询。", "e.g. http://127.0.0.1:9097 (Clash Verge Rev / Mihomo Party). Strictly read-only."),
            10.5, fg: _monitor.ClashDetectFeedback is not null ? UiHelpers.BrushFromHex("#67E8F9") : UiHelpers.WhiteAlpha(0.55));
        clashNote.TextWrapping = TextWrapping.Wrap;
        sec2.Children.Add(clashNote);
        stack.Children.Add(BuildSection(L.T("代理生态联动 (Clash / Mihomo · 只读)", "Proxy Ecosystem (Clash / Mihomo · Read-Only)"), sec2));

        // 3. Traffic Audit Settings
        var sec3 = new StackPanel();
        sec3.Children.Add(MakeToggle(L.T("启用后台流量监测（Clash 代理精算 / Windows 兜底）", "Enable background traffic audit (Clash proxy-only / Windows fallback)"), _monitor.Settings.TrafficMonitoringEnabled, _monitor.SetTrafficMonitoringEnabled));
        sec3.Children.Add(MakeToggle(L.T("在悬浮窗底部显示实时速率与已用流量条", "Show live throughput & usage strip on Floating HUD"), _monitor.Settings.ShowHudTrafficStrip, v => { _monitor.Settings.ShowHudTrafficStrip = v; _monitor.Settings.Save(); _onHudSettingsChanged(); }));

        var thRow = new DockPanel { Margin = new Thickness(0, 4, 0, 4) };
        var thLbl = UiHelpers.Txt(L.T("单应用会话耗流提醒阈值", "Per-App High-Usage Alert"), 12);
        thLbl.VerticalAlignment = VerticalAlignment.Center;
        DockPanel.SetDock(thLbl, Dock.Left);
        thRow.Children.Add(thLbl);

        var thBtns = new StackPanel { Orientation = Orientation.Horizontal };
        foreach (var (lbl, mb) in new[] { (L.T("关闭", "Off"), 0), ("50 MB", 50), ("100 MB", 100), ("300 MB", 300), ("500 MB", 500) })
        {
            var sel = _monitor.Settings.TrafficAlertThresholdMB == mb;
            var b = UiHelpers.CreateActionButton(lbl, () => { _monitor.Settings.TrafficAlertThresholdMB = mb; _monitor.Settings.Save(); Render(); }, accentHex: sel ? "#3B82F6" : null, solid: sel, fontSize: 10.5, padding: new Thickness(8, 3, 8, 3));
            b.Margin = new Thickness(4, 0, 0, 0);
            thBtns.Children.Add(b);
        }
        DockPanel.SetDock(thBtns, Dock.Right);
        thRow.Children.Add(thBtns);
        sec3.Children.Add(thRow);
        stack.Children.Add(BuildSection(L.T("流量审计与超额提醒", "Traffic Audit & Quota Alerts"), sec3));

        // 4. Floating HUD
        var sec4 = new StackPanel();
        sec4.Children.Add(MakeToggle(L.T("显示桌面悬浮窗", "Show floating HUD"), _monitor.Settings.HudVisible, v => { _monitor.Settings.HudVisible = v; _monitor.Settings.Save(); _onHudSettingsChanged(); }));
        sec4.Children.Add(MakeToggle(L.T("悬浮窗始终置顶在所有窗口上方", "Keep HUD always on top"), _monitor.Settings.HudAlwaysOnTop, v => { _monitor.Settings.HudAlwaysOnTop = v; _monitor.Settings.Save(); _onHudSettingsChanged(); }));

        var styleRow = new DockPanel { Margin = new Thickness(0, 4, 0, 6) };
        var stLbl = UiHelpers.Txt(L.T("悬浮窗形态", "HUD Style"), 12);
        stLbl.VerticalAlignment = VerticalAlignment.Center;
        DockPanel.SetDock(stLbl, Dock.Left);
        styleRow.Children.Add(stLbl);
        var stBtns = new StackPanel { Orientation = Orientation.Horizontal };
        var pillB = UiHelpers.CreateActionButton(L.T("极简胶囊", "Compact Pill"), () => { _monitor.Settings.HudExpanded = false; _monitor.Settings.Save(); _onHudSettingsChanged(); Render(); }, accentHex: !_monitor.Settings.HudExpanded ? "#3B82F6" : null, solid: !_monitor.Settings.HudExpanded, fontSize: 11, padding: new Thickness(10, 4, 10, 4));
        pillB.Margin = new Thickness(0, 0, 5, 0);
        stBtns.Children.Add(pillB);
        stBtns.Children.Add(UiHelpers.CreateActionButton(L.T("完整卡片", "Expanded Card"), () => { _monitor.Settings.HudExpanded = true; _monitor.Settings.Save(); _onHudSettingsChanged(); Render(); }, accentHex: _monitor.Settings.HudExpanded ? "#3B82F6" : null, solid: _monitor.Settings.HudExpanded, fontSize: 11, padding: new Thickness(10, 4, 10, 4)));
        DockPanel.SetDock(stBtns, Dock.Right);
        styleRow.Children.Add(stBtns);
        sec4.Children.Add(styleRow);

        var opRow = new DockPanel { Margin = new Thickness(0, 0, 0, 6) };
        var opLbl = UiHelpers.Txt(L.T($"悬浮窗不透明度 ({_monitor.Settings.HudOpacity * 100:0}%)", $"HUD Opacity ({_monitor.Settings.HudOpacity * 100:0}%)"), 12);
        opLbl.VerticalAlignment = VerticalAlignment.Center;
        DockPanel.SetDock(opLbl, Dock.Left);
        opRow.Children.Add(opLbl);
        var slider = new Slider { Minimum = 0.5, Maximum = 1.0, Value = _monitor.Settings.HudOpacity, Width = 180, TickFrequency = 0.05, IsSnapToTickEnabled = true, VerticalAlignment = VerticalAlignment.Center };
        slider.ValueChanged += (_, e) =>
        {
            _monitor.Settings.HudOpacity = e.NewValue;
            _monitor.Settings.Save();
            opLbl.Text = L.T($"悬浮窗不透明度 ({e.NewValue * 100:0}%)", $"HUD Opacity ({e.NewValue * 100:0}%)");
            _onHudSettingsChanged();
        };
        DockPanel.SetDock(slider, Dock.Right);
        opRow.Children.Add(slider);
        sec4.Children.Add(opRow);

        var posRow = new DockPanel();
        var posHint = UiHelpers.Txt(L.T("按住悬浮窗任意空白处拖动，位置自动记忆。", "Drag any empty area on the HUD; position is saved automatically."), 10.5, fg: UiHelpers.WhiteAlpha(0.55));
        posHint.VerticalAlignment = VerticalAlignment.Center;
        DockPanel.SetDock(posHint, Dock.Left);
        posRow.Children.Add(posHint);
        var resetPos = UiHelpers.CreateActionButton(L.T("重置到右上角", "Reset Position"), _onResetHudPosition, fontSize: 10.5, padding: new Thickness(9, 4, 9, 4));
        DockPanel.SetDock(resetPos, Dock.Right);
        posRow.Children.Add(resetPos);
        sec4.Children.Add(posRow);
        stack.Children.Add(BuildSection(L.T("桌面悬浮组件", "Desktop Floating HUD"), sec4));

        // 5. Stealth Mode, Intervals & Baseline IP
        var sec5 = new StackPanel();
        sec5.Children.Add(MakeToggle(L.T("隐蔽静默巡检模式（定时检测不触达 OpenAI 域名）", "Stealth Mode (zero OpenAI hits on scheduled checks)"), _monitor.Settings.StealthMode, _monitor.SetStealthMode));
        var stNote = UiHelpers.Txt(L.T("开启后，后台定时巡检仅测本机代理/TUN、Cloudflare 出口 IP 与缓存 ASN；点击「全量检测」时才做完整探测。", "Scheduled checks only probe local proxy/TUN, Cloudflare edge, and cached ASN. Click Full Check anytime."), 10.5, fg: UiHelpers.WhiteAlpha(0.52));
        stNote.Margin = new Thickness(24, 0, 0, 8);
        stNote.TextWrapping = TextWrapping.Wrap;
        sec5.Children.Add(stNote);

        var intGrid = new UniformGrid { Columns = 4, Margin = new Thickness(0, 4, 0, 10) };
        var intervals = new[] { (L.T("10 秒", "10s"), 10), (L.T("15 秒", "15s"), 15), (L.T("30 秒", "30s"), 30), (L.T("1 分钟", "1m"), 60), (L.T("5 分钟", "5m"), 300), (L.T("10 分钟", "10m"), 600), (L.T("30 分钟", "30m"), 1800), (L.T("仅手动", "Manual"), 0) };
        foreach (var (lbl, sec) in intervals)
        {
            var sel = _monitor.Settings.RefreshInterval == sec;
            var b = UiHelpers.CreateActionButton(lbl, () => _monitor.SetRefreshInterval(sec), accentHex: sel ? "#3B82F6" : null, solid: sel, fontSize: 11, padding: new Thickness(6, 6, 6, 6));
            b.Margin = new Thickness(3);
            intGrid.Children.Add(b);
        }
        sec5.Children.Add(intGrid);

        var baseRow = new DockPanel();
        var baseLeft = new StackPanel();
        baseLeft.Children.Add(UiHelpers.Txt(L.T("当前安全基准 IP", "Pinned Safe Baseline IP"), 12));
        baseLeft.Children.Add(UiHelpers.Txt(
            string.IsNullOrEmpty(_monitor.Settings.BaselineIP) ? L.T("尚未锁定（首次正常 IPv4 会自动设为基准）", "Not pinned yet (first clean IPv4 is auto-pinned)") : $"{_monitor.Settings.BaselineIP} ({_monitor.Settings.BaselineLoc})",
            11, fg: UiHelpers.BrushFromHex("#22D3EE"), mono: true));
        DockPanel.SetDock(baseLeft, Dock.Left);
        baseRow.Children.Add(baseLeft);

        var baseBtns = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        var p1 = UiHelpers.CreateActionButton(L.T("锁定当前 IP", "Pin Current"), _monitor.LockCurrentIPAsBaseline, fontSize: 10.5, padding: new Thickness(8, 4, 8, 4));
        p1.Margin = new Thickness(0, 0, 5, 0);
        baseBtns.Children.Add(p1);
        baseBtns.Children.Add(UiHelpers.CreateActionButton(L.T("清除基准", "Clear"), _monitor.ClearBaseline, fontSize: 10.5, padding: new Thickness(8, 4, 8, 4)));
        DockPanel.SetDock(baseBtns, Dock.Right);
        baseRow.Children.Add(baseBtns);
        sec5.Children.Add(baseRow);
        stack.Children.Add(BuildSection(L.T("隐蔽巡检、检测频率与安全基准 IP", "Stealth Mode, Polling Interval & Baseline IP"), sec5));

        // 6. Software Update
        var sec6 = new DockPanel();
        var uLeft = new StackPanel();
        uLeft.Children.Add(UiHelpers.Txt($"NetGuard · Windows v{NetworkMonitor.AppVersion}", 12.5, FontWeights.Bold, mono: true));
        string uMsg = _monitor.UpdateState.Status switch
        {
            UpdateCheckStatus.Checking => L.T("正在连接 GitHub Releases API...", "Contacting GitHub Releases API..."),
            UpdateCheckStatus.UpToDate => L.T($"✓ 当前已是最新版本 (v{_monitor.UpdateState.CurrentVersion})", $"✓ You are up to date (v{_monitor.UpdateState.CurrentVersion})"),
            UpdateCheckStatus.UpdateAvailable => L.T($"🎉 发现新版本 {_monitor.UpdateState.LatestTag}，可点击前往下载", $"🎉 New release {_monitor.UpdateState.LatestTag} is available"),
            UpdateCheckStatus.Failed => _monitor.UpdateState.ErrorMessage ?? L.T("检查失败", "Check failed"),
            _ => L.T("点击右侧按钮从 GitHub Releases 检查最新版", "Check GitHub Releases for the latest Windows build")
        };
        var uColor = _monitor.UpdateState.Status switch
        {
            UpdateCheckStatus.UpToDate => RiskLevel.Safe.HexColor(),
            UpdateCheckStatus.UpdateAvailable => RiskLevel.Caution.HexColor(),
            UpdateCheckStatus.Failed => RiskLevel.Danger.HexColor(),
            UpdateCheckStatus.Checking => "#22D3EE",
            _ => "#94A3B8"
        };
        uLeft.Children.Add(UiHelpers.Txt(uMsg, 11, fg: UiHelpers.BrushFromHex(uColor)));
        DockPanel.SetDock(uLeft, Dock.Left);
        sec6.Children.Add(uLeft);

        var uBtns = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        if (_monitor.UpdateState.Status == UpdateCheckStatus.UpdateAvailable)
        {
            var dl = UiHelpers.CreateActionButton(L.T("前往下载", "Download"), _monitor.OpenReleaseDownloadPage, accentHex: RiskLevel.Safe.HexColor(), solid: true, fontSize: 11, padding: new Thickness(10, 5, 10, 5));
            dl.Margin = new Thickness(0, 0, 6, 0);
            uBtns.Children.Add(dl);
        }
        uBtns.Children.Add(UiHelpers.CreateActionButton(
            _monitor.UpdateState.Status == UpdateCheckStatus.Checking ? L.T("检查中...", "Checking...") : L.T("↻ 一键检查更新", "↻ Check for Updates"),
            () => _ = _monitor.CheckForUpdatesAsync(),
            fontSize: 11, padding: new Thickness(10, 5, 10, 5),
            isEnabled: _monitor.UpdateState.Status != UpdateCheckStatus.Checking));
        DockPanel.SetDock(uBtns, Dock.Right);
        sec6.Children.Add(uBtns);
        stack.Children.Add(BuildSection(L.T("版本与一键检查更新", "Version & Software Updates"), sec6));

        // Quit button
        var qBtn = UiHelpers.CreateActionButton(L.T("彻底退出 网络哨兵", "Quit NetGuard"), _onQuitApp, accentHex: RiskLevel.Danger.HexColor(), fontSize: 11.5, padding: new Thickness(14, 6, 14, 6));
        qBtn.HorizontalAlignment = HorizontalAlignment.Right;
        stack.Children.Add(qBtn);

        return new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Content = stack };
    }

    private static StackPanel BuildSection(string title, UIElement content)
    {
        var sp = new StackPanel { Margin = new Thickness(0, 0, 0, 12) };
        var hdr = UiHelpers.Txt(title, 11.5, FontWeights.Bold, UiHelpers.WhiteAlpha(0.7));
        hdr.Margin = new Thickness(2, 0, 0, 6);
        sp.Children.Add(hdr);
        sp.Children.Add(UiHelpers.CreateCard(content, 12, new Thickness(14)));
        return sp;
    }

    private static Border BuildStatCard(string title, string value, string detail, string hexColor, Thickness margin)
    {
        var sp = new StackPanel();
        sp.Children.Add(UiHelpers.Txt(title, 10, FontWeights.Medium, UiHelpers.WhiteAlpha(0.55)));
        var v = UiHelpers.Txt(value, 16, FontWeights.Bold, UiHelpers.BrushFromHex(hexColor), mono: true);
        v.Margin = new Thickness(0, 3, 0, 3);
        sp.Children.Add(v);
        sp.Children.Add(UiHelpers.Txt(detail, 10, fg: UiHelpers.WhiteAlpha(0.52)));
        var card = UiHelpers.CreateCard(sp, 11, new Thickness(12));
        card.Margin = margin;
        return card;
    }

    private static CheckBox MakeToggle(string label, bool initial, Action<bool> onChanged)
    {
        var cb = new CheckBox
        {
            Content = label,
            IsChecked = initial,
            Foreground = Brushes.White,
            FontSize = 12.5,
            FontFamily = UiHelpers.UiFont,
            Margin = new Thickness(0, 0, 0, 7)
        };
        cb.Checked += (_, _) => onChanged(true);
        cb.Unchecked += (_, _) => onChanged(false);
        return cb;
    }

    private static TextBox MakeTextBox(string initial, Action<string> onChanged)
    {
        var tb = new TextBox
        {
            Text = initial,
            Background = UiHelpers.DarkAlpha(10, 13, 18, 0.9),
            Foreground = Brushes.White,
            CaretBrush = Brushes.White,
            BorderBrush = UiHelpers.WhiteAlpha(0.18),
            BorderThickness = new Thickness(1),
            FontFamily = UiHelpers.MonoFont,
            FontSize = 11.5,
            Padding = new Thickness(7, 4, 7, 4)
        };
        tb.TextChanged += (_, _) => onChanged(tb.Text);
        return tb;
    }
}

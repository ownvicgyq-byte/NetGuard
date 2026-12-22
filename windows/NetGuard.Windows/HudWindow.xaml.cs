using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using NetGuard.Core;

namespace NetGuard.Windows;

public partial class HudWindow : Window
{
    private readonly NetworkMonitor _monitor;
    private readonly Action _onOpenConsole;
    private readonly Action _onOpenTraffic;
    private readonly Action _onHide;
    private readonly Action _onToggleExpand;
    private bool _copiedIp;

    public HudWindow(
        NetworkMonitor monitor,
        Action onOpenConsole,
        Action onOpenTraffic,
        Action onHide,
        Action onToggleExpand)
    {
        InitializeComponent();
        _monitor = monitor;
        _onOpenConsole = onOpenConsole;
        _onOpenTraffic = onOpenTraffic;
        _onHide = onHide;
        _onToggleExpand = onToggleExpand;

        Topmost = _monitor.Settings.HudAlwaysOnTop;
        Opacity = _monitor.Settings.HudOpacity;

        if (_monitor.Settings.HudLeft.HasValue && _monitor.Settings.HudTop.HasValue)
        {
            Left = _monitor.Settings.HudLeft.Value;
            Top = _monitor.Settings.HudTop.Value;
        }
        else
        {
            Loaded += (_, _) => PlaceTopRight();
        }

        LocationChanged += (_, _) =>
        {
            if (IsLoaded && Left > -2000 && Top > -2000)
            {
                _monitor.Settings.HudLeft = Left;
                _monitor.Settings.HudTop = Top;
                _monitor.Settings.Save();
            }
        };

        _monitor.StateChanged += () => Dispatcher.Invoke(() => Render(false));
        Render(false);
    }

    public void PlaceTopRight()
    {
        var wa = SystemParameters.WorkArea;
        UpdateLayout();
        var w = ActualWidth > 10 ? ActualWidth : 352;
        Left = wa.Right - w - 18;
        Top = wa.Top + 18;
        _monitor.Settings.HudLeft = Left;
        _monitor.Settings.HudTop = Top;
        _monitor.Settings.Save();
    }

    private void OnDragMouseDown(object sender, MouseButtonEventArgs e)
    {
        if (e.LeftButton != MouseButtonState.Pressed) return;
        if (e.OriginalSource is DependencyObject src)
        {
            DependencyObject? cur = src;
            while (cur is not null)
            {
                if (cur is System.Windows.Controls.Primitives.ButtonBase) return;
                cur = VisualTreeHelper.GetParent(cur);
            }
        }
        try { DragMove(); } catch { }
    }

    private bool _lastRenderedExpanded = true;

    public void Render(bool animateTransition = false)
    {
        Topmost = _monitor.Settings.HudAlwaysOnTop;
        Opacity = _monitor.Settings.HudOpacity;
        var expandedNow = _monitor.Settings.HudExpanded;
        var shouldAnimate = animateTransition || (_lastRenderedExpanded != expandedNow);
        _lastRenderedExpanded = expandedNow;

        var content = expandedNow ? BuildExpandedCard() : BuildCompactPill();
        RootHost.Children.Clear();
        RootHost.Children.Add(content);

        if (shouldAnimate && content is FrameworkElement fe)
        {
            var scale = new ScaleTransform(1.0, expandedNow ? 0.90 : 1.06);
            fe.RenderTransformOrigin = new Point(0.5, 0.0);
            fe.RenderTransform = scale;
            fe.Opacity = 0.45;

            var ease = new CubicEase { EasingMode = EasingMode.EaseOut };
            var dur = TimeSpan.FromMilliseconds(220);

            scale.BeginAnimation(ScaleTransform.ScaleYProperty, new DoubleAnimation(expandedNow ? 0.90 : 1.06, 1.0, dur) { EasingFunction = ease });
            fe.BeginAnimation(UIElement.OpacityProperty, new DoubleAnimation(0.45, 1.0, dur) { EasingFunction = ease });
        }
    }

    private UIElement BuildCompactPill()
    {
        var L = _monitor.L;
        var lang = _monitor.ResolvedLang;
        var snap = _monitor.Snapshot;
        var riskHex = snap?.RiskLevel.HexColor() ?? "#8A94A6";

        var row = new DockPanel { LastChildFill = false };

        var left = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        left.Children.Add(UiHelpers.CreateStatusDot(riskHex, 8));

        if (snap is not null)
        {
            var pill = UiHelpers.CreatePill(snap.RiskLevel.Label(lang), riskHex, 10);
            pill.Margin = new Thickness(6, 0, 6, 0);
            left.Children.Add(pill);

            if (snap.ChatgptTrace.Ok)
            {
                var loc = UiHelpers.Txt(string.IsNullOrEmpty(snap.ChatgptTrace.Loc) ? "--" : snap.ChatgptTrace.Loc, 11, FontWeights.Bold);
                loc.Margin = new Thickness(0, 0, 6, 0);
                loc.VerticalAlignment = VerticalAlignment.Center;
                left.Children.Add(loc);

                var ip = UiHelpers.Txt(NetGuardFormat.ShortIP(snap.ChatgptTrace.Ip), 11, FontWeights.Medium, UiHelpers.WhiteAlpha(0.78), mono: true);
                ip.Margin = new Thickness(0, 0, 6, 0);
                ip.VerticalAlignment = VerticalAlignment.Center;
                left.Children.Add(ip);

                var lat = UiHelpers.Txt(NetGuardFormat.Latency(snap.ChatgptTrace.TtfbSeconds), 11, FontWeights.Bold, UiHelpers.BrushFromHex(NetGuardFormat.LatencyHexColor(snap.ChatgptTrace.TtfbSeconds)), mono: true);
                lat.VerticalAlignment = VerticalAlignment.Center;
                left.Children.Add(lat);
            }
            else
            {
                var err = UiHelpers.Txt(L.T("连接异常", "Offline"), 11, FontWeights.Bold, UiHelpers.BrushFromHex(RiskLevel.Danger.HexColor()));
                err.VerticalAlignment = VerticalAlignment.Center;
                left.Children.Add(err);
            }
        }
        else
        {
            var chk = UiHelpers.Txt(L.T("检测中...", "Probing..."), 11, FontWeights.Medium, UiHelpers.WhiteAlpha(0.8));
            chk.Margin = new Thickness(6, 0, 0, 0);
            chk.VerticalAlignment = VerticalAlignment.Center;
            left.Children.Add(chk);
        }

        DockPanel.SetDock(left, Dock.Left);
        row.Children.Add(left);

        var right = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        var consoleBtn = UiHelpers.CreateActionButton("⚙", _onOpenConsole, padding: new Thickness(6, 2, 6, 2), fontSize: 11);
        consoleBtn.ToolTip = L.T("打开控制台", "Open Console");
        consoleBtn.Margin = new Thickness(4, 0, 0, 0);
        right.Children.Add(consoleBtn);

        var refreshBtn = UiHelpers.CreateActionButton("↻", () => _ = _monitor.CheckNowAsync(true), padding: new Thickness(6, 2, 6, 2), fontSize: 11);
        refreshBtn.ToolTip = L.T("立即全量检测", "Full Check Now");
        refreshBtn.Margin = new Thickness(4, 0, 0, 0);
        right.Children.Add(refreshBtn);

        var expandBtn = UiHelpers.CreateActionButton("▾", _onToggleExpand, padding: new Thickness(6, 2, 6, 2), fontSize: 11);
        expandBtn.ToolTip = L.T("展开完整卡片", "Expand HUD");
        expandBtn.Margin = new Thickness(4, 0, 0, 0);
        right.Children.Add(expandBtn);

        DockPanel.SetDock(right, Dock.Right);
        row.Children.Add(right);

        var container = new Border
        {
            Width = 336,
            Height = 40,
            Background = UiHelpers.DarkAlpha(14, 17, 23, 0.94),
            BorderBrush = UiHelpers.GlassRimBrush(),
            BorderThickness = new Thickness(0.85),
            CornerRadius = new CornerRadius(19),
            Padding = new Thickness(12, 4, 10, 4),
            Child = row
        };
        container.MouseLeftButtonDown += OnDragMouseDown;
        return container;
    }

    private UIElement BuildExpandedCard()
    {
        var L = _monitor.L;
        var lang = _monitor.ResolvedLang;
        var snap = _monitor.Snapshot;
        var riskHex = snap?.RiskLevel.HexColor() ?? "#8A94A6";

        var root = new StackPanel { Width = 324 };

        // Header
        var header = new DockPanel { Margin = new Thickness(0, 0, 0, 10) };
        var titleLeft = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        titleLeft.Children.Add(UiHelpers.CreateStatusDot(riskHex, 9));
        var titleTextStack = new StackPanel { Margin = new Thickness(7, 0, 0, 0), MaxWidth = 175 };
        titleTextStack.Children.Add(UiHelpers.Txt(L.T("网络哨兵 · NetGuard", "NetGuard"), 13, FontWeights.Bold));
        titleTextStack.Children.Add(UiHelpers.Txt(
            snap?.RiskLevel.Subtitle(lang) ?? L.T("正在初始化网络探针...", "Initializing probes..."),
            9.5, fg: UiHelpers.WhiteAlpha(0.62)));
        titleLeft.Children.Add(titleTextStack);
        DockPanel.SetDock(titleLeft, Dock.Left);
        header.Children.Add(titleLeft);

        var headerRight = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        if (snap is not null)
        {
            var scorePill = UiHelpers.CreatePill($"{snap.RiskLevel.Label(lang)} {snap.RiskScore}", riskHex, 10.5);
            scorePill.Margin = new Thickness(0, 0, 5, 0);
            headerRight.Children.Add(scorePill);
        }
        var collapseBtn = UiHelpers.CreateActionButton("▴", _onToggleExpand, padding: new Thickness(6, 2, 6, 2), fontSize: 10);
        collapseBtn.ToolTip = L.T("收起为极简胶囊", "Collapse to Pill");
        collapseBtn.Margin = new Thickness(0, 0, 4, 0);
        headerRight.Children.Add(collapseBtn);

        var hideBtn = UiHelpers.CreateActionButton("—", _onHide, padding: new Thickness(6, 2, 6, 2), fontSize: 10);
        hideBtn.ToolTip = L.T("隐藏到系统托盘", "Hide to Tray");
        headerRight.Children.Add(hideBtn);

        DockPanel.SetDock(headerRight, Dock.Right);
        header.Children.Add(headerRight);
        root.Children.Add(header);

        if (snap is not null)
        {
            // Exit IP Card
            var ipStack = new StackPanel();
            var topRow = new DockPanel { Margin = new Thickness(0, 0, 0, 5) };
            var ipTitle = UiHelpers.Txt(
                snap.ProbeMode == ProbeMode.Stealth ? L.T("当前出口 IP (静默)", "Exit IP (Stealth)") : L.T("ChatGPT 出口 IP", "ChatGPT Exit IP"),
                10, FontWeights.Medium, UiHelpers.WhiteAlpha(0.58));
            ipTitle.VerticalAlignment = VerticalAlignment.Center;
            DockPanel.SetDock(ipTitle, Dock.Left);
            topRow.Children.Add(ipTitle);

            var badges = new StackPanel { Orientation = Orientation.Horizontal };
            if (snap.IpIntel.Ok)
            {
                var b = UiHelpers.CreatePill(snap.IpIntel.Category.BadgeText(lang), snap.IpIntel.Category.HexColor(), 9);
                b.Margin = new Thickness(0, 0, 4, 0);
                badges.Children.Add(b);
            }
            if (snap.ChatgptTrace.Ok)
            {
                var v = UiHelpers.CreatePill(snap.ChatgptTrace.IsIPv6 ? "IPv6 ⚠" : "IPv4",
                    snap.ChatgptTrace.IsIPv6 ? RiskLevel.Danger.HexColor() : RiskLevel.Safe.HexColor(), 9);
                v.Margin = new Thickness(0, 0, 4, 0);
                badges.Children.Add(v);
                badges.Children.Add(UiHelpers.CreatePill($"{snap.ChatgptTrace.Loc}·{snap.ChatgptTrace.Colo}", "#22D3EE", 9));
            }
            DockPanel.SetDock(badges, Dock.Right);
            topRow.Children.Add(badges);
            ipStack.Children.Add(topRow);

            var ipRow = new DockPanel { Margin = new Thickness(0, 0, 0, 4) };
            var ipVal = UiHelpers.Txt(
                snap.ChatgptTrace.Ok ? snap.ChatgptTrace.Ip : L.T("不可达", "Unreachable"),
                14.5, FontWeights.Bold,
                snap.ChatgptTrace.Ok ? Brushes.White : UiHelpers.BrushFromHex(RiskLevel.Danger.HexColor()),
                mono: true);
            ipVal.VerticalAlignment = VerticalAlignment.Center;
            DockPanel.SetDock(ipVal, Dock.Left);
            ipRow.Children.Add(ipVal);

            if (snap.ChatgptTrace.Ok)
            {
                var copyBtn = UiHelpers.CreateActionButton(_copiedIp ? "✓" : "⧉", () =>
                {
                    try { Clipboard.SetText(snap.ChatgptTrace.Ip); } catch { }
                    _copiedIp = true;
                    Render(false);
                    var t = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromSeconds(1.5) };
                    t.Tick += (_, _) => { t.Stop(); _copiedIp = false; Render(false); };
                    t.Start();
                }, accentHex: _copiedIp ? RiskLevel.Safe.HexColor() : null, padding: new Thickness(6, 1, 6, 1), fontSize: 10);
                copyBtn.ToolTip = L.T("复制出口 IP", "Copy Exit IP");
                DockPanel.SetDock(copyBtn, Dock.Right);
                ipRow.Children.Add(copyBtn);
            }
            ipStack.Children.Add(ipRow);

            if (snap.IpIntel.Ok)
            {
                var asnTxt = UiHelpers.Txt($"⌂ {snap.IpIntel.ShortOrgLabel(lang)}", 10, fg: UiHelpers.WhiteAlpha(0.76), mono: true);
                asnTxt.Margin = new Thickness(0, 0, 0, 3);
                ipStack.Children.Add(asnTxt);
            }

            if (snap.ClashInfo is { Connected: true } clash)
            {
                var clashRow = new DockPanel { Margin = new Thickness(0, 0, 0, 3) };
                var nodeTxt = UiHelpers.Txt($"⚡ {clash.ShortNodeDisplay}", 10, FontWeights.SemiBold, UiHelpers.BrushFromHex("#D8B4FE"), mono: true);
                nodeTxt.VerticalAlignment = VerticalAlignment.Center;
                DockPanel.SetDock(nodeTxt, Dock.Left);
                clashRow.Children.Add(nodeTxt);

                var modePill = UiHelpers.CreatePill(clash.ModeBadge, "#A855F7", 8.5);
                DockPanel.SetDock(modePill, Dock.Right);
                clashRow.Children.Add(modePill);
                ipStack.Children.Add(clashRow);
            }

            var subRow = new DockPanel();
            string subInfo;
            Brush subColor;
            if (snap.ProbeMode == ProbeMode.Stealth)
            {
                subInfo = L.T("👁 静默模式：零 OpenAI 触达", "👁 Stealth: zero OpenAI hits");
                subColor = UiHelpers.BrushFromHex("#67E8F9");
            }
            else
            {
                var same = snap.GeneralTrace.Ok && snap.ChatgptTrace.Ok && snap.GeneralTrace.Ip == snap.ChatgptTrace.Ip;
                subInfo = snap.GeneralTrace.Ok
                    ? (same ? L.T("✓ 与普通出口一致（无劫持）", "✓ Matches general exit (clean)") : L.T($"⚠ 普通出口: {NetGuardFormat.ShortIP(snap.GeneralTrace.Ip)}", $"⚠ General: {NetGuardFormat.ShortIP(snap.GeneralTrace.Ip)}"))
                    : L.T("普通出口检测失败", "General probe failed");
                subColor = same ? UiHelpers.BrushFromHex(RiskLevel.Safe.HexColor()) : UiHelpers.BrushFromHex(RiskLevel.Caution.HexColor());
            }
            var subLeft = UiHelpers.Txt(subInfo, 9.5, fg: subColor);
            DockPanel.SetDock(subLeft, Dock.Left);
            subRow.Children.Add(subLeft);

            if (!string.IsNullOrEmpty(_monitor.Settings.BaselineIP))
            {
                var pinTxt = UiHelpers.Txt(
                    snap.IpChangedFromBaseline ? L.T("偏离基准", "Drifted") : L.T("基准匹配", "Pinned"),
                    9.5, FontWeights.Bold,
                    UiHelpers.BrushFromHex(snap.IpChangedFromBaseline ? RiskLevel.Danger.HexColor() : RiskLevel.Safe.HexColor()));
                DockPanel.SetDock(pinTxt, Dock.Right);
                subRow.Children.Add(pinTxt);
            }
            ipStack.Children.Add(subRow);

            var ipCard = UiHelpers.CreateCard(ipStack, 10, new Thickness(10), 0.065);
            ipCard.Margin = new Thickness(0, 0, 0, 8);
            root.Children.Add(ipCard);

            // 2x2 Metrics Grid
            var grid = new System.Windows.Controls.Primitives.UniformGrid { Columns = 2, Margin = new Thickness(0, 0, 0, 8) };
            grid.Children.Add(BuildMetricTile(
                snap.ProbeMode == ProbeMode.Stealth ? L.T("外网响应 (CF)", "Edge Latency (CF)") : L.T("ChatGPT 响应", "ChatGPT Latency"),
                snap.ChatgptTrace.Ok ? NetGuardFormat.Latency(snap.ChatgptTrace.TtfbSeconds) : L.T("超时", "Timeout"),
                snap.ChatgptTrace.Ok ? $"DNS {snap.ChatgptTrace.DnsMs:0}ms · TLS {snap.ChatgptTrace.TlsSeconds:0.00}s" : L.T("请检查节点", "Check node"),
                snap.ChatgptTrace.Ok ? NetGuardFormat.LatencyHexColor(snap.ChatgptTrace.TtfbSeconds) : RiskLevel.Danger.HexColor(),
                new Thickness(0, 0, 4, 4)));

            var wsStealth = snap.ProbeMode == ProbeMode.Stealth && snap.WsProbe.HttpCode == 0;
            grid.Children.Add(BuildMetricTile(
                L.T("流式通道 WS", "Streaming WS"),
                wsStealth ? L.T("静默跳过", "Stealth") : (snap.WsProbe.Ok ? NetGuardFormat.Latency(snap.WsProbe.TtfbSeconds) : L.T("异常", "Error")),
                wsStealth ? L.T("点全量检测可测", "Run Full Check") : (snap.WsProbe.Ok ? $"TLS {snap.WsProbe.TlsSeconds:0.00}s" : "ws.chatgpt.com"),
                wsStealth ? "#22D3EE" : (snap.WsProbe.Ok ? NetGuardFormat.LatencyHexColor(snap.WsProbe.TtfbSeconds) : RiskLevel.Danger.HexColor()),
                new Thickness(4, 0, 0, 4)));

            grid.Children.Add(BuildMetricTile(
                L.T("本地代理模式", "Local Proxy"),
                snap.Proxy.ModeLabel(lang),
                snap.Proxy.TunActive ? L.T("全流量已接管", "TUN routing all") : L.T("建议开启 TUN", "Enable TUN"),
                snap.Proxy.TunActive ? RiskLevel.Safe.HexColor() : (snap.Proxy.HttpEnabled ? RiskLevel.Caution.HexColor() : RiskLevel.Danger.HexColor()),
                new Thickness(0, 4, 4, 0)));

            var stStealth = snap.OpenaiStatus.Indicator == "stealth";
            grid.Children.Add(BuildMetricTile(
                L.T("OpenAI 官方", "OpenAI Status"),
                stStealth ? L.T("静默跳过", "Stealth") : (snap.OpenaiStatus.Ok ? (snap.OpenaiStatus.Indicator == "none" ? L.T("运行正常", "Operational") : L.T("服务波动", "Degraded")) : L.T("未获取", "Unknown")),
                stStealth ? L.T("点全量检测刷新", "Run Full Check") : (snap.OpenaiStatus.Ok ? "status.openai.com" : L.T("状态页超时", "Status timeout")),
                stStealth ? "#22D3EE" : (snap.OpenaiStatus.Ok ? (snap.OpenaiStatus.Indicator == "none" ? RiskLevel.Safe.HexColor() : RiskLevel.Caution.HexColor()) : "#8A94A6"),
                new Thickness(4, 4, 0, 0)));

            root.Children.Add(grid);

            // Latency Sparkline
            var sparkStack = new StackPanel();
            var sparkHeader = new DockPanel { Margin = new Thickness(0, 0, 0, 4) };
            var shLeft = UiHelpers.Txt(L.T($"延迟趋势 (最近 {_monitor.History.Count} 次)", $"Latency Trend ({_monitor.History.Count} probes)"), 9.5, FontWeights.Medium, UiHelpers.WhiteAlpha(0.55));
            DockPanel.SetDock(shLeft, Dock.Left);
            sparkHeader.Children.Add(shLeft);
            var validMs = _monitor.History.Where(h => h.Ok).Select(h => h.TtfbMs).ToList();
            if (validMs.Count > 0)
            {
                var shRight = UiHelpers.Txt(
                    L.T($"均值 {validMs.Average():0} ms · 变动 {snap.IpChangeCount} 次", $"Avg {validMs.Average():0} ms · {snap.IpChangeCount} swaps"),
                    9.5, fg: UiHelpers.WhiteAlpha(0.65), mono: true);
                DockPanel.SetDock(shRight, Dock.Right);
                sparkHeader.Children.Add(shRight);
            }
            sparkStack.Children.Add(sparkHeader);
            sparkStack.Children.Add(UiHelpers.CreateSparkline(_monitor.History, riskHex, 304, 30));
            var sparkCard = UiHelpers.CreateCard(sparkStack, 10, new Thickness(10, 7, 10, 7), 0.05);
            sparkCard.Margin = new Thickness(0, 0, 0, 8);
            root.Children.Add(sparkCard);

            // Risk Diagnostics (Top 3)
            var diagStack = new StackPanel();
            diagStack.Children.Add(UiHelpers.Txt(L.T("风险诊断", "Risk Diagnostics"), 9.5, FontWeights.SemiBold, UiHelpers.WhiteAlpha(0.55)));
            foreach (var f in snap.Findings.Take(3))
            {
                var fRow = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 4, 0, 0) };
                var dot = new System.Windows.Shapes.Ellipse
                {
                    Width = 6, Height = 6,
                    Fill = UiHelpers.BrushFromHex(f.Level.HexColor()),
                    VerticalAlignment = VerticalAlignment.Top,
                    Margin = new Thickness(0, 4, 6, 0)
                };
                fRow.Children.Add(dot);
                var fTxt = new StackPanel { MaxWidth = 285 };
                fTxt.Children.Add(UiHelpers.Txt(f.Title, 10.5, FontWeights.SemiBold, UiHelpers.WhiteAlpha(0.92)));
                var det = UiHelpers.Txt(f.Detail, 9.5, fg: UiHelpers.WhiteAlpha(0.6));
                det.TextWrapping = TextWrapping.Wrap;
                fTxt.Children.Add(det);
                fRow.Children.Add(fTxt);
                diagStack.Children.Add(fRow);
            }
            var diagCard = UiHelpers.CreateCard(diagStack, 10, new Thickness(10), 0.05);
            diagCard.Margin = new Thickness(0, 0, 0, 8);
            root.Children.Add(diagCard);

            // Manual Safe Quit Codex Bar
            var running = _monitor.CodexProcessCount > 0;
            var codexRow = new DockPanel();
            var codexLeft = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            codexLeft.Children.Add(new System.Windows.Shapes.Ellipse
            {
                Width = 6, Height = 6,
                Fill = UiHelpers.BrushFromHex(running ? RiskLevel.Caution.HexColor() : RiskLevel.Safe.HexColor()),
                Margin = new Thickness(0, 0, 6, 0)
            });
            codexLeft.Children.Add(UiHelpers.Txt(
                running ? L.T($"Codex 运行中 ({_monitor.CodexProcessCount}进程)", $"Codex Active ({_monitor.CodexProcessCount} proc)") : L.T("Codex 已完全退出", "Codex Exited"),
                10, FontWeights.Medium, UiHelpers.WhiteAlpha(0.8)));
            DockPanel.SetDock(codexLeft, Dock.Left);
            codexRow.Children.Add(codexLeft);

            var quitBtn = UiHelpers.CreateActionButton(
                _monitor.IsQuittingCodex ? L.T("正在退出...", "Quitting...") : (running ? L.T("一键安全退出 Codex", "Safe Quit Codex") : L.T("再次校验", "Re-verify")),
                () => _ = _monitor.SafeQuitCodexAsync(),
                accentHex: running ? RiskLevel.Danger.HexColor() : RiskLevel.Safe.HexColor(),
                fontSize: 9.5,
                padding: new Thickness(8, 3, 8, 3),
                isEnabled: !_monitor.IsQuittingCodex);
            quitBtn.ToolTip = L.T("仅手动触发：优雅退出 ChatGPT/Codex 及子进程（警报绝不自动强杀）", "Manual only: safely quit ChatGPT/Codex helpers (alerts never auto-kill)");
            DockPanel.SetDock(quitBtn, Dock.Right);
            codexRow.Children.Add(quitBtn);

            var codexCard = UiHelpers.CreateCard(codexRow, 10, new Thickness(10, 6, 10, 6), 0.05);
            codexCard.Margin = new Thickness(0, 0, 0, 7);
            root.Children.Add(codexCard);

            if (!string.IsNullOrEmpty(_monitor.CodexQuitFeedback))
            {
                var fbCard = new Border
                {
                    Background = UiHelpers.BrushFromHex(RiskLevel.Safe.HexColor(), 36),
                    CornerRadius = new CornerRadius(7),
                    Padding = new Thickness(9, 4, 9, 4),
                    Margin = new Thickness(0, 0, 0, 7),
                    Child = UiHelpers.Txt($"✓ {_monitor.CodexQuitFeedback}", 9.5, FontWeights.Medium, UiHelpers.WhiteAlpha(0.92))
                };
                root.Children.Add(fbCard);
            }

            // Live Traffic Strip
            if (_monitor.Settings.TrafficMonitoringEnabled && _monitor.Settings.ShowHudTrafficStrip && _monitor.TrafficSnapshot is { } ts)
            {
                var tRow = new DockPanel();
                var tLeft = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                tLeft.Children.Add(UiHelpers.Txt("⇅ ", 11, FontWeights.Bold, UiHelpers.BrushFromHex(ts.EngineMode == TrafficEngineMode.ClashProxyOnly ? RiskLevel.Safe.HexColor() : "#22D3EE")));
                var tTot = UiHelpers.Txt($"{ts.EngineMode.ShortTag(lang)} {NetGuardFormat.Bytes(ts.SessionProxyTotalBytes)}  ", 10, FontWeights.Bold, UiHelpers.WhiteAlpha(0.92), mono: true);
                tLeft.Children.Add(tTot);
                tLeft.Children.Add(UiHelpers.Txt($"↓{NetGuardFormat.Rate(ts.DownloadRateBps)}", 10, fg: UiHelpers.BrushFromHex("#22D3EE"), mono: true));
                DockPanel.SetDock(tLeft, Dock.Left);
                tRow.Children.Add(tLeft);

                var tRight = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                if (ts.Apps.Count > 0)
                {
                    var topTxt = UiHelpers.Txt($"Top: {ts.Apps[0].ProcessName}", 9.5, fg: UiHelpers.WhiteAlpha(0.62));
                    topTxt.MaxWidth = 92;
                    topTxt.VerticalAlignment = VerticalAlignment.Center;
                    topTxt.Margin = new Thickness(0, 0, 5, 0);
                    tRight.Children.Add(topTxt);
                }
                var goTraffic = UiHelpers.CreateActionButton("›", _onOpenTraffic, padding: new Thickness(6, 1, 6, 1), fontSize: 10);
                goTraffic.ToolTip = L.T("打开流量审计详情", "Open Traffic Audit");
                tRight.Children.Add(goTraffic);
                DockPanel.SetDock(tRight, Dock.Right);
                tRow.Children.Add(tRight);

                var trafficCard = UiHelpers.CreateCard(tRow, 9, new Thickness(10, 5, 8, 5), 0.05);
                trafficCard.Margin = new Thickness(0, 0, 0, 8);
                root.Children.Add(trafficCard);
            }

            // Footer Controls
            var footer = new DockPanel { Margin = new Thickness(0, 0, 0, 6) };
            var fLeft = new StackPanel { Orientation = Orientation.Horizontal };
            var fullBtn = UiHelpers.CreateActionButton(
                _monitor.IsChecking ? L.T("检测中", "Probing") : L.T("↻ 全量检测", "↻ Full Check"),
                () => _ = _monitor.CheckNowAsync(true),
                fontSize: 10.5, padding: new Thickness(9, 4, 9, 4), isEnabled: !_monitor.IsChecking);
            fullBtn.Margin = new Thickness(0, 0, 5, 0);
            fLeft.Children.Add(fullBtn);

            var pinBtn = UiHelpers.CreateActionButton(L.T("🔒 锁基准", "🔒 Pin IP"), _monitor.LockCurrentIPAsBaseline, fontSize: 10.5, padding: new Thickness(8, 4, 8, 4));
            pinBtn.Margin = new Thickness(0, 0, 5, 0);
            fLeft.Children.Add(pinBtn);

            var consBtn = UiHelpers.CreateActionButton(L.T("⚙ 控制台", "⚙ Console"), _onOpenConsole, accentHex: "#22D3EE", fontSize: 10.5, padding: new Thickness(9, 4, 9, 4));
            fLeft.Children.Add(consBtn);
            DockPanel.SetDock(fLeft, Dock.Left);
            footer.Children.Add(fLeft);

            var intBtn = UiHelpers.CreateActionButton(NetGuardFormat.Interval(_monitor.Settings.RefreshInterval, lang), _onOpenConsole, fontSize: 9.5, padding: new Thickness(7, 4, 7, 4));
            intBtn.ToolTip = L.T("前往控制台调整自动检测间隔", "Change check interval in Console");
            DockPanel.SetDock(intBtn, Dock.Right);
            footer.Children.Add(intBtn);
            root.Children.Add(footer);

            // Bottom timestamp row
            var tsRow = new DockPanel();
            var tsLeft = UiHelpers.Txt(L.T($"更新于 {snap.Timestamp:HH:mm:ss}", $"Updated {snap.Timestamp:HH:mm:ss}"), 9, fg: UiHelpers.WhiteAlpha(0.42), mono: true);
            DockPanel.SetDock(tsLeft, Dock.Left);
            tsRow.Children.Add(tsLeft);
            var tsRight = UiHelpers.Txt(_monitor.LaunchAtLogin ? L.T("开机自启: 开", "Auto-start: On") : L.T("按住空白处拖动", "Drag empty area"), 9, fg: UiHelpers.WhiteAlpha(0.42));
            DockPanel.SetDock(tsRight, Dock.Right);
            tsRow.Children.Add(tsRight);
            root.Children.Add(tsRow);
        }
        else
        {
            var loading = UiHelpers.Txt(L.T("正在探测代理与网络线路...", "Probing proxy & network route..."), 11.5, fg: UiHelpers.WhiteAlpha(0.75));
            loading.HorizontalAlignment = HorizontalAlignment.Center;
            loading.Margin = new Thickness(0, 36, 0, 36);
            root.Children.Add(loading);
        }

        var shell = new Border
        {
            Width = 336,
            Background = UiHelpers.DarkAlpha(14, 17, 23, 0.94),
            BorderBrush = UiHelpers.GlassRimBrush(),
            BorderThickness = new Thickness(0.85),
            CornerRadius = new CornerRadius(16),
            Padding = new Thickness(15),
            Child = root
        };
        shell.MouseLeftButtonDown += OnDragMouseDown;
        return shell;
    }

    private static Border BuildMetricTile(string title, string value, string sub, string hexColor, Thickness margin)
    {
        var sp = new StackPanel();
        sp.Children.Add(UiHelpers.Txt(title, 9.5, FontWeights.Medium, UiHelpers.WhiteAlpha(0.55)));
        var v = UiHelpers.Txt(value, 13, FontWeights.Bold, UiHelpers.BrushFromHex(hexColor), mono: true);
        v.Margin = new Thickness(0, 2, 0, 2);
        sp.Children.Add(v);
        sp.Children.Add(UiHelpers.Txt(sub, 9, fg: UiHelpers.WhiteAlpha(0.5)));

        var card = UiHelpers.CreateCard(sp, 9, new Thickness(8), 0.05);
        card.Margin = margin;
        return card;
    }
}

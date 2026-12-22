using System.Threading;
using System.Windows;
using NetGuard.Core;
using WinForms = System.Windows.Forms;
using Drawing = System.Drawing;

namespace NetGuard.Windows;

public partial class App : Application
{
    private Mutex? _singleInstanceMutex;
    private NetworkMonitor? _monitor;
    private HudWindow? _hudWindow;
    private ConsoleWindow? _consoleWindow;
    private WinForms.NotifyIcon? _trayIcon;
    private Drawing.Icon? _currentTrayIcon;

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);

        _singleInstanceMutex = new Mutex(true, "Local\\NetGuard_Monitor_SingleInstance", out var createdNew);
        if (!createdNew)
        {
            Shutdown();
            return;
        }

        _monitor = new NetworkMonitor();
        _monitor.NotificationRequested += OnNotificationRequested;
        _monitor.StateChanged += () => Dispatcher.Invoke(RefreshTrayState);

        SetupTrayIcon();
        SetupHudWindow();
        RefreshTrayState();
    }

    private void SetupTrayIcon()
    {
        _currentTrayIcon = IconGenerator.CreateTrayStatusIcon(null);
        _trayIcon = new WinForms.NotifyIcon
        {
            Icon = _currentTrayIcon,
            Visible = true,
            Text = "NetGuard · 网络哨兵"
        };
        _trayIcon.DoubleClick += (_, _) => Dispatcher.Invoke(() => OpenConsole());
        RebuildTrayMenu();
    }

    private void SetupHudWindow()
    {
        if (_monitor is null) return;
        _hudWindow = new HudWindow(
            _monitor,
            onOpenConsole: () => OpenConsole(),
            onOpenTraffic: () => OpenConsole(1),
            onHide: () => SetHudVisible(false),
            onToggleExpand: ToggleHudExpand);

        if (_monitor.Settings.HudVisible)
            _hudWindow.Show();
    }

    private void OpenConsole(int? tabIndex = null)
    {
        if (_monitor is null) return;
        _consoleWindow ??= new ConsoleWindow(
            _monitor,
            onHudSettingsChanged: ApplyHudSettings,
            onResetHudPosition: ResetHudPosition,
            onQuitApp: QuitApp);
        _consoleWindow.ShowAndFocus(tabIndex);
    }

    private void SetHudVisible(bool visible)
    {
        if (_monitor is null || _hudWindow is null) return;
        _monitor.Settings.HudVisible = visible;
        _monitor.Settings.Save();
        if (visible) _hudWindow.Show();
        else _hudWindow.Hide();
        RebuildTrayMenu();
    }

    private void ToggleHudExpand()
    {
        if (_monitor is null || _hudWindow is null) return;
        _monitor.Settings.HudExpanded = !_monitor.Settings.HudExpanded;
        _monitor.Settings.Save();
        _hudWindow.Render(true);
        RebuildTrayMenu();
    }

    private void ApplyHudSettings()
    {
        if (_monitor is null || _hudWindow is null) return;
        if (_monitor.Settings.HudVisible) _hudWindow.Show();
        else _hudWindow.Hide();
        _hudWindow.Render();
        RebuildTrayMenu();
    }

    private void ResetHudPosition()
    {
        SetHudVisible(true);
        _hudWindow?.PlaceTopRight();
    }

    private void RefreshTrayState()
    {
        if (_trayIcon is null || _monitor is null) return;
        var snap = _monitor.Snapshot;
        var L = _monitor.L;
        var lang = _monitor.ResolvedLang;

        var oldIcon = _currentTrayIcon;
        _currentTrayIcon = IconGenerator.CreateTrayStatusIcon(snap?.RiskLevel);
        _trayIcon.Icon = _currentTrayIcon;
        oldIcon?.Dispose();

        string tip;
        if (snap is null)
        {
            tip = L.T("网络哨兵 · 检测中...", "NetGuard · Probing...");
        }
        else if (snap.ChatgptTrace.Ok)
        {
            tip = $"NetGuard | {snap.RiskLevel.Label(lang)}({snap.RiskScore}) | {snap.ChatgptTrace.Loc} {NetGuardFormat.Latency(snap.ChatgptTrace.TtfbSeconds)}";
        }
        else
        {
            tip = $"NetGuard | {L.T("连接异常", "Offline")}";
        }
        _trayIcon.Text = tip.Length > 63 ? tip[..63] : tip;
        RebuildTrayMenu();
    }

    private void RebuildTrayMenu()
    {
        if (_trayIcon is null || _monitor is null) return;
        var L = _monitor.L;
        var menu = new WinForms.ContextMenuStrip();

        menu.Items.Add(L.T("打开控制台", "Open Console"), null, (_, _) => Dispatcher.Invoke(() => OpenConsole()));
        menu.Items.Add(L.T("打开梯子流量审计", "Open Traffic Audit"), null, (_, _) => Dispatcher.Invoke(() => OpenConsole(1)));
        menu.Items.Add(_monitor.Settings.HudVisible ? L.T("隐藏桌面悬浮窗", "Hide Floating HUD") : L.T("显示桌面悬浮窗", "Show Floating HUD"),
            null, (_, _) => Dispatcher.Invoke(() => SetHudVisible(!_monitor.Settings.HudVisible)));
        menu.Items.Add(_monitor.Settings.HudExpanded ? L.T("悬浮窗切换为极简胶囊", "Collapse HUD to Pill") : L.T("悬浮窗展开为完整卡片", "Expand HUD Card"),
            null, (_, _) => Dispatcher.Invoke(ToggleHudExpand));
        menu.Items.Add(L.T("重置悬浮窗位置到右上角", "Reset HUD Position"), null, (_, _) => Dispatcher.Invoke(ResetHudPosition));

        menu.Items.Add(new WinForms.ToolStripSeparator());

        menu.Items.Add(L.T("立即全量检测 (含 OpenAI)", "Run Full Check (incl. OpenAI)"),
            null, (_, _) => Dispatcher.Invoke(() => _ = _monitor.CheckNowAsync(true)));
        menu.Items.Add(_monitor.Settings.StealthMode ? L.T("✓ 隐蔽静默巡检模式", "✓ Stealth Mode") : L.T("开启 隐蔽静默巡检模式", "Enable Stealth Mode"),
            null, (_, _) => Dispatcher.Invoke(() => _monitor.SetStealthMode(!_monitor.Settings.StealthMode)));

        var quitCodexLbl = _monitor.CodexProcessCount > 0
            ? L.T($"一键安全完全退出 Codex ({_monitor.CodexProcessCount} 进程)", $"Safe Quit Codex ({_monitor.CodexProcessCount} proc)")
            : L.T("一键安全完全退出 Codex (已退出)", "Safe Quit Codex (Exited)");
        menu.Items.Add(quitCodexLbl, null, (_, _) => Dispatcher.Invoke(() => _ = _monitor.SafeQuitCodexAsync()));

        menu.Items.Add(L.T("锁定当前 IP 为安全基准", "Pin Current IP as Baseline"),
            null, (_, _) => Dispatcher.Invoke(_monitor.LockCurrentIPAsBaseline));
        menu.Items.Add(_monitor.LaunchAtLogin ? L.T("✓ 开机自动启动", "✓ Launch at Login") : L.T("开启 开机自动启动", "Enable Launch at Login"),
            null, (_, _) => Dispatcher.Invoke(() => _monitor.LaunchAtLogin = !_monitor.LaunchAtLogin));

        menu.Items.Add(new WinForms.ToolStripSeparator());

        var updLbl = _monitor.UpdateState.Status switch
        {
            UpdateCheckStatus.Checking => L.T("正在检查更新...", "Checking for Updates..."),
            UpdateCheckStatus.UpdateAvailable => L.T($"下载新版本 {_monitor.UpdateState.LatestTag}...", $"Download Update {_monitor.UpdateState.LatestTag}..."),
            UpdateCheckStatus.UpToDate => L.T($"检查更新 (已是最新 v{NetworkMonitor.AppVersion})", $"Check for Updates (v{NetworkMonitor.AppVersion} Latest)"),
            _ => L.T($"一键检查更新 (v{NetworkMonitor.AppVersion})", $"Check for Updates (v{NetworkMonitor.AppVersion})")
        };
        menu.Items.Add(updLbl, null, (_, _) => Dispatcher.Invoke(() =>
        {
            if (_monitor.UpdateState.Status == UpdateCheckStatus.UpdateAvailable)
                _monitor.OpenReleaseDownloadPage();
            else
                _ = _monitor.CheckForUpdatesAsync();
        }));

        menu.Items.Add(L.T("退出 网络哨兵", "Quit NetGuard"), null, (_, _) => Dispatcher.Invoke(QuitApp));

        var oldMenu = _trayIcon.ContextMenuStrip;
        _trayIcon.ContextMenuStrip = menu;
        oldMenu?.Dispose();
    }

    private void OnNotificationRequested(string title, string body, bool isWarning)
    {
        Dispatcher.Invoke(() =>
        {
            if (_trayIcon is null) return;
            _trayIcon.BalloonTipTitle = title;
            _trayIcon.BalloonTipText = body;
            _trayIcon.BalloonTipIcon = isWarning ? WinForms.ToolTipIcon.Warning : WinForms.ToolTipIcon.Info;
            _trayIcon.ShowBalloonTip(5000);
        });
    }

    private void QuitApp()
    {
        if (_trayIcon is not null)
        {
            _trayIcon.Visible = false;
            _trayIcon.Dispose();
            _trayIcon = null;
        }
        _currentTrayIcon?.Dispose();
        _singleInstanceMutex?.Dispose();
        Shutdown();
    }
}

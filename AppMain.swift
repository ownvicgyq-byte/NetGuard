import SwiftUI
import AppKit
import Combine
import QuartzCore

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let monitor = NetworkMonitor()
    private var panel: FloatingPanel!
    private var consoleWindow: NSWindow?
    private var statusItem: NSStatusItem!
    private var hudHostingController: NSHostingController<AnyView>!
    private var cancellables = Set<AnyCancellable>()

    private var isExpanded = true
    private var isHudVisible = true
    private var isAnimatingResize = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupMenuBar()
        setupFloatingPanel()
        observeMonitor()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openConsole()
        return true
    }

    func windowDidMove(_ notification: Notification) {
        guard !isAnimatingResize, let win = notification.object as? NSWindow, win == panel else { return }
        UserDefaults.standard.set(Double(win.frame.origin.x), forKey: "netguard.hudX")
        UserDefaults.standard.set(Double(win.frame.origin.y), forKey: "netguard.hudY")
    }

    func windowWillClose(_ notification: Notification) {
        guard let win = notification.object as? NSWindow, win == consoleWindow else { return }
        monitor.setConsoleVisible(false)
    }

    // MARK: - Menu Bar

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = statusItem.button {
            btn.title = monitor.l10n("⚪ 检测中", "⚪ Probing")
            btn.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        }
        rebuildMenu()
    }

    private func rebuildMenu() {
        let L = monitor.l10n
        let menu = NSMenu()

        let consoleItem = NSMenuItem(title: L("打开控制台", "Open Console"), action: #selector(openConsoleAction), keyEquivalent: ",")
        consoleItem.target = self
        menu.addItem(consoleItem)

        let trafficItem = NSMenuItem(title: L("打开梯子流量审计", "Open Traffic Audit"), action: #selector(openTrafficAction), keyEquivalent: "t")
        trafficItem.target = self
        menu.addItem(trafficItem)

        let toggleVisible = NSMenuItem(
            title: isHudVisible ? L("隐藏桌面悬浮窗", "Hide Floating HUD") : L("显示桌面悬浮窗", "Show Floating HUD"),
            action: #selector(togglePanelVisibility),
            keyEquivalent: "h"
        )
        toggleVisible.target = self
        menu.addItem(toggleVisible)

        let toggleSize = NSMenuItem(
            title: isExpanded ? L("悬浮窗切换为极简胶囊", "Collapse HUD to Pill") : L("悬浮窗展开为完整卡片", "Expand HUD Card"),
            action: #selector(toggleExpand),
            keyEquivalent: "e"
        )
        toggleSize.target = self
        menu.addItem(toggleSize)

        let resetPos = NSMenuItem(title: L("重置悬浮窗位置到右上角", "Reset HUD Position"), action: #selector(resetHudPositionAction), keyEquivalent: "")
        resetPos.target = self
        menu.addItem(resetPos)

        menu.addItem(.separator())

        let refreshItem = NSMenuItem(title: L("立即全量检测 (含 OpenAI)", "Run Full Check (incl. OpenAI)"), action: #selector(triggerRefresh), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let stealthItem = NSMenuItem(
            title: monitor.stealthMode ? L("✓ 隐蔽静默巡检模式", "✓ Stealth Mode (Zero OpenAI Hits)") : L("开启 隐蔽静默巡检模式", "Enable Stealth Mode"),
            action: #selector(toggleStealthMode),
            keyEquivalent: ""
        )
        stealthItem.target = self
        menu.addItem(stealthItem)

        let quitCodexTitle = monitor.codexProcessCount > 0
            ? L("一键安全完全退出 Codex (\(monitor.codexProcessCount) 进程)", "Safe Quit Codex (\(monitor.codexProcessCount) proc)")
            : L("一键安全完全退出 Codex (已退出)", "Safe Quit Codex (Exited)")
        let quitCodexItem = NSMenuItem(title: quitCodexTitle, action: #selector(safeQuitCodexAction), keyEquivalent: "k")
        quitCodexItem.target = self
        menu.addItem(quitCodexItem)

        let lockItem = NSMenuItem(title: L("锁定当前 IP 为安全基准", "Pin Current IP as Baseline"), action: #selector(lockBaseline), keyEquivalent: "l")
        lockItem.target = self
        menu.addItem(lockItem)

        let autostartItem = NSMenuItem(
            title: monitor.launchAtLogin ? L("✓ 开机自动启动", "✓ Launch at Login") : L("开启 开机自动启动", "Enable Launch at Login"),
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        autostartItem.target = self
        menu.addItem(autostartItem)

        menu.addItem(.separator())

        let updateTitle: String
        switch monitor.updateState {
        case .checking:
            updateTitle = L("正在检查更新...", "Checking for Updates...")
        case .updateAvailable(let latest, _):
            updateTitle = L("下载新版本 \(latest)...", "Download Update \(latest)...")
        case .upToDate(let current):
            updateTitle = L("检查更新 (已是最新 v\(current))", "Check for Updates (v\(current) Latest)")
        default:
            updateTitle = L("一键检查更新 (v\(NetworkMonitor.appVersion))", "Check for Updates (v\(NetworkMonitor.appVersion))")
        }
        let updateItem = NSMenuItem(title: updateTitle, action: #selector(checkUpdatesAction), keyEquivalent: "u")
        updateItem.target = self
        menu.addItem(updateItem)

        let quitItem = NSMenuItem(title: L("退出 网络哨兵", "Quit NetGuard"), action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    // MARK: - Floating HUD Panel

    private func setupFloatingPanel() {
        let contentRect = NSRect(x: 0, y: 0, width: 328, height: 420)
        panel = FloatingPanel(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.delegate = self
        panel.isFloatingPanel = true
        panel.level = monitor.hudAlwaysOnTop ? .floating : .normal
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = true
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false

        updateHudRootView()

        if UserDefaults.standard.object(forKey: "netguard.hudX") != nil,
           UserDefaults.standard.object(forKey: "netguard.hudY") != nil {
            let savedX = UserDefaults.standard.double(forKey: "netguard.hudX")
            let savedY = UserDefaults.standard.double(forKey: "netguard.hudY")
            panel.setFrameOrigin(NSPoint(x: savedX, y: savedY))
        } else {
            placePanelTopRight()
        }

        panel.orderFrontRegardless()
    }

    private func placePanelTopRight() {
        guard let screen = NSScreen.main else { return }
        let vf = screen.visibleFrame
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: vf.maxX - size.width - 18, y: vf.maxY - size.height - 18))
    }

    private func updateHudRootView() {
        let expandedBinding = Binding<Bool>(
            get: { [weak self] in self?.isExpanded ?? false },
            set: { [weak self] val in self?.setExpanded(val) }
        )
        let view = FloatingHUDView(
            monitor: monitor,
            isExpanded: expandedBinding,
            onToggleExpand: { [weak self] in self?.toggleExpand() },
            onOpenConsole: { [weak self] in self?.openConsole() },
            onOpenTraffic: { [weak self] in self?.openTrafficAudit() },
            onHide: { [weak self] in self?.setHudVisible(false) }
        )

        if hudHostingController == nil {
            hudHostingController = NSHostingController(rootView: AnyView(view))
            hudHostingController.view.wantsLayer = true
            hudHostingController.view.layer?.backgroundColor = NSColor.clear.cgColor
            panel.contentViewController = hudHostingController
        } else {
            hudHostingController.rootView = AnyView(view)
        }
        resizePanelKeepingTopRight()
    }

    private func resizePanelKeepingTopRight(animated: Bool = true) {
        guard let panel = panel, let contentView = hudHostingController?.view else { return }
        contentView.layoutSubtreeIfNeeded()
        let fitting = contentView.fittingSize
        let targetWidth: CGFloat = 328
        let targetHeight: CGFloat = isExpanded ? max(380, fitting.height) : 40

        let oldFrame = panel.frame
        let newOriginX = oldFrame.maxX - targetWidth
        let newOriginY = oldFrame.maxY - targetHeight
        let targetFrame = NSRect(x: newOriginX, y: newOriginY, width: targetWidth, height: targetHeight)

        if abs(oldFrame.height - targetHeight) < 1 && abs(oldFrame.width - targetWidth) < 1 {
            return
        }

        if !animated {
            isAnimatingResize = true
            panel.setFrame(targetFrame, display: true, animate: false)
            isAnimatingResize = false
            return
        }

        isAnimatingResize = true
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.24
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            ctx.allowsImplicitAnimation = true
            panel.animator().setFrame(targetFrame, display: true)
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                self?.isAnimatingResize = false
            }
        })
    }

    private func setExpanded(_ expanded: Bool) {
        guard isExpanded != expanded else { return }
        isExpanded = expanded
        withAnimation(.easeOut(duration: 0.22)) {
            updateHudRootView()
        }
        rebuildMenu()
    }

    private func setHudVisible(_ visible: Bool) {
        isHudVisible = visible
        if visible {
            panel.orderFrontRegardless()
        } else {
            panel.orderOut(nil)
        }
        rebuildMenu()
    }

    // MARK: - Control Console Window

    func openTrafficAudit() {
        monitor.consoleSelectedTab = 1
        openConsole()
    }

    func openConsole() {
        if let win = consoleWindow {
            win.title = monitor.l10n("网络哨兵 · 控制台", "NetGuard Console")
            NSApp.activate(ignoringOtherApps: true)
            win.makeKeyAndOrderFront(nil)
            monitor.setConsoleVisible(true)
            return
        }

        let visibleBinding = Binding<Bool>(
            get: { [weak self] in self?.isHudVisible ?? true },
            set: { [weak self] val in self?.setHudVisible(val) }
        )
        let expandedBinding = Binding<Bool>(
            get: { [weak self] in self?.isExpanded ?? true },
            set: { [weak self] val in self?.setExpanded(val) }
        )

        let consoleView = ConsoleView(
            monitor: monitor,
            isHudVisible: visibleBinding,
            isHudExpanded: expandedBinding,
            onResetHudPosition: { [weak self] in self?.placePanelTopRight() },
            onQuitApp: { [weak self] in self?.quitApp() }
        )

        let hosting = NSHostingController(rootView: consoleView)
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.delegate = self
        win.title = monitor.l10n("网络哨兵 · 控制台", "NetGuard Console")
        win.titlebarAppearsTransparent = true
        win.backgroundColor = NSColor(calibratedRed: 0.055, green: 0.063, blue: 0.082, alpha: 1.0)
        win.isReleasedWhenClosed = false
        win.contentViewController = hosting
        win.center()
        consoleWindow = win

        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
        monitor.setConsoleVisible(true)
    }

    // MARK: - Observers

    private func observeMonitor() {
        monitor.$snapshot
            .receive(on: DispatchQueue.main)
            .sink { [weak self] snap in
                guard let self else { return }
                self.updateMenuBarTitle(snap)
                if self.isExpanded {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        self.resizePanelKeepingTopRight()
                    }
                }
            }
            .store(in: &cancellables)

        monitor.$hudAlwaysOnTop
            .receive(on: DispatchQueue.main)
            .sink { [weak self] alwaysOnTop in
                self?.panel?.level = alwaysOnTop ? .floating : .normal
            }
            .store(in: &cancellables)

        monitor.$launchAtLogin
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)

        monitor.$codexProcessCount
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)

        monitor.$stealthMode
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)

        monitor.$updateState
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)

        monitor.$language
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.rebuildMenu()
                self.updateMenuBarTitle(self.monitor.snapshot)
                self.consoleWindow?.title = self.monitor.l10n("网络哨兵 · 控制台", "NetGuard Console")
                if self.isExpanded {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        self.resizePanelKeepingTopRight()
                    }
                }
            }
            .store(in: &cancellables)

        monitor.$codexQuitFeedback
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.isExpanded else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    self.resizePanelKeepingTopRight()
                }
            }
            .store(in: &cancellables)

        monitor.$showHudTrafficStrip
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.isExpanded else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    self.resizePanelKeepingTopRight()
                }
            }
            .store(in: &cancellables)

        monitor.$trafficMonitoringEnabled
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.isExpanded else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    self.resizePanelKeepingTopRight()
                }
            }
            .store(in: &cancellables)
    }

    private func updateMenuBarTitle(_ snap: NetworkSnapshot?) {
        guard let btn = statusItem.button else { return }
        let L = monitor.l10n
        guard let snap else {
            btn.title = L("⚪ 检测中", "⚪ Probing")
            return
        }
        let emoji = snap.riskLevel.menuEmoji
        if snap.chatgptTrace.ok {
            let loc = snap.chatgptTrace.loc.isEmpty ? "??" : snap.chatgptTrace.loc
            let lat = snap.chatgptTrace.ttfbSeconds < 1.0
                ? String(format: "%.0fms", snap.chatgptTrace.ttfbSeconds * 1000)
                : String(format: "%.1fs", snap.chatgptTrace.ttfbSeconds)
            btn.title = "\(emoji) \(loc) \(lat)"
        } else {
            btn.title = "\(emoji) \(L("离线", "Offline"))"
        }
    }

    // MARK: - Actions

    @objc private func openConsoleAction() { openConsole() }
    @objc private func openTrafficAction() { openTrafficAudit() }
    @objc private func togglePanelVisibility() { setHudVisible(!isHudVisible) }
    @objc private func toggleExpand() { setExpanded(!isExpanded) }
    @objc private func resetHudPositionAction() {
        setHudVisible(true)
        placePanelTopRight()
    }
    @objc private func triggerRefresh() { Task { await monitor.checkNow(forceFull: true) } }
    @objc private func toggleStealthMode() { monitor.stealthMode.toggle() }
    @objc private func safeQuitCodexAction() { Task { await monitor.safeQuitCodex() } }
    @objc private func lockBaseline() { monitor.lockCurrentIPAsBaseline() }
    @objc private func toggleLaunchAtLogin() { monitor.launchAtLogin.toggle() }
    @objc private func checkUpdatesAction() {
        if case .updateAvailable = monitor.updateState {
            monitor.openReleaseDownloadPage()
        } else {
            Task { await monitor.checkForUpdates() }
        }
    }
    @objc private func quitApp() { NSApp.terminate(nil) }
}

@main
struct NetGuardLauncher {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}

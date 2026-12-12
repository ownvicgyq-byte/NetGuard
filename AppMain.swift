import SwiftUI
import AppKit
import Combine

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
        guard let win = notification.object as? NSWindow, win == panel else { return }
        UserDefaults.standard.set(Double(win.frame.origin.x), forKey: "netguard.hudX")
        UserDefaults.standard.set(Double(win.frame.origin.y), forKey: "netguard.hudY")
    }

    // MARK: - Menu Bar

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = statusItem.button {
            btn.title = "⚪ 检测中"
            btn.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        }
        rebuildMenu()
    }

    private func rebuildMenu() {
        let menu = NSMenu()

        let consoleItem = NSMenuItem(title: "打开控制台", action: #selector(openConsoleAction), keyEquivalent: ",")
        consoleItem.target = self
        menu.addItem(consoleItem)

        let toggleVisible = NSMenuItem(title: isHudVisible ? "隐藏桌面悬浮窗" : "显示桌面悬浮窗", action: #selector(togglePanelVisibility), keyEquivalent: "h")
        toggleVisible.target = self
        menu.addItem(toggleVisible)

        let toggleSize = NSMenuItem(title: isExpanded ? "悬浮窗切换为极简胶囊" : "悬浮窗展开为完整卡片", action: #selector(toggleExpand), keyEquivalent: "e")
        toggleSize.target = self
        menu.addItem(toggleSize)

        let resetPos = NSMenuItem(title: "重置悬浮窗位置到右上角", action: #selector(resetHudPositionAction), keyEquivalent: "")
        resetPos.target = self
        menu.addItem(resetPos)

        menu.addItem(.separator())

        let refreshItem = NSMenuItem(title: "立即全量检测 (含 OpenAI)", action: #selector(triggerRefresh), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let stealthItem = NSMenuItem(title: monitor.stealthMode ? "✓ 隐蔽静默巡检模式" : "开启 隐蔽静默巡检模式", action: #selector(toggleStealthMode), keyEquivalent: "")
        stealthItem.target = self
        menu.addItem(stealthItem)

        let quitCodexTitle = monitor.codexProcessCount > 0
            ? "一键安全完全退出 Codex (\(monitor.codexProcessCount) 进程)"
            : "一键安全完全退出 Codex (已退出)"
        let quitCodexItem = NSMenuItem(title: quitCodexTitle, action: #selector(safeQuitCodexAction), keyEquivalent: "k")
        quitCodexItem.target = self
        menu.addItem(quitCodexItem)

        let lockItem = NSMenuItem(title: "锁定当前 IP 为安全基准", action: #selector(lockBaseline), keyEquivalent: "l")
        lockItem.target = self
        menu.addItem(lockItem)

        let autostartItem = NSMenuItem(title: monitor.launchAtLogin ? "✓ 开机自动启动" : "开启 开机自动启动", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        autostartItem.target = self
        menu.addItem(autostartItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 网络哨兵", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    // MARK: - Floating HUD Panel

    private func setupFloatingPanel() {
        let contentRect = NSRect(x: 0, y: 0, width: 336, height: 470)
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
        panel.isMovableByWindowBackground = true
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

    private func resizePanelKeepingTopRight() {
        guard let panel = panel, let contentView = hudHostingController?.view else { return }
        contentView.layoutSubtreeIfNeeded()
        let fitting = contentView.fittingSize
        let targetWidth: CGFloat = isExpanded ? 336 : 320
        let targetHeight: CGFloat = isExpanded ? max(420, fitting.height) : 42

        let oldFrame = panel.frame
        let newOriginX = oldFrame.maxX - targetWidth
        let newOriginY = oldFrame.maxY - targetHeight
        panel.setFrame(NSRect(x: newOriginX, y: newOriginY, width: targetWidth, height: targetHeight), display: true, animate: true)
    }

    private func setExpanded(_ expanded: Bool) {
        isExpanded = expanded
        updateHudRootView()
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

    func openConsole() {
        if let win = consoleWindow {
            NSApp.activate(ignoringOtherApps: true)
            win.makeKeyAndOrderFront(nil)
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
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 540),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "网络哨兵 · 控制台"
        win.titlebarAppearsTransparent = true
        win.backgroundColor = NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.11, alpha: 1.0)
        win.isReleasedWhenClosed = false
        win.contentViewController = hosting
        win.center()
        consoleWindow = win

        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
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
            .sink { [weak self] _ in
                self?.rebuildMenu()
            }
            .store(in: &cancellables)

        monitor.$codexProcessCount
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.rebuildMenu()
            }
            .store(in: &cancellables)

        monitor.$stealthMode
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.rebuildMenu()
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
    }

    private func updateMenuBarTitle(_ snap: NetworkSnapshot?) {
        guard let btn = statusItem.button else { return }
        guard let snap else {
            btn.title = "⚪ 检测中"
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
            btn.title = "\(emoji) 离线"
        }
    }

    // MARK: - Actions

    @objc private func openConsoleAction() { openConsole() }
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

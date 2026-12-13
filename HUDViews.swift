import SwiftUI
import AppKit

// MARK: - Native Window Drag View (100% reliable macOS performDrag)

final class DragNSView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> DragNSView {
        let v = DragNSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor.clear.cgColor
        return v
    }
    func updateNSView(_ nsView: DragNSView, context: Context) {}
}

// MARK: - Frosted Glass Background (NSVisualEffectView)

struct VisualEffectBlur: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

// MARK: - Status Dot

struct PulsingDot: View {
    let color: Color
    let active: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(active ? 0.48 : 0.25))
                .frame(width: 14, height: 14)
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
                .shadow(color: color.opacity(0.85), radius: 3)
        }
    }
}

// MARK: - Latency Sparkline

struct LatencySparkline: View {
    let samples: [LatencySample]
    let accentColor: Color

    var body: some View {
        GeometryReader { _ in
            let valid = samples.map { $0.ok ? $0.ttfbMs : 0 }
            let maxVal = max(valid.max() ?? 1000, 1200)
            Canvas { ctx, size in
                guard samples.count >= 2 else { return }
                let stepX = size.width / CGFloat(max(samples.count - 1, 1))
                var linePath = Path()
                var fillPath = Path()

                for (i, sample) in samples.enumerated() {
                    let x = CGFloat(i) * stepX
                    let norm = sample.ok ? min(1.0, sample.ttfbMs / maxVal) : 1.0
                    let y = size.height - CGFloat(norm) * (size.height - 6) - 3
                    if i == 0 {
                        linePath.move(to: CGPoint(x: x, y: y))
                        fillPath.move(to: CGPoint(x: x, y: size.height))
                        fillPath.addLine(to: CGPoint(x: x, y: y))
                    } else {
                        linePath.addLine(to: CGPoint(x: x, y: y))
                        fillPath.addLine(to: CGPoint(x: x, y: y))
                    }
                    if i == samples.count - 1 {
                        fillPath.addLine(to: CGPoint(x: x, y: size.height))
                        fillPath.closeSubpath()
                    }
                }

                ctx.fill(
                    fillPath,
                    with: .linearGradient(
                        Gradient(colors: [accentColor.opacity(0.32), accentColor.opacity(0.02)]),
                        startPoint: CGPoint(x: 0, y: 0),
                        endPoint: CGPoint(x: 0, y: size.height)
                    )
                )
                ctx.stroke(
                    linePath,
                    with: .color(accentColor),
                    style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
                )
            }
        }
    }
}

// MARK: - Shared Formatting Helpers

func ngShortIP(_ ip: String) -> String {
    if ip.count <= 16 { return ip }
    return "\(ip.prefix(11))…\(ip.suffix(4))"
}

func ngFormatLatency(_ seconds: Double) -> String {
    if seconds < 1.0 {
        return String(format: "%.0fms", seconds * 1000)
    }
    return String(format: "%.2fs", seconds)
}

func ngFormatInterval(_ seconds: Int, lang: ResolvedLanguage = .zh) -> String {
    if seconds <= 0 { return lang == .zh ? "手动" : "Manual" }
    if seconds < 60 { return lang == .zh ? "\(seconds)秒" : "\(seconds)s" }
    return lang == .zh ? "\(seconds / 60)分钟" : "\(seconds / 60)m"
}

func ngLatencyColor(_ seconds: Double) -> Color {
    if seconds < 1.2 { return RiskLevel.safe.color }
    if seconds < 2.8 { return RiskLevel.caution.color }
    return RiskLevel.danger.color
}

// MARK: - Main Floating HUD View

struct FloatingHUDView: View {
    @ObservedObject var monitor: NetworkMonitor
    @Binding var isExpanded: Bool
    var onToggleExpand: () -> Void
    var onOpenConsole: () -> Void
    var onOpenTraffic: () -> Void = {}
    var onHide: () -> Void

    private var L: L10n { monitor.l10n }
    private var lang: ResolvedLanguage { monitor.resolvedLanguage }

    private var riskColor: Color {
        monitor.snapshot?.riskLevel.color ?? .gray
    }

    var body: some View {
        Group {
            if isExpanded {
                expandedCard
            } else {
                compactPill
            }
        }
        .opacity(monitor.hudOpacity)
        .preferredColorScheme(.dark)
    }

    // MARK: Compact Pill

    private var compactPill: some View {
        ZStack {
            VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
            Color.black.opacity(0.48)
            WindowDragArea()

            HStack(spacing: 7) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.white.opacity(0.4))
                    .allowsHitTesting(false)

                PulsingDot(color: riskColor, active: monitor.isChecking)
                    .allowsHitTesting(false)

                if let snap = monitor.snapshot {
                    Text(snap.riskLevel.label(lang))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(riskColor)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(riskColor.opacity(0.16))
                        .clipShape(Capsule())
                        .allowsHitTesting(false)

                    if snap.chatgptTrace.ok {
                        Text(snap.chatgptTrace.loc.isEmpty ? "--" : snap.chatgptTrace.loc)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundColor(.white.opacity(0.92))
                            .allowsHitTesting(false)

                        Text(ngShortIP(snap.chatgptTrace.ip))
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundColor(.white.opacity(0.75))
                            .lineLimit(1)
                            .allowsHitTesting(false)

                        Text(ngFormatLatency(snap.chatgptTrace.ttfbSeconds))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(ngLatencyColor(snap.chatgptTrace.ttfbSeconds))
                            .allowsHitTesting(false)
                    } else {
                        Text(L("连接异常", "Offline"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(RiskLevel.danger.color)
                            .allowsHitTesting(false)
                    }
                } else {
                    Text(L("检测中...", "Checking..."))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.8))
                        .allowsHitTesting(false)
                }

                Spacer(minLength: 2)

                Button(action: onOpenConsole) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white.opacity(0.72))
                }
                .buttonStyle(.plain)
                .help(L("打开控制台", "Open Console"))

                Button {
                    Task { await monitor.checkNow(forceFull: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white.opacity(0.72))
                }
                .buttonStyle(.plain)
                .help(L("立即全量检测", "Run Full Check Now"))

                Button(action: onToggleExpand) {
                    Image(systemName: "chevron.down.circle.fill")
                        .font(.system(size: 14))
                        .foregroundColor(.white.opacity(0.78))
                }
                .buttonStyle(.plain)
                .help(L("展开详情", "Expand HUD"))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(width: 332, height: 42)
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .strokeBorder(riskColor.opacity(0.55), lineWidth: 1.2)
                .allowsHitTesting(false)
        )
    }

    // MARK: Expanded Card

    private var expandedCard: some View {
        ZStack {
            VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
            Color.black.opacity(0.54)
            WindowDragArea()

            VStack(alignment: .leading, spacing: 10) {
                // Dedicated Drag Bar & Header
                ZStack {
                    WindowDragArea()
                    HStack(spacing: 8) {
                        PulsingDot(color: riskColor, active: monitor.isChecking)
                            .allowsHitTesting(false)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 5) {
                                Text(L("网络哨兵 · NetGuard", "NetGuard"))
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(.white)
                                Image(systemName: "hand.draw")
                                    .font(.system(size: 9))
                                    .foregroundColor(.white.opacity(0.35))
                            }
                            Text(monitor.snapshot?.riskLevel.subtitle(lang) ?? L("正在初始化网络探针...", "Initializing network probes..."))
                                .font(.system(size: 10))
                                .foregroundColor(.white.opacity(0.65))
                                .lineLimit(1)
                        }
                        .allowsHitTesting(false)

                        Spacer()

                        if let snap = monitor.snapshot {
                            HStack(spacing: 4) {
                                Text(snap.riskLevel.label(lang))
                                    .font(.system(size: 11, weight: .bold))
                                Text("\(snap.riskScore)")
                                    .font(.system(size: 11, weight: .heavy, design: .monospaced))
                            }
                            .foregroundColor(riskColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(riskColor.opacity(0.18))
                            .clipShape(Capsule())
                            .overlay(Capsule().strokeBorder(riskColor.opacity(0.45), lineWidth: 0.8))
                            .allowsHitTesting(false)
                        }

                        Button(action: onToggleExpand) {
                            Image(systemName: "chevron.up.circle.fill")
                                .font(.system(size: 15))
                                .foregroundColor(.white.opacity(0.72))
                        }
                        .buttonStyle(.plain)
                        .help(L("收起为悬浮胶囊", "Collapse to Pill"))

                        Button(action: onHide) {
                            Image(systemName: "minus.circle.fill")
                                .font(.system(size: 15))
                                .foregroundColor(.white.opacity(0.45))
                        }
                        .buttonStyle(.plain)
                        .help(L("隐藏到菜单栏", "Hide to Menu Bar"))
                    }
                }
                .frame(height: 32)

                if let snap = monitor.snapshot {
                    // Exit IP Card
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 4) {
                            Text(snap.probeMode == .stealth
                                 ? L("当前出口 IP (静默)", "Exit IP (Stealth)")
                                 : L("ChatGPT 出口 IP", "ChatGPT Exit IP"))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.white.opacity(0.55))
                            Spacer()
                            if snap.ipIntel.ok {
                                badge(
                                    text: snap.ipIntel.category.badgeText(lang),
                                    color: snap.ipIntel.category.color
                                )
                            }
                            if snap.chatgptTrace.ok {
                                badge(
                                    text: snap.chatgptTrace.isIPv6 ? "IPv6 ⚠" : "IPv4",
                                    color: snap.chatgptTrace.isIPv6 ? RiskLevel.danger.color : RiskLevel.safe.color
                                )
                                badge(
                                    text: "\(snap.chatgptTrace.loc)·\(snap.chatgptTrace.colo)",
                                    color: Color.cyan
                                )
                            }
                        }
                        .allowsHitTesting(false)

                        HStack(spacing: 6) {
                            Text(snap.chatgptTrace.ok ? snap.chatgptTrace.ip : L("不可达", "Unreachable"))
                                .font(.system(size: 14, weight: .bold, design: .monospaced))
                                .foregroundColor(snap.chatgptTrace.ok ? .white : RiskLevel.danger.color)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .allowsHitTesting(false)
                            Spacer()
                            if snap.chatgptTrace.ok {
                                Button {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(snap.chatgptTrace.ip, forType: .string)
                                    monitor.copiedIP = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                        Task { @MainActor in monitor.copiedIP = false }
                                    }
                                } label: {
                                    Image(systemName: monitor.copiedIP ? "checkmark" : "doc.on.doc")
                                        .font(.system(size: 11))
                                        .foregroundColor(monitor.copiedIP ? RiskLevel.safe.color : .white.opacity(0.65))
                                }
                                .buttonStyle(.plain)
                                .help(L("复制出口 IP", "Copy Exit IP"))
                            }
                        }

                        if snap.ipIntel.ok {
                            HStack(spacing: 5) {
                                Image(systemName: snap.ipIntel.category == .residential || snap.ipIntel.category == .mobile ? "house.fill" : "server.rack")
                                    .font(.system(size: 9))
                                    .foregroundColor(snap.ipIntel.category.color)
                                Text(snap.ipIntel.shortOrgLabel(lang))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.75))
                                    .lineLimit(1)
                                Spacer()
                            }
                            .allowsHitTesting(false)
                        }

                        if let clash = snap.clashInfo, clash.connected {
                            HStack(spacing: 5) {
                                Image(systemName: "bolt.horizontal.circle.fill")
                                    .font(.system(size: 9))
                                    .foregroundColor(.purple.opacity(0.95))
                                Text("\(clash.shortNodeDisplay)")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.88))
                                    .lineLimit(1)
                                Spacer()
                                badge(text: clash.modeBadge, color: .purple)
                            }
                            .allowsHitTesting(false)
                        }

                        HStack(spacing: 6) {
                            if snap.probeMode == .stealth {
                                Image(systemName: "eye.slash.fill")
                                    .font(.system(size: 10))
                                    .foregroundColor(.cyan.opacity(0.85))
                                Text(L("静默模式：未触达 OpenAI 域名", "Stealth: zero OpenAI domain hits"))
                                    .font(.system(size: 10))
                                    .foregroundColor(.white.opacity(0.68))
                                    .lineLimit(1)
                            } else {
                                let genSame = snap.generalTrace.ok && snap.chatgptTrace.ok && snap.generalTrace.ip == snap.chatgptTrace.ip
                                Image(systemName: genSame ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                                    .font(.system(size: 10))
                                    .foregroundColor(genSame ? RiskLevel.safe.color : RiskLevel.caution.color)
                                if snap.generalTrace.ok {
                                    Text(genSame
                                         ? L("与普通出口一致（无劫持分流）", "Matches general exit (no hijack)")
                                         : L("普通出口: \(ngShortIP(snap.generalTrace.ip)) (\(snap.generalTrace.loc))", "General: \(ngShortIP(snap.generalTrace.ip)) (\(snap.generalTrace.loc))"))
                                        .font(.system(size: 10))
                                        .foregroundColor(.white.opacity(0.7))
                                        .lineLimit(1)
                                } else {
                                    Text(L("普通出口检测失败", "General probe failed"))
                                        .font(.system(size: 10))
                                        .foregroundColor(.white.opacity(0.55))
                                }
                            }
                            Spacer()
                            if !monitor.baselineIP.isEmpty {
                                Text(snap.ipChangedFromBaseline ? L("偏离基准", "Drifted") : L("基准匹配", "Pinned"))
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundColor(snap.ipChangedFromBaseline ? RiskLevel.danger.color : RiskLevel.safe.color)
                            }
                        }
                        .allowsHitTesting(false)
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                    // 2x2 Metrics Grid
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        metricTile(
                            title: snap.probeMode == .stealth ? L("外网响应 (CF)", "Edge Latency (CF)") : L("ChatGPT 响应", "ChatGPT Latency"),
                            value: snap.chatgptTrace.ok ? ngFormatLatency(snap.chatgptTrace.ttfbSeconds) : L("超时", "Timeout"),
                            sub: snap.chatgptTrace.ok
                                ? String(format: "DNS %.0fms · TLS %.2fs", snap.chatgptTrace.dnsMs, snap.chatgptTrace.tlsSeconds)
                                : L("请检查节点", "Check node"),
                            color: snap.chatgptTrace.ok ? ngLatencyColor(snap.chatgptTrace.ttfbSeconds) : RiskLevel.danger.color
                        )
                        metricTile(
                            title: L("流式通道 WS", "Streaming WS"),
                            value: snap.probeMode == .stealth && snap.wsProbe.httpCode == 0
                                ? L("静默跳过", "Stealth")
                                : (snap.wsProbe.ok ? ngFormatLatency(snap.wsProbe.ttfbSeconds) : L("异常", "Error")),
                            sub: snap.probeMode == .stealth && snap.wsProbe.httpCode == 0
                                ? L("点全量检测可测", "Run Full Check")
                                : (snap.wsProbe.ok ? String(format: "TLS %.2fs", snap.wsProbe.tlsSeconds) : "ws.chatgpt.com"),
                            color: snap.probeMode == .stealth && snap.wsProbe.httpCode == 0
                                ? .cyan
                                : (snap.wsProbe.ok ? ngLatencyColor(snap.wsProbe.ttfbSeconds) : RiskLevel.danger.color)
                        )
                        metricTile(
                            title: L("本地代理模式", "Local Proxy"),
                            value: snap.proxy.modeLabel(lang),
                            sub: snap.proxy.tunActive ? L("全流量已接管", "TUN routing all") : L("建议开启 TUN", "Enable TUN"),
                            color: snap.proxy.tunActive ? RiskLevel.safe.color : (snap.proxy.httpEnabled ? RiskLevel.caution.color : RiskLevel.danger.color)
                        )
                        metricTile(
                            title: L("OpenAI 官方", "OpenAI Status"),
                            value: snap.openaiStatus.indicator == "stealth"
                                ? L("静默跳过", "Stealth")
                                : (snap.openaiStatus.ok ? (snap.openaiStatus.indicator == "none" ? L("运行正常", "Operational") : L("服务波动", "Degraded")) : L("未获取", "Unknown")),
                            sub: snap.openaiStatus.indicator == "stealth"
                                ? L("点全量检测刷新", "Run Full Check")
                                : (snap.openaiStatus.ok ? "status.openai.com" : L("状态页超时", "Status timeout")),
                            color: snap.openaiStatus.indicator == "stealth"
                                ? .cyan
                                : (snap.openaiStatus.ok ? (snap.openaiStatus.indicator == "none" ? RiskLevel.safe.color : RiskLevel.caution.color) : .gray)
                        )
                    }
                    .allowsHitTesting(false)

                    // Latency Sparkline
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(L("延迟趋势 (最近 \(monitor.history.count) 次)", "Latency Trend (\(monitor.history.count) probes)"))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.white.opacity(0.55))
                            Spacer()
                            let validMs = monitor.history.filter { $0.ok }.map { $0.ttfbMs }
                            if !validMs.isEmpty {
                                let avg = validMs.reduce(0, +) / Double(validMs.count)
                                Text(String(format: L("均值 %.0f ms · 变动 %d 次", "Avg %.0f ms · %d swaps"), avg, snap.ipChangeCount))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.65))
                            }
                        }
                        LatencySparkline(samples: monitor.history, accentColor: riskColor)
                            .frame(height: 32)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.white.opacity(0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .allowsHitTesting(false)

                    // Risk Diagnostics
                    VStack(alignment: .leading, spacing: 5) {
                        Text(L("风险诊断", "Risk Diagnostics"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.white.opacity(0.55))

                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(snap.findings.prefix(3)) { item in
                                HStack(alignment: .top, spacing: 6) {
                                    Circle()
                                        .fill(item.level.color)
                                        .frame(width: 6, height: 6)
                                        .padding(.top, 4)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.title)
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundColor(.white.opacity(0.92))
                                        Text(item.detail)
                                            .font(.system(size: 10))
                                            .foregroundColor(.white.opacity(0.6))
                                            .lineLimit(2)
                                    }
                                }
                            }
                        }
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .allowsHitTesting(false)

                    // One-click Manual Safe Quit Codex Bar
                    HStack(spacing: 8) {
                        let running = monitor.codexProcessCount > 0
                        HStack(spacing: 5) {
                            Circle()
                                .fill(running ? RiskLevel.caution.color : RiskLevel.safe.color)
                                .frame(width: 6, height: 6)
                            Text(running
                                 ? L("Codex 运行中 (\(monitor.codexProcessCount)进程)", "Codex Active (\(monitor.codexProcessCount) proc)")
                                 : L("Codex 已完全退出", "Codex Exited"))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.white.opacity(0.78))
                        }
                        .allowsHitTesting(false)

                        Spacer()

                        Button {
                            Task { await monitor.safeQuitCodex() }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: monitor.isQuittingCodex ? "hourglass" : (running ? "power" : "checkmark.shield.fill"))
                                Text(monitor.isQuittingCodex
                                     ? L("正在退出...", "Quitting...")
                                     : (running ? L("一键安全退出 Codex", "Safe Quit Codex") : L("再次校验", "Re-verify")))
                            }
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(running ? RiskLevel.danger.color : RiskLevel.safe.color)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background((running ? RiskLevel.danger.color : RiskLevel.safe.color).opacity(0.16))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .strokeBorder((running ? RiskLevel.danger.color : RiskLevel.safe.color).opacity(0.4), lineWidth: 0.8)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(monitor.isQuittingCodex)
                        .help(L("仅手动触发：优雅退出 ChatGPT/Codex 及子进程并清理锁文件", "Manual only: gracefully quit ChatGPT/Codex helpers & stale locks"))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.white.opacity(0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                    if let feedback = monitor.codexQuitFeedback {
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundColor(RiskLevel.safe.color)
                            Text(feedback)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.white.opacity(0.9))
                                .lineLimit(1)
                            Spacer()
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(RiskLevel.safe.color.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                        .allowsHitTesting(false)
                    }

                    // Live Traffic Strip (v1.3)
                    if monitor.trafficMonitoringEnabled && monitor.showHudTrafficStrip,
                       let ts = monitor.trafficSnapshot {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.up.arrow.down.circle.fill")
                                .font(.system(size: 11))
                                .foregroundColor(ts.engineMode == .clashProxyOnly ? RiskLevel.safe.color : .cyan)
                                .allowsHitTesting(false)

                            Text("\(ts.engineMode.shortTag(lang)) \(ngFormatBytes(ts.sessionProxyTotalBytes))")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundColor(.white.opacity(0.9))
                                .allowsHitTesting(false)

                            Text("↓\(ngFormatRate(ts.downloadRateBps))")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.cyan.opacity(0.9))
                                .lineLimit(1)
                                .allowsHitTesting(false)

                            Spacer(minLength: 2)

                            if let topApp = ts.apps.first {
                                Text("Top: \(topApp.processName)")
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundColor(.white.opacity(0.62))
                                    .lineLimit(1)
                                    .frame(maxWidth: 92, alignment: .trailing)
                                    .allowsHitTesting(false)
                            }

                            Button(action: onOpenTraffic) {
                                Image(systemName: "chevron.right.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundColor(.white.opacity(0.55))
                            }
                            .buttonStyle(.plain)
                            .help(L("打开流量审计详情", "Open Traffic Audit"))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.05))
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                    }

                    // Footer Controls
                    HStack(spacing: 6) {
                        Button {
                            Task { await monitor.checkNow(forceFull: true) }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.clockwise")
                                Text(monitor.isChecking ? L("检测中", "Probing") : L("全量检测", "Full Check"))
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(.plain)
                        .disabled(monitor.isChecking)
                        .help(L("手动执行完整检测（含 ChatGPT / WS / OpenAI 状态）", "Run complete probe including ChatGPT / WS / OpenAI Status"))

                        Button {
                            monitor.lockCurrentIPAsBaseline()
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "lock.fill")
                                Text(L("锁基准", "Pin IP"))
                            }
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.white.opacity(0.85))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.09))
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(.plain)
                        .help(L("将当前出口 IP 设为安全基准", "Pin current exit IP as safe baseline"))

                        Button(action: onOpenConsole) {
                            HStack(spacing: 3) {
                                Image(systemName: "slider.horizontal.3")
                                Text(L("控制台", "Console"))
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(Color.cyan)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color.cyan.opacity(0.16))
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(.plain)
                        .help(L("打开完整控制台与设置", "Open full Console & Preferences"))

                        Spacer()

                        Menu {
                            Button(L("每 10 秒", "Every 10s")) { monitor.refreshInterval = 10 }
                            Button(L("每 15 秒", "Every 15s")) { monitor.refreshInterval = 15 }
                            Button(L("每 30 秒", "Every 30s")) { monitor.refreshInterval = 30 }
                            Button(L("每 1 分钟", "Every 1m")) { monitor.refreshInterval = 60 }
                            Divider()
                            Button(L("每 5 分钟", "Every 5m")) { monitor.refreshInterval = 300 }
                            Button(L("每 10 分钟", "Every 10m")) { monitor.refreshInterval = 600 }
                            Button(L("每 30 分钟", "Every 30m")) { monitor.refreshInterval = 1800 }
                            Divider()
                            Button(L("仅手动检测", "Manual Only")) { monitor.refreshInterval = 0 }
                        } label: {
                            Text(ngFormatInterval(monitor.refreshInterval, lang: lang))
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundColor(.white.opacity(0.75))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(Color.white.opacity(0.08))
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }

                    HStack {
                        Text(L("更新于 \(timeFormatter.string(from: snap.timestamp))", "Updated \(timeFormatter.string(from: snap.timestamp))"))
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundColor(.white.opacity(0.4))
                        Spacer()
                        Text(monitor.launchAtLogin ? L("开机自启: 开", "Auto-start: On") : L("按住空白处拖动", "Drag empty area"))
                            .font(.system(size: 9))
                            .foregroundColor(.white.opacity(0.4))
                    }
                    .allowsHitTesting(false)
                } else {
                    HStack {
                        ProgressView().scaleEffect(0.7)
                        Text(L("正在探测代理与网络线路...", "Probing proxy & network route..."))
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.75))
                    }
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .allowsHitTesting(false)
                }
            }
            .padding(14)
        }
        .frame(width: 344)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(riskColor.opacity(0.48), lineWidth: 1.2)
                .allowsHitTesting(false)
        )
    }

    private func badge(text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .bold, design: .monospaced))
            .foregroundColor(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.16))
            .clipShape(Capsule())
    }

    private func metricTile(title: String, value: String, sub: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.white.opacity(0.55))
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundColor(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(sub)
                .font(.system(size: 9))
                .foregroundColor(.white.opacity(0.5))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 9))
    }

    private var timeFormatter: DateFormatter {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }
}

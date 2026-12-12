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

func ngFormatInterval(_ seconds: Int) -> String {
    if seconds <= 0 { return "手动" }
    if seconds < 60 { return "\(seconds)秒" }
    return "\(seconds / 60)分钟"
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
    var onHide: () -> Void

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
                    Text(snap.riskLevel.rawValue)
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
                        Text("连接异常")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(RiskLevel.danger.color)
                            .allowsHitTesting(false)
                    }
                } else {
                    Text("检测中...")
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
                .help("打开控制台")

                Button {
                    Task { await monitor.checkNow(forceFull: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white.opacity(0.72))
                }
                .buttonStyle(.plain)
                .help("立即全量检测")

                Button(action: onToggleExpand) {
                    Image(systemName: "chevron.down.circle.fill")
                        .font(.system(size: 14))
                        .foregroundColor(.white.opacity(0.78))
                }
                .buttonStyle(.plain)
                .help("展开详情")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(width: 320, height: 42)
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
                                Text("网络哨兵 · NetGuard")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(.white)
                                Image(systemName: "hand.draw")
                                    .font(.system(size: 9))
                                    .foregroundColor(.white.opacity(0.35))
                            }
                            Text(monitor.snapshot?.riskLevel.subtitle ?? "正在初始化网络探针...")
                                .font(.system(size: 10))
                                .foregroundColor(.white.opacity(0.65))
                                .lineLimit(1)
                        }
                        .allowsHitTesting(false)

                        Spacer()

                        if let snap = monitor.snapshot {
                            HStack(spacing: 4) {
                                Text(snap.riskLevel.rawValue)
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
                        .help("收起为悬浮胶囊")

                        Button(action: onHide) {
                            Image(systemName: "minus.circle.fill")
                                .font(.system(size: 15))
                                .foregroundColor(.white.opacity(0.45))
                        }
                        .buttonStyle(.plain)
                        .help("隐藏到菜单栏")
                    }
                }
                .frame(height: 32)

                if let snap = monitor.snapshot {
                    // Exit IP Card
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 4) {
                            Text(snap.probeMode == .stealth ? "当前出口 IP (静默)" : "ChatGPT 出口 IP")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.white.opacity(0.55))
                            Spacer()
                            if snap.ipIntel.ok {
                                badge(
                                    text: snap.ipIntel.category.badgeText,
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
                            Text(snap.chatgptTrace.ok ? snap.chatgptTrace.ip : "不可达")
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
                                .help("复制出口 IP")
                            }
                        }

                        if snap.ipIntel.ok {
                            HStack(spacing: 5) {
                                Image(systemName: snap.ipIntel.category == .residential || snap.ipIntel.category == .mobile ? "house.fill" : "server.rack")
                                    .font(.system(size: 9))
                                    .foregroundColor(snap.ipIntel.category.color)
                                Text(snap.ipIntel.shortOrgLabel)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.75))
                                    .lineLimit(1)
                                Spacer()
                            }
                            .allowsHitTesting(false)
                        }

                        HStack(spacing: 6) {
                            if snap.probeMode == .stealth {
                                Image(systemName: "eye.slash.fill")
                                    .font(.system(size: 10))
                                    .foregroundColor(.cyan.opacity(0.85))
                                Text("静默模式：未触达 OpenAI 域名")
                                    .font(.system(size: 10))
                                    .foregroundColor(.white.opacity(0.68))
                                    .lineLimit(1)
                            } else {
                                let genSame = snap.generalTrace.ok && snap.chatgptTrace.ok && snap.generalTrace.ip == snap.chatgptTrace.ip
                                Image(systemName: genSame ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                                    .font(.system(size: 10))
                                    .foregroundColor(genSame ? RiskLevel.safe.color : RiskLevel.caution.color)
                                if snap.generalTrace.ok {
                                    Text(genSame ? "与普通出口一致（无劫持分流）" : "普通出口: \(ngShortIP(snap.generalTrace.ip)) (\(snap.generalTrace.loc))")
                                        .font(.system(size: 10))
                                        .foregroundColor(.white.opacity(0.7))
                                        .lineLimit(1)
                                } else {
                                    Text("普通出口检测失败")
                                        .font(.system(size: 10))
                                        .foregroundColor(.white.opacity(0.55))
                                }
                            }
                            Spacer()
                            if !monitor.baselineIP.isEmpty {
                                Text(snap.ipChangedFromBaseline ? "偏离基准" : "基准匹配")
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
                            title: snap.probeMode == .stealth ? "外网响应 (CF)" : "ChatGPT 响应",
                            value: snap.chatgptTrace.ok ? ngFormatLatency(snap.chatgptTrace.ttfbSeconds) : "超时",
                            sub: snap.chatgptTrace.ok ? String(format: "TLS %.2fs", snap.chatgptTrace.tlsSeconds) : "请检查节点",
                            color: snap.chatgptTrace.ok ? ngLatencyColor(snap.chatgptTrace.ttfbSeconds) : RiskLevel.danger.color
                        )
                        metricTile(
                            title: "流式通道 WS",
                            value: snap.probeMode == .stealth && snap.wsProbe.httpCode == 0 ? "静默跳过" : (snap.wsProbe.ok ? ngFormatLatency(snap.wsProbe.ttfbSeconds) : "异常"),
                            sub: snap.probeMode == .stealth && snap.wsProbe.httpCode == 0 ? "点全量检测可测" : (snap.wsProbe.ok ? String(format: "TLS %.2fs", snap.wsProbe.tlsSeconds) : "ws.chatgpt.com"),
                            color: snap.probeMode == .stealth && snap.wsProbe.httpCode == 0 ? .cyan : (snap.wsProbe.ok ? ngLatencyColor(snap.wsProbe.ttfbSeconds) : RiskLevel.danger.color)
                        )
                        metricTile(
                            title: "本地代理模式",
                            value: snap.proxy.modeLabel,
                            sub: snap.proxy.tunActive ? "全流量已接管" : "建议开启 TUN",
                            color: snap.proxy.tunActive ? RiskLevel.safe.color : (snap.proxy.httpEnabled ? RiskLevel.caution.color : RiskLevel.danger.color)
                        )
                        metricTile(
                            title: "OpenAI 官方",
                            value: snap.openaiStatus.indicator == "stealth" ? "静默跳过" : (snap.openaiStatus.ok ? (snap.openaiStatus.indicator == "none" ? "运行正常" : "服务波动") : "未获取"),
                            sub: snap.openaiStatus.indicator == "stealth" ? "点全量检测刷新" : (snap.openaiStatus.ok ? "status.openai.com" : "状态页超时"),
                            color: snap.openaiStatus.indicator == "stealth" ? .cyan : (snap.openaiStatus.ok ? (snap.openaiStatus.indicator == "none" ? RiskLevel.safe.color : RiskLevel.caution.color) : .gray)
                        )
                    }
                    .allowsHitTesting(false)

                    // Latency Sparkline
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("延迟趋势 (最近 \(monitor.history.count) 次)")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.white.opacity(0.55))
                            Spacer()
                            let validMs = monitor.history.filter { $0.ok }.map { $0.ttfbMs }
                            if !validMs.isEmpty {
                                let avg = validMs.reduce(0, +) / Double(validMs.count)
                                Text(String(format: "均值 %.0f ms · 变动 %d 次", avg, snap.ipChangeCount))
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
                        Text("风险诊断")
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

                    // One-click Safe Quit Codex Bar
                    HStack(spacing: 8) {
                        let running = monitor.codexProcessCount > 0
                        HStack(spacing: 5) {
                            Circle()
                                .fill(running ? RiskLevel.caution.color : RiskLevel.safe.color)
                                .frame(width: 6, height: 6)
                            Text(running ? "Codex 运行中 (\(monitor.codexProcessCount)进程)" : "Codex 已完全退出")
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
                                Text(monitor.isQuittingCodex ? "正在退出..." : (running ? "一键安全退出 Codex" : "再次校验"))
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
                        .help("优雅退出 ChatGPT/Codex 及其全部后台子进程，并清理过期锁文件")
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

                    // Footer Controls
                    HStack(spacing: 6) {
                        Button {
                            Task { await monitor.checkNow(forceFull: true) }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.clockwise")
                                Text(monitor.isChecking ? "检测中" : "全量检测")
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
                        .help("手动执行完整检测（包含 ChatGPT / WS / OpenAI 官方状态）")

                        Button {
                            monitor.lockCurrentIPAsBaseline()
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "lock.fill")
                                Text("锁基准")
                            }
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.white.opacity(0.85))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.09))
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(.plain)
                        .help("将当前出口 IP 设为安全基准")

                        Button(action: onOpenConsole) {
                            HStack(spacing: 3) {
                                Image(systemName: "slider.horizontal.3")
                                Text("控制台")
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(Color.cyan)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color.cyan.opacity(0.16))
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(.plain)
                        .help("打开完整控制台与设置")

                        Spacer()

                        Menu {
                            Button("每 10 秒") { monitor.refreshInterval = 10 }
                            Button("每 15 秒") { monitor.refreshInterval = 15 }
                            Button("每 30 秒") { monitor.refreshInterval = 30 }
                            Button("每 1 分钟") { monitor.refreshInterval = 60 }
                            Divider()
                            Button("每 5 分钟") { monitor.refreshInterval = 300 }
                            Button("每 10 分钟") { monitor.refreshInterval = 600 }
                            Button("每 30 分钟") { monitor.refreshInterval = 1800 }
                            Divider()
                            Button("仅手动检测") { monitor.refreshInterval = 0 }
                        } label: {
                            Text("\(ngFormatInterval(monitor.refreshInterval)) ⌄")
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
                        Text("更新于 \(timeFormatter.string(from: snap.timestamp))")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundColor(.white.opacity(0.4))
                        Spacer()
                        Text(monitor.launchAtLogin ? "开机自启: 开" : "按住空白处拖动")
                            .font(.system(size: 9))
                            .foregroundColor(.white.opacity(0.4))
                    }
                    .allowsHitTesting(false)
                } else {
                    HStack {
                        ProgressView().scaleEffect(0.7)
                        Text("正在探测代理与 OpenAI 线路...")
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.75))
                    }
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .allowsHitTesting(false)
                }
            }
            .padding(14)
        }
        .frame(width: 336)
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

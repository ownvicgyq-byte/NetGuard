import SwiftUI
import AppKit

// MARK: - Design Tokens (Refined Dark Obsidian / Apple HIG + Linear Aesthetic)

enum NGTheme {
    static let canvasBg = Color(red: 0.055, green: 0.063, blue: 0.082)        // #0E1015
    static let sidebarBg = Color(red: 0.043, green: 0.049, blue: 0.065)       // #0B0D11
    static let surface = Color.white.opacity(0.038)
    static let surfaceElevated = Color.white.opacity(0.062)
    static let hairline = Color.white.opacity(0.085)
    static let rimTop = Color.white.opacity(0.20)
    static let rimBottom = Color.white.opacity(0.05)

    static let textPrimary = Color(red: 0.95, green: 0.96, blue: 0.98)        // #F2F5FA
    static let textSecondary = Color(red: 0.62, green: 0.66, blue: 0.73)      // #9EA8BA
    static let textMuted = Color(red: 0.42, green: 0.46, blue: 0.54)          // #6B758A

    static let accent = Color(red: 0.22, green: 0.74, blue: 0.97)             // #38BDF8 Ice Blue
    static let indigo = Color(red: 0.51, green: 0.55, blue: 0.97)             // #818CF8 Soft Indigo
    static let purple = Color(red: 0.68, green: 0.55, blue: 0.98)             // #AD8CFA Soft Violet
}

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

// MARK: - Refined Status Dot

struct PulsingDot: View {
    let color: Color
    let active: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(active ? 0.34 : 0.18))
                .frame(width: 13, height: 13)
            Circle()
                .fill(color)
                .frame(width: 6.5, height: 6.5)
                .shadow(color: color.opacity(0.65), radius: 2.5)
        }
    }
}

// MARK: - Smooth Latency Sparkline

struct LatencySparkline: View {
    let samples: [LatencySample]
    let accentColor: Color

    var body: some View {
        GeometryReader { _ in
            let valid = samples.map { $0.ok ? $0.ttfbMs : 0 }
            let maxVal = max(valid.max() ?? 1000, 1200)
            Canvas { ctx, size in
                // Subtle baseline guide
                var guide = Path()
                guide.move(to: CGPoint(x: 0, y: size.height * 0.5))
                guide.addLine(to: CGPoint(x: size.width, y: size.height * 0.5))
                ctx.stroke(guide, with: .color(.white.opacity(0.05)), style: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))

                guard samples.count >= 2 else { return }
                let stepX = size.width / CGFloat(max(samples.count - 1, 1))
                var pts: [CGPoint] = []
                for (i, sample) in samples.enumerated() {
                    let x = CGFloat(i) * stepX
                    let norm = sample.ok ? min(1.0, sample.ttfbMs / maxVal) : 1.0
                    let y = size.height - CGFloat(norm) * (size.height - 8) - 4
                    pts.append(CGPoint(x: x, y: y))
                }

                var linePath = Path()
                var fillPath = Path()
                linePath.move(to: pts[0])
                fillPath.move(to: CGPoint(x: 0, y: size.height))
                fillPath.addLine(to: pts[0])

                for i in 1..<pts.count {
                    let prev = pts[i - 1]
                    let cur = pts[i]
                    let midX = (prev.x + cur.x) / 2
                    let c1 = CGPoint(x: midX, y: prev.y)
                    let c2 = CGPoint(x: midX, y: cur.y)
                    linePath.addCurve(to: cur, control1: c1, control2: c2)
                    fillPath.addCurve(to: cur, control1: c1, control2: c2)
                }
                fillPath.addLine(to: CGPoint(x: size.width, y: size.height))
                fillPath.closeSubpath()

                ctx.fill(
                    fillPath,
                    with: .linearGradient(
                        Gradient(colors: [accentColor.opacity(0.20), accentColor.opacity(0.0)]),
                        startPoint: CGPoint(x: 0, y: 0),
                        endPoint: CGPoint(x: 0, y: size.height)
                    )
                )
                ctx.stroke(
                    linePath,
                    with: .color(accentColor.opacity(0.9)),
                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
                )

                // End dot
                if let last = pts.last {
                    let dotRect = CGRect(x: last.x - 2.5, y: last.y - 2.5, width: 5, height: 5)
                    ctx.fill(Path(ellipseIn: dotRect), with: .color(accentColor))
                }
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
        monitor.snapshot?.riskLevel.color ?? NGTheme.textMuted
    }

    private var glassRim: LinearGradient {
        LinearGradient(
            colors: [NGTheme.rimTop, NGTheme.rimBottom],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    var body: some View {
        ZStack(alignment: .top) {
            if isExpanded {
                expandedCard
                    .transition(
                        .asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.96, anchor: .top)),
                            removal: .opacity.combined(with: .scale(scale: 0.98, anchor: .top))
                        )
                    )
            } else {
                compactPill
                    .transition(
                        .asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.97, anchor: .top)),
                            removal: .opacity
                        )
                    )
            }
        }
        .frame(width: 328, alignment: .top)
        .frame(maxHeight: .infinity, alignment: .top)
        .animation(.easeOut(duration: 0.22), value: isExpanded)
        .opacity(monitor.hudOpacity)
        .preferredColorScheme(.dark)
    }

    // MARK: Compact Pill (Ultra-clean macOS glass capsule)

    private var compactPill: some View {
        ZStack {
            VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
            Color(red: 0.055, green: 0.065, blue: 0.088).opacity(0.76)
            WindowDragArea()

            HStack(spacing: 8) {
                PulsingDot(color: riskColor, active: monitor.isChecking)
                    .allowsHitTesting(false)

                if let snap = monitor.snapshot {
                    if snap.chatgptTrace.ok {
                        HStack(spacing: 6) {
                            Text(snap.chatgptTrace.loc.isEmpty ? "--" : snap.chatgptTrace.loc)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(NGTheme.textPrimary)

                            Text(ngShortIP(snap.chatgptTrace.ip))
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundColor(NGTheme.textSecondary)
                                .lineLimit(1)

                            Text("·")
                                .foregroundColor(NGTheme.textMuted)

                            Text(ngFormatLatency(snap.chatgptTrace.ttfbSeconds))
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundColor(ngLatencyColor(snap.chatgptTrace.ttfbSeconds))
                        }
                        .allowsHitTesting(false)
                    } else {
                        Text(L("连接异常", "Offline"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(RiskLevel.danger.color)
                            .allowsHitTesting(false)
                    }
                } else {
                    Text(L("检测中…", "Probing…"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(NGTheme.textSecondary)
                        .allowsHitTesting(false)
                }

                Spacer(minLength: 4)

                HStack(spacing: 5) {
                    hudIconButton(systemName: "sidebar.left", size: 10.5, hitSize: 24, help: L("打开控制台", "Open Console"), action: onOpenConsole)

                    hudIconButton(systemName: "arrow.clockwise", size: 10.5, hitSize: 24, help: L("立即全量检测", "Run Full Check")) {
                        Task { await monitor.checkNow(forceFull: true) }
                    }

                    hudIconButton(systemName: "chevron.down", size: 11, hitSize: 24, foreground: NGTheme.textPrimary, highlighted: true, help: L("展开卡片", "Expand HUD"), action: onToggleExpand)
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 8)
        }
        .frame(width: 328, height: 40)
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .strokeBorder(glassRim, lineWidth: 0.75)
                .allowsHitTesting(false)
        )
    }

    // MARK: Expanded Card (Unified Glass Surface, Hairline Dividers, Zero Neon Clutter)

    private var expandedCard: some View {
        ZStack {
            VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
            Color(red: 0.055, green: 0.065, blue: 0.088).opacity(0.80)

            // Subtle ambient radial tint in top-left corner only
            RadialGradient(
                colors: [riskColor.opacity(0.11), Color.clear],
                center: .topLeading,
                startRadius: 8,
                endRadius: 190
            )
            .allowsHitTesting(false)

            WindowDragArea()

            VStack(alignment: .leading, spacing: 0) {
                // Top Header Bar (no redundant inner drag layer competing with buttons)
                HStack(spacing: 8) {
                    PulsingDot(color: riskColor, active: monitor.isChecking)
                        .allowsHitTesting(false)
                    Text(L("网络哨兵", "NetGuard"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(NGTheme.textPrimary)
                        .allowsHitTesting(false)

                    if let snap = monitor.snapshot {
                        HStack(spacing: 4) {
                            Text(snap.riskLevel.label(lang))
                                .font(.system(size: 10, weight: .semibold))
                            Text("\(snap.riskScore)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                        }
                        .foregroundColor(riskColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(riskColor.opacity(0.12))
                        .clipShape(Capsule())
                        .allowsHitTesting(false)
                    }

                    Spacer()

                    HStack(spacing: 6) {
                        hudIconButton(systemName: "chevron.up", size: 11, hitSize: 26, foreground: NGTheme.textPrimary, highlighted: true, help: L("收起为极简胶囊", "Collapse to Pill"), action: onToggleExpand)

                        hudIconButton(systemName: "minus", size: 11, hitSize: 26, foreground: NGTheme.textSecondary, help: L("隐藏到菜单栏", "Hide to Menu Bar"), action: onHide)
                    }
                }
                .frame(height: 28)
                .padding(.leading, 16)
                .padding(.trailing, 12)
                .padding(.top, 11)
                .padding(.bottom, 9)

                if let snap = monitor.snapshot {
                    // Hero Exit IP Section
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(snap.chatgptTrace.ok ? snap.chatgptTrace.ip : L("不可达", "Unreachable"))
                                .font(.system(size: 17, weight: .semibold, design: .monospaced))
                                .foregroundColor(snap.chatgptTrace.ok ? NGTheme.textPrimary : RiskLevel.danger.color)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .allowsHitTesting(false)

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
                                        .font(.system(size: 10.5))
                                        .foregroundColor(monitor.copiedIP ? RiskLevel.safe.color : NGTheme.textMuted)
                                        .frame(width: 24, height: 24)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help(L("复制出口 IP", "Copy Exit IP"))
                            }

                            Spacer()

                            if snap.chatgptTrace.ok {
                                Text("\(snap.chatgptTrace.loc) · \(snap.chatgptTrace.colo)")
                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .foregroundColor(NGTheme.textSecondary)
                                    .allowsHitTesting(false)
                            }
                        }

                        // Clean single-line metadata row (ASN + Category + IPv4/6)
                        HStack(spacing: 6) {
                            if snap.ipIntel.ok {
                                subtleTag(snap.ipIntel.category.badgeText(lang), color: snap.ipIntel.category.color)
                                Text(snap.ipIntel.shortOrgLabel(lang))
                                    .font(.system(size: 10.5))
                                    .foregroundColor(NGTheme.textSecondary)
                                    .lineLimit(1)
                            } else if snap.chatgptTrace.ok {
                                subtleTag(snap.chatgptTrace.isIPv6 ? "IPv6" : "IPv4",
                                          color: snap.chatgptTrace.isIPv6 ? RiskLevel.danger.color : RiskLevel.safe.color)
                            }
                            Spacer(minLength: 4)
                            if !monitor.baselineIP.isEmpty {
                                HStack(spacing: 3) {
                                    Circle()
                                        .fill(snap.ipChangedFromBaseline ? RiskLevel.danger.color : RiskLevel.safe.color)
                                        .frame(width: 4.5, height: 4.5)
                                    Text(snap.ipChangedFromBaseline ? L("偏离", "Drifted") : L("基准", "Pinned"))
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundColor(snap.ipChangedFromBaseline ? RiskLevel.danger.color : NGTheme.textMuted)
                                }
                            }
                        }
                        .allowsHitTesting(false)

                        // Clash Node & Stealth / Consistency status line
                        HStack(spacing: 6) {
                            if let clash = snap.clashInfo, clash.connected {
                                HStack(spacing: 4) {
                                    Image(systemName: "bolt.fill")
                                        .font(.system(size: 8.5))
                                        .foregroundColor(NGTheme.purple)
                                    Text(clash.shortNodeDisplay)
                                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                                        .foregroundColor(NGTheme.textPrimary.opacity(0.85))
                                        .lineLimit(1)
                                    Text(clash.modeBadge)
                                        .font(.system(size: 9, weight: .medium))
                                        .foregroundColor(NGTheme.purple)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(NGTheme.purple.opacity(0.12))
                                        .clipShape(Capsule())
                                }
                            } else if snap.probeMode == .stealth {
                                HStack(spacing: 4) {
                                    Image(systemName: "eye.slash")
                                        .font(.system(size: 9.5))
                                        .foregroundColor(NGTheme.accent.opacity(0.8))
                                    Text(L("静默巡检 · 零 OpenAI 触达", "Stealth · zero OpenAI hits"))
                                        .font(.system(size: 10))
                                        .foregroundColor(NGTheme.textMuted)
                                }
                            } else {
                                let genSame = snap.generalTrace.ok && snap.chatgptTrace.ok && snap.generalTrace.ip == snap.chatgptTrace.ip
                                HStack(spacing: 4) {
                                    Image(systemName: genSame ? "checkmark.circle" : "exclamationmark.triangle")
                                        .font(.system(size: 9.5))
                                        .foregroundColor(genSame ? RiskLevel.safe.color : RiskLevel.caution.color)
                                    Text(genSame
                                         ? L("与普通出口一致 · 无分流劫持", "Consistent exit · no hijack")
                                         : L("普通出口: \(ngShortIP(snap.generalTrace.ip))", "General: \(ngShortIP(snap.generalTrace.ip))"))
                                        .font(.system(size: 10))
                                        .foregroundColor(NGTheme.textMuted)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                        }
                        .allowsHitTesting(false)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)

                    hairlineDivider

                    // Unified 2x2 Hairline Metric Grid (No chunky nested cards!)
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            metricCell(
                                title: snap.probeMode == .stealth ? L("边缘延迟", "Edge RTT") : L("ChatGPT 延迟", "ChatGPT"),
                                value: snap.chatgptTrace.ok ? ngFormatLatency(snap.chatgptTrace.ttfbSeconds) : L("超时", "Timeout"),
                                sub: snap.chatgptTrace.ok
                                    ? String(format: "DNS %.0fms · TLS %.2fs", snap.chatgptTrace.dnsMs, snap.chatgptTrace.tlsSeconds)
                                    : L("检查节点", "Check node"),
                                color: snap.chatgptTrace.ok ? ngLatencyColor(snap.chatgptTrace.ttfbSeconds) : RiskLevel.danger.color
                            )
                            verticalHairline
                            metricCell(
                                title: L("流式通道 WS", "Streaming WS"),
                                value: snap.probeMode == .stealth && snap.wsProbe.httpCode == 0
                                    ? L("静默", "Stealth")
                                    : (snap.wsProbe.ok ? ngFormatLatency(snap.wsProbe.ttfbSeconds) : L("异常", "Error")),
                                sub: snap.probeMode == .stealth && snap.wsProbe.httpCode == 0
                                    ? L("点全量可测", "Run Full")
                                    : (snap.wsProbe.ok ? String(format: "TLS %.2fs", snap.wsProbe.tlsSeconds) : "ws.chatgpt.com"),
                                color: snap.probeMode == .stealth && snap.wsProbe.httpCode == 0
                                    ? NGTheme.textSecondary
                                    : (snap.wsProbe.ok ? ngLatencyColor(snap.wsProbe.ttfbSeconds) : RiskLevel.danger.color)
                            )
                        }
                        hairlineDivider
                        HStack(spacing: 0) {
                            metricCell(
                                title: L("代理接管", "Proxy Mode"),
                                value: snap.proxy.modeLabel(lang),
                                sub: snap.proxy.tunActive ? L("TUN 全局接管", "TUN active") : L("建议开 TUN", "Enable TUN"),
                                color: snap.proxy.tunActive ? NGTheme.textPrimary : (snap.proxy.httpEnabled ? RiskLevel.caution.color : RiskLevel.danger.color)
                            )
                            verticalHairline
                            metricCell(
                                title: L("OpenAI 状态", "OpenAI API"),
                                value: snap.openaiStatus.indicator == "stealth"
                                    ? L("静默", "Stealth")
                                    : (snap.openaiStatus.ok ? (snap.openaiStatus.indicator == "none" ? L("正常", "Healthy") : L("波动", "Degraded")) : L("未知", "Unknown")),
                                sub: snap.openaiStatus.indicator == "stealth"
                                    ? L("全量时刷新", "On Full Check")
                                    : "status.openai.com",
                                color: snap.openaiStatus.indicator == "stealth"
                                    ? NGTheme.textSecondary
                                    : (snap.openaiStatus.ok ? (snap.openaiStatus.indicator == "none" ? RiskLevel.safe.color : RiskLevel.caution.color) : NGTheme.textMuted)
                            )
                        }
                    }
                    .allowsHitTesting(false)

                    hairlineDivider

                    // Latency Sparkline + Compact Diagnostics
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(L("延迟走势", "Latency"))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(NGTheme.textMuted)
                            Spacer()
                            let validMs = monitor.history.filter { $0.ok }.map { $0.ttfbMs }
                            if !validMs.isEmpty {
                                let avg = validMs.reduce(0, +) / Double(validMs.count)
                                Text(String(format: L("均值 %.0fms · %d次变动", "Avg %.0fms · %d swaps"), avg, snap.ipChangeCount))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(NGTheme.textMuted)
                            }
                        }
                        LatencySparkline(samples: monitor.history, accentColor: riskColor)
                            .frame(height: 28)

                        // Calm Diagnostic Summary (up to 2 items)
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(snap.findings.prefix(2)) { item in
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Circle()
                                        .fill(item.level.color)
                                        .frame(width: 5, height: 5)
                                    Text(item.title)
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundColor(NGTheme.textPrimary.opacity(0.88))
                                        .lineLimit(1)
                                    Spacer()
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .allowsHitTesting(false)

                    // Optional Traffic Ticker Row
                    if monitor.trafficMonitoringEnabled && monitor.showHudTrafficStrip,
                       let ts = monitor.trafficSnapshot {
                        hairlineDivider
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundColor(ts.engineMode == .clashProxyOnly ? RiskLevel.safe.color : NGTheme.accent)
                                .allowsHitTesting(false)

                            Text("\(ts.engineMode.shortTag(lang)) \(ngFormatBytes(ts.sessionProxyTotalBytes))")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundColor(NGTheme.textPrimary.opacity(0.9))
                                .allowsHitTesting(false)

                            Text("↓\(ngFormatRate(ts.downloadRateBps))")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(NGTheme.textSecondary)
                                .lineLimit(1)
                                .allowsHitTesting(false)

                            Spacer(minLength: 2)

                            if let topApp = ts.apps.first {
                                Text(topApp.processName)
                                    .font(.system(size: 10))
                                    .foregroundColor(NGTheme.textMuted)
                                    .lineLimit(1)
                                    .frame(maxWidth: 86, alignment: .trailing)
                                    .allowsHitTesting(false)
                            }

                            Button(action: onOpenTraffic) {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(NGTheme.textSecondary)
                                    .frame(width: 24, height: 24)
                                    .background(Color.white.opacity(0.05))
                                    .clipShape(Circle())
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help(L("打开流量审计", "Open Traffic Audit"))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }

                    hairlineDivider

                    // Codex Safe Quit + Action Bar
                    VStack(spacing: 8) {
                        HStack(spacing: 6) {
                            let running = monitor.codexProcessCount > 0
                            Circle()
                                .fill(running ? RiskLevel.caution.color : RiskLevel.safe.color)
                                .frame(width: 5.5, height: 5.5)
                                .allowsHitTesting(false)
                            Text(monitor.codexQuitFeedback ?? (running
                                 ? L("Codex 运行中 (\(monitor.codexProcessCount))", "Codex active (\(monitor.codexProcessCount))")
                                 : L("Codex 已安全退出", "Codex exited")))
                                .font(.system(size: 10.5))
                                .foregroundColor(NGTheme.textSecondary)
                                .lineLimit(1)
                                .allowsHitTesting(false)

                            Spacer()

                            Button {
                                Task { await monitor.safeQuitCodex() }
                            } label: {
                                Text(monitor.isQuittingCodex
                                     ? L("退出中…", "Quitting…")
                                     : (running ? L("安全退出", "Safe Quit") : L("校验", "Verify")))
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(running ? RiskLevel.danger.color : NGTheme.textSecondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background((running ? RiskLevel.danger.color : Color.white).opacity(0.10))
                                    .clipShape(RoundedRectangle(cornerRadius: 5))
                            }
                            .buttonStyle(.plain)
                            .disabled(monitor.isQuittingCodex)
                            .help(L("仅手动触发：优雅退出 ChatGPT/Codex 及子进程", "Manual only: safely quit ChatGPT/Codex helpers"))
                        }

                        // Footer Actions
                        HStack(spacing: 6) {
                            ghostButton(
                                icon: "arrow.clockwise",
                                title: monitor.isChecking ? L("检测中", "Probing") : L("全量检测", "Full Check"),
                                accent: nil,
                                disabled: monitor.isChecking
                            ) {
                                Task { await monitor.checkNow(forceFull: true) }
                            }

                            ghostButton(icon: "lock", title: L("基准", "Pin"), accent: nil) {
                                monitor.lockCurrentIPAsBaseline()
                            }

                            ghostButton(icon: "sidebar.left", title: L("控制台", "Console"), accent: NGTheme.accent) {
                                onOpenConsole()
                            }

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
                                    .foregroundColor(NGTheme.textSecondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 4)
                                    .background(Color.white.opacity(0.05))
                                    .clipShape(RoundedRectangle(cornerRadius: 5))
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.16))
                } else {
                    HStack(spacing: 8) {
                        ProgressView().scaleEffect(0.65)
                        Text(L("正在探测网络环境…", "Probing network…"))
                            .font(.system(size: 11.5))
                            .foregroundColor(NGTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 110)
                    .allowsHitTesting(false)
                }
            }
        }
        .frame(width: 328)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(glassRim, lineWidth: 0.75)
                .allowsHitTesting(false)
        )
    }

    // MARK: - Subcomponents

    private var hairlineDivider: some View {
        Rectangle()
            .fill(NGTheme.hairline)
            .frame(height: 0.5)
    }

    private var verticalHairline: some View {
        Rectangle()
            .fill(NGTheme.hairline)
            .frame(width: 0.5)
    }

    private func subtleTag(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundColor(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(color.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private func metricCell(title: String, value: String, sub: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundColor(NGTheme.textMuted)
            Text(value)
                .font(.system(size: 13.5, weight: .semibold, design: .monospaced))
                .foregroundColor(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(sub)
                .font(.system(size: 9))
                .foregroundColor(NGTheme.textMuted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
    }

    private func hudIconButton(
        systemName: String,
        size: CGFloat,
        hitSize: CGFloat,
        foreground: Color = NGTheme.textSecondary,
        highlighted: Bool = false,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .semibold))
                .foregroundColor(foreground)
                .frame(width: hitSize, height: hitSize)
                .background(Color.white.opacity(highlighted ? 0.10 : 0.05))
                .clipShape(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func ghostButton(icon: String, title: String, accent: Color?, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .medium))
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
            }
            .foregroundColor(accent ?? NGTheme.textPrimary.opacity(0.85))
            .padding(.horizontal, 8)
            .padding(.vertical, 4.5)
            .background((accent ?? Color.white).opacity(accent != nil ? 0.12 : 0.07))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

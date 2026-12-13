import SwiftUI
import AppKit

struct ConsoleView: View {
    @ObservedObject var monitor: NetworkMonitor
    @Binding var isHudVisible: Bool
    @Binding var isHudExpanded: Bool
    var onResetHudPosition: () -> Void
    var onQuitApp: () -> Void

    private var L: L10n { monitor.l10n }
    private var lang: ResolvedLanguage { monitor.resolvedLanguage }

    private var riskColor: Color {
        monitor.snapshot?.riskLevel.color ?? .gray
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top Navigation Bar
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    PulsingDot(color: riskColor, active: monitor.isChecking)
                    Text(L("网络哨兵 · 控制台", "NetGuard Console"))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.white)
                }

                Spacer()

                Picker("", selection: $monitor.consoleSelectedTab) {
                    Text(L("实时监控", "Overview")).tag(0)
                    Text(L("流量审计", "Traffic")).tag(1)
                    Text(L("检测记录 (\(monitor.logs.count))", "Logs (\(monitor.logs.count))")).tag(2)
                    Text(L("偏好设置", "Preferences")).tag(3)
                }
                .pickerStyle(.segmented)
                .frame(width: 360)

                Spacer()

                Button {
                    Task { await monitor.checkNow(forceFull: true) }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                        Text(monitor.isChecking ? L("检测中...", "Checking...") : L("全量检测", "Full Check"))
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(Color.accentColor.opacity(0.85))
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .disabled(monitor.isChecking)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(Color.white.opacity(0.04))

            Divider().background(Color.white.opacity(0.1))

            // Main Content
            Group {
                if monitor.consoleSelectedTab == 0 {
                    overviewTab
                } else if monitor.consoleSelectedTab == 1 {
                    trafficTab
                } else if monitor.consoleSelectedTab == 2 {
                    logsTab
                } else {
                    settingsTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 740, minHeight: 560)
        .background(Color(red: 0.08, green: 0.09, blue: 0.11))
        .preferredColorScheme(.dark)
    }

    // MARK: - Tab 0: Overview

    private var overviewTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let snap = monitor.snapshot {
                    // Hero Row: Risk Gauge + IP Summary
                    HStack(spacing: 14) {
                        // Risk Score Gauge
                        VStack(spacing: 8) {
                            ZStack {
                                Circle()
                                    .stroke(Color.white.opacity(0.1), lineWidth: 9)
                                    .frame(width: 88, height: 88)
                                Circle()
                                    .trim(from: 0, to: CGFloat(snap.riskScore) / 100.0)
                                    .stroke(riskColor, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                                    .frame(width: 88, height: 88)
                                VStack(spacing: 1) {
                                    Text("\(snap.riskScore)")
                                        .font(.system(size: 24, weight: .heavy, design: .monospaced))
                                        .foregroundColor(riskColor)
                                    Text(snap.riskLevel.label(lang))
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(riskColor)
                                }
                            }
                            Text(L("危险度评分 (0-100)", "Risk Score (0–100)"))
                                .font(.system(size: 10))
                                .foregroundColor(.white.opacity(0.55))
                        }
                        .frame(width: 150)
                        .padding(.vertical, 14)
                        .background(Color.white.opacity(0.05))
                        .clipShape(RoundedRectangle(cornerRadius: 12))

                        // Exit IP & Routing Card
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                Text(snap.probeMode == .stealth
                                     ? L("实时出口 (静默巡检)", "Live Exit (Stealth)")
                                     : L("ChatGPT 实时出口 (全量)", "ChatGPT Live Exit (Full)"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(.white.opacity(0.6))
                                Spacer()
                                if snap.ipIntel.ok {
                                    tagPill(snap.ipIntel.category.badgeText(lang), color: snap.ipIntel.category.color)
                                }
                                if snap.chatgptTrace.ok {
                                    tagPill(
                                        snap.chatgptTrace.isIPv6 ? L("IPv6 高危", "IPv6 Risk") : L("固定 IPv4", "IPv4"),
                                        color: snap.chatgptTrace.isIPv6 ? RiskLevel.danger.color : RiskLevel.safe.color
                                    )
                                    tagPill("\(snap.chatgptTrace.loc) · \(snap.chatgptTrace.colo)", color: .cyan)
                                }
                            }

                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(snap.chatgptTrace.ok ? snap.chatgptTrace.ip : L("无法连接", "Unreachable"))
                                        .font(.system(size: 20, weight: .bold, design: .monospaced))
                                        .foregroundColor(snap.chatgptTrace.ok ? .white : RiskLevel.danger.color)
                                        .textSelection(.enabled)
                                    if snap.ipIntel.ok {
                                        Text("\(snap.ipIntel.shortOrgLabel(lang))\(snap.ipIntel.locationLabel.isEmpty ? "" : " · \(snap.ipIntel.locationLabel)")")
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundColor(snap.ipIntel.category.color.opacity(0.92))
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                Button {
                                    monitor.lockCurrentIPAsBaseline()
                                } label: {
                                    Label(L("设为安全基准", "Pin Baseline"), systemImage: "lock.fill")
                                        .font(.system(size: 11, weight: .medium))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(Color.white.opacity(0.1))
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                }
                                .buttonStyle(.plain)
                            }

                            if let clash = snap.clashInfo {
                                HStack(spacing: 6) {
                                    Image(systemName: clash.connected ? "bolt.horizontal.circle.fill" : "exclamationmark.triangle.fill")
                                        .font(.system(size: 11))
                                        .foregroundColor(clash.connected ? .purple : RiskLevel.caution.color)
                                    if clash.connected {
                                        Text(L("Clash 当前节点：", "Clash Active Node: "))
                                            .font(.system(size: 11))
                                            .foregroundColor(.white.opacity(0.6))
                                        Text(clash.shortNodeDisplay)
                                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                                            .foregroundColor(.white)
                                            .lineLimit(1)
                                        if !clash.nodeType.isEmpty {
                                            tagPill(clash.nodeType, color: .indigo)
                                        }
                                        tagPill(clash.modeBadge, color: .purple)
                                    } else {
                                        Text("Clash: \(clash.errorMessage ?? L("未连接", "Disconnected"))")
                                            .font(.system(size: 11))
                                            .foregroundColor(RiskLevel.caution.color)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(Color.purple.opacity(clash.connected ? 0.14 : 0.06))
                                .clipShape(RoundedRectangle(cornerRadius: 7))
                            }

                            Divider().background(Color.white.opacity(0.08))

                            HStack(spacing: 16) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(snap.probeMode == .stealth
                                         ? L("隐蔽静默模式状态", "Stealth Mode Status")
                                         : L("普通流量出口 (Cloudflare)", "General Exit (Cloudflare)"))
                                        .font(.system(size: 10))
                                        .foregroundColor(.white.opacity(0.5))
                                    Text(snap.probeMode == .stealth
                                         ? L("定时巡检零 OpenAI 触达（点右上角可全量检测）", "Zero OpenAI hits on background checks (click Full Check to probe)")
                                         : (snap.generalTrace.ok ? "\(snap.generalTrace.ip) (\(snap.generalTrace.loc))" : L("检测失败", "Probe failed")))
                                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                                        .foregroundColor(snap.probeMode == .stealth ? .cyan.opacity(0.9) : .white.opacity(0.88))
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(L("已锁定安全基准 IP", "Pinned Safe Baseline"))
                                        .font(.system(size: 10))
                                        .foregroundColor(.white.opacity(0.5))
                                    Text(monitor.baselineIP.isEmpty ? L("未设置", "Not set") : "\(monitor.baselineIP) (\(monitor.baselineLoc))")
                                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                                        .foregroundColor(snap.ipChangedFromBaseline ? RiskLevel.danger.color : RiskLevel.safe.color)
                                }
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity)
                        .background(Color.white.opacity(0.05))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }

                    // 4 Metrics Row
                    HStack(spacing: 10) {
                        statCard(
                            title: snap.probeMode == .stealth ? L("外网响应 (CF)", "Edge Latency (CF)") : L("ChatGPT 响应", "ChatGPT Latency"),
                            value: snap.chatgptTrace.ok ? ngFormatLatency(snap.chatgptTrace.ttfbSeconds) : L("超时", "Timeout"),
                            detail: snap.chatgptTrace.ok ? String(format: "TLS %.2fs · %@", snap.chatgptTrace.tlsSeconds, snap.chatgptTrace.httpVersion) : L("无法建连", "Connection failed"),
                            color: snap.chatgptTrace.ok ? ngLatencyColor(snap.chatgptTrace.ttfbSeconds) : RiskLevel.danger.color
                        )
                        statCard(
                            title: L("流式通道 WS", "Streaming WS"),
                            value: snap.probeMode == .stealth && snap.wsProbe.httpCode == 0 ? L("静默跳过", "Stealth") : (snap.wsProbe.ok ? ngFormatLatency(snap.wsProbe.ttfbSeconds) : L("异常", "Error")),
                            detail: snap.probeMode == .stealth && snap.wsProbe.httpCode == 0 ? L("手动全量检测时测试", "Probed on Full Check") : (snap.wsProbe.ok ? String(format: "TLS %.2fs · HTTP %d", snap.wsProbe.tlsSeconds, snap.wsProbe.httpCode) : "ws.chatgpt.com"),
                            color: snap.probeMode == .stealth && snap.wsProbe.httpCode == 0 ? .cyan : (snap.wsProbe.ok ? ngLatencyColor(snap.wsProbe.ttfbSeconds) : RiskLevel.danger.color)
                        )
                        statCard(
                            title: L("本地代理模式", "Local Proxy"),
                            value: snap.proxy.modeLabel(lang),
                            detail: snap.proxy.tunActive ? L("TUN 虚拟网卡已接管", "TUN virtual NIC active") : L("仅系统代理 / 直连", "System proxy / Direct"),
                            color: snap.proxy.tunActive ? RiskLevel.safe.color : (snap.proxy.httpEnabled ? RiskLevel.caution.color : RiskLevel.danger.color)
                        )
                        statCard(
                            title: L("OpenAI 官方服务", "OpenAI Status"),
                            value: snap.openaiStatus.indicator == "stealth" ? L("静默跳过", "Stealth") : (snap.openaiStatus.ok ? (snap.openaiStatus.indicator == "none" ? L("运行正常", "Operational") : L("服务波动", "Degraded")) : L("未获取", "Unknown")),
                            detail: snap.openaiStatus.description,
                            color: snap.openaiStatus.indicator == "stealth" ? .cyan : (snap.openaiStatus.ok ? (snap.openaiStatus.indicator == "none" ? RiskLevel.safe.color : RiskLevel.caution.color) : .gray)
                        )
                    }

                    // NEW: Deep Network Health & Consistency Card
                    deepDiagnosticsCard(snap)

                    // Codex Safe Quit Control Strip (STRICTLY MANUAL)
                    HStack(spacing: 12) {
                        let running = monitor.codexProcessCount > 0
                        ZStack {
                            Circle()
                                .fill((running ? RiskLevel.caution.color : RiskLevel.safe.color).opacity(0.18))
                                .frame(width: 34, height: 34)
                            Image(systemName: running ? "terminal.fill" : "checkmark.shield.fill")
                                .font(.system(size: 15))
                                .foregroundColor(running ? RiskLevel.caution.color : RiskLevel.safe.color)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(L("ChatGPT / Codex 进程状态", "ChatGPT / Codex Processes"))
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(.white)
                                tagPill(
                                    running
                                        ? L("运行中 · \(monitor.codexProcessCount) 个进程", "Running · \(monitor.codexProcessCount) proc")
                                        : L("已安全退出 · 0 进程", "Exited · 0 proc"),
                                    color: running ? RiskLevel.caution.color : RiskLevel.safe.color
                                )
                            }
                            Text(monitor.codexQuitFeedback ?? (running
                                 ? L("仅支持手动点击退出：切节点或关代理前可一键安全清理（警报绝不自动强杀）", "Manual only: safely quit helpers before switching nodes (alerts never auto-kill)")
                                 : L("后台已无任何 ChatGPT / Codex 进程，当前可放心切换或关闭代理", "Zero ChatGPT / Codex processes running — safe to switch proxy nodes")))
                                .font(.system(size: 11))
                                .foregroundColor(.white.opacity(0.65))
                                .lineLimit(1)
                        }

                        Spacer()

                        Button {
                            Task { await monitor.safeQuitCodex() }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: monitor.isQuittingCodex ? "hourglass" : "power")
                                Text(monitor.isQuittingCodex
                                     ? L("正在安全退出...", "Quitting...")
                                     : L("一键安全完全退出 Codex", "Safe Quit Codex"))
                            }
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 7)
                            .background(running ? RiskLevel.danger.color.opacity(0.85) : Color.white.opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                        .disabled(monitor.isQuittingCodex)
                    }
                    .padding(12)
                    .background(Color.white.opacity(0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                    // Latency Trend
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(L("延迟趋势 (最近 \(monitor.history.count) 次)", "Latency Trend (Last \(monitor.history.count) Probes)"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white.opacity(0.8))
                            Spacer()
                            let validMs = monitor.history.filter { $0.ok }.map { $0.ttfbMs }
                            if !validMs.isEmpty {
                                let avg = validMs.reduce(0, +) / Double(validMs.count)
                                let maxV = validMs.max() ?? 0
                                Text(String(format: L("均值 %.0f ms · 峰值 %.0f ms · 会话 IP 变动 %d 次", "Avg %.0f ms · Peak %.0f ms · %d IP swaps"), avg, maxV, snap.ipChangeCount))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.65))
                            }
                        }
                        LatencySparkline(samples: monitor.history, accentColor: riskColor)
                            .frame(height: 64)
                    }
                    .padding(14)
                    .background(Color.white.opacity(0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                    // Full Risk Diagnostics
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L("风险诊断明细", "Diagnostic Breakdown"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.white.opacity(0.8))

                        ForEach(snap.findings) { item in
                            HStack(alignment: .top, spacing: 10) {
                                tagPill(item.level.label(lang), color: item.level.color)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(.white)
                                    Text(item.detail)
                                        .font(.system(size: 11))
                                        .foregroundColor(.white.opacity(0.65))
                                }
                                Spacer()
                            }
                            .padding(10)
                            .background(Color.white.opacity(0.04))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    .padding(14)
                    .background(Color.white.opacity(0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                } else {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text(L("正在进行首次全链路网络探测...", "Running initial network diagnostics..."))
                            .foregroundColor(.white.opacity(0.7))
                    }
                    .frame(maxWidth: .infinity, minHeight: 300)
                }
            }
            .padding(18)
        }
    }

    // MARK: - Deep Diagnostics Card (Timing Breakdown + Timezone/DNS Consistency)

    private func deepDiagnosticsCard(_ snap: NetworkSnapshot) -> some View {
        let trace = snap.chatgptTrace
        let cons = snap.consistency
        let dnsMs = trace.dnsMs
        let tcpMs = trace.tcpMs
        let tlsMs = trace.tlsStageMs
        let waitMs = trace.serverWaitMs
        let total = max(dnsMs + tcpMs + tlsMs + waitMs, 1.0)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L("深度网络体检 · 耗时拆解与环境一致性", "Deep Diagnostics · Timing Breakdown & Consistency"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.85))
                Spacer()
                if trace.ok {
                    Text(String(format: "TTFB %.0f ms", trace.ttfbSeconds * 1000))
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(ngLatencyColor(trace.ttfbSeconds))
                }
            }

            if trace.ok {
                // Visual Segmented Timing Bar
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.cyan)
                            .frame(width: max(4, geo.size.width * CGFloat(dnsMs / total)))
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.blue)
                            .frame(width: max(4, geo.size.width * CGFloat(tcpMs / total)))
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.purple)
                            .frame(width: max(4, geo.size.width * CGFloat(tlsMs / total)))
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.green)
                            .frame(width: max(4, geo.size.width * CGFloat(waitMs / total)))
                    }
                }
                .frame(height: 8)

                HStack(spacing: 14) {
                    timingLegend(color: .cyan, label: "DNS", ms: dnsMs)
                    timingLegend(color: .blue, label: "TCP", ms: tcpMs)
                    timingLegend(color: .purple, label: "TLS", ms: tlsMs)
                    timingLegend(color: .green, label: L("首包等待", "Server Wait"), ms: waitMs)
                    Spacer()
                }
            }

            Divider().background(Color.white.opacity(0.08))

            // Consistency Row: Timezone + System DNS
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Image(systemName: "clock.badge.checkmark")
                            .font(.system(size: 11))
                            .foregroundColor(cons.isTimezoneMatched ? RiskLevel.safe.color : RiskLevel.caution.color)
                        Text(L("出口时区一致性", "Timezone Consistency"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.white.opacity(0.6))
                        if let diff = cons.timezoneOffsetDiffHours {
                            let absH = abs(diff)
                            tagPill(
                                absH <= 1.0 ? L("一致", "Match") : String(format: L("时差 %.0fh", "Δ %.0fh"), absH),
                                color: absH <= 1.0 ? RiskLevel.safe.color : RiskLevel.caution.color
                            )
                        }
                    }
                    Text("\(cons.localTimezone)  ↔  \(cons.exitTimezone.isEmpty ? "--" : cons.exitTimezone)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.white.opacity(0.85))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Divider().frame(height: 28).background(Color.white.opacity(0.1))

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        let dnsRisk = cons.dnsHealth.hasDomesticDNS && !snap.proxy.tunActive
                        Image(systemName: "network.badge.shield.half.filled")
                            .font(.system(size: 11))
                            .foregroundColor(dnsRisk ? RiskLevel.caution.color : RiskLevel.safe.color)
                        Text(L("系统 DNS 状态", "System DNS Health"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.white.opacity(0.6))
                        if cons.dnsHealth.isFakeIP {
                            tagPill("Fake-IP", color: RiskLevel.safe.color)
                        }
                    }
                    Text(cons.dnsHealth.statusLabel(lang, tunActive: snap.proxy.tunActive))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.white.opacity(0.85))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func timingLegend(color: Color, label: String, ms: Double) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(String(format: "%@ %.0fms", label, ms))
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.white.opacity(0.75))
        }
    }

    // MARK: - Tab 1: Proxy Traffic Audit (v1.3)

    private var trafficTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let ts = monitor.trafficSnapshot {
                    let isClash = (ts.engineMode == .clashProxyOnly)

                    // Top 3 Summary Cards
                    HStack(spacing: 12) {
                        statCard(
                            title: isClash
                                ? L("本次会话梯子总消耗", "Session Proxy Traffic")
                                : L("本次会话系统增量", "Session System Delta"),
                            value: ngFormatBytes(ts.sessionProxyTotalBytes),
                            detail: "↓ \(ngFormatBytes(ts.sessionProxyDownloadBytes)) · ↑ \(ngFormatBytes(ts.sessionProxyUploadBytes))",
                            color: isClash ? RiskLevel.safe.color : .cyan
                        )
                        statCard(
                            title: L("当前实时速率", "Live Throughput"),
                            value: "↓ \(ngFormatRate(ts.downloadRateBps))",
                            detail: "↑ \(ngFormatRate(ts.uploadRateBps)) · \(ts.activeProxyConnections) \(L("活跃连接", "active"))",
                            color: .cyan
                        )
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L("流量审计引擎", "Audit Engine"))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.white.opacity(0.55))
                            HStack(spacing: 6) {
                                Text(ts.engineMode.label(lang))
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(isClash ? RiskLevel.safe.color : RiskLevel.caution.color)
                                    .lineLimit(1)
                                Spacer()
                            }
                            if isClash {
                                Text(L("已剔除 DIRECT 直连：\(ngFormatBytes(ts.sessionDirectBytes))", "Excluded DIRECT: \(ngFormatBytes(ts.sessionDirectBytes))"))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.6))
                                    .lineLimit(1)
                            } else {
                                Button {
                                    monitor.consoleSelectedTab = 3
                                } label: {
                                    Text(L("开启 Clash 精算 →", "Enable Clash Precision →"))
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundColor(.purple)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white.opacity(0.05))
                        .clipShape(RoundedRectangle(cornerRadius: 11))
                    }

                    // Mode Notice or Copied Rule Toast + Controls
                    HStack(spacing: 10) {
                        if let fb = monitor.trafficCopiedFeedback {
                            HStack(spacing: 5) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundColor(RiskLevel.safe.color)
                                Text(fb)
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.92))
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(RiskLevel.safe.color.opacity(0.16))
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                        } else if let note = ts.note {
                            HStack(spacing: 5) {
                                Image(systemName: "info.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundColor(RiskLevel.caution.color)
                                Text(note)
                                    .font(.system(size: 11))
                                    .foregroundColor(.white.opacity(0.7))
                                    .lineLimit(2)
                            }
                        } else {
                            HStack(spacing: 5) {
                                Image(systemName: "checkmark.shield.fill")
                                    .font(.system(size: 11))
                                    .foregroundColor(RiskLevel.safe.color)
                                Text(L("仅统计经过代理节点的流量，点击应用可展开具体域名并一键复制 DIRECT 排除规则。", "Counting proxy-node bytes only. Expand an app to inspect domains or copy a DIRECT rule."))
                                    .font(.system(size: 11))
                                    .foregroundColor(.white.opacity(0.65))
                                    .lineLimit(1)
                            }
                        }

                        Spacer()

                        Button {
                            Task { await monitor.sampleTrafficNow() }
                        } label: {
                            Label(L("刷新", "Refresh"), systemImage: "arrow.clockwise")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(monitor.isSamplingTraffic)

                        Button {
                            monitor.resetTrafficSession()
                        } label: {
                            Label(L("重置统计", "Reset"), systemImage: "trash")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    // Per-App Traffic Leaderboard
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(isClash
                                 ? L("应用梯子流量消耗排行 (Top \(ts.apps.count))", "Top Proxy Consumers (\(ts.apps.count) Apps)")
                                 : L("应用系统流量增量排行 (Top \(ts.apps.count))", "Top System Traffic Deltas (\(ts.apps.count) Apps)"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white.opacity(0.82))
                            Spacer()
                            if monitor.trafficAlertThresholdMB > 0 {
                                Text(L("单应用超额提醒阈值：\(monitor.trafficAlertThresholdMB) MB", "Alert threshold: \(monitor.trafficAlertThresholdMB) MB/app"))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.5))
                            }
                        }

                        if ts.apps.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "waveform.path.ecg")
                                    .font(.system(size: 24))
                                    .foregroundColor(.white.opacity(0.35))
                                Text(L("暂无应用流量记录，请稍候片刻或点击右上角刷新", "No active traffic deltas yet — wait a moment or click Refresh"))
                                    .font(.system(size: 12))
                                    .foregroundColor(.white.opacity(0.55))
                            }
                            .frame(maxWidth: .infinity, minHeight: 160)
                        } else {
                            let maxBytes = max(Double(ts.apps.first?.totalBytes ?? 1), 1.0)
                            let thresholdBytes = Int64(monitor.trafficAlertThresholdMB) * 1024 * 1024

                            ForEach(Array(ts.apps.enumerated()), id: \.element.id) { idx, app in
                                let overLimit = monitor.trafficAlertThresholdMB > 0 && app.totalBytes >= thresholdBytes
                                let isExpandedRow = (monitor.expandedTrafficAppID == app.id)
                                let ratio = min(1.0, Double(app.totalBytes) / maxBytes)

                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 10) {
                                        Text("#\(idx + 1)")
                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                            .foregroundColor(idx < 3 ? RiskLevel.caution.color : .white.opacity(0.45))
                                            .frame(width: 24, alignment: .leading)

                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 6) {
                                                Text(app.processName)
                                                    .font(.system(size: 12, weight: .bold))
                                                    .foregroundColor(overLimit ? RiskLevel.danger.color : .white)
                                                    .lineLimit(1)
                                                if overLimit {
                                                    tagPill(L("超额", "High"), color: RiskLevel.danger.color)
                                                }
                                                if app.activeConnections > 0 {
                                                    Text("\(app.activeConnections) \(L("连接", "conn"))")
                                                        .font(.system(size: 9, design: .monospaced))
                                                        .foregroundColor(.white.opacity(0.48))
                                                }
                                                if !app.topRule.isEmpty {
                                                    Text(app.topRule)
                                                        .font(.system(size: 9, design: .monospaced))
                                                        .foregroundColor(.purple.opacity(0.85))
                                                        .lineLimit(1)
                                                }
                                            }
                                            GeometryReader { g in
                                                ZStack(alignment: .leading) {
                                                    RoundedRectangle(cornerRadius: 2.5)
                                                        .fill(Color.white.opacity(0.08))
                                                    RoundedRectangle(cornerRadius: 2.5)
                                                        .fill(overLimit ? RiskLevel.danger.color : (isClash ? RiskLevel.safe.color : Color.cyan))
                                                        .frame(width: max(4, g.size.width * CGFloat(ratio)))
                                                }
                                            }
                                            .frame(height: 5)
                                        }

                                        Spacer(minLength: 6)

                                        VStack(alignment: .trailing, spacing: 1) {
                                            Text(ngFormatBytes(app.totalBytes))
                                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                                .foregroundColor(overLimit ? RiskLevel.danger.color : .white)
                                            Text(app.totalRateBps > 0 ? "↓\(ngFormatRate(app.downloadRateBps))" : "↑\(ngFormatBytes(app.uploadBytes))")
                                                .font(.system(size: 9, design: .monospaced))
                                                .foregroundColor(.cyan.opacity(0.8))
                                        }
                                        .frame(width: 82, alignment: .trailing)

                                        if !app.topDomains.isEmpty {
                                            Button {
                                                monitor.expandedTrafficAppID = isExpandedRow ? nil : app.id
                                            } label: {
                                                HStack(spacing: 3) {
                                                    Text(L("域名(\(app.topDomains.count))", "Hosts(\(app.topDomains.count))"))
                                                    Image(systemName: isExpandedRow ? "chevron.up" : "chevron.down")
                                                }
                                                .font(.system(size: 10, weight: .medium))
                                                .foregroundColor(.white.opacity(0.8))
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 4)
                                                .background(Color.white.opacity(0.09))
                                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                            }
                                            .buttonStyle(.plain)
                                        }

                                        Button {
                                            monitor.copyDirectProcessRule(app.processName)
                                        } label: {
                                            HStack(spacing: 3) {
                                                Image(systemName: "doc.on.doc")
                                                Text(L("直连规则", "DIRECT"))
                                            }
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundColor(.cyan)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 4)
                                            .background(Color.cyan.opacity(0.14))
                                            .clipShape(RoundedRectangle(cornerRadius: 6))
                                        }
                                        .buttonStyle(.plain)
                                        .help(L("复制 Clash PROCESS-NAME DIRECT 规则到剪贴板", "Copy Clash PROCESS-NAME DIRECT rule"))
                                    }

                                    // Expanded Domain Breakdown (Clash Mode)
                                    if isExpandedRow && !app.topDomains.isEmpty {
                                        VStack(alignment: .leading, spacing: 4) {
                                            ForEach(app.topDomains) { dom in
                                                HStack(spacing: 8) {
                                                    Text(dom.host)
                                                        .font(.system(size: 11, design: .monospaced))
                                                        .foregroundColor(.white.opacity(0.88))
                                                        .lineLimit(1)
                                                    if !dom.lastRule.isEmpty {
                                                        tagPill(dom.lastRule, color: .purple)
                                                    }
                                                    if !dom.lastChain.isEmpty {
                                                        Text(dom.lastChain)
                                                            .font(.system(size: 9, design: .monospaced))
                                                            .foregroundColor(.white.opacity(0.5))
                                                            .lineLimit(1)
                                                    }
                                                    Spacer()
                                                    Text(ngFormatBytes(dom.totalBytes))
                                                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                                        .foregroundColor(.white.opacity(0.8))
                                                    Button {
                                                        monitor.copyDirectDomainRule(dom.host)
                                                    } label: {
                                                        Text(L("复制域名直连", "Copy Host"))
                                                            .font(.system(size: 9, weight: .semibold))
                                                            .foregroundColor(.cyan)
                                                            .padding(.horizontal, 6)
                                                            .padding(.vertical, 2)
                                                            .background(Color.cyan.opacity(0.14))
                                                            .clipShape(RoundedRectangle(cornerRadius: 5))
                                                    }
                                                    .buttonStyle(.plain)
                                                }
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 4)
                                                .background(Color.black.opacity(0.22))
                                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                            }
                                        }
                                        .padding(.leading, 30)
                                    }
                                }
                                .padding(10)
                                .background(Color.white.opacity(0.04))
                                .clipShape(RoundedRectangle(cornerRadius: 9))
                            }
                        }
                    }
                    .padding(14)
                    .background(Color.white.opacity(0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                } else {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text(L("正在初始化流量审计引擎...", "Initializing traffic audit engine..."))
                            .foregroundColor(.white.opacity(0.7))
                    }
                    .frame(maxWidth: .infinity, minHeight: 300)
                }
            }
            .padding(18)
        }
    }

    // MARK: - Tab 2: Probe Logs

    private var logsTab: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L("实时探测记录 (保留最近 60 条)", "Live Probe Logs (Latest 60 Entries)"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.75))
                Spacer()
                Button(L("清空记录", "Clear Logs")) {
                    monitor.clearLogs()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)

            Divider().background(Color.white.opacity(0.08))

            // Table Header
            HStack(spacing: 8) {
                Text(L("时间", "Time")).frame(width: 60, alignment: .leading)
                Text(L("模式", "Mode")).frame(width: 44, alignment: .leading)
                Text(L("风险", "Risk")).frame(width: 72, alignment: .leading)
                Text(L("出口 IP", "Exit IP")).frame(width: 128, alignment: .leading)
                Text(L("属性", "Type")).frame(width: 72, alignment: .leading)
                Text(L("延迟", "TTFB")).frame(width: 58, alignment: .trailing)
                Text(L("诊断摘要", "Summary")).frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(.white.opacity(0.55))
            .padding(.horizontal, 18)
            .padding(.vertical, 7)
            .background(Color.white.opacity(0.03))

            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(monitor.logs) { row in
                        HStack(spacing: 8) {
                            Text(timeFormatter.string(from: row.timestamp))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.white.opacity(0.65))
                                .frame(width: 60, alignment: .leading)

                            Text(row.probeMode.shortLabel(lang))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(row.probeMode == .stealth ? .cyan : .white.opacity(0.7))
                                .frame(width: 44, alignment: .leading)

                            Text("\(row.riskLevel.label(lang)) \(row.riskScore)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundColor(row.riskLevel.color)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(row.riskLevel.color.opacity(0.15))
                                .clipShape(Capsule())
                                .frame(width: 72, alignment: .leading)

                            Text("\(ngShortIP(row.ip)) (\(row.loc))")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(row.isIPv6 ? RiskLevel.danger.color : .white.opacity(0.9))
                                .lineLimit(1)
                                .frame(width: 128, alignment: .leading)

                            Text(row.ipCategory.badgeText(lang))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(row.ipCategory.color)
                                .frame(width: 72, alignment: .leading)

                            Text(row.ok ? String(format: "%.0fms", row.chatgptTtfbMs) : L("超时", "Timeout"))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(row.ok ? ngLatencyColor(row.chatgptTtfbMs / 1000.0) : RiskLevel.danger.color)
                                .frame(width: 58, alignment: .trailing)

                            Text(row.summary)
                                .font(.system(size: 11))
                                .foregroundColor(.white.opacity(0.78))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 7)
                        .background(Color.white.opacity(0.02))
                    }
                }
            }
        }
    }

    // MARK: - Tab 2: Settings

    private var settingsTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Language & Startup & Alerts
                settingsSection(title: L("语言、启动与原生通知", "Language, Startup & Native Notifications")) {
                    HStack {
                        Text(L("界面语言 / Interface Language", "Interface Language / 界面语言"))
                            .font(.system(size: 13))
                        Spacer()
                        Picker("", selection: $monitor.language) {
                            ForEach(AppLanguage.allCases) { opt in
                                Text(opt.pickerTitle(lang)).tag(opt)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 240)
                    }

                    Divider().background(Color.white.opacity(0.08))

                    Toggle(L("开机自动启动「网络哨兵」(macOS LaunchAgent)", "Launch NetGuard at login (macOS LaunchAgent)"), isOn: $monitor.launchAtLogin)
                        .font(.system(size: 13))
                    Text(L("开启后会写入 ~/Library/LaunchAgents/com.netguard.monitor.plist，下次重启 Mac 自动拉起。", "Writes ~/Library/LaunchAgents/com.netguard.monitor.plist to start automatically on login."))
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.5))

                    Divider().background(Color.white.opacity(0.08))

                    Toggle(L("启用 macOS 原生系统通知（高危预警 / IP 漂移 / 降级机房）", "Enable macOS Native Notifications (High Risk / IP Drift / Downgrade)"), isOn: $monitor.enableSystemNotifications)
                        .font(.system(size: 13))
                    Text(L("安全声明：系统通知仅作提醒，绝不会因警报自动关闭你的 Codex / ChatGPT 或任何系统进程。", "Safety guarantee: alerts only notify you and will NEVER auto-terminate Codex, ChatGPT, or any system process."))
                        .font(.system(size: 11))
                        .foregroundColor(.cyan.opacity(0.8))

                    Toggle(L("高危或出口 IP 变动时播放提示音", "Play alert sound on High Risk or exit IP change"), isOn: $monitor.alertSoundOnDanger)
                        .font(.system(size: 13))
                }

                // Clash / Mihomo Proxy Ecosystem Integration
                settingsSection(title: L("代理生态联动 (Clash / Mihomo · 只读)", "Proxy Ecosystem (Clash / Mihomo · Read-Only)")) {
                    Toggle(L("启用 Clash / Mihomo 节点名称与模式联动", "Enable Clash / Mihomo Active Node & Mode Display"), isOn: $monitor.clashEnabled)
                        .font(.system(size: 13))

                    HStack(spacing: 8) {
                        Text(L("控制器地址", "Controller"))
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.75))
                            .frame(width: 72, alignment: .leading)
                        TextField("http://127.0.0.1:9097", text: $monitor.clashEndpoint)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                        Button {
                            Task { await monitor.autoDetectClashController() }
                        } label: {
                            Text(monitor.isDetectingClash ? L("扫描中...", "Scanning...") : L("自动探测", "Auto-Detect"))
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .controlSize(.small)
                        .disabled(monitor.isDetectingClash)
                    }

                    HStack(spacing: 8) {
                        Text("Secret")
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.75))
                            .frame(width: 72, alignment: .leading)
                        SecureField(L("留空则无鉴权 (可选)", "Optional Bearer secret"), text: $monitor.clashSecret)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                    }

                    if let fb = monitor.clashDetectFeedback {
                        Text(fb)
                            .font(.system(size: 11))
                            .foregroundColor(.cyan)
                    } else {
                        Text(L("支持 HTTP 地址（如 http://127.0.0.1:9097）或 Unix Socket（unix:///path/verge-mihomo.sock），仅只读查询当前命中节点与 Rule/Global 模式。", "Supports HTTP (e.g. http://127.0.0.1:9097) or Unix socket (unix:///.../verge-mihomo.sock). Strictly read-only."))
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.5))
                    }
                }

                // Traffic Audit & Quota Alert Settings (v1.3)
                settingsSection(title: L("流量审计与超额提醒", "Traffic Audit & Quota Alerts")) {
                    Toggle(L("启用后台流量监测（Clash 代理精算 / nettop 兜底）", "Enable background traffic audit (Clash proxy-only / nettop fallback)"), isOn: $monitor.trafficMonitoringEnabled)
                        .font(.system(size: 13))

                    Toggle(L("在悬浮窗底部显示实时速率与已用流量条", "Show live throughput & usage strip on Floating HUD"), isOn: $monitor.showHudTrafficStrip)
                        .font(.system(size: 13))

                    HStack {
                        Text(L("单应用会话耗流提醒阈值", "Per-App High-Usage Alert"))
                            .font(.system(size: 13))
                        Spacer()
                        let thresholds: [(String, Int)] = [
                            (L("关闭", "Off"), 0),
                            ("50 MB", 50),
                            ("100 MB", 100),
                            ("300 MB", 300),
                            ("500 MB", 500)
                        ]
                        HStack(spacing: 6) {
                            ForEach(thresholds, id: \.1) { item in
                                let selected = monitor.trafficAlertThresholdMB == item.1
                                Button {
                                    monitor.trafficAlertThresholdMB = item.1
                                } label: {
                                    Text(item.0)
                                        .font(.system(size: 11, weight: selected ? .bold : .medium))
                                        .foregroundColor(selected ? .white : .white.opacity(0.75))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(selected ? Color.accentColor.opacity(0.85) : Color.white.opacity(0.08))
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Text(L("达到阈值仅推送一次原生系统通知，帮助你及时用 DIRECT 规则止损，绝不自动终止任何进程。", "Sends a single native notification when crossed so you can add a DIRECT rule — never auto-kills processes."))
                        .font(.system(size: 11))
                        .foregroundColor(.cyan.opacity(0.8))
                }

                // Floating HUD settings
                settingsSection(title: L("桌面悬浮组件", "Desktop Floating HUD")) {
                    Toggle(L("显示桌面悬浮窗", "Show floating HUD"), isOn: $isHudVisible)
                        .font(.system(size: 13))

                    Toggle(L("悬浮窗始终置顶在所有窗口上方", "Keep HUD always on top"), isOn: $monitor.hudAlwaysOnTop)
                        .font(.system(size: 13))

                    HStack {
                        Text(L("悬浮窗形态", "HUD Style"))
                            .font(.system(size: 13))
                        Spacer()
                        Picker("", selection: $isHudExpanded) {
                            Text(L("极简胶囊", "Compact Pill")).tag(false)
                            Text(L("完整卡片", "Expanded Card")).tag(true)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 210)
                    }

                    HStack {
                        Text(String(format: L("悬浮窗不透明度 (%.0f%%)", "HUD Opacity (%.0f%%)"), monitor.hudOpacity * 100))
                            .font(.system(size: 13))
                        Spacer()
                        Slider(value: $monitor.hudOpacity, in: 0.5...1.0, step: 0.05)
                            .frame(width: 180)
                    }

                    HStack {
                        Text(L("按住悬浮窗任意非按钮区域即可拖动，位置自动记忆。", "Drag any empty area on the HUD to move it; position is saved automatically."))
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.55))
                        Spacer()
                        Button(L("重置到右上角", "Reset Position"), action: onResetHudPosition)
                            .controlSize(.small)
                    }
                }

                // Probe & Baseline settings
                settingsSection(title: L("隐蔽巡检、检测频率与安全基准 IP", "Stealth Mode, Polling Interval & Baseline IP")) {
                    Toggle(L("隐蔽静默巡检模式（定时检测不触达 OpenAI 域名）", "Stealth Mode (zero OpenAI hits on scheduled checks)"), isOn: $monitor.stealthMode)
                        .font(.system(size: 13))
                    Text(L("开启后，后台定时巡检只查本机代理/TUN、Cloudflare 出口 IP 与 ASN 家宽属性，完全不请求 chatgpt.com / ws.chatgpt.com；点击「全量检测」时才做全链路探测。", "When enabled, scheduled checks only probe local proxy/TUN, Cloudflare edge, and cached ASN intel — zero hits to OpenAI. Use Full Check anytime for end-to-end tests."))
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.5))

                    Divider().background(Color.white.opacity(0.08))

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(L("自动检测间隔", "Auto-Check Interval"))
                                .font(.system(size: 13))
                            Spacer()
                            Text(monitor.refreshInterval > 0
                                 ? L("当前：每 \(ngFormatInterval(monitor.refreshInterval, lang: lang))", "Current: Every \(ngFormatInterval(monitor.refreshInterval, lang: lang))")
                                 : L("当前：仅手动检测", "Current: Manual Only"))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.cyan)
                        }

                        let intervalOptions: [(String, Int)] = [
                            (L("10 秒", "10s"), 10), (L("15 秒", "15s"), 15), (L("30 秒", "30s"), 30), (L("1 分钟", "1m"), 60),
                            (L("5 分钟", "5m"), 300), (L("10 分钟", "10m"), 600), (L("30 分钟", "30m"), 1800), (L("仅手动", "Manual"), 0)
                        ]
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                            ForEach(intervalOptions, id: \.1) { item in
                                let selected = monitor.refreshInterval == item.1
                                Button {
                                    monitor.refreshInterval = item.1
                                } label: {
                                    Text(item.0)
                                        .font(.system(size: 12, weight: selected ? .bold : .medium))
                                        .foregroundColor(selected ? .white : .white.opacity(0.75))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                        .background(selected ? Color.accentColor.opacity(0.85) : Color.white.opacity(0.08))
                                        .clipShape(RoundedRectangle(cornerRadius: 7))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 7)
                                                .strokeBorder(selected ? Color.white.opacity(0.35) : Color.clear, lineWidth: 0.8)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Divider().background(Color.white.opacity(0.08))

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("当前安全基准 IP", "Pinned Safe Baseline IP"))
                                .font(.system(size: 13))
                            Text(monitor.baselineIP.isEmpty
                                 ? L("尚未锁定（首次正常 IPv4 会自动设为基准）", "Not pinned yet (first clean IPv4 is auto-pinned)")
                                 : "\(monitor.baselineIP) (\(monitor.baselineLoc))")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(.cyan)
                        }
                        Spacer()
                        Button(L("锁定当前 IP", "Pin Current")) { monitor.lockCurrentIPAsBaseline() }
                            .controlSize(.small)
                        Button(L("清除基准", "Clear")) { monitor.clearBaseline() }
                            .controlSize(.small)
                    }
                }

                // Software Update & About
                settingsSection(title: L("版本与一键检查更新", "Version & Software Updates")) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("NetGuard · v\(NetworkMonitor.appVersion)")
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .foregroundColor(.white)
                            updateStatusLabel
                        }
                        Spacer()

                        if case .updateAvailable = monitor.updateState {
                            Button {
                                monitor.openReleaseDownloadPage()
                            } label: {
                                Label(L("前往下载 .dmg", "Download .dmg"), systemImage: "arrow.down.circle.fill")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(RiskLevel.safe.color.opacity(0.85))
                                    .clipShape(RoundedRectangle(cornerRadius: 7))
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            Task { await monitor.checkForUpdates() }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                Text(monitor.updateState == .checking
                                     ? L("检查中...", "Checking...")
                                     : L("一键检查更新", "Check for Updates"))
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(.plain)
                        .disabled(monitor.updateState == .checking)
                    }
                }

                HStack {
                    Spacer()
                    Button(role: .destructive, action: onQuitApp) {
                        Text(L("彻底退出 网络哨兵", "Quit NetGuard"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(RiskLevel.danger.color)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(RiskLevel.danger.color.opacity(0.15))
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(18)
        }
    }

    @ViewBuilder
    private var updateStatusLabel: some View {
        switch monitor.updateState {
        case .idle:
            Text(L("点击右侧按钮从 GitHub Releases 检查最新版", "Check GitHub Releases for the latest macOS Universal build"))
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.55))
        case .checking:
            Text(L("正在连接 GitHub Releases API...", "Contacting GitHub Releases API..."))
                .font(.system(size: 11))
                .foregroundColor(.cyan)
        case .upToDate(let current):
            Text(L("✓ 当前已是最新版本 (v\(current))", "✓ You are up to date (v\(current))"))
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(RiskLevel.safe.color)
        case .updateAvailable(let latest, _):
            Text(L("🎉 发现新版本 \(latest)，可点击前往下载", "🎉 New release \(latest) is available"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(RiskLevel.caution.color)
        case .failed(let msg):
            Text(msg)
                .font(.system(size: 11))
                .foregroundColor(RiskLevel.danger.color)
        }
    }

    // MARK: - Helpers

    private func settingsSection<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.white.opacity(0.7))
            VStack(alignment: .leading, spacing: 10) {
                content()
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    private func statCard(title: String, value: String, detail: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.white.opacity(0.55))
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .monospaced))
                .foregroundColor(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(detail)
                .font(.system(size: 10))
                .foregroundColor(.white.opacity(0.5))
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 11))
    }

    private func tagPill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundColor(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.18))
            .clipShape(Capsule())
    }

    private var timeFormatter: DateFormatter {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }
}

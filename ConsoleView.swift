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
        monitor.snapshot?.riskLevel.color ?? NGTheme.textMuted
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle()
                .fill(NGTheme.hairline)
                .frame(width: 0.5)
            mainContent
        }
        .frame(minWidth: 820, minHeight: 580)
        .background(NGTheme.canvasBg)
        .preferredColorScheme(.dark)
    }

    // MARK: - Left Sidebar (Linear / OrbStack / macOS Sequoia Aesthetic)

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            // App Brand Header
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [RiskLevel.safe.color.opacity(0.22), NGTheme.accent.opacity(0.14)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 26, height: 26)
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
                        )
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(RiskLevel.safe.color)
                }

                VStack(alignment: .leading, spacing: 0) {
                    Text(L("网络哨兵", "NetGuard"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(NGTheme.textPrimary)
                    Text("v\(NetworkMonitor.appVersion)")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundColor(NGTheme.textMuted)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 18)
            .padding(.bottom, 18)

            // Navigation List
            VStack(spacing: 3) {
                navItem(index: 0, icon: "waveform.path.ecg", title: L("实时监控", "Overview"), badge: nil)
                navItem(index: 1, icon: "arrow.up.arrow.down.circle", title: L("流量审计", "Traffic Audit"), badge: nil)
                navItem(index: 2, icon: "list.bullet.rectangle", title: L("检测记录", "Probe Logs"), badge: monitor.logs.isEmpty ? nil : "\(monitor.logs.count)")
                navItem(index: 3, icon: "gearshape", title: L("偏好设置", "Preferences"), badge: nil)
            }
            .padding(.horizontal, 10)

            Spacer()

            // Live Mini Status Footer inside Sidebar
            VStack(alignment: .leading, spacing: 8) {
                if let snap = monitor.snapshot {
                    HStack(spacing: 6) {
                        PulsingDot(color: riskColor, active: monitor.isChecking)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(snap.riskLevel.label(lang)) · \(snap.riskScore)")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundColor(riskColor)
                            Text(snap.chatgptTrace.ok ? "\(snap.chatgptTrace.loc) · \(ngFormatLatency(snap.chatgptTrace.ttfbSeconds))" : L("离线", "Offline"))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(NGTheme.textMuted)
                        }
                        Spacer()
                    }
                    .padding(9)
                    .background(NGTheme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(NGTheme.hairline, lineWidth: 0.5)
                    )
                }

                Button {
                    Task { await monitor.checkNow(forceFull: true) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(monitor.isChecking ? L("正在探测…", "Probing…") : L("立即全量检测", "Run Full Check"))
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundColor(NGTheme.textPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(Color.white.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
                    )
                }
                .buttonStyle(.plain)
                .disabled(monitor.isChecking)
            }
            .padding(12)
        }
        .frame(width: 178)
        .background(NGTheme.sidebarBg)
    }

    private func navItem(index: Int, icon: String, title: String, badge: String?) -> some View {
        let selected = monitor.consoleSelectedTab == index
        return Button {
            monitor.consoleSelectedTab = index
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .foregroundColor(selected ? NGTheme.textPrimary : NGTheme.textSecondary)
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                    .foregroundColor(selected ? NGTheme.textPrimary : NGTheme.textSecondary)
                Spacer()
                if let b = badge {
                    Text(b)
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundColor(NGTheme.textMuted)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.white.opacity(0.06))
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(selected ? Color.white.opacity(0.085) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Right Content Pane

    private var mainContent: some View {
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

    // MARK: - Tab 0: Overview (Airy, High-Contrast, Hairline KPI Strip)

    private var overviewTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let snap = monitor.snapshot {
                    // Unified Hero Panel (IP + Metadata + Minimalist Thin Ring Gauge)
                    VStack(spacing: 0) {
                        HStack(alignment: .center, spacing: 18) {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 7) {
                                    Text(snap.probeMode == .stealth
                                         ? L("实时出口 · 静默巡检", "LIVE EXIT · STEALTH")
                                         : L("ChatGPT 实时出口 · 全量", "CHATGPT LIVE EXIT · FULL"))
                                        .font(.system(size: 10, weight: .semibold))
                                        .tracking(0.5)
                                        .foregroundColor(NGTheme.textMuted)

                                    if snap.ipIntel.ok {
                                        softPill(snap.ipIntel.category.badgeText(lang), color: snap.ipIntel.category.color)
                                    }
                                    if snap.chatgptTrace.ok {
                                        softPill(
                                            snap.chatgptTrace.isIPv6 ? "IPv6" : "IPv4",
                                            color: snap.chatgptTrace.isIPv6 ? RiskLevel.danger.color : RiskLevel.safe.color
                                        )
                                        softPill("\(snap.chatgptTrace.loc) · \(snap.chatgptTrace.colo)", color: NGTheme.accent)
                                    }
                                }

                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Text(snap.chatgptTrace.ok ? snap.chatgptTrace.ip : L("无法连接", "Unreachable"))
                                        .font(.system(size: 24, weight: .semibold, design: .monospaced))
                                        .foregroundColor(snap.chatgptTrace.ok ? NGTheme.textPrimary : RiskLevel.danger.color)
                                        .textSelection(.enabled)

                                    Button {
                                        monitor.lockCurrentIPAsBaseline()
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: "lock")
                                                .font(.system(size: 9.5))
                                            Text(L("设为基准", "Pin Baseline"))
                                                .font(.system(size: 10.5, weight: .medium))
                                        }
                                        .foregroundColor(NGTheme.textSecondary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3.5)
                                        .background(Color.white.opacity(0.06))
                                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }

                                if snap.ipIntel.ok {
                                    Text("\(snap.ipIntel.shortOrgLabel(lang))\(snap.ipIntel.locationLabel.isEmpty ? "" : "  ·  \(snap.ipIntel.locationLabel)")")
                                        .font(.system(size: 11.5))
                                        .foregroundColor(NGTheme.textSecondary)
                                        .lineLimit(1)
                                }

                                // Subtle Inline Clash & Baseline Strip
                                HStack(spacing: 12) {
                                    if let clash = snap.clashInfo, clash.connected {
                                        HStack(spacing: 5) {
                                            Image(systemName: "bolt.fill")
                                                .font(.system(size: 9.5))
                                                .foregroundColor(NGTheme.purple)
                                            Text(clash.shortNodeDisplay)
                                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                                .foregroundColor(NGTheme.textPrimary.opacity(0.9))
                                            if !clash.nodeType.isEmpty {
                                                softPill(clash.nodeType, color: NGTheme.indigo)
                                            }
                                            softPill(clash.modeBadge, color: NGTheme.purple)
                                        }
                                    } else {
                                        Text(snap.probeMode == .stealth
                                             ? L("后台定时巡检零 OpenAI 触达", "Zero OpenAI hits on background polls")
                                             : (snap.generalTrace.ok ? L("普通出口 \(snap.generalTrace.ip) (\(snap.generalTrace.loc))", "General \(snap.generalTrace.ip) (\(snap.generalTrace.loc))") : L("普通出口异常", "General probe failed")))
                                            .font(.system(size: 11))
                                            .foregroundColor(NGTheme.textMuted)
                                    }

                                    Spacer(minLength: 4)

                                    if !monitor.baselineIP.isEmpty {
                                        Text(L("基准 ", "Pinned ") + monitor.baselineIP)
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundColor(snap.ipChangedFromBaseline ? RiskLevel.danger.color : NGTheme.textMuted)
                                    }
                                }
                                .padding(.top, 2)
                            }

                            Spacer(minLength: 8)

                            // Minimalist Thin-Arc Risk Score Ring
                            ZStack {
                                Circle()
                                    .stroke(Color.white.opacity(0.08), lineWidth: 5)
                                    .frame(width: 78, height: 78)
                                Circle()
                                    .trim(from: 0, to: max(0.03, CGFloat(snap.riskScore) / 100.0))
                                    .stroke(riskColor, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                                    .frame(width: 78, height: 78)
                                VStack(spacing: 1) {
                                    Text("\(snap.riskScore)")
                                        .font(.system(size: 22, weight: .bold, design: .monospaced))
                                        .foregroundColor(NGTheme.textPrimary)
                                    Text(snap.riskLevel.label(lang))
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundColor(riskColor)
                                }
                            }
                        }
                        .padding(18)

                        // Unified Hairline 4-KPI Strip (Stripe / Linear style)
                        Rectangle().fill(NGTheme.hairline).frame(height: 0.5)
                        HStack(spacing: 0) {
                            kpiColumn(
                                title: snap.probeMode == .stealth ? L("边缘延迟 (CF)", "Edge Latency") : L("ChatGPT 响应", "ChatGPT TTFB"),
                                value: snap.chatgptTrace.ok ? ngFormatLatency(snap.chatgptTrace.ttfbSeconds) : L("超时", "Timeout"),
                                detail: snap.chatgptTrace.ok ? String(format: "TLS %.2fs · %@", snap.chatgptTrace.tlsSeconds, snap.chatgptTrace.httpVersion) : L("建连失败", "Failed"),
                                color: snap.chatgptTrace.ok ? ngLatencyColor(snap.chatgptTrace.ttfbSeconds) : RiskLevel.danger.color
                            )
                            vDivider
                            kpiColumn(
                                title: L("流式通道 WS", "Streaming WS"),
                                value: snap.probeMode == .stealth && snap.wsProbe.httpCode == 0 ? L("静默跳过", "Stealth") : (snap.wsProbe.ok ? ngFormatLatency(snap.wsProbe.ttfbSeconds) : L("异常", "Error")),
                                detail: snap.probeMode == .stealth && snap.wsProbe.httpCode == 0 ? L("全量检测可测", "On Full Check") : (snap.wsProbe.ok ? "HTTP \(snap.wsProbe.httpCode)" : "ws.chatgpt.com"),
                                color: snap.probeMode == .stealth && snap.wsProbe.httpCode == 0 ? NGTheme.textSecondary : (snap.wsProbe.ok ? ngLatencyColor(snap.wsProbe.ttfbSeconds) : RiskLevel.danger.color)
                            )
                            vDivider
                            kpiColumn(
                                title: L("本地代理模式", "Local Proxy"),
                                value: snap.proxy.modeLabel(lang),
                                detail: snap.proxy.tunActive ? L("TUN 虚拟网卡接管", "TUN virtual NIC") : L("仅系统代理", "System proxy"),
                                color: snap.proxy.tunActive ? NGTheme.textPrimary : (snap.proxy.httpEnabled ? RiskLevel.caution.color : RiskLevel.danger.color)
                            )
                            vDivider
                            kpiColumn(
                                title: L("OpenAI 官方", "OpenAI Status"),
                                value: snap.openaiStatus.indicator == "stealth" ? L("静默跳过", "Stealth") : (snap.openaiStatus.ok ? (snap.openaiStatus.indicator == "none" ? L("运行正常", "Operational") : L("服务波动", "Degraded")) : L("未获取", "Unknown")),
                                detail: snap.openaiStatus.description,
                                color: snap.openaiStatus.indicator == "stealth" ? NGTheme.textSecondary : (snap.openaiStatus.ok ? (snap.openaiStatus.indicator == "none" ? RiskLevel.safe.color : RiskLevel.caution.color) : NGTheme.textMuted)
                            )
                        }
                    }
                    .background(NGTheme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(NGTheme.hairline, lineWidth: 0.5)
                    )

                    // Deep Diagnostics & Consistency
                    deepDiagnosticsCard(snap)

                    // Latency Trend + Codex Control Row
                    VStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(L("延迟走势 (最近 \(monitor.history.count) 次)", "Latency Trend (\(monitor.history.count) Probes)"))
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(NGTheme.textPrimary.opacity(0.85))
                                Spacer()
                                let validMs = monitor.history.filter { $0.ok }.map { $0.ttfbMs }
                                if !validMs.isEmpty {
                                    let avg = validMs.reduce(0, +) / Double(validMs.count)
                                    let maxV = validMs.max() ?? 0
                                    Text(String(format: L("均值 %.0f ms · 峰值 %.0f ms · %d 次 IP 变动", "Avg %.0f ms · Peak %.0f ms · %d swaps"), avg, maxV, snap.ipChangeCount))
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundColor(NGTheme.textMuted)
                                }
                            }
                            LatencySparkline(samples: monitor.history, accentColor: riskColor)
                                .frame(height: 54)
                        }
                        .padding(16)

                        Rectangle().fill(NGTheme.hairline).frame(height: 0.5)

                        // Refined Codex Manual Safe Quit Strip (Calm, Non-Alarmist)
                        HStack(spacing: 12) {
                            let running = monitor.codexProcessCount > 0
                            Image(systemName: running ? "terminal" : "checkmark.shield")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(running ? RiskLevel.caution.color : RiskLevel.safe.color)
                                .frame(width: 24)

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(L("ChatGPT / Codex 进程", "ChatGPT / Codex Processes"))
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(NGTheme.textPrimary)
                                    softPill(
                                        running ? L("运行中 · \(monitor.codexProcessCount)", "Active · \(monitor.codexProcessCount)") : L("已退出", "Exited"),
                                        color: running ? RiskLevel.caution.color : RiskLevel.safe.color
                                    )
                                }
                                Text(monitor.codexQuitFeedback ?? (running
                                     ? L("仅支持手动点击：切节点前安全清理主程序与子进程（警报绝不自动强杀）", "Manual only: gracefully quit helpers before switching nodes (alerts never auto-kill)")
                                     : L("后台已无残留进程，当前可安心切换节点", "Zero residual processes — safe to switch nodes")))
                                    .font(.system(size: 11))
                                    .foregroundColor(NGTheme.textMuted)
                                    .lineLimit(1)
                            }

                            Spacer()

                            Button {
                                Task { await monitor.safeQuitCodex() }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: monitor.isQuittingCodex ? "hourglass" : "power")
                                        .font(.system(size: 10.5, weight: .semibold))
                                    Text(monitor.isQuittingCodex
                                         ? L("退出中…", "Quitting…")
                                         : L("一键安全退出", "Safe Quit"))
                                        .font(.system(size: 11.5, weight: .semibold))
                                }
                                .foregroundColor(running ? RiskLevel.danger.color : NGTheme.textSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background((running ? RiskLevel.danger.color : Color.white).opacity(running ? 0.14 : 0.07))
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder((running ? RiskLevel.danger.color : Color.white).opacity(running ? 0.28 : 0.08), lineWidth: 0.5)
                                )
                            }
                            .buttonStyle(.plain)
                            .disabled(monitor.isQuittingCodex)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                    .background(NGTheme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(NGTheme.hairline, lineWidth: 0.5)
                    )

                    // Risk Diagnostics (Clean Accent-Bar List)
                    VStack(alignment: .leading, spacing: 10) {
                        Text(L("风险诊断明细", "Diagnostics"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(NGTheme.textSecondary)

                        VStack(spacing: 0) {
                            ForEach(Array(snap.findings.enumerated()), id: \.element.id) { idx, item in
                                HStack(alignment: .top, spacing: 12) {
                                    RoundedRectangle(cornerRadius: 1.5)
                                        .fill(item.level.color)
                                        .frame(width: 2.5, height: 30)
                                        .padding(.top, 2)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(NGTheme.textPrimary)
                                        Text(item.detail)
                                            .font(.system(size: 11))
                                            .foregroundColor(NGTheme.textSecondary)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)

                                if idx < snap.findings.count - 1 {
                                    Rectangle().fill(NGTheme.hairline).frame(height: 0.5).padding(.leading, 28)
                                }
                            }
                        }
                        .background(NGTheme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(NGTheme.hairline, lineWidth: 0.5)
                        )
                    }
                } else {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text(L("正在进行首次网络探测…", "Running initial network diagnostics…"))
                            .font(.system(size: 12))
                            .foregroundColor(NGTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 340)
                }
            }
            .padding(22)
        }
    }

    // MARK: - Deep Diagnostics Card

    private func deepDiagnosticsCard(_ snap: NetworkSnapshot) -> some View {
        let trace = snap.chatgptTrace
        let cons = snap.consistency
        let dnsMs = trace.dnsMs
        let tcpMs = trace.tcpMs
        let tlsMs = trace.tlsStageMs
        let waitMs = trace.serverWaitMs
        let total = max(dnsMs + tcpMs + tlsMs + waitMs, 1.0)

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L("深度体检 · 耗时拆解与环境一致性", "Deep Diagnostics · Timing & Consistency"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(NGTheme.textPrimary.opacity(0.88))
                Spacer()
                if trace.ok {
                    Text(String(format: "TTFB %.0f ms", trace.ttfbSeconds * 1000))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(ngLatencyColor(trace.ttfbSeconds))
                }
            }

            if trace.ok {
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        RoundedRectangle(cornerRadius: 2.5)
                            .fill(NGTheme.accent)
                            .frame(width: max(4, geo.size.width * CGFloat(dnsMs / total)))
                        RoundedRectangle(cornerRadius: 2.5)
                            .fill(Color(red: 0.38, green: 0.65, blue: 0.98))
                            .frame(width: max(4, geo.size.width * CGFloat(tcpMs / total)))
                        RoundedRectangle(cornerRadius: 2.5)
                            .fill(NGTheme.indigo)
                            .frame(width: max(4, geo.size.width * CGFloat(tlsMs / total)))
                        RoundedRectangle(cornerRadius: 2.5)
                            .fill(RiskLevel.safe.color)
                            .frame(width: max(4, geo.size.width * CGFloat(waitMs / total)))
                    }
                }
                .frame(height: 5)

                HStack(spacing: 16) {
                    timingLegend(color: NGTheme.accent, label: "DNS", ms: dnsMs)
                    timingLegend(color: Color(red: 0.38, green: 0.65, blue: 0.98), label: "TCP", ms: tcpMs)
                    timingLegend(color: NGTheme.indigo, label: "TLS", ms: tlsMs)
                    timingLegend(color: RiskLevel.safe.color, label: L("首包等待", "Wait"), ms: waitMs)
                    Spacer()
                }
            }

            Rectangle().fill(NGTheme.hairline).frame(height: 0.5)

            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(L("出口时区一致性", "Timezone Match"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(NGTheme.textMuted)
                        if let diff = cons.timezoneOffsetDiffHours {
                            let absH = abs(diff)
                            softPill(
                                absH <= 1.0 ? L("一致", "Match") : String(format: L("时差 %.0fh", "Δ %.0fh"), absH),
                                color: absH <= 1.0 ? RiskLevel.safe.color : RiskLevel.caution.color
                            )
                        }
                    }
                    Text("\(cons.localTimezone)  ↔  \(cons.exitTimezone.isEmpty ? "--" : cons.exitTimezone)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(NGTheme.textPrimary.opacity(0.85))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                vDivider.frame(height: 28)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(L("系统 DNS 状态", "System DNS"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(NGTheme.textMuted)
                        if cons.dnsHealth.isFakeIP {
                            softPill("Fake-IP", color: RiskLevel.safe.color)
                        }
                    }
                    Text(cons.dnsHealth.statusLabel(lang, tunActive: snap.proxy.tunActive))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(NGTheme.textPrimary.opacity(0.85))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
        .background(NGTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(NGTheme.hairline, lineWidth: 0.5)
        )
    }

    private func timingLegend(color: Color, label: String, ms: Double) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(String(format: "%@ %.0fms", label, ms))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundColor(NGTheme.textSecondary)
        }
    }

    // MARK: - Tab 1: Proxy Traffic Audit (Clean Linear Table)

    private var trafficTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let ts = monitor.trafficSnapshot {
                    let isClash = (ts.engineMode == .clashProxyOnly)

                    // Unified 3-KPI Strip
                    HStack(spacing: 0) {
                        kpiColumn(
                            title: isClash ? L("本会话梯子消耗", "Session Proxy") : L("本会话系统增量", "Session System"),
                            value: ngFormatBytes(ts.sessionProxyTotalBytes),
                            detail: "↓ \(ngFormatBytes(ts.sessionProxyDownloadBytes)) · ↑ \(ngFormatBytes(ts.sessionProxyUploadBytes))",
                            color: isClash ? RiskLevel.safe.color : NGTheme.accent
                        )
                        vDivider
                        kpiColumn(
                            title: L("当前实时速率", "Live Speed"),
                            value: "↓ \(ngFormatRate(ts.downloadRateBps))",
                            detail: "↑ \(ngFormatRate(ts.uploadRateBps)) · \(ts.activeProxyConnections) \(L("活跃", "active"))",
                            color: NGTheme.accent
                        )
                        vDivider
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L("审计引擎", "Engine"))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(NGTheme.textMuted)
                            Text(ts.engineMode.label(lang))
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(isClash ? RiskLevel.safe.color : RiskLevel.caution.color)
                                .lineLimit(1)
                            if isClash {
                                Text(L("已剔除 DIRECT：\(ngFormatBytes(ts.sessionDirectBytes))", "DIRECT excluded: \(ngFormatBytes(ts.sessionDirectBytes))"))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(NGTheme.textMuted)
                                    .lineLimit(1)
                            } else {
                                Button {
                                    monitor.consoleSelectedTab = 3
                                } label: {
                                    Text(L("配置 Clash 精算 →", "Enable Clash →"))
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundColor(NGTheme.purple)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .background(NGTheme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(NGTheme.hairline, lineWidth: 0.5)
                    )

                    // Action & Status Bar
                    HStack(spacing: 10) {
                        if let fb = monitor.trafficCopiedFeedback {
                            HStack(spacing: 5) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundColor(RiskLevel.safe.color)
                                Text(fb)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(NGTheme.textPrimary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(RiskLevel.safe.color.opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        } else {
                            Text(ts.note ?? L("仅统计经过代理节点的流量，可展开域名并一键复制 DIRECT 规则止损。", "Counting proxy-node bytes only. Expand hosts or copy a DIRECT rule."))
                                .font(.system(size: 11))
                                .foregroundColor(NGTheme.textMuted)
                                .lineLimit(2)
                        }

                        Spacer()

                        subtleActionBtn(icon: "arrow.clockwise", title: L("刷新", "Refresh"), disabled: monitor.isSamplingTraffic) {
                            Task { await monitor.sampleTrafficNow() }
                        }
                        subtleActionBtn(icon: "trash", title: L("重置", "Reset")) {
                            monitor.resetTrafficSession()
                        }
                    }

                    // Leaderboard Surface
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text(isClash
                                 ? L("应用梯子耗流排行 (\(ts.apps.count))", "Top Proxy Consumers (\(ts.apps.count))")
                                 : L("应用系统增量排行 (\(ts.apps.count))", "Top System Deltas (\(ts.apps.count))"))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(NGTheme.textSecondary)
                            Spacer()
                            if monitor.trafficAlertThresholdMB > 0 {
                                Text(L("超额提醒：\(monitor.trafficAlertThresholdMB) MB", "Alert: \(monitor.trafficAlertThresholdMB) MB"))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(NGTheme.textMuted)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)

                        Rectangle().fill(NGTheme.hairline).frame(height: 0.5)

                        if ts.apps.isEmpty {
                            Text(L("暂无应用流量增量，请稍候片刻或点击刷新", "No active traffic deltas yet — click Refresh"))
                                .font(.system(size: 12))
                                .foregroundColor(NGTheme.textMuted)
                                .frame(maxWidth: .infinity, minHeight: 150)
                        } else {
                            let maxBytes = max(Double(ts.apps.first?.totalBytes ?? 1), 1.0)
                            let thresholdBytes = Int64(monitor.trafficAlertThresholdMB) * 1024 * 1024

                            ForEach(Array(ts.apps.enumerated()), id: \.element.id) { idx, app in
                                let overLimit = monitor.trafficAlertThresholdMB > 0 && app.totalBytes >= thresholdBytes
                                let isExpandedRow = (monitor.expandedTrafficAppID == app.id)
                                let ratio = min(1.0, Double(app.totalBytes) / maxBytes)

                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(spacing: 10) {
                                        Text(String(format: "%02d", idx + 1))
                                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                            .foregroundColor(NGTheme.textMuted)
                                            .frame(width: 22, alignment: .leading)

                                        VStack(alignment: .leading, spacing: 5) {
                                            HStack(spacing: 6) {
                                                Text(app.processName)
                                                    .font(.system(size: 12, weight: .semibold))
                                                    .foregroundColor(overLimit ? RiskLevel.danger.color : NGTheme.textPrimary)
                                                    .lineLimit(1)
                                                if overLimit {
                                                    softPill(L("超额", "High"), color: RiskLevel.danger.color)
                                                }
                                                if app.activeConnections > 0 {
                                                    Text("\(app.activeConnections) \(L("连接", "conn"))")
                                                        .font(.system(size: 9.5, design: .monospaced))
                                                        .foregroundColor(NGTheme.textMuted)
                                                }
                                                if !app.topRule.isEmpty {
                                                    Text(app.topRule)
                                                        .font(.system(size: 9.5, design: .monospaced))
                                                        .foregroundColor(NGTheme.purple.opacity(0.85))
                                                        .lineLimit(1)
                                                }
                                            }
                                            GeometryReader { g in
                                                ZStack(alignment: .leading) {
                                                    Capsule().fill(Color.white.opacity(0.06))
                                                    Capsule()
                                                        .fill(overLimit ? RiskLevel.danger.color : (isClash ? RiskLevel.safe.color : NGTheme.accent))
                                                        .frame(width: max(4, g.size.width * CGFloat(ratio)))
                                                }
                                            }
                                            .frame(height: 3.5)
                                        }

                                        Spacer(minLength: 6)

                                        VStack(alignment: .trailing, spacing: 1) {
                                            Text(ngFormatBytes(app.totalBytes))
                                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                                .foregroundColor(overLimit ? RiskLevel.danger.color : NGTheme.textPrimary)
                                            Text(app.totalRateBps > 0 ? "↓\(ngFormatRate(app.downloadRateBps))" : "↑\(ngFormatBytes(app.uploadBytes))")
                                                .font(.system(size: 9.5, design: .monospaced))
                                                .foregroundColor(NGTheme.textMuted)
                                        }
                                        .frame(width: 82, alignment: .trailing)

                                        if !app.topDomains.isEmpty {
                                            Button {
                                                monitor.expandedTrafficAppID = isExpandedRow ? nil : app.id
                                            } label: {
                                                HStack(spacing: 3) {
                                                    Text(L("域名 \(app.topDomains.count)", "\(app.topDomains.count) hosts"))
                                                    Image(systemName: isExpandedRow ? "chevron.up" : "chevron.down")
                                                        .font(.system(size: 8.5))
                                                }
                                                .font(.system(size: 10, weight: .medium))
                                                .foregroundColor(NGTheme.textSecondary)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 4)
                                                .background(Color.white.opacity(0.06))
                                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                            }
                                            .buttonStyle(.plain)
                                        }

                                        Button {
                                            monitor.copyDirectProcessRule(app.processName)
                                        } label: {
                                            Text(L("直连规则", "DIRECT"))
                                                .font(.system(size: 10, weight: .medium))
                                                .foregroundColor(NGTheme.accent)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 4)
                                                .background(NGTheme.accent.opacity(0.11))
                                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                        }
                                        .buttonStyle(.plain)
                                        .help(L("复制 Clash PROCESS-NAME DIRECT 规则", "Copy Clash PROCESS-NAME DIRECT rule"))
                                    }

                                    if isExpandedRow && !app.topDomains.isEmpty {
                                        VStack(spacing: 4) {
                                            ForEach(app.topDomains) { dom in
                                                HStack(spacing: 8) {
                                                    Text(dom.host)
                                                        .font(.system(size: 11, design: .monospaced))
                                                        .foregroundColor(NGTheme.textPrimary.opacity(0.88))
                                                        .lineLimit(1)
                                                    if !dom.lastRule.isEmpty {
                                                        softPill(dom.lastRule, color: NGTheme.purple)
                                                    }
                                                    if !dom.lastChain.isEmpty {
                                                        Text(dom.lastChain)
                                                            .font(.system(size: 9.5, design: .monospaced))
                                                            .foregroundColor(NGTheme.textMuted)
                                                            .lineLimit(1)
                                                    }
                                                    Spacer()
                                                    Text(ngFormatBytes(dom.totalBytes))
                                                        .font(.system(size: 10.5, design: .monospaced))
                                                        .foregroundColor(NGTheme.textSecondary)
                                                    Button {
                                                        monitor.copyDirectDomainRule(dom.host)
                                                    } label: {
                                                        Text(L("复制直连", "Copy"))
                                                            .font(.system(size: 9.5, weight: .medium))
                                                            .foregroundColor(NGTheme.accent)
                                                            .padding(.horizontal, 6)
                                                            .padding(.vertical, 2)
                                                            .background(NGTheme.accent.opacity(0.10))
                                                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                                    }
                                                    .buttonStyle(.plain)
                                                }
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 5)
                                                .background(Color.black.opacity(0.24))
                                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                            }
                                        }
                                        .padding(.leading, 32)
                                    }
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 11)

                                if idx < ts.apps.count - 1 {
                                    Rectangle().fill(NGTheme.hairline).frame(height: 0.5).padding(.leading, 48)
                                }
                            }
                        }
                    }
                    .background(NGTheme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(NGTheme.hairline, lineWidth: 0.5)
                    )
                } else {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text(L("正在初始化流量审计…", "Initializing traffic audit…"))
                            .font(.system(size: 12))
                            .foregroundColor(NGTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 340)
                }
            }
            .padding(22)
        }
    }

    // MARK: - Tab 2: Probe Logs

    private var logsTab: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L("探测记录", "Probe Logs"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(NGTheme.textPrimary)
                Text(L("保留最近 60 条", "Latest 60"))
                    .font(.system(size: 11))
                    .foregroundColor(NGTheme.textMuted)
                Spacer()
                subtleActionBtn(icon: "trash", title: L("清空", "Clear")) {
                    monitor.clearLogs()
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)

            Rectangle().fill(NGTheme.hairline).frame(height: 0.5)

            HStack(spacing: 8) {
                Text(L("时间", "Time")).frame(width: 58, alignment: .leading)
                Text(L("模式", "Mode")).frame(width: 42, alignment: .leading)
                Text(L("风险", "Risk")).frame(width: 68, alignment: .leading)
                Text(L("出口 IP", "Exit IP")).frame(width: 126, alignment: .leading)
                Text(L("属性", "Type")).frame(width: 68, alignment: .leading)
                Text(L("延迟", "TTFB")).frame(width: 54, alignment: .trailing)
                Text(L("摘要", "Summary")).frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.system(size: 10.5, weight: .medium))
            .foregroundColor(NGTheme.textMuted)
            .padding(.horizontal, 22)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.02))

            Rectangle().fill(NGTheme.hairline).frame(height: 0.5)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(monitor.logs) { row in
                        HStack(spacing: 8) {
                            Text(timeFormatter.string(from: row.timestamp))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(NGTheme.textMuted)
                                .frame(width: 58, alignment: .leading)

                            Text(row.probeMode.shortLabel(lang))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(row.probeMode == .stealth ? NGTheme.accent : NGTheme.textSecondary)
                                .frame(width: 42, alignment: .leading)

                            HStack(spacing: 4) {
                                Circle().fill(row.riskLevel.color).frame(width: 5, height: 5)
                                Text("\(row.riskScore)")
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .foregroundColor(row.riskLevel.color)
                            }
                            .frame(width: 68, alignment: .leading)

                            Text("\(ngShortIP(row.ip)) (\(row.loc))")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(row.isIPv6 ? RiskLevel.danger.color : NGTheme.textPrimary.opacity(0.9))
                                .lineLimit(1)
                                .frame(width: 126, alignment: .leading)

                            Text(row.ipCategory.badgeText(lang))
                                .font(.system(size: 10.5))
                                .foregroundColor(row.ipCategory.color)
                                .frame(width: 68, alignment: .leading)

                            Text(row.ok ? String(format: "%.0fms", row.chatgptTtfbMs) : L("超时", "Timeout"))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(row.ok ? ngLatencyColor(row.chatgptTtfbMs / 1000.0) : RiskLevel.danger.color)
                                .frame(width: 54, alignment: .trailing)

                            Text(row.summary)
                                .font(.system(size: 11))
                                .foregroundColor(NGTheme.textSecondary)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 22)
                        .padding(.vertical, 8)
                        Rectangle().fill(NGTheme.hairline).frame(height: 0.5).padding(.leading, 22)
                    }
                }
            }
        }
    }

    // MARK: - Tab 3: Preferences (macOS Sequoia / Linear Inset Grouped Lists)

    private var settingsTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // 1. General & Notifications
                settingsGroup(title: L("通用与原生通知", "General & Notifications")) {
                    HStack {
                        Text(L("界面语言", "Language"))
                            .font(.system(size: 12.5))
                            .foregroundColor(NGTheme.textPrimary)
                        Spacer()
                        Picker("", selection: $monitor.language) {
                            ForEach(AppLanguage.allCases) { opt in
                                Text(opt.pickerTitle(lang)).tag(opt)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 220)
                    }
                    groupDivider
                    Toggle(L("开机自动启动 (macOS LaunchAgent)", "Launch at login (macOS LaunchAgent)"), isOn: $monitor.launchAtLogin)
                        .font(.system(size: 12.5))
                    groupDivider
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(L("macOS 原生系统通知（高危 / IP 漂移 / 降级）", "Native macOS notifications (High Risk / Drift / Downgrade)"), isOn: $monitor.enableSystemNotifications)
                            .font(.system(size: 12.5))
                        Text(L("仅推送提醒，绝不会因警报自动终止 Codex / ChatGPT 或任何系统进程。", "Notification-only — never auto-terminates Codex, ChatGPT, or any system process."))
                            .font(.system(size: 10.5))
                            .foregroundColor(NGTheme.textMuted)
                    }
                    groupDivider
                    Toggle(L("高危或出口 IP 变动时播放提示音", "Alert sound on High Risk or IP change"), isOn: $monitor.alertSoundOnDanger)
                        .font(.system(size: 12.5))
                }

                // 2. Clash / Mihomo Integration
                settingsGroup(title: L("代理生态联动 (Clash / Mihomo · 只读)", "Proxy Ecosystem (Clash / Mihomo · Read-Only)")) {
                    Toggle(L("启用 Clash / Mihomo 节点展示与代理流量精算", "Enable Clash / Mihomo node display & proxy-only audit"), isOn: $monitor.clashEnabled)
                        .font(.system(size: 12.5))
                    groupDivider
                    HStack(spacing: 8) {
                        Text(L("控制器", "Endpoint"))
                            .font(.system(size: 12))
                            .foregroundColor(NGTheme.textSecondary)
                            .frame(width: 58, alignment: .leading)
                        TextField("http://127.0.0.1:9097", text: $monitor.clashEndpoint)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5, design: .monospaced))
                        subtleActionBtn(icon: "magnifyingglass", title: monitor.isDetectingClash ? L("扫描中…", "Scanning…") : L("自动探测", "Auto-Detect"), disabled: monitor.isDetectingClash) {
                            Task { await monitor.autoDetectClashController() }
                        }
                    }
                    HStack(spacing: 8) {
                        Text("Secret")
                            .font(.system(size: 12))
                            .foregroundColor(NGTheme.textSecondary)
                            .frame(width: 58, alignment: .leading)
                        SecureField(L("留空则无鉴权 (可选)", "Optional Bearer secret"), text: $monitor.clashSecret)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5, design: .monospaced))
                    }
                    if let fb = monitor.clashDetectFeedback {
                        Text(fb)
                            .font(.system(size: 11))
                            .foregroundColor(NGTheme.accent)
                    }
                }

                // 3. Traffic Audit
                settingsGroup(title: L("流量审计与超额提醒", "Traffic Audit & Alerts")) {
                    Toggle(L("启用后台流量监测", "Enable background traffic audit"), isOn: $monitor.trafficMonitoringEnabled)
                        .font(.system(size: 12.5))
                    groupDivider
                    Toggle(L("悬浮窗底部显示实时速率条", "Show live traffic ticker on HUD"), isOn: $monitor.showHudTrafficStrip)
                        .font(.system(size: 12.5))
                    groupDivider
                    HStack {
                        Text(L("单应用超额提醒阈值", "Per-app alert threshold"))
                            .font(.system(size: 12.5))
                        Spacer()
                        let thresholds: [(String, Int)] = [
                            (L("关闭", "Off"), 0), ("50 MB", 50), ("100 MB", 100), ("300 MB", 300), ("500 MB", 500)
                        ]
                        HStack(spacing: 5) {
                            ForEach(thresholds, id: \.1) { item in
                                let sel = monitor.trafficAlertThresholdMB == item.1
                                Button {
                                    monitor.trafficAlertThresholdMB = item.1
                                } label: {
                                    Text(item.0)
                                        .font(.system(size: 10.5, weight: sel ? .semibold : .regular))
                                        .foregroundColor(sel ? NGTheme.textPrimary : NGTheme.textSecondary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(sel ? Color.white.opacity(0.14) : Color.white.opacity(0.04))
                                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // 4. Floating HUD
                settingsGroup(title: L("桌面悬浮窗", "Floating HUD")) {
                    Toggle(L("显示桌面悬浮窗", "Show floating HUD"), isOn: $isHudVisible)
                        .font(.system(size: 12.5))
                    groupDivider
                    Toggle(L("始终置顶在所有窗口上方", "Keep always on top"), isOn: $monitor.hudAlwaysOnTop)
                        .font(.system(size: 12.5))
                    groupDivider
                    HStack {
                        Text(L("悬浮窗形态", "Style"))
                            .font(.system(size: 12.5))
                        Spacer()
                        Picker("", selection: $isHudExpanded) {
                            Text(L("极简胶囊", "Pill")).tag(false)
                            Text(L("完整卡片", "Card")).tag(true)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 170)
                    }
                    groupDivider
                    HStack {
                        Text(String(format: L("不透明度 (%.0f%%)", "Opacity (%.0f%%)"), monitor.hudOpacity * 100))
                            .font(.system(size: 12.5))
                        Spacer()
                        Slider(value: $monitor.hudOpacity, in: 0.5...1.0, step: 0.05)
                            .frame(width: 170)
                    }
                    groupDivider
                    HStack {
                        Text(L("拖动空白处即可移动位置并自动记忆", "Drag empty space to move; position auto-saves"))
                            .font(.system(size: 11))
                            .foregroundColor(NGTheme.textMuted)
                        Spacer()
                        subtleActionBtn(icon: "arrow.uturn.backward", title: L("重置位置", "Reset")) {
                            onResetHudPosition()
                        }
                    }
                }

                // 5. Stealth Polling & Baseline IP
                settingsGroup(title: L("静默巡检、间隔与基准 IP", "Stealth Polling & Baseline")) {
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(L("隐蔽静默巡检模式（后台零 OpenAI 触达）", "Stealth Mode (zero OpenAI hits on schedule)"), isOn: $monitor.stealthMode)
                            .font(.system(size: 12.5))
                        Text(L("后台只测本机代理/TUN、Cloudflare 出口与缓存 ASN；手动点击全量检测才探测 OpenAI。", "Background polls skip OpenAI domains completely; run Full Check anytime."))
                            .font(.system(size: 10.5))
                            .foregroundColor(NGTheme.textMuted)
                    }
                    groupDivider
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(L("自动巡检间隔", "Polling Interval"))
                                .font(.system(size: 12.5))
                            Spacer()
                            Text(monitor.refreshInterval > 0 ? ngFormatInterval(monitor.refreshInterval, lang: lang) : L("仅手动", "Manual"))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(NGTheme.accent)
                        }
                        let intervalOptions: [(String, Int)] = [
                            (L("10秒", "10s"), 10), (L("15秒", "15s"), 15), (L("30秒", "30s"), 30), (L("1分钟", "1m"), 60),
                            (L("5分钟", "5m"), 300), (L("10分钟", "10m"), 600), (L("30分钟", "30m"), 1800), (L("手动", "Manual"), 0)
                        ]
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                            ForEach(intervalOptions, id: \.1) { item in
                                let sel = monitor.refreshInterval == item.1
                                Button {
                                    monitor.refreshInterval = item.1
                                } label: {
                                    Text(item.0)
                                        .font(.system(size: 11, weight: sel ? .semibold : .regular))
                                        .foregroundColor(sel ? NGTheme.textPrimary : NGTheme.textSecondary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 5)
                                        .background(sel ? Color.white.opacity(0.14) : Color.white.opacity(0.04))
                                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    groupDivider
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("安全基准 IP", "Pinned Baseline IP"))
                                .font(.system(size: 12.5))
                            Text(monitor.baselineIP.isEmpty ? L("尚未锁定", "Not set") : "\(monitor.baselineIP) (\(monitor.baselineLoc))")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(NGTheme.textSecondary)
                        }
                        Spacer()
                        subtleActionBtn(icon: "lock", title: L("锁定当前", "Pin")) { monitor.lockCurrentIPAsBaseline() }
                        subtleActionBtn(icon: "xmark", title: L("清除", "Clear")) { monitor.clearBaseline() }
                    }
                }

                // 6. Updates & Quit
                settingsGroup(title: L("版本与更新", "Version & Updates")) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("NetGuard v\(NetworkMonitor.appVersion)")
                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                .foregroundColor(NGTheme.textPrimary)
                            updateStatusLabel
                        }
                        Spacer()
                        if case .updateAvailable = monitor.updateState {
                            Button {
                                monitor.openReleaseDownloadPage()
                            } label: {
                                Text(L("前往下载", "Download"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(.black)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(RiskLevel.safe.color)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                        subtleActionBtn(
                            icon: "arrow.triangle.2.circlepath",
                            title: monitor.updateState == .checking ? L("检查中…", "Checking…") : L("检查更新", "Check Updates"),
                            disabled: monitor.updateState == .checking
                        ) {
                            Task { await monitor.checkForUpdates() }
                        }
                    }
                }

                HStack {
                    Spacer()
                    Button(role: .destructive, action: onQuitApp) {
                        Text(L("退出 网络哨兵", "Quit NetGuard"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(RiskLevel.danger.color)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RiskLevel.danger.color.opacity(0.10))
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(22)
        }
    }

    @ViewBuilder
    private var updateStatusLabel: some View {
        switch monitor.updateState {
        case .idle:
            Text(L("从 GitHub Releases 检查最新版本", "Check GitHub Releases for updates"))
                .font(.system(size: 11))
                .foregroundColor(NGTheme.textMuted)
        case .checking:
            Text(L("正在连接 GitHub…", "Contacting GitHub…"))
                .font(.system(size: 11))
                .foregroundColor(NGTheme.accent)
        case .upToDate(let current):
            Text(L("已是最新版本 (v\(current))", "Up to date (v\(current))"))
                .font(.system(size: 11))
                .foregroundColor(RiskLevel.safe.color)
        case .updateAvailable(let latest, _):
            Text(L("发现新版本 \(latest)", "New release \(latest) available"))
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(RiskLevel.caution.color)
        case .failed(let msg):
            Text(msg)
                .font(.system(size: 11))
                .foregroundColor(RiskLevel.danger.color)
        }
    }

    // MARK: - Refined Reusable Components

    private var vDivider: some View {
        Rectangle().fill(NGTheme.hairline).frame(width: 0.5)
    }

    private var groupDivider: some View {
        Rectangle().fill(NGTheme.hairline).frame(height: 0.5)
    }

    private func settingsGroup<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(NGTheme.textMuted)
                .padding(.leading, 4)
            VStack(alignment: .leading, spacing: 11) {
                content()
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NGTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(NGTheme.hairline, lineWidth: 0.5)
            )
        }
    }

    private func kpiColumn(title: String, value: String, detail: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(NGTheme.textMuted)
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .monospaced))
                .foregroundColor(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(detail)
                .font(.system(size: 10))
                .foregroundColor(NGTheme.textMuted)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func softPill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
            .foregroundColor(color)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2)
            .background(color.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
    }

    private func subtleActionBtn(icon: String, title: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 10))
                Text(title).font(.system(size: 11, weight: .medium))
            }
            .foregroundColor(NGTheme.textPrimary.opacity(0.85))
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(Color.white.opacity(0.07))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    private var timeFormatter: DateFormatter {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }
}

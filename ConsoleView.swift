import SwiftUI
import AppKit

struct ConsoleView: View {
    @ObservedObject var monitor: NetworkMonitor
    @Binding var isHudVisible: Bool
    @Binding var isHudExpanded: Bool
    var onResetHudPosition: () -> Void
    var onQuitApp: () -> Void

    private var riskColor: Color {
        monitor.snapshot?.riskLevel.color ?? .gray
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top Navigation Bar
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    PulsingDot(color: riskColor, active: monitor.isChecking)
                    Text("网络哨兵 · 控制台")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.white)
                }

                Spacer()

                Picker("", selection: $monitor.consoleSelectedTab) {
                    Text("实时监控").tag(0)
                    Text("检测记录 (\(monitor.logs.count))").tag(1)
                    Text("偏好设置").tag(2)
                }
                .pickerStyle(.segmented)
                .frame(width: 280)

                Spacer()

                Button {
                    Task { await monitor.checkNow(forceFull: true) }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                        Text(monitor.isChecking ? "检测中..." : "全量检测")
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
                    logsTab
                } else {
                    settingsTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 680, minHeight: 500)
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
                                    Text(snap.riskLevel.rawValue)
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(riskColor)
                                }
                            }
                            Text("危险度评分 (0-100)")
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
                                Text(snap.probeMode == .stealth ? "实时出口 (静默巡检)" : "ChatGPT 实时出口 (全量)")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(.white.opacity(0.6))
                                Spacer()
                                if snap.ipIntel.ok {
                                    tagPill(snap.ipIntel.category.badgeText, color: snap.ipIntel.category.color)
                                }
                                if snap.chatgptTrace.ok {
                                    tagPill(snap.chatgptTrace.isIPv6 ? "IPv6 高危" : "固定 IPv4", color: snap.chatgptTrace.isIPv6 ? RiskLevel.danger.color : RiskLevel.safe.color)
                                    tagPill("\(snap.chatgptTrace.loc) · \(snap.chatgptTrace.colo)", color: .cyan)
                                }
                            }

                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(snap.chatgptTrace.ok ? snap.chatgptTrace.ip : "无法连接")
                                        .font(.system(size: 20, weight: .bold, design: .monospaced))
                                        .foregroundColor(snap.chatgptTrace.ok ? .white : RiskLevel.danger.color)
                                        .textSelection(.enabled)
                                    if snap.ipIntel.ok {
                                        Text("\(snap.ipIntel.shortOrgLabel)\(snap.ipIntel.locationLabel.isEmpty ? "" : " · \(snap.ipIntel.locationLabel)")")
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundColor(snap.ipIntel.category.color.opacity(0.92))
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                Button {
                                    monitor.lockCurrentIPAsBaseline()
                                } label: {
                                    Label("设为安全基准", systemImage: "lock.fill")
                                        .font(.system(size: 11, weight: .medium))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(Color.white.opacity(0.1))
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                }
                                .buttonStyle(.plain)
                            }

                            Divider().background(Color.white.opacity(0.08))

                            HStack(spacing: 16) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(snap.probeMode == .stealth ? "隐蔽静默模式状态" : "普通流量出口 (Cloudflare)")
                                        .font(.system(size: 10))
                                        .foregroundColor(.white.opacity(0.5))
                                    Text(snap.probeMode == .stealth ? "定时巡检零 OpenAI 触达（点右上角可全量检测）" : (snap.generalTrace.ok ? "\(snap.generalTrace.ip) (\(snap.generalTrace.loc))" : "检测失败"))
                                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                                        .foregroundColor(snap.probeMode == .stealth ? .cyan.opacity(0.9) : .white.opacity(0.88))
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("已锁定安全基准 IP")
                                        .font(.system(size: 10))
                                        .foregroundColor(.white.opacity(0.5))
                                    Text(monitor.baselineIP.isEmpty ? "未设置" : "\(monitor.baselineIP) (\(monitor.baselineLoc))")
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
                            title: snap.probeMode == .stealth ? "外网响应 (CF)" : "ChatGPT 响应",
                            value: snap.chatgptTrace.ok ? ngFormatLatency(snap.chatgptTrace.ttfbSeconds) : "超时",
                            detail: snap.chatgptTrace.ok ? String(format: "TLS %.2fs · %@", snap.chatgptTrace.tlsSeconds, snap.chatgptTrace.httpVersion) : "无法建连",
                            color: snap.chatgptTrace.ok ? ngLatencyColor(snap.chatgptTrace.ttfbSeconds) : RiskLevel.danger.color
                        )
                        statCard(
                            title: "流式通道 WS",
                            value: snap.probeMode == .stealth && snap.wsProbe.httpCode == 0 ? "静默跳过" : (snap.wsProbe.ok ? ngFormatLatency(snap.wsProbe.ttfbSeconds) : "异常"),
                            detail: snap.probeMode == .stealth && snap.wsProbe.httpCode == 0 ? "手动全量检测时测试" : (snap.wsProbe.ok ? String(format: "TLS %.2fs · HTTP %d", snap.wsProbe.tlsSeconds, snap.wsProbe.httpCode) : "ws.chatgpt.com"),
                            color: snap.probeMode == .stealth && snap.wsProbe.httpCode == 0 ? .cyan : (snap.wsProbe.ok ? ngLatencyColor(snap.wsProbe.ttfbSeconds) : RiskLevel.danger.color)
                        )
                        statCard(
                            title: "本地代理模式",
                            value: snap.proxy.modeLabel,
                            detail: snap.proxy.tunActive ? "TUN 虚拟网卡已接管" : "仅系统代理 / 直连",
                            color: snap.proxy.tunActive ? RiskLevel.safe.color : (snap.proxy.httpEnabled ? RiskLevel.caution.color : RiskLevel.danger.color)
                        )
                        statCard(
                            title: "OpenAI 官方服务",
                            value: snap.openaiStatus.indicator == "stealth" ? "静默跳过" : (snap.openaiStatus.ok ? (snap.openaiStatus.indicator == "none" ? "运行正常" : "服务波动") : "未获取"),
                            detail: snap.openaiStatus.description,
                            color: snap.openaiStatus.indicator == "stealth" ? .cyan : (snap.openaiStatus.ok ? (snap.openaiStatus.indicator == "none" ? RiskLevel.safe.color : RiskLevel.caution.color) : .gray)
                        )
                    }

                    // Codex Safe Quit Control Strip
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
                                Text("ChatGPT / Codex 进程状态")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(.white)
                                tagPill(
                                    running ? "运行中 · \(monitor.codexProcessCount) 个进程" : "已安全退出 · 0 进程",
                                    color: running ? RiskLevel.caution.color : RiskLevel.safe.color
                                )
                            }
                            Text(monitor.codexQuitFeedback ?? (running ? "切节点或关代理前，建议一键彻底退出主程序及全部后台子进程" : "后台已无任何 ChatGPT / Codex 进程，当前可放心切换或关闭代理"))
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
                                Text(monitor.isQuittingCodex ? "正在安全退出..." : "一键安全完全退出 Codex")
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
                            Text("ChatGPT 延迟趋势 (最近 \(monitor.history.count) 次)")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white.opacity(0.8))
                            Spacer()
                            let validMs = monitor.history.filter { $0.ok }.map { $0.ttfbMs }
                            if !validMs.isEmpty {
                                let avg = validMs.reduce(0, +) / Double(validMs.count)
                                let maxV = validMs.max() ?? 0
                                Text(String(format: "均值 %.0f ms · 峰值 %.0f ms · 会话 IP 变动 %d 次", avg, maxV, snap.ipChangeCount))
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
                        Text("风险诊断明细")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.white.opacity(0.8))

                        ForEach(snap.findings) { item in
                            HStack(alignment: .top, spacing: 10) {
                                tagPill(item.level.rawValue, color: item.level.color)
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
                        Text("正在进行首次全链路网络探测...")
                            .foregroundColor(.white.opacity(0.7))
                    }
                    .frame(maxWidth: .infinity, minHeight: 300)
                }
            }
            .padding(18)
        }
    }

    // MARK: - Tab 1: Probe Logs

    private var logsTab: some View {
        VStack(spacing: 0) {
            HStack {
                Text("实时探测记录 (保留最近 60 条)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.75))
                Spacer()
                Button("清空记录") {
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
                Text("时间").frame(width: 60, alignment: .leading)
                Text("模式").frame(width: 38, alignment: .leading)
                Text("风险").frame(width: 58, alignment: .leading)
                Text("出口 IP").frame(width: 128, alignment: .leading)
                Text("属性").frame(width: 60, alignment: .leading)
                Text("延迟").frame(width: 60, alignment: .trailing)
                Text("诊断摘要").frame(maxWidth: .infinity, alignment: .leading)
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

                            Text(row.probeMode == .stealth ? "静默" : "全量")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(row.probeMode == .stealth ? .cyan : .white.opacity(0.7))
                                .frame(width: 38, alignment: .leading)

                            Text("\(row.riskLevel.rawValue) \(row.riskScore)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundColor(row.riskLevel.color)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(row.riskLevel.color.opacity(0.15))
                                .clipShape(Capsule())
                                .frame(width: 58, alignment: .leading)

                            Text("\(ngShortIP(row.ip)) (\(row.loc))")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(row.isIPv6 ? RiskLevel.danger.color : .white.opacity(0.9))
                                .lineLimit(1)
                                .frame(width: 128, alignment: .leading)

                            Text(row.ipCategory.badgeText)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(row.ipCategory.color)
                                .frame(width: 60, alignment: .leading)

                            Text(row.ok ? String(format: "%.0fms", row.chatgptTtfbMs) : "超时")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(row.ok ? ngLatencyColor(row.chatgptTtfbMs / 1000.0) : RiskLevel.danger.color)
                                .frame(width: 60, alignment: .trailing)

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
                // Startup & Alerts
                settingsSection(title: "启动与告警") {
                    Toggle("开机自动启动「网络哨兵」(macOS LaunchAgent)", isOn: $monitor.launchAtLogin)
                        .font(.system(size: 13))
                    Text("开启后会写入 ~/Library/LaunchAgents/com.netguard.monitor.plist，下次重启 Mac 自动在后台拉起悬浮窗和菜单栏。")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.5))

                    Divider().background(Color.white.opacity(0.08))

                    Toggle("风险升至「高危」或出口 IP 突然变动时播放提示音", isOn: $monitor.alertSoundOnDanger)
                        .font(.system(size: 13))
                }

                // Floating HUD settings
                settingsSection(title: "桌面悬浮组件") {
                    Toggle("显示桌面悬浮窗", isOn: $isHudVisible)
                        .font(.system(size: 13))

                    Toggle("悬浮窗始终置顶在所有窗口上方", isOn: $monitor.hudAlwaysOnTop)
                        .font(.system(size: 13))

                    HStack {
                        Text("悬浮窗形态")
                            .font(.system(size: 13))
                        Spacer()
                        Picker("", selection: $isHudExpanded) {
                            Text("极简胶囊").tag(false)
                            Text("完整卡片").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 180)
                    }

                    HStack {
                        Text(String(format: "悬浮窗不透明度 (%.0f%%)", monitor.hudOpacity * 100))
                            .font(.system(size: 13))
                        Spacer()
                        Slider(value: $monitor.hudOpacity, in: 0.5...1.0, step: 0.05)
                            .frame(width: 180)
                    }

                    HStack {
                        Text("拖动提示：直接按住悬浮窗任意非按钮区域即可自由拖动，位置会自动记忆。")
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.55))
                        Spacer()
                        Button("重置到右上角", action: onResetHudPosition)
                            .controlSize(.small)
                    }
                }

                // Probe & Baseline settings
                settingsSection(title: "隐蔽巡检、检测频率与安全基准 IP") {
                    Toggle("隐蔽静默巡检模式（定时检测不触达 OpenAI 域名）", isOn: $monitor.stealthMode)
                        .font(.system(size: 13))
                    Text("开启后，后台定时巡检只查本机代理/TUN、Cloudflare 出口 IP 与 ASN 家宽属性，完全不请求 chatgpt.com / ws.chatgpt.com；点击「全量检测」时才做全链路探测。")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.5))

                    Divider().background(Color.white.opacity(0.08))

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("自动检测间隔")
                                .font(.system(size: 13))
                            Spacer()
                            Text("当前：\(monitor.refreshInterval > 0 ? "每 \(ngFormatInterval(monitor.refreshInterval))" : "仅手动检测")")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.cyan)
                        }

                        let intervalOptions: [(String, Int)] = [
                            ("10 秒", 10), ("15 秒", 15), ("30 秒", 30), ("1 分钟", 60),
                            ("5 分钟", 300), ("10 分钟", 600), ("30 分钟", 1800), ("仅手动", 0)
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
                            Text("当前安全基准 IP")
                                .font(.system(size: 13))
                            Text(monitor.baselineIP.isEmpty ? "尚未锁定（首次正常 IPv4 会自动设为基准）" : "\(monitor.baselineIP) (\(monitor.baselineLoc))")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(.cyan)
                        }
                        Spacer()
                        Button("锁定当前 IP") { monitor.lockCurrentIPAsBaseline() }
                            .controlSize(.small)
                        Button("清除基准") { monitor.clearBaseline() }
                            .controlSize(.small)
                    }
                }

                HStack {
                    Spacer()
                    Button(role: .destructive, action: onQuitApp) {
                        Text("彻底退出 网络哨兵")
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

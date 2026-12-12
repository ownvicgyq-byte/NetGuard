# 网络哨兵 · NetGuard (macOS)

一款为 **ChatGPT / Codex / AI 重度用户** 打造的原生 macOS 轻量级网络环境与风控预警工具（纯 SwiftUI + AppKit，零外部依赖，物理内存仅 ~38 MB）。

提供 **置顶可拖动磨砂悬浮窗**、**顶部菜单栏状态指示器** 以及 **完整可视化控制台**，实时监测出口 IP 纯净度、IPv4/IPv6 泄露、机场二次劫持分流、延迟波动，并支持 **一键安全完全退出 ChatGPT / Codex 及其后台子进程**。

---

## 核心特性

- **双形态置顶悬浮窗（自由拖动 + 位置记忆）**
  - **完整卡片模式**：展示 ChatGPT 出口 IP、IPv4/IPv6 标记、地区/机房、普通出口一致性比对、ChatGPT / WS 延迟、代理模式（TUN / 系统代理）、OpenAI 官方状态、最近 30 次延迟趋势折线图与风险诊断。
  - **极简胶囊模式**：一键收起成悬浮小胶囊，常驻全桌面不遮挡工作区。
- **0–100 风控危险度实时评分引擎**
  - 🟢 **安全 (0–25)**：固定支持地区 IPv4、无分流劫持、TUN 正常、延迟健康
  - 🟡 **注意 (26–59)**：延迟偏高、仅系统代理未开 TUN、单次 IP 偏离基准、OpenAI 官方波动
  - 🔴 **高危 (60–100)**：
    - 出口为 **IPv6**（特别是 `2001:470::` HE 免费 IPv6 隧道）
    - 出口 IP **频繁跳变 / 跨国漂移**
    - **OpenAI 流量被二次劫持分流**（ChatGPT 出口与普通出口不一致）
    - 出口落入 OpenAI **不支持地区**（如 `CN`、`HK`、`MO` 等）或未开代理直连
    - 建连严重卡顿（`>4.5s`，如 DNS 5 秒超时）或断连
- **完整控制台（3 大视图）**
  - **实时监控**：大号风险分仪表盘、出口 IP 对比、基准 IP 锁定、延迟趋势图、风险诊断明细
  - **检测记录**：保留最近 60 条探测流水（时间、风险分、IP、地区、延迟、诊断摘要）
  - **偏好设置**：开机自启（macOS LaunchAgent）、悬浮窗显示/形态/置顶/透明度、多档自动扫描频率（`10秒 / 15秒 / 30秒 / 1分钟 / 5分钟 / 10分钟 / 30分钟 / 仅手动`）、高危/IP 变动声音提醒
- **一键安全完全退出 Codex / ChatGPT**
  - 切节点或关代理前一键执行：先优雅退出 `ChatGPT.app`（保证 SQLite 正常落盘）→ 精准清理残余 `Codex` / `cua_node` / `computer-use` 后台子进程 → 自动移除过期 `SingletonLock` 死锁文件 → 核验进程归零。
- **隐私与安全**
  - 所有探针均为**纯匿名请求**，绝不携带任何登录 Cookie、Token 或本地 `auth.json`。

---

## 快速构建与安装

### 环境要求
- macOS 14.0+（Apple Silicon / arm64）
- Xcode Command Line Tools（`xcode-select --install`）

### 一键编译打包到桌面
```bash
git clone https://github.com/ownvicgyq-byte/NetGuard.git
cd NetGuard
chmod +x build.sh
./build.sh
```

编译完成后会在 `~/Desktop/网络哨兵.app` 生成带图标并已签名的独立 macOS 应用，直接双击即可运行。

### 运行风控引擎对抗测试
```bash
swiftc -parse-as-library -framework AppKit -framework SwiftUI -framework Combine \
  Models.swift NetworkMonitor.swift AdversarialTests.swift -o /tmp/netguard_test && \
  /tmp/netguard_test && rm -f /tmp/netguard_test
```

---

## 项目结构

```text
NetGuard/
├── Models.swift            # 数据模型与风险等级定义
├── NetworkMonitor.swift    # 异步网络探针、风控评分引擎、LaunchAgent 与 Codex 安全退出
├── HUDViews.swift          # 磨砂悬浮窗（胶囊/卡片）、原生拖拽层、延迟折线图
├── ConsoleView.swift       # 独立控制台窗口（实时监控 / 检测记录 / 偏好设置）
├── AppMain.swift           # NSPanel 悬浮窗管理、菜单栏常驻、控制台窗口生命周期
├── make_icon.swift         # CoreGraphics 程序化生成 AppIcon.icns
├── build.sh                # 一键编译、生成图标、打包 .app 与签名脚本
├── AdversarialTests.swift  # 9 项典型风控陷阱对抗测试
└── LICENSE                 # MIT License
```

---

## License

[MIT](./LICENSE)

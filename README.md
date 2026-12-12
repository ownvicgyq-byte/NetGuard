<p align="right">
  <strong>简体中文</strong> | <a href="./README_EN.md">English</a>
</p>

# 网络哨兵 · NetGuard (macOS)

[![Release macOS DMG](https://github.com/ownvicgyq-byte/NetGuard/actions/workflows/release.yml/badge.svg)](https://github.com/ownvicgyq-byte/NetGuard/actions/workflows/release.yml)
[![Latest Release](https://img.shields.io/github/v/release/ownvicgyq-byte/NetGuard?label=Download%20DMG)](https://github.com/ownvicgyq-byte/NetGuard/releases/latest)
[![Platform](https://img.shields.io/badge/macOS-14.0%2B%20Universal-blue.svg)](https://github.com/ownvicgyq-byte/NetGuard/releases)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](./LICENSE)

一款为 **ChatGPT / Codex / AI 重度用户** 打造的原生 macOS 轻量级网络环境与风控预警工具（纯 SwiftUI + AppKit，零外部依赖，物理内存仅 ~38 MB）。

提供 **置顶可拖动磨砂悬浮窗**、**顶部菜单栏状态指示器** 以及 **完整可视化控制台**，实时监测出口 IP 纯净度（ASN 家宽/机房识别）、IPv4/IPv6 泄露、机场二次劫持分流、延迟波动，内置 **隐蔽静默巡检模式** 与 **一键安全完全退出 ChatGPT / Codex**。

---

## 核心特性

- **ASN 住宅 / 机房 / 高危代理识别（v1.1 新增）**
  - 自动查询出口 IP 的 **ASN、ISP / 组织名称、所在城市与网络属性**，实时区分：
    - `家宽/ISP`（住宅宽带）
    - `移动蜂窝`（移动网络）
    - `商业机房`（VPS / 云主机 / 数据中心，如 AWS、Linode、DigitalOcean、Vultr 等，风险 `+25`）
    - `高危代理`（公开代理 / 代理段 / 机场中转池，风险 `+40`）
  - 内置按 IP 缓存机制：只要出口 IP 未发生变化，后台不会重复请求外部情报接口；双源兜底（`ip-api.com` 主查询 + `ipinfo.io` 备用）。
- **隐蔽静默巡检模式（v1.1 新增，默认开启）**
  - 开启后，后台定时自动巡检**仅检测本机代理 / TUN 状态、Cloudflare 边缘出口与缓存的 ASN 情报**，**全程零请求触达 `chatgpt.com` / `ws.chatgpt.com` / `status.openai.com`**，彻底消除高频心跳探测引发的风控顾虑。
  - 当你需要实测 ChatGPT 建连速度或 WebSocket 流式通道时，只需点击「**全量检测**」即可发起一次完整的匿名端到端探针。
- **双形态置顶悬浮窗（自由拖动 + 位置记忆）**
  - **完整卡片模式**：展示 ChatGPT 出口 IP、IPv4/IPv6 与家宽/机房徽章、ASN/ISP 信息、地区/机房、普通出口一致性比对、ChatGPT / WS 延迟（或静默巡检状态）、代理模式（TUN / 系统代理）、OpenAI 官方状态、最近 30 次延迟趋势折线图与风险诊断。
  - **极简胶囊模式**：一键收起成悬浮小胶囊，常驻全桌面不遮挡工作区。
- **0–100 风控危险度实时评分引擎**
  - 🟢 **安全 (0–25)**：固定支持地区住宅 IPv4、无分流劫持、TUN 正常、延迟健康
  - 🟡 **注意 (26–59)**：商业机房 / VPS 出口、延迟偏高、仅系统代理未开 TUN、单次 IP 偏离基准、OpenAI 官方波动
  - 🔴 **高危 (60–100)**：
    - 出口为 **IPv6**（特别是 `2001:470::` HE 免费 IPv6 隧道）
    - 出口为 **高危代理 / 机场段 IP** 并伴随 IP 跳变或劫持
    - 出口 IP **频繁跳变 / 跨国漂移**
    - **OpenAI 流量被二次劫持分流**（ChatGPT 出口与普通出口不一致）
    - 出口落入 OpenAI **不支持地区**（如 `CN`、`HK`、`MO` 等）或未开代理直连
    - 建连严重卡顿（`>4.5s`，如 DNS 5 秒超时）或断连
- **完整控制台（3 大视图）**
  - **实时监控**：大号风险分仪表盘、ASN/ISP 归属与家宽/机房标签、出口 IP 对比、基准 IP 锁定、延迟趋势图、风险诊断明细
  - **检测记录**：保留最近 60 条探测流水（时间、风险分、巡检模式、IP、网络属性、地区、延迟、诊断摘要）
  - **偏好设置**：开机自启（macOS LaunchAgent）、隐蔽静默巡检开关、悬浮窗显示/形态/置顶/透明度、多档自动扫描频率（`10秒 / 15秒 / 30秒 / 1分钟 / 5分钟 / 10分钟 / 30分钟 / 仅手动`）、高危/IP 变动声音提醒
- **一键安全完全退出 Codex / ChatGPT**
  - 切节点或关代理前一键执行：先优雅退出 `ChatGPT.app`（保证 SQLite 正常落盘）→ 精准清理残余 `Codex` / `cua_node` / `computer-use` 后台子进程 → 自动移除过期 `SingletonLock` 死锁文件 → 核验进程归零。
- **隐私与安全**
  - 所有探针均为**纯匿名请求**，绝不携带任何登录 Cookie、Token 或本地 `auth.json`。

---

## 安装方式

### 方式一：直接下载安装包（推荐）

前往 [GitHub Releases](https://github.com/ownvicgyq-byte/NetGuard/releases/latest) 下载最新的 `NetGuard-v*-macOS-Universal.dmg`（原生支持 Apple Silicon & Intel，要求 macOS 14.0+）：

1. 双击打开 `.dmg`，将 **网络哨兵.app** 拖入 `Applications` 文件夹。
2. 由于个人开源项目未购买 Apple 付费公证证书（采用 ad-hoc 签名），首次打开若提示「无法验证开发者」，在终端执行一次以下命令解除隔离即可：
   ```bash
   xattr -cr /Applications/网络哨兵.app
   ```

### 方式二：从源码一键编译打包

**环境要求**：macOS 14.0+、Xcode Command Line Tools（`xcode-select --install`）

```bash
git clone https://github.com/ownvicgyq-byte/NetGuard.git
cd NetGuard
chmod +x build.sh
./build.sh
```

编译完成后会在 `~/Desktop/网络哨兵.app` 生成带图标并已签名的独立 macOS 应用，直接双击即可运行。如需打包 Universal（`arm64` + `x86_64`）版本：

```bash
UNIVERSAL=true ./build.sh
```

### 运行风控引擎对抗测试（11 项用例）

```bash
swiftc -parse-as-library -framework AppKit -framework SwiftUI -framework Combine \
  Models.swift NetworkMonitor.swift AdversarialTests.swift -o /tmp/netguard_test && \
  /tmp/netguard_test && rm -f /tmp/netguard_test
```

---

## 项目结构

```text
NetGuard/
├── .github/workflows/
│   └── release.yml         # GitHub Actions 自动测试、编译 Universal .app 并打包 .dmg 发布
├── Models.swift            # 数据模型、IP 住宅/机房分类、巡检模式与风险等级定义
├── NetworkMonitor.swift    # 异步网络探针、ASN 情报查询缓存、隐蔽静默模式、风控引擎与 Codex 安全退出
├── HUDViews.swift          # 磨砂悬浮窗（胶囊/卡片）、ASN 徽章、原生拖拽层、延迟折线图
├── ConsoleView.swift       # 独立控制台窗口（实时监控 / 检测记录 / 偏好设置）
├── AppMain.swift           # NSPanel 悬浮窗管理、菜单栏常驻、控制台窗口生命周期
├── make_icon.swift         # CoreGraphics 程序化生成 AppIcon.icns
├── build.sh                # 一键编译（支持原生 / Universal）、生成图标、打包 .app 与签名
├── AdversarialTests.swift  # 11 项典型风控陷阱、机房识别与静默模式对抗测试
├── README_EN.md            # English Documentation
└── LICENSE                 # MIT License
```

---

## License

[MIT](./LICENSE)

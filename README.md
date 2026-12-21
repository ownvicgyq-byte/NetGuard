<p align="right">
  <strong>简体中文</strong> | <a href="./README_EN.md">English</a>
</p>

# 网络哨兵 · NetGuard (macOS & Windows)

[![Release macOS & Windows](https://github.com/ownvicgyq-byte/NetGuard/actions/workflows/release.yml/badge.svg)](https://github.com/ownvicgyq-byte/NetGuard/actions/workflows/release.yml)
[![Latest Release](https://img.shields.io/github/v/release/ownvicgyq-byte/NetGuard?label=Download%20macOS%20%2F%20Windows)](https://github.com/ownvicgyq-byte/NetGuard/releases/latest)
[![Platform](https://img.shields.io/badge/Platform-macOS%2014%2B%20%7C%20Windows%2010%2F11-blue.svg)](https://github.com/ownvicgyq-byte/NetGuard/releases)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](./LICENSE)

一款为 **ChatGPT / Codex / AI 重度用户** 打造的跨平台原生轻量级网络环境与风控预警工具（macOS 为纯 SwiftUI + AppKit，Windows 为原生 .NET 8 WPF 独立单文件 `.exe`，均无需额外外部依赖，支持中/英双语 UI）。

提供 **置顶可拖动磨砂悬浮窗**、**顶部菜单栏状态指示器** 以及 **完整可视化控制台**，实时监测出口 IP 纯净度（ASN 家宽/机房识别）、IPv4/IPv6 泄露、分流劫持、DNS/TCP/TLS/TTFB 耗时拆解与时区一致性，支持 **Clash / Mihomo 节点只读联动**、**隐蔽静默巡检模式**、**macOS 原生系统通知** 与 **一键安全完全退出 ChatGPT / Codex**。

---

## 界面预览

<p align="center">
  <img src="./docs/preview-hud.png" alt="NetGuard Bilingual Floating HUD Preview" width="760" />
</p>
<p align="center">
  <em>双语置顶磨砂悬浮窗：极简胶囊 + 完整卡片（简体中文 / English 实时切换）</em>
</p>

<p align="center">
  <img src="./docs/preview-console.png" alt="NetGuard Console Overview" width="780" />
</p>
<p align="center">
  <em>可视化控制台：风险仪表盘、ASN 家宽标识、Clash 节点联动、四段耗时拆解、时区/DNS 一致性体检与安全退出</em>
</p>

<p align="center">
  <img src="./docs/preview-traffic.png" alt="NetGuard Proxy Traffic Audit" width="780" />
</p>
<p align="center">
  <em>双引擎梯子流量审计：剔除 DIRECT 直连只精算代理额度，展开查看具体域名并一键复制 DIRECT 排除规则</em>
</p>

---

## 核心特性

- **双引擎梯子流量审计（v1.3 新增）**
  - **Clash / Mihomo 代理精算模式**：对接本地 `/connections` API，**自动剔除 `DIRECT` / `REJECT` 直连，只精确统计真正消耗代理额度的应用与具体域名**（按连接 ID 做差值累计，短连接断开也不会漏算）。
  - **macOS 原生 `nettop` 免配置兜底**：未开启 Clash 外部控制或使用其他代理软件时自动无缝回退，免 `sudo` 追踪全机进程增量排行。
  - **防偷跑止损工具**：展开应用即可查看命中的具体域名与分流规则，点击**「直连规则 / 复制域名直连」**一键生成标准 Clash `DIRECT` 规则；支持单应用超额耗流原生通知提醒（`50/100/300/500 MB`），**严守底线绝不自动杀进程**。
  - **悬浮窗轻量速率条**：悬浮窗底部实时展示已用代理流量、下载速率与头号耗流应用，一键直达审计页。
- **中 / 英双语 UI 国际化（v1.2 新增）**
  - 支持 `跟随系统 / 简体中文 / English` 实时无缝切换，悬浮窗、控制台、菜单栏、风险诊断明细与系统通知全链路同步本地化。
- **macOS 原生系统通知 & 一键检查更新（v1.2 新增）**
  - 风险升至高危、发生跨国 IP 漂移或出口降级为商业机房/代理段时，主动推送原生 macOS 横幅通知（带去重冷却防刷屏）。
  - **安全底线**：所有警报**仅作通知提醒，绝不自动强杀用户的 Codex、ChatGPT 或任何系统进程**。
  - 内置 GitHub Releases 一键检查更新（菜单栏 & 控制台偏好设置均可触发），发现新版本可直接跳转下载最新 Universal `.dmg`。
- **代理生态只读联动 · Clash / Mihomo（v1.2 新增）**
  - 支持 HTTP External Controller（如 `http://127.0.0.1:9097`）与 Unix Socket（如 Clash Verge Rev 的 `verge-mihomo.sock`），提供一键「自动探测」。
  - 严格只读查询当前命中的代理链最终节点名称、协议类型与 `Rule / Global / Direct` 模式，直接展示在悬浮窗与控制台。
- **深度网络体检（v1.2 新增）**
  - **四段可视化耗时拆解**：单次探测自动拆解 `DNS` / `TCP` / `TLS` / `首包等待` 毫秒占比，一眼定位是“节点拥堵”还是“本地 DNS 5 秒回退超时”。
  - **环境一致性与 DNS 健康体检**：实时比对本机系统时区与出口 IP 时区偏移量，并解析系统 `resolver #1` 判断 `Fake-IP` 接管状态与未开 TUN 时的国内 DNS 泄露风险。
- **ASN 住宅 / 机房 / 高危代理识别**
  - 自动查询出口 IP 的 **ASN、ISP / 组织名称、所在城市与时区**，区分 `家宽/ISP`、`移动蜂窝`、`商业机房`（风险 `+25`）与 `高危代理`（风险 `+40`）；按 IP 自动缓存，支持 `ip-api.com` + `ipinfo.io` 双源兜底。
- **隐蔽静默巡检模式（默认开启）**
  - 后台定时巡检仅检测本机代理 / TUN、Cloudflare 边缘出口与缓存 ASN 情报，**全程零请求触达 `chatgpt.com` / `ws.chatgpt.com` / `status.openai.com`**；需要实测 OpenAI 端到端速度时点击「全量检测」即可。
- **一键安全完全退出 Codex / ChatGPT（仅手动触发）**
  - 切节点或关代理前手动点击：优雅退出 `ChatGPT.app` → 精准清理残余 `Codex` / `computer-use` 子进程 → 清除过期 `SingletonLock` 死锁文件 → 核验进程归零。
- **0–100 风控危险度实时评分引擎**
  - 🟢 **安全 (0–25)**：固定支持地区住宅 IPv4、无分流劫持、TUN 正常、延迟健康
  - 🟡 **注意 (26–59)**：商业机房 / VPS 出口、延迟偏高、仅系统代理未开 TUN、单次 IP 偏离基准、OpenAI 官方波动
  - 🔴 **高危 (60–100)**：IPv6（含 HE `2001:470::` 隧道）、高危代理段、跨国 IP 漂移 / 频繁跳变、OpenAI 流量分流劫持、不支持地区（`CN` / `HK` / `MO` 等）、DNS 超时卡顿或断连

---

## 安装方式

### 方式一：直接下载预编译安装包（推荐）

前往 [GitHub Releases](https://github.com/ownvicgyq-byte/NetGuard/releases/latest) 按系统下载最新版：

#### Windows 10 / 11 (x64)
1. 下载 `NetGuard-v*-Windows-x64.exe`（独立单文件绿色版，已内置运行时，**无需安装 .NET**，双击即用）或 `NetGuard-v*-Windows-x64.zip`。
2. 首次运行如遇 Windows SmartScreen 提示“Windows 已保护你的电脑”（个人开源版本未购买付费代码签名证书），点击 **「更多信息 → 仍要运行」** 即可。

#### macOS 14.0+ (Apple Silicon & Intel Universal)
1. 下载 `NetGuard-v*-macOS-Universal.dmg`，双击打开后将 **网络哨兵.app** 拖入 `Applications` 文件夹。
2. 首次打开若提示「无法验证开发者」（ad-hoc 签名），在终端执行一次解除隔离即可：
   ```bash
   xattr -cr /Applications/网络哨兵.app
   ```

### 方式二：从源码编译

#### Windows（需要 .NET 8 SDK）
```powershell
git clone https://github.com/ownvicgyq-byte/NetGuard.git
cd NetGuard

# 运行 19 项核心风控与流量审计测试
dotnet run --project windows/NetGuard.Tests/NetGuard.Tests.csproj -c Release

# 编译为独立单文件 NetGuard.exe
dotnet publish windows/NetGuard.Windows/NetGuard.Windows.csproj `
  -c Release -r win-x64 --self-contained true `
  -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true `
  -o windows/publish/win-x64
```

#### macOS（需要 macOS 14.0+ 与 Xcode Command Line Tools）
```bash
git clone https://github.com/ownvicgyq-byte/NetGuard.git
cd NetGuard
chmod +x build.sh
./build.sh
```

编译完成后会在 `~/Desktop/网络哨兵.app` 生成带图标并已签名的独立 macOS 应用。如需打包 Universal（`arm64` + `x86_64`）版本：

```bash
UNIVERSAL=true ./build.sh
```

### 运行 macOS 风控引擎对抗测试（19 项用例）

```bash
swiftc -parse-as-library \
  -framework AppKit -framework SwiftUI -framework Combine -framework UserNotifications \
  Localization.swift Models.swift TrafficMonitor.swift NetworkMonitor.swift AdversarialTests.swift \
  -o /tmp/netguard_test && /tmp/netguard_test && rm -f /tmp/netguard_test
```

---

## 项目结构

```text
NetGuard/
├── .github/workflows/
│   ├── ci.yml              # 双平台 Push/PR 自动化构建与 19 项测试门禁
│   └── release.yml         # macOS Universal .dmg + Windows x64 .exe/.zip 自动发布
├── windows/                # Windows 10/11 原生客户端 (.NET 8 WPF)
│   ├── NetGuard.sln        # Visual Studio / dotnet 解决方案
│   ├── NetGuard.Core/      # 跨平台核心库（双语/模型/风控引擎/Clash 联动/流量审计）
│   ├── NetGuard.Windows/   # WPF 悬浮窗、系统托盘、四标签控制台与 Windows 原生探针
│   └── NetGuard.Tests/     # Windows 端 19 项自动化对抗与流量审计测试
├── docs/                   # 脱敏实机预览图（中/英双语 HUD、控制台与流量审计）
├── Localization.swift      # 零依赖中/英双语本地化引擎
├── Models.swift            # 数据模型、ASN 分类、耗时拆解、流量审计与 Clash 节点模型
├── TrafficMonitor.swift    # 双引擎流量审计（Clash /connections 精算 + nettop 兜底 + DIRECT 规则生成）
├── NetworkMonitor.swift    # 异步探针、原生通知、更新检查、Clash 只读联动、风控引擎与手动安全退出
├── HUDViews.swift          # 磨砂悬浮窗（胶囊/卡片）、速率条、ASN/Clash 徽章、原生拖拽层与折线图
├── ConsoleView.swift       # 独立控制台（实时监控 / 流量审计 / 检测记录 / 偏好设置）
├── AppMain.swift           # NSPanel 悬浮窗管理、双语菜单栏常驻、控制台窗口生命周期
├── make_icon.swift         # CoreGraphics 程序化生成 AppIcon.icns
├── build.sh                # 一键编译（支持原生 / Universal）、生成图标、打包 .app 与签名
├── AdversarialTests.swift  # 19 项风控陷阱、DNS 慢解析、双语输出、Clash 代理链与流量精算测试
├── README_EN.md            # English Documentation
└── LICENSE                 # MIT License
```

---

## License

[MIT](./LICENSE)

<p align="right">
  <a href="./README.md">简体中文</a> | <strong>English</strong>
</p>

# NetGuard · 网络哨兵 (macOS)

[![Release macOS DMG](https://github.com/ownvicgyq-byte/NetGuard/actions/workflows/release.yml/badge.svg)](https://github.com/ownvicgyq-byte/NetGuard/actions/workflows/release.yml)
[![Latest Release](https://img.shields.io/github/v/release/ownvicgyq-byte/NetGuard?label=Download%20DMG)](https://github.com/ownvicgyq-byte/NetGuard/releases/latest)
[![Platform](https://img.shields.io/badge/macOS-14.0%2B%20Universal-blue.svg)](https://github.com/ownvicgyq-byte/NetGuard/releases)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](./LICENSE)

A lightweight, native macOS network environment monitor and risk-alert HUD built for **ChatGPT / Codex / AI power users** (pure SwiftUI + AppKit, zero third-party dependencies, ~38 MB physical RAM, live Bilingual UI).

NetGuard pairs a **draggable frosted floating HUD**, a **menu bar indicator**, and a **full visual console** to watch exit IP purity (ASN residential vs. datacenter/proxy classification), IPv4/IPv6 leaks, split-tunnel hijacking, DNS/TCP/TLS/TTFB timing breakdowns, and timezone/DNS consistency—with **read-only Clash / Mihomo node integration**, **Stealth Mode**, **native macOS notifications**, and **manual One-Click Safe Quit for ChatGPT / Codex**.

---

## Visual Preview

<p align="center">
  <img src="./docs/preview-hud.png" alt="NetGuard Bilingual Floating HUD Preview" width="760" />
</p>
<p align="center">
  <em>Bilingual Frosted Floating HUD: Compact Pill & Expanded Card (live Chinese / English switching)</em>
</p>

<p align="center">
  <img src="./docs/preview-console-en.png" alt="NetGuard Console Overview (English)" width="780" />
</p>
<p align="center">
  <em>Visual Console: Risk Gauge, ASN Residential Badge, Clash Node Display, Timing Breakdown, Timezone/DNS Health & Safe Quit</em>
</p>

<p align="center">
  <img src="./docs/preview-traffic.png" alt="NetGuard Dual-Engine Proxy Traffic Audit" width="780" />
</p>
<p align="center">
  <em>Dual-Engine Proxy Traffic Audit: excludes DIRECT traffic to measure true proxy consumption, inspect per-app domains & copy Clash DIRECT rules</em>
</p>

---

## Key Features

- **Dual-Engine Proxy Traffic Audit (New in v1.3)**
  - **Clash / Mihomo Proxy-Only Precision**: Queries local `/connections` API, **automatically excludes `DIRECT` / `REJECT` traffic**, and tracks per-connection deltas so short-lived connections never lose bytes.
  - **Zero-Config `nettop` Fallback**: Seamlessly falls back to macOS native `nettop` (no `sudo` required) when Clash External Controller isn't enabled, tracking live per-process deltas.
  - **Bandwidth Leak Controls (Non-Destructive)**: Expand any app to see exact domains & matched rules, copy ready-to-paste Clash `PROCESS-NAME` / `DOMAIN-SUFFIX` `DIRECT` rules in one click, and enable per-app high-usage native alerts (`50/100/300/500 MB`)—**never auto-killing any process**.
  - **HUD Live Traffic Strip**: Optional single-line footer strip showing session proxy usage, live download speed, and the top consumer app.
- **Live Bilingual UI Localization (v1.2)**
  - Seamlessly switch between `System`, `简体中文`, and `English` with zero restart across the floating HUD, Console, Menu Bar, risk diagnostics, and notifications.
- **Native macOS Notifications & One-Click Update Check (New in v1.2)**
  - Sends native macOS banners (with anti-spam cooldown) on High-Risk transitions, cross-country IP drift, or exit downgrades to datacenter/proxy subnets.
  - **Strict Safety Guarantee**: Alerts are **notification-only** and will **NEVER** automatically terminate Codex, ChatGPT, or any system process.
  - Built-in one-click GitHub Releases update check from both the Menu Bar and Console Preferences.
- **Read-Only Clash / Mihomo Ecosystem Integration (New in v1.2)**
  - Supports HTTP External Controllers (e.g., `http://127.0.0.1:9097`) and Unix Sockets (such as Clash Verge Rev's `verge-mihomo.sock`) with one-click **Auto-Detect**.
  - Recursively resolves the active leaf proxy node name, protocol (`VLESS`, `Trojan`, etc.), and routing mode (`Rule` / `Global` / `Direct`) directly on the HUD and Console.
- **Deep Network Diagnostics (New in v1.2)**
  - **4-Stage Segmented Timing Bar**: Breaks every probe down into `DNS` / `TCP` / `TLS` / `Server Wait` in milliseconds to immediately distinguish local DNS fallback timeouts from congested nodes.
  - **Timezone & DNS Consistency Check**: Compares local macOS timezone against the exit IP's timezone offset and inspects system `resolver #1` for `Fake-IP` routing vs. domestic DNS leak risks.
- **ASN Residential / Datacenter / Proxy IP Intelligence**
  - Classifies exit IPs into `Residential`, `Mobile`, `Datacenter` (`+25` risk), and `Proxy/VPN` (`+40` risk) with ASN/ISP/city metadata, per-IP caching, and `ip-api.com` + `ipinfo.io` dual-provider fallback.
- **Stealth Mode Background Polling (Enabled by Default)**
  - Scheduled checks only probe local proxy/TUN state, Cloudflare edge trace, and cached ASN intel—making **zero requests to `chatgpt.com`, `ws.chatgpt.com`, or `status.openai.com`**. Trigger a manual **Full Check** whenever you want end-to-end OpenAI latency diagnostics.
- **One-Click Safe Quit for Codex / ChatGPT (Manual Only)**
  - Before switching nodes or disabling your proxy: gracefully quits `ChatGPT.app` → terminates lingering `Codex` / `computer-use` helpers → removes stale `SingletonLock` files → verifies zero residual processes.

---

## Installation

### Option 1: Download Prebuilt `.dmg` (Recommended)

Grab the latest `NetGuard-v*-macOS-Universal.dmg` from [GitHub Releases](https://github.com/ownvicgyq-byte/NetGuard/releases/latest) (Universal binary for Apple Silicon & Intel, requires macOS 14.0+):

1. Open the `.dmg` and drag **网络哨兵.app** into `Applications`.
2. Because this open-source build is ad-hoc signed (without a paid Apple Developer notarization certificate), clear macOS Gatekeeper quarantine once if prompted:
   ```bash
   xattr -cr /Applications/网络哨兵.app
   ```

### Option 2: Build from Source

**Requirements**: macOS 14.0+, Xcode Command Line Tools (`xcode-select --install`)

```bash
git clone https://github.com/ownvicgyq-byte/NetGuard.git
cd NetGuard
chmod +x build.sh
./build.sh
```

This generates a signed standalone app bundle with its icon at `~/Desktop/网络哨兵.app`. To build a Universal (`arm64` + `x86_64`) bundle:

```bash
UNIVERSAL=true ./build.sh
```

### Run Risk Engine Adversarial Tests (19 Cases)

```bash
swiftc -parse-as-library \
  -framework AppKit -framework SwiftUI -framework Combine -framework UserNotifications \
  Localization.swift Models.swift TrafficMonitor.swift NetworkMonitor.swift AdversarialTests.swift \
  -o /tmp/netguard_test && /tmp/netguard_test && rm -f /tmp/netguard_test
```

---

## Project Structure

```text
NetGuard/
├── .github/workflows/
│   └── release.yml         # GitHub Actions CI: 19 tests, Universal .app build & .dmg Release
├── docs/                   # Anonymized live-rendered HUD, Console & Traffic Audit screenshots
├── Localization.swift      # Zero-dependency Chinese / English localization engine
├── Models.swift            # Data models, ASN intel, timing breakdown, traffic audit & Clash models
├── TrafficMonitor.swift    # Dual-engine traffic auditor (Clash /connections + nettop fallback + DIRECT rules)
├── NetworkMonitor.swift    # Async probes, native notifications, update check, Clash API & risk engine
├── HUDViews.swift          # Frosted floating HUD (pill/card), traffic strip, ASN/Clash badges & sparkline
├── ConsoleView.swift       # Standalone Console (Overview / Traffic Audit / Logs / Preferences)
├── AppMain.swift           # NSPanel HUD controller, bilingual menu bar & window lifecycle
├── make_icon.swift         # Programmatic CoreGraphics AppIcon.icns generator
├── build.sh                # One-command build script (native or Universal), icon & ad-hoc signing
├── AdversarialTests.swift  # 19 tests (risk traps, slow DNS, i18n, Clash chain & traffic accounting)
├── README.md               # 中文文档
└── LICENSE                 # MIT License
```

---

## License

[MIT](./LICENSE)

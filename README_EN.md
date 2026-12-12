<p align="right">
  <a href="./README.md">简体中文</a> | <strong>English</strong>
</p>

# NetGuard · 网络哨兵 (macOS)

[![Release macOS DMG](https://github.com/ownvicgyq-byte/NetGuard/actions/workflows/release.yml/badge.svg)](https://github.com/ownvicgyq-byte/NetGuard/actions/workflows/release.yml)
[![Latest Release](https://img.shields.io/github/v/release/ownvicgyq-byte/NetGuard?label=Download%20DMG)](https://github.com/ownvicgyq-byte/NetGuard/releases/latest)
[![Platform](https://img.shields.io/badge/macOS-14.0%2B%20Universal-blue.svg)](https://github.com/ownvicgyq-byte/NetGuard/releases)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](./LICENSE)

A lightweight, native macOS network environment monitor and risk-alert HUD built for **ChatGPT / Codex / AI power users** (pure SwiftUI + AppKit, zero third-party dependencies, ~38 MB physical RAM footprint).

NetGuard combines a **draggable translucent floating HUD**, a **menu bar status indicator**, and a **full visual console** to continuously watch exit IP purity (ASN residential vs. datacenter/proxy classification), IPv4/IPv6 leaks, split-tunnel hijacking, and latency spikes—with **Stealth Mode** background polling and **One-Click Safe Quit for ChatGPT / Codex**.

---

## Key Features

- **ASN Residential / Datacenter / Proxy IP Intelligence (New in v1.1)**
  - Automatically inspects your exit IP's **ASN, ISP/Org, city/region, and network type**, classifying it in real time:
    - `Residential / ISP` (`家宽/ISP`)
    - `Mobile` (`移动蜂窝`)
    - `Datacenter / VPS` (`商业机房`, e.g., AWS, Linode, DigitalOcean, Vultr — adds `+25` risk)
    - `High-Risk Proxy` (`高危代理`, public proxy / relay pools — adds `+40` risk)
  - Built-in per-IP caching ensures external IP intelligence endpoints are only queried when your exit IP actually changes, with dual-provider fallback (`ip-api.com` primary + `ipinfo.io` backup).
- **Stealth Mode Background Polling (New in v1.1, Enabled by Default)**
  - Scheduled background checks **only inspect local proxy/TUN state, Cloudflare edge trace, and cached ASN intel**—making **zero requests to `chatgpt.com`, `ws.chatgpt.com`, or `status.openai.com`**, eliminating any concern about repetitive probing triggering rate limits or risk heuristics.
  - Whenever you want live ChatGPT TTFB and WebSocket streaming channel diagnostics, simply trigger a manual **Full Check (`全量检测`)**.
- **Dual-Form Floating Always-on-Top HUD (Draggable + Position Memory)**
  - **Expanded Card**: Displays exit IP, IPv4/IPv6 & ASN category badge, ISP/ASN label, region/colo, split-tunnel comparison against general traffic, ChatGPT/WS latency (or Stealth Mode status), proxy mode (TUN / System Proxy), OpenAI service status, a 30-sample latency sparkline, and risk diagnostics.
  - **Compact Capsule**: Collapses into a minimal floating pill that stays out of your way across all macOS Spaces.
- **0–100 Real-Time Risk Scoring Engine**
  - 🟢 **Safe (0–25)**: Stable supported-region residential IPv4, no split-tunnel hijacking, active TUN, healthy latency
  - 🟡 **Caution (26–59)**: Datacenter/VPS exit IP, elevated latency, System Proxy without TUN, single deviation from pinned baseline IP, OpenAI service degradation
  - 🔴 **High Risk (60–100)**:
    - **IPv6** exit (especially `2001:470::` HE free IPv6 tunnels)
    - **High-risk proxy / relay IP** combined with IP flapping or hijacking
    - **Frequent IP rotation / cross-country drift**
    - **OpenAI traffic split-hijacked** (ChatGPT exit IP diverges from general exit IP)
    - Unsupported OpenAI region (e.g., `CN`, `HK`, `MO`) or direct unproxied connection
    - Severe connection stall (`>4.5s`, e.g., DNS 5s fallback timeout) or disconnect
- **Full Console Window (3 Tabs)**
  - **Live Overview**: Risk gauge, ASN/ISP & IP category pill, exit IP comparison, baseline IP pinning, latency trend chart, diagnostic breakdown
  - **Probe Logs**: Keeps the latest 60 probe entries (timestamp, risk score, probe mode, IP, category, region, latency, summary)
  - **Preferences**: Launch at login (macOS LaunchAgent), Stealth Mode toggle, HUD visibility/style/pin/opacity, flexible refresh intervals (`10s / 15s / 30s / 1m / 5m / 10m / 30m / Manual`), high-risk & IP-change audio alerts
- **One-Click Safe Quit for Codex / ChatGPT**
  - Before switching proxy nodes or turning off your VPN: gracefully terminates `ChatGPT.app` (flushing SQLite cleanly) → cleans up lingering `Codex` / `cua_node` / `computer-use` child processes → removes stale `SingletonLock` files → verifies zero residual processes.
- **Privacy by Design**
  - Every network probe is **100% anonymous**—never sending cookies, session tokens, or local `auth.json` credentials.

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

### Run Risk Engine Adversarial Tests (11 Cases)

```bash
swiftc -parse-as-library -framework AppKit -framework SwiftUI -framework Combine \
  Models.swift NetworkMonitor.swift AdversarialTests.swift -o /tmp/netguard_test && \
  /tmp/netguard_test && rm -f /tmp/netguard_test
```

---

## Project Structure

```text
NetGuard/
├── .github/workflows/
│   └── release.yml         # GitHub Actions CI: tests, Universal .app build & .dmg Release
├── Models.swift            # Data models, ASN IP category, probe modes & risk levels
├── NetworkMonitor.swift    # Async network probes, cached ASN intel, Stealth Mode, risk engine & Safe Quit
├── HUDViews.swift          # Translucent floating HUD (capsule/card), ASN badge, native drag & sparkline
├── ConsoleView.swift       # Standalone Console window (Overview / Probe Logs / Preferences)
├── AppMain.swift           # NSPanel HUD controller, menu bar status item & window lifecycle
├── make_icon.swift         # Programmatic CoreGraphics AppIcon.icns generator
├── build.sh                # One-command build script (native or Universal), icon & ad-hoc signing
├── AdversarialTests.swift  # 11 adversarial risk, datacenter ASN & Stealth Mode tests
├── README.md               # 中文文档
└── LICENSE                 # MIT License
```

---

## License

[MIT](./LICENSE)

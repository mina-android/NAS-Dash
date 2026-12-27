<div align="center">

<img src="assets/app_icon.png" alt="NAS Dash Logo" width="112" height="112" />

# NAS Dash

[![Platform](https://img.shields.io/badge/Platform-Android-3DDC84?style=flat&logo=android&logoColor=white)](https://developer.android.com) [![Framework](https://img.shields.io/badge/Framework-Flutter%203.50.3-02569B?style=flat&logo=flutter&logoColor=white)](https://flutter.dev) [![Release](https://img.shields.io/badge/Release-v1.2.0-blue?style=flat)](https://github.com/mina-android/NAS-Dash/releases) [![Backend](https://img.shields.io/badge/Backend-TrueNAS%20SCALE%2025.10.8-0095D5?style=flat&logo=truenas&logoColor=white)](https://www.truenas.com) [![License](https://img.shields.io/badge/License-GPL--3.0-black?style=flat)](LICENSE)

<p align="center">
  A native Android dashboard and management client for TrueNAS SCALE servers, providing real-time WSS telemetry, read-only ZFS storage inspection, containerized application lifecycle controls, Wake-on-LAN recovery, Landscape Kiosk / OLED AOD mode, and TOFU certificate-pinned remote routing.
</p>

</div>

---

## Navigation

[Features](#features) &bull; [Downloads](#downloads) &bull; [Self Building & Local Setup](#self-building--local-setup) &bull; [Contribution](#contribution) &bull; [About the Developer](#about-the-developer) &bull; [Donate](#donate) &bull; [License](#license)

---

## Features

### Core Capabilities

- **Single Multiplexed WSS JSON-RPC 2.0 Transport**: Streams real-time CPU load (with `1m/5m/15m` load averages and per-core load chips), per-core thermals, ZFS ARC (hit % computed from live hit/miss counters, plus **ARC Free**) and physical memory breakdowns, network interface RX/TX throughput, disk I/O, active alerts, and background jobs over a single encrypted `wss://<host>/api/current` WebSocket (`TruenasRpcClient`), seeded once on connect by a single batched 60s `reporting.netdata_get_data` call. Replaces deprecated REST `/api/v2.0/*` polling to eliminate TrueNAS SCALE `25.10.8` `RESTAPIUsage` warnings and cut steady-state traffic by ~97%.
- **Live Sparklines & Health Summary**: Renders smooth `fl_chart` cubic spline sparklines (20-sample rolling buffers) for CPU load, RAM usage, and dual-line network RX/TX throughput. Includes a live AppBar health status dot (`Healthy` / `Warning` / `Critical`) opening a `HealthSummarySheet`, distinct **CPU Load** and **CPU Thermals** cards, a **UPS Power Monitor** card (when configured), and interactive dashboard drill-downs to Storage, Apps, and Settings.
- **Landscape Lock & Customizable Always-On Display (AOD)**: Locks orientation to landscape with `FLAG_KEEP_SCREEN_ON` wake-lock, `SystemUiMode.immersiveSticky`, a live top-bar telemetry cluster (active `LAN`/`VPN` route, phone battery percentage, and clock), a full-height frosted `LandscapeSideNavBar`, and 2-column masonry/grid layouts. After a configurable inactivity timeout (`15s` / `30s` / `60s` / `300s`), it transitions to a true-black (`#000000`) OLED desk display with 60-second burn-in pixel shifting, configurable dim factor, night tint (`Neutral` / `Amber` / `Red`), and selectable metric tiles.
- **Dynamic Server Status & Wake-on-LAN (WoL)**: Gates the shell on live server reachability, displaying dedicated views for **Server is Off**, **Server is Restarting** (3-minute wall-clock countdown with auto-reconnect), and **Server Offline or Disconnected**. Sends 102-byte UDP magic packets using auto-discovered (`interface.query`) or configured MAC addresses with VPN/subnet warnings, polling every 5 seconds for up to 3 minutes until online.
- **Customizable Collapsible Dashboard**: Provides 12 modular dashboard cards (automatically hiding unconfigured phantom cards like GPU/UPS) with drag-to-reorder, **Expand All / Collapse All**, **Compact / Full** size toggles, persistent single-line collapse states (`AnimatedCrossFade`), and clickable inline alert actions.
- **Read-Only ZFS Storage & Dataset Inspector**: Strictly read-only inspection of multi-vdev pools (`PoolDetailSheet` with scrub history, fragmentation, and accurate multi-vdev usable capacity), physical disks (`DiskDetailSheet` with search and sort by name/temp/size), hierarchical collapsible/searchable datasets (`DatasetDetailSheet` with compression, quota, recordsize, encryption badge, and snapshot counts), and OS boot pool wear (`BootPoolSheet`).
- **Containerized App Management**: Lists TrueNAS SCALE catalog apps in a scrollable `CustomScrollView` with search and status filters (`All`, `Running`, `Stopped`, `Updates`), **Start / Stop / Restart / Upgrade** actions with confirmation dialogs, batch **Upgrade All**, live `core.get_jobs` progress streaming, and a full **`AppDetailSheet`** featuring lazy-loaded upgrade changelogs (`app.upgrade_summary`), exposed ports, **Open Portal**, and **Copy Portal URL**.
- **Dual-Endpoint Routing & Quick Switcher**: Probes the primary LAN host first and falls back to a secondary VPN overlay host (NetBird, Tailscale, WireGuard), rewriting `0.0.0.0` / `localhost` / blank app portal hosts on both LAN and VPN routes. Includes a quick AppBar server switcher when 2+ profiles are saved.
- **Biometric Security & Host Controls**: Guards host Reboot and Shutdown behind fail-closed `local_auth` biometric / device PIN authentication with an explicit typed **`REBOOT` / `SHUTDOWN`** confirmation fallback when no biometric or PIN is enrolled, alongside a read-only **System Services** sheet, SMB share toggles with username-resolved ACL inspection, host power history, active jobs monitor, and user account inspection.

### Architecture, Security & Language

- **Per-Profile TOFU TLS Pinning**: Enforces `https://` and `wss://` (`android:usesCleartextTraffic="false"`, rejecting plaintext `http://` / `ws://` URLs) with host-scoped SHA-256 certificate fingerprint pinning (`TruenasTlsFactory`, zero global `HttpOverrides`). Pin mismatches halt reconnects and let the user explicitly inspect and trust updated fingerprints.
- **Local-First Encrypted Storage**: Server profiles and API keys remain on-device inside `flutter_secure_storage 11.2.0` (`resetOnError: true`, `migrateOnAlgorithmChange: true`), while UI preferences use `SharedPreferences`.
- **Battery & Background Efficiency**: Automatically pauses the WebSocket, telemetry timers, and 15-second battery polling when backgrounded or in portrait, and runs battery-aware 15-minute `WorkManager` alert and pool capacity warning checks (`requiresBatteryNotLow: true`).
- **English-Only & Zero Telemetry**: Intentionally English-only (no localization overhead) with zero analytics, crash reporters, or third-party tracking SDKs.

---

## Downloads

Official release packages are published under the [GitHub Releases](https://github.com/mina-android/NAS-Dash/releases) repository page.

| Platform | Architecture | Package Type | Download Link | Notes |
| :--- | :--- | :--- | :--- | :--- |
| **Android** | arm64-v8a | `.apk` | [Download (v1.2.0)](https://github.com/mina-android/NAS-Dash/releases/latest) | Modern 64-bit devices (recommended) |
| **Android** | armeabi-v7a | `.apk` | [Download (v1.2.0)](https://github.com/mina-android/NAS-Dash/releases/latest) | Legacy 32-bit devices |
| **Android** | x86_64 | `.apk` | [Download (v1.2.0)](https://github.com/mina-android/NAS-Dash/releases/latest) | Android emulators and x86 tablets |
| **Android** | Universal | `.apk` | [Download (v1.2.0)](https://github.com/mina-android/NAS-Dash/releases/latest) | Combined installer supporting all architectures |

---

## Self Building & Local Setup

### 1. Prerequisites

Ensure your development environment has the following software installed:

- **Flutter SDK**: `3.50.3` (stable)
- **Dart SDK**: `3.14.3` (bundled with Flutter `3.50.3`, `sdk: '>=3.12.0 <4.0.0'`)
- **Android Toolchain**: Gradle `9.3.1`, AGP `9.1.1`, Kotlin `2.4.0`
- **Android SDK**: `compileSdk 37`, `targetSdk 36`, `minSdk 26`
- **Java Development Kit**: JDK `17`
- **Git**: `2.30+`

### 2. Repository Setup

```bash
# Clone the repository
git clone https://github.com/mina-android/NAS-Dash.git

# Navigate into the project root
cd NAS-Dash

# Verify development environment
flutter doctor
```

### 3. Dependency Installation

```bash
# Fetch required dependencies
flutter pub get
```

### 4. Build Compilation

Release builds require `android/key.properties` with keystore credentials. For local unsigned/debug-signed testing, pass `-Pallow-debug-signing`:

```bash
# Compile universal and split-per-ABI release APKs (with android/key.properties)
flutter build apk --release
flutter build apk --split-per-abi

# Local release test build without keystore
flutter build apk --release -Pallow-debug-signing
```

Compiled binaries are generated inside `build/app/outputs/flutter-apk/`.

### 5. Running the Application Locally

```bash
# Connect a target device/emulator, then execute
flutter run --release
```

---

## Contribution

Contributions that improve stability, fix reproducible bugs, or improve documentation are welcome.

### Contribution Process

1. **Check Issues**: Review existing GitHub Issues to verify whether a problem or enhancement is already documented.
2. **Open a Discussion**: For substantial structural or architectural alterations (or newer TrueNAS SCALE API changes), open an issue first to discuss the design.
3. **Branching**: Branch off `main` using descriptive branch names (`fix/issue-description` or `feat/feature-name`).
4. **Code Quality**:
   - Ensure code passes static analysis: `flutter analyze`
   - Run unit and widget tests: `flutter test`
5. **Pull Request**: Open a pull request against `main` providing a clear breakdown of changes and relevant issue links.

---

## About the Developer

This project is authored and maintained by **mina-android**, focused on developing transparent, local-first utilities and privacy-conscious software.

[![Portfolio](https://img.shields.io/badge/Portfolio-mina--android-181717?style=flat&logo=cloudflare&logoColor=white)](https://portfolio.minaashraf285.workers.dev/) [![GitHub](https://img.shields.io/badge/GitHub-mina--android-181717?style=flat&logo=github&logoColor=white)](https://github.com/mina-android) [![Issues](https://img.shields.io/badge/Issues-Report%20a%20Bug-181717?style=flat&logo=github&logoColor=white)](https://github.com/mina-android/NAS-Dash/issues)

---

## Donate

Development and maintenance of this software are independent and self-supported. If this project helps you in your workflow, consider supporting development:

[![PayPal](https://img.shields.io/badge/PayPal-Donate-00457C?style=flat&logo=paypal&logoColor=white)](https://paypal.me/minaashraf285) [![GitHub Sponsors](https://img.shields.io/badge/GitHub%20Sponsors-Sponsor-EA4AAA?style=flat&logo=githubsponsors&logoColor=white)](https://github.com/sponsors/mina-android) [![Ko-fi](https://img.shields.io/badge/Ko--fi-Support-FF5E5B?style=flat&logo=kofi&logoColor=white)](https://ko-fi.com/minaashraf285)

---

## License

Distributed under the **GNU General Public License v3.0**. See the [`LICENSE`](LICENSE) file in the root directory for the complete legal text.

```text
Copyright (c) 2026 mina-android
Licensed under the GNU General Public License v3.0.
```

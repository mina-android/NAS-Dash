# NAS Dash System Architecture & Data Flow

This document provides a comprehensive blueprint of the **NAS Dash** (`nasdash` / `com.ma.nasdash`, `v1.2.0+4`) architecture, including layer-by-layer software structure, Mermaid data-flow diagrams, Riverpod `3.5.0` state pipelines, multiplexed WSS JSON-RPC 2.0 transport with TOFU TLS pinning, background alert monitoring, Material 3 (`material_ui 1.14.0`) frosted chrome, and read-only storage safety guardrails.

---

## 1. High-Level System Architecture

NAS Dash is an English-only Flutter/Dart application (`Flutter 3.50.3` / `Dart 3.14.3`) targeting Android (`minSdk 26`, `targetSdk 36`, `compileSdk 37`). It uses `flutter_riverpod 3.5.0` for reactive state management, a single multiplexed `dart:io` **WSS JSON-RPC 2.0** client (`TruenasRpcClient`) with per-profile **TOFU SHA-256 TLS pinning** (`TruenasTlsFactory`), `fl_chart 1.3.2` for sparkline visualizations, and `flutter_local_notifications 23.2.0` with upstream `workmanager 0.10.11` for background alert and pool-capacity monitoring.

```mermaid
flowchart TD
    subgraph UI ["Presentation Layer (material_ui 1.14.0 • Space Grotesk)"]
        Nav["AppShell (Portrait: NavigationBar | Landscape: LandscapeSideNavBar)"]
        FrostedTop["FrostedAppBar (48x48dp Pills • _LandscapeStatusCluster • Health Dot)"]
        Onboard["OnboardingScreen (Setup Wizard • HTTPS Check • TOFU Pin UI)"]
        StatusUI["ServerStatusScreen (Off / Offline / Restarting / Waking + WoL)"]
        Dash["DashboardScreen (12 Collapsible Cards • fl_chart Sparklines • UPS • HealthSummarySheet)"]
        StorageUI["StorageScreen (Read-Only Pools/Disks/Datasets • Detail Sheets • Search/Sort)"]
        AppsUI["AppsScreen (CustomScrollView • Search/Filters • AppDetailSheet • Upgrade All)"]
        SettingsUI["SettingsScreen (Monochrome Icons • Fail-Closed Biometrics • AOD • ServicesSheet)"]
        Shared["Shared UI (AppModalSheet • state_views.dart • GlassCard • FormatUtils)"]
    end

    subgraph State ["Riverpod 3.5.0 State & Notifier Layer"]
        NavProv["navigation_provider.dart (appTabIndexProvider / storageTabIndexProvider)"]
        AuthProv["AuthNotifier (Profiles, TOFU Pins, Route Probe, kSecureStorage)"]
        ConnProv["ServerConnectionNotifier (State Machine, 30m Refresh, 3m Reboot, Lifecycle)"]
        TelemProv["TelemetryNotifier (reporting.realtime/alert.list/core.get_jobs + 60s Slow Refresh)"]
        StorageProv["StorageNotifier (Read-Only Pools/Multi-VDEV/Disks/Datasets/Snapshots)"]
        AppsProv["AppsNotifier (AppJobAction, Lazy upgrade_summary, Restart, core.get_jobs Stream)"]
        SysProv["SystemNotifier (Boot Pool, Users, Shares, ACL, Jobs, Power, Audit, Services)"]
        LandProv["LandscapeModeNotifier, AodModeNotifier & DeviceTelemetryNotifier"]
        ThemeProv["ThemeSettingsNotifier (System/Dark/Light & Dynamic Color)"]
    end

    subgraph NativeBridge ["Native Android Platform Layer (Kotlin • MainActivity.kt)"]
        Biometrics["LocalAuthentication (local_auth 3.0.4 Fail-Closed + Typed Fallback)"]
        LocalNotif["NotificationService (23.2.0 • FNV-1a IDs • Dismiss Action • Pool Warnings)"]
        WorkMgr["BackgroundAlertWorker (Upstream workmanager 0.10.11 • 15m • Battery-Aware)"]
        DeviceChan["DeviceChannel (com.ma.nasdash/device: WakeLock, Brightness, Battery, getAppVersion)"]
        WolSvc["WakeOnLanService (RawDatagramSocket UDP Magic Packet + VPN/Subnet Warnings)"]
    end

    subgraph Transport ["Encrypted WSS Transport & Pinning Layer"]
        RpcClient["TruenasRpcClient (Single Multiplexed WSS JSON-RPC 2.0 • Backoff • Pause)"]
        TlsFactory["TruenasTlsFactory (Host-Scoped TOFU SHA-256 Pinning • No Global HttpOverrides)"]
        Failover["Dual-Endpoint Failover (LAN Primary <-> NetBird/VPN Secondary)"]
    end

    subgraph TrueNAS ["TrueNAS SCALE Server Backend (25.10.8)"]
        ZFS["ZFS Subsystem (Read-Only Pools, Datasets, Snapshots, Boot Pool)"]
        WSRPC["JSON-RPC 2.0 WebSocket API (wss://<host>/api/current)"]
        AppsMW["App Middleware (Docker Workloads • Lazy upgrade_summary)"]
    end

    UI -->|Selects State Slices| State
    UI -->|Uses| Shared
    State -->|Native Calls| NativeBridge
    State -->|Dispatches RPC / Subscribes| Transport
    RpcClient --> TlsFactory
    Transport -->|Pinned WSS Only| TrueNAS
```

---

## 2. Navigation & Layer Division

1. **4 Primary Destinations in `AppShell` (`appTabIndexProvider`)**:
   - **Dashboard**: 12 modular cards using `CollapsibleDashboardCard` (`AnimatedCrossFade` + `RepaintBoundary`, `borderRadius: 20.0`, animated chevron, and `headerActions` rendered outside the collapse tap target). Features distinct **CPU Load** and **CPU Thermals** cards, `fl_chart 1.3.2` cubic spline sparklines (CPU, RAM, dual-line Network RX/TX), nullable `'—'` display via `FormatUtils`, **UPS Power Monitor** (`UpsStatusWidget`), live AppBar `HealthLevel` status dot (`HealthSummarySheet`), phantom widget filtering, per-card `.select(...)` isolation, and interactive drill-downs into Storage (`storageTabIndexProvider`), Apps, and Settings.
   - **Storage**: Strictly **read-only** inspection of multi-vdev ZFS pools (`PoolDetailSheet`), physical disks (`DiskDetailSheet` with search and sort by Name / Temp / Size), hierarchical collapsible/searchable datasets (`DatasetDetailSheet` wrapped in `GlassCard` with encryption tooltips and read-only snapshot counts), and OS boot pool state. Preserves `state.value` across transient refresh failures.
   - **Apps**: Scrollable `CustomScrollView` with search and filter chips (`All`, `Running`, `Stopped`, `Updates`), SVG/raster icons (`AppIconWidget` with DPR-scaled `cacheWidth`/`cacheHeight`), confirmation dialogs for `Stop`, `Upgrade`, and `Upgrade All`, **Restart** support, `AppJobAction` enum progress via `core.get_jobs` stream, and **`AppDetailSheet`** (lazy `fetchUpgradeSummary`, exposed ports, Open/Copy portal URL with `resolveAppPortalUrl` rewriting on both LAN and VPN).
   - **Settings**: Unified control center with uniform neutral monochrome icons (`colorScheme.onSurfaceVariant`), dynamic `getAppVersion()`, fail-closed biometric power guard with typed `REBOOT`/`SHUTDOWN` fallback, server management with delete confirmations, **Landscape Kiosk & AOD** customization, pool warning threshold slider (`kPoolWarningThresholdKey`), read-only **System Services** (`ServicesSheet`), SMB share toggles + username-resolved ACL inspector (`SmbAclBottomSheet`), host power logs (`PowerLogsSheet`), active jobs (`ActiveJobsSheet`), boot pool (`BootPoolSheet`), app containers & ports (`AppResourceUsageSheet`), and users (`UsersSheet`).

2. **Transport, Request Reduction & TrueNAS `25.10.8` Compatibility**:
   - All REST `/api/v2.0/*` calls are removed; every feature shares a single multiplexed `TruenasRpcClient` on `wss://<host>[:port]/api/current`, cutting steady-state traffic from `180+ req/min` (overlapping REST loops) to `~2–6 WSS calls/min` (**~97% reduction**) and dropping per-call latency from `~1.4s` to `~190ms`.
   - Subscriptions (`reporting.realtime`, `alert.list`, `core.get_jobs`) route `collection_update` push events and auto-resubscribe with exponential backoff (`3s -> 6s -> 12s -> 30s -> 60s -> 5m` with jitter).
   - `TelemetryNotifier` runs a foreground-only 60s slow refresh (`disk.temperatures`, `pool.query`, `sharing.smb.query`, `boot.get_state`, `service.query`, `app.query`) with an in-flight guard and pauses cleanly in background.
   - Respects `25.10.8` constraints: `arcsize` replaces `zfs_arc_size`, `swap` removed, `device.get_info([{"type":"GPU"}])` parsed as a `List`, aggregate CPU read from `fields.cpu.cpu` (not `average`), flat `fields.memory` keys (`ARC Free` tile replaces `Cache / Swap`), ZFS `arcHitRatio` computed from `hits / (hits + misses)` (since `*_percentage` returns `0`), one-shot 60s batched `reporting.netdata_get_data` sparkline seed (`legend.indexOf(...)`), and no nonexistent `disk.smart*` / `smart.*` / `app.stat*` / `app.log*` or container CPU/RAM stats RPCs.

3. **Theming, Frosted Chrome, Landscape Lock & AOD**:
   - `material_ui 1.14.0` + `dynamic_color 2.1.0` adaptive Light/Dark palettes with System/Dark/Light switching and **Space Grotesk** (`google_fonts 9.0.0`) typography using `FontFeature.tabularFigures()` for live metrics.
   - `GlassCard` avoids `BackdropFilter` blur for smooth scrolling; frosted blur (`sigma: 18–20`) is reserved for `FrostedAppBar`, portrait `NavigationBar`, and landscape **`LandscapeSideNavBar`** (full-height equal-sized tiles replacing `NavigationRail`).
   - `AppShell` applies `SafeArea(left: false, top: false)` to the landscape content pane and pauses/resumes `TruenasRpcClient`, `TelemetryNotifier`, `ServerConnectionNotifier`, `AodModeNotifier`, and `DeviceTelemetryNotifier` (15s battery poll) with lifecycle transitions.
   - `AodModeNotifier` / `LandscapeAodOverlay` provide true-black (`#000000`) OLED desk display with 60s pixel shift, persisted timeout (`15s`/`30s`/`60s`/`300s`), dim factor (`0.05`–`0.90`), `AodNightTint` (`neutral`/`amber`/`red`), and selectable `AodMetricTile`s, always restoring brightness (`-1.0`) on touch, `onAppPaused()`, `MainActivity.onPause()`, or `onDestroy()`.

4. **Fail-Safe Startup, Storage Safety & Android Icon Topology**:
   - `main()` invokes `runApp()` immediately without blocking on native/network calls and with zero global `HttpOverrides`. Global `FlutterError.onError`, `PlatformDispatcher.instance.onError`, and theme-neutral `ErrorWidget.builder` prevent blank screens.
   - `NotificationService.instance.requestPermissions()` is deferred to `WidgetsBinding.instance.addPostFrameCallback` in `AppShell`; `kSecureStorage` uses `AndroidOptions(resetOnError: true, migrateOnAlgorithmChange: true)` (`flutter_secure_storage 11.2.0`).
   - All storage/pool/dataset/snapshot mutations remain strictly prohibited in the UI.
   - **Android Launcher & Notification Icon Scale (Authoritative)**:
     - Colored launcher icon (`assets/app_icon.png`): adaptive foreground (`ic_launcher_foreground.png`) strictly at **51% canvas height** on solid `#FFFFFF`; legacy icons (`ic_launcher.png`, `ic_launcher_round.png`) strictly at **66% canvas height** on solid `#FFFFFF`.
     - Monochrome adaptive icon (`ic_launcher_monochrome.png`): strictly at **51% canvas height** generated from `assets/adaptive_icon.png`.
     - Status bar notification icon (`ic_notification.png`): full-width **90% glyph scale** generated from `assets/adaptive_icon.png`, protected by `res/raw/keep.xml` and `isShrinkResources = false`.

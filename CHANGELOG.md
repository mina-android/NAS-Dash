# Changelog

All notable changes to the **NAS Dash** project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [1.2.0+4] - 2026-12-26

### Major Architecture: WSS JSON-RPC 2.0 Migration & Request Hammering Fix
- **Single Multiplexed WSS Client (`TruenasRpcClient`, `api_endpoints.dart`)**:
  - Replaced all deprecated REST `/api/v2.0/*` calls and the legacy WebSocket client with a single multiplexed **JSON-RPC 2.0 over TLS WebSocket** client (`wss://<host>[:port]/api/current`, `dart:io` `WebSocket`).
  - Eliminated TrueNAS SCALE `25.10.8` `RESTAPIUsage` deprecation warnings (`374` REST auth events/24h) and avoided upcoming `26.04` REST removal.
  - Reduced steady-state server traffic by **~97%** (from `180+ req/min` overlapping REST loops to `~2–6 WSS calls/min`) and lowered per-call middleware latency ~6–8× (`~1.4s` REST to `~190ms` WSS).
  - Replaced the 4-second 12-call REST polling loop with ref-counted `core.subscribe` push streams (`reporting.realtime`, `alert.list`, `core.get_jobs`) handling `collection_update` events, plus a foreground-only 60s slow refresh (`_isSlowFetching` in-flight guard) for `disk.temperatures`, `pool.query`, `sharing.smb.query`, `boot.get_state`, `service.query`, and `app.query`.
  - Dropped N+1 `app.upgrade_summary` fan-out from `fetchApps()` (now lazy-loaded in `AppDetailSheet`) and replaced 1.5s `core/get_jobs` polling with the shared `core.get_jobs` push stream.
  - Added exponential backoff with jitter (`3s -> 6s -> 12s -> 30s -> 60s -> 5m`), `WebSocket.pingInterval = 30s`, single `auth.login` fallback per socket, `withOneShot(...)` for probes/background worker, and clean `setPaused(bool)` / `dispose()` lifecycle management.
  - Fixed `ServerConnectionNotifier` teardown bug: benign metadata edits (such as WoL MAC auto-discovery) no longer recreate sockets or providers (`ServerProfile.sameConnectionTarget`).

### TrueNAS SCALE `25.10.8` Compatibility & Accurate Telemetry
- Removed deprecated/nonexistent endpoint calls (`disk.smart*`, `smart.*`, `app.stat*`, `app.log*`, and per-container CPU/RAM stats APIs).
- Replaced invalid `zfs_arc_size` with `arcsize` and dropped removed `swap` from `validNetdataGraphs`.
- Fixed `device.get_info([{"type": "GPU"}])` parsing for `List` responses so dedicated GPUs display accurately.
- Fixed live TrueNAS `25.10.8` `reporting.realtime` parsing:
  - Read aggregate CPU usage & temp from `fields.cpu.cpu` (not `average`) and exclude both `'cpu'` and `'average'` from `perCoreTempsByKey` / `perCoreUsageByKey` (`8 cores` instead of `9 sensors` with `No sensor`).
  - Parse flat `fields.memory` keys (`arc_size`, `arc_free_memory`, `arc_available_memory`, `physical_memory_total`, `physical_memory_available`) and replaced the empty `Cache / Swap` tile with real **`ARC Free`**.
  - Compute ZFS `arcHitRatio` from `demand_data_hits_per_second` / `demand_data_misses_per_second` (since `25.10.8` returns `0` for `demand_data_hit_percentage` even at 100% hits), leaving `null` (`'—'`) when idle.
  - Added `1m` / `5m` / `15m` Load Average pills and per-core `cpu0..cpu7` load chips on the **CPU Load** card.
  - Added a single batched **60s `reporting.netdata_get_data` sparkline seed** on connect (`~123ms`, never polled) indexed strictly by `legend.indexOf(...)`.
  - Aligned `totalNetRxBytesPerSec` / `totalNetTxBytesPerSec` virtual-interface filtering with sparkline history, updated `linkStatus` on `link_state` changes, and handled flat `fields.disks` aggregates.
- Removed all hardcoded fake telemetry fallbacks (`2.5%`, `41.0°C`, `98.4%`, synthetic memory ratios): unpopulated live values are nullable and display `'—'` via `FormatUtils`.
- Fixed `ZfsPool` multi-vdev usable capacity calculation across all data vdevs (`MIRROR`, `RAIDZ1`, `RAIDZ2`, `RAIDZ3`, `STRIPE`), fixing 2×2 mirror pools reporting ¼ capacity instead of ½.

### Security & Hardening
- **Per-Profile TOFU SHA-256 TLS Pinning (`TruenasTlsFactory`, `ServerProfile`, `OnboardingScreen`)**:
  - Removed global `HttpOverrides` (`_TrueNasHttpOverrides`) from `main.dart`.
  - Added host-scoped `TruenasTlsFactory` computing SHA-256 DER fingerprints (`crypto`), enforcing `pinnedCertSha256`, raising `TlsCertMismatchException` on mismatch, halting auto-reconnect on cert mismatch or auth failure, and adding **Trust New Fingerprint** / **Clear Pin** UI in `OnboardingScreen`.
  - Enforced `android:usesCleartextTraffic="false"` in `AndroidManifest.xml` and strictly rejected `http://` / `ws://` URLs via `ServerProfile.isInsecureHttp`.
- **Biometric Fail-Closed Guard (`local_auth 3.0.4`, `SettingsScreen`)**:
  - Migrated to `local_auth 3.0.4` named API (`biometricOnly: false, sensitiveTransaction: true`, no `AuthenticationOptions`).
  - Made authentication **fail closed**: catches `LocalAuthException` and any error returning `false` with SnackBar feedback, and falls back to a typed confirmation dialog requiring exact **`REBOOT`** or **`SHUTDOWN`** input when no biometric or device PIN is enrolled.
- **Additional Hardening & Safety**:
  - Added confirmation dialogs for `Delete Server` (both menu sites), `Stop App`, `Upgrade`, and `Upgrade All`.
  - Added deterministic 31-bit FNV-1a notification IDs replacing `hashCode` in `NotificationService`.
  - Added Gradle release signing guard in `android/app/build.gradle.kts` requiring `key.properties` (or explicit `-Pallow-debug-signing`).
  - Fixed `AppActionResult` timeout false-success reporting (`timedOut: true`).

### Dead Code & Legacy Dependency Removal
- Removed unused/replaced Dart dependencies: `dio`, `go_router`, `web_socket_channel`, `open_filex`, `path_provider`, `cupertino_icons`.
- Removed legacy Android/SMB artifacts: `jcifs-ng`, `bcprov-jdk18on`, `kotlinx-coroutines-android`, `SmbManager.kt`, `smb_platform_service.dart`, and unused SMB fields from `ServerProfile`.
- Removed deleted network clients (`truenas_http_client.dart`, `truenas_ws_client.dart`) and vendored `plugins/workmanager/` override (now using upstream `workmanager 0.10.11`).

### Dependency & Toolchain Upgrades
- **SDK & Android Toolchain**:
  - Flutter `3.50.3` / Dart `3.14.3` (`sdk: '>=3.12.0 <4.0.0'`)
  - Gradle `9.3.1`, AGP `9.1.1`, Kotlin `2.4.0`, Java/JVM `17`, `desugar_jdk_libs:2.1.5`
  - `compileSdk 37`, `targetSdk 36`, `minSdk 26`, `isShrinkResources = false`
- **Packages (resolved in `pubspec.lock`)**:
  - `flutter_riverpod 3.5.0` (migrated legacy notifiers/state providers to `package:flutter_riverpod/legacy.dart` and `.value` replacing `.valueOrNull`)
  - `material_ui 1.14.0` (migrated UI imports to `package:material_ui/material_ui.dart`)
  - `shared_preferences 2.5.6`, `flutter_secure_storage 11.2.0` (shared `kSecureStorage` with `resetOnError: true, migrateOnAlgorithmChange: true`; removed `encryptedSharedPreferences`)
  - `local_auth 3.0.4`, `crypto 3.0.8` (`^3.0.7` in `pubspec.yaml`)
  - `flutter_local_notifications 23.2.0` (named-parameter APIs), `workmanager 0.10.11` (upstream)
  - `fl_chart 1.3.2`, `intl 0.20.3`, `url_launcher 6.3.3`, `dynamic_color 2.1.0`, `google_fonts 9.0.0`, `flutter_svg 2.6.0`, `flutter_lints 6.0.0`

### Tier 1 & Tier 2 Features
- **Live `fl_chart 1.3.2` Sparklines**: Smooth cubic spline sparklines with `RepaintBoundary` in `CpuWidget`, `MemoryArcWidget`, and dual-line `NetworkTrafficWidget`.
- **Health Status Dot & Summary Sheet (`HealthSummarySheet`)**: Real-time `HealthLevel` AppBar indicator opening a modal summary of pools, active alerts, temps, and services.
- **Interactive Dashboard Drill-Downs (`navigation_provider.dart`)**: Shared `appTabIndexProvider` and `storageTabIndexProvider` allow tapping Pools/Disks/Apps/Shares cards to jump directly to the matching tab.
- **UPS Power Monitor (`UpsStatusWidget`)**: Displays live UPS battery %, load %, runtime, driver/port/mode, and status when configured (hidden automatically when absent).
- **System Services Status (`ServicesSheet` & `SharesServicesWidget`)**: Read-only view of running/stopped and auto-start status for system services with filter chips and refresh.
- **Read-Only Storage Detail Sheets & Search/Sort (`storage_detail_sheets.dart`, `storage_screen.dart`)**: Added `PoolDetailSheet` (multi-vdev topology, scrub history, fragmentation), `DiskDetailSheet` (serial, model, bus, slot, RPM/SSD, temp), `DatasetDetailSheet` (mountpoint, recordsize, compression, quota, reservation, encryption tooltip, snapshot count), Disk search & sort (Name / Temp / Size), and Dataset search + collapsible tree.
- **App Detail Sheet & Restart Action (`app_detail_sheet.dart`, `apps_screen.dart`)**: Full description, lazy `fetchUpgradeSummary` changelog & available versions, exposed ports, **Restart** app action (`AppJobAction` enum), **Open Portal**, and **Copy Portal URL** (with `resolveAppPortalUrl` fixing `0.0.0.0`/`localhost`/blank hosts on both LAN and VPN).
- **Dashboard Customizer & AOD Settings**: Added **Expand All / Collapse All**, per-card **Compact / Full** toggle, dynamic `getAppVersion()` in Settings, quick AppBar server switcher (when 2+ profiles exist), and persisted **Landscape Kiosk & AOD** customization (timeout `15s`/`30s`/`60s`/`300s`, dim slider `0.05`–`0.90`, `AodNightTint` `neutral`/`amber`/`red`, and selectable `AodMetricTile`s).
- **Background Pool Capacity Warnings**: `BackgroundAlertWorker` queries `alert.list` and `pool.query` using `kSecureStorage`, alerting against `kPoolWarningThresholdKey` (`50–99%`, default `85%`) with daily/threshold dedupe.

### UI/UX Fixes & Design System Standardization
- Rebuilt `CollapsibleDashboardCard` with `borderRadius: 20.0`, **`AnimatedCrossFade`**, animated chevron, `Semantics`, and `headerActions` placed **outside** the collapse tap target (fixing broken **Dismiss All** / **View Dismissed** buttons).
- Split **CPU Load** (`cpuUsage`) and **CPU Thermals** (`cpuTemp`) into distinct cards and filtered unconfigured/empty phantom cards before wrapping.
- Added shared `AppModalSheet` / `showAppModalSheet` (all 7 Settings sheets, Storage/App detail sheets, Health Summary, Customizer, Dismissed/All Alerts/Jobs, Server Management), `state_views.dart` (`AppEmptyState`, `AppErrorState`, `SkeletonCard`, `SkeletonList`), and centralized `FormatUtils`.
- Fixed overflow risks across Onboarding, Dashboard, Storage, Apps, and Settings (`Expanded`/`Flexible`/`Wrap`), light-mode contrast on Apps portal/Upgrade controls, `SegmentedButton` ThemeMode squeeze, `SafeArea(left: false, top: false)` in landscape content pane, and 48×48dp tap targets on `frostedAppBarActionStyle`.
- Converted `AppsScreen` filter header into a scrollable `CustomScrollView`, replaced silent `.take(4)`/`.take(3)` truncation in `AlertsJobsWidget` with `"+N more"` modal sheets, retitled `AppResourceUsageSheet` to **App Containers & Ports** (accurate for `25.10.8`), fixed missing `mounted` checks, added `RefreshIndicator` across screens, added `FontFeature.tabularFigures()`, and applied `FormatUtils` IEC units in `LandscapeAodOverlay`.
- Added API key obscure/reveal toggle, URL/keyboard insets, and typed `ConnectionTestErrorCode` banners in `OnboardingScreen`, and upgraded `ServerStatusScreen` to use `FrostedAppBar`, active route host display, and direct **Configure Wake on LAN** navigation.

### Battery & Power Improvements
- Paused `TruenasRpcClient`, `TelemetryNotifier` 60s refresh, `ServerConnectionNotifier` timers, and `DeviceTelemetryNotifier` 15s battery poll when app is backgrounded/paused (and paused battery polling in portrait).
- Moved `deviceTelemetryProvider` and `activeServerProvider` watches inside `_LandscapeStatusCluster` so portrait AppBars stop rebuilding every 15 seconds; added `batteryDisplay` (`'—'` until first native reading).
- Used narrow `.select(...)` watches on Dashboard cards and Settings sections, single shared `AnimationController` inside `SkeletonList`, and DPR-scaled `cacheWidth`/`cacheHeight` + removed eager CDN fallback inside `AppIconWidget`'s SVG placeholder.
- Added `requiresBatteryNotLow: true` and `ExistingPeriodicWorkPolicy.keep` to `WorkManager` periodic registration, early-exit when notifications are disabled, and guaranteed brightness restoration in `MainActivity.onPause()` / `onDestroy()`.
- Memoized `areNotificationsEnabled()` in `SettingsScreen` (refreshed on resume).

### Design Decisions & Documentation Synchronization
- **English-Only Decision**: Explicitly kept NAS Dash English-only (no `flutter_localizations`, `l10n.yaml`, or `.arb` files).
- **Documentation Sync**: Synchronized all 6 root `.md` files (`AGENTS.md`, `AI_INSTRUCTIONS.md`, `CLAUDE.md`, `README.md`, `STRUCTURE.md`, `CHANGELOG.md`) to `1.2.0+4`, fixed `CLAUDE.md` hardcoded path and directory tree, resolved icon scale inconsistencies (`51%` adaptive foreground/monochrome, `66%` legacy, `90%` notification), and removed references to deleted doc files (`AUDIT_FIX_PLAN.md`, `release_notes_*.md`, `README_TEMPLATE.md`).

---

## [1.1.1] - 2026-11-25

### Changed
- **README & GitHub Releases**: Removed the Frequently Asked Questions section and navigation link from `README.md`, and aligned GitHub release notes (`v1.0.0`–`v1.1.1`).

### Dynamic Server Connection States, Wake-on-LAN & Landscape AOD (2026-11-25)
- **Wake-on-LAN (WoL) Service & Server Profile (`wake_on_lan_service.dart`, `server_profile.dart`, `auth_provider.dart`, `onboarding_screen.dart`)**:
  - Added `WakeOnLanService` (`RawDatagramSocket` UDP magic packet sender with MAC normalization, 102-byte payload builder, subnet broadcast derivation + `255.255.255.255`, and 3-burst transmission).
  - Added `wolMacAddress`, `wolBroadcastAddress`, and `wolPort` (default `9`) to `ServerProfile` with backward-compatible JSON serialization and an optional **Wake-on-LAN** section in `OnboardingScreen`.
  - Added automatic physical NIC MAC discovery (`state.link_address`) persisted via `AuthNotifier.updateWolMacIfEmpty()`.
- **Dynamic Server Status Machine & Screens (`server_connection_provider.dart`, `server_status_screen.dart`, `app_shell.dart`, `settings_screen.dart`)**:
  - Added `ServerConnectionNotifier` (`checking`, `online`, `offline`, `shutDown`, `restarting`, `waking`) and gated `AppShell` on `ServerConnectionStatus.online`.
  - Added **Server is Off**, **Server Offline or Disconnected**, and **Server is Restarting** (`03:00` countdown + auto-refresh) flows plus 30-minute periodic LAN-first/VPN-fallback health checks.
- **Landscape Dashboard Always-On Display (AOD) (`aod_mode_provider.dart`, `landscape_aod_overlay.dart`, `MainActivity.kt`)**:
  - Added `AodModeNotifier` and `LandscapeAodOverlay` triggering after 30 seconds of inactivity on the Landscape Dashboard, dimming brightness by 10% (`0.90` factor, `0.02` floor) via `dimScreenBrightness` and restoring system brightness (`-1.0`) on wake or pause.
- **Unit Tests (`test/connection_wol_aod_test.dart`)**: Added tests for WoL, `ServerProfile` serialization, `ServerConnectionNotifier`, and `AodModeNotifier`.
- **Version Bump (`1.1.1+3`)**: Bumped from `1.1.0+2` to `1.1.1+3`.

---

## [1.1.0] - 2026-11-22

### TrueNAS SCALE App Upgrade & Lifecycle Fix (2026-11-22)
- Updated `AppsNotifier.upgradeApp()`, `startApp()`, and `stopApp()` for modern TrueNAS payload routes with multi-version fallbacks.
- Added `AppActionResult`, `BatchUpgradeResult`, `AppJobProgress`, live job tracking, target upgrade version enrichment, per-app progress UI, and **Upgrade All (N)** batch action.
- Added unit tests in `test/app_upgrade_test.dart`.

### Release & Repository Maintenance (2026-11-22)
- Bumped version from `1.0.0+1` to `1.1.0+2`, updated `README.md` badges/links, and updated `.gitignore`.

### Landscape Navigation Rail & UI/UX Polish (2026-11-22)
- Added `frostedAppBarActionStyle`, full-height `LandscapeSideNavBar`, live `Badge.count` navigation indicators, `_FadeIndexedStack` tab cross-fade, and `AppsScreen` search & status filter chips.
- Added widget tests in `test/landscape_nav_and_apps_test.dart`.

### Landscape Lock Mode — On-The-Go Server Dashboard & Kiosk Mode (2026-11-22)
- Added `LandscapeModeNotifier` (`nas_dash_landscape_lock`), `SystemUiMode.immersiveSticky`, `com.ma.nasdash/device` wake-lock & battery channel in `MainActivity.kt`, top-bar telemetry cluster, and 2-column masonry/grid layouts across all 4 tabs.

### Host Power Management Fix (2026-11-16)
- Added mandatory `reason` payload for TrueNAS SCALE `25.04+` / `25.10+` Reboot & Shutdown audit compliance, `PowerCommandResult`, Audit Reason dialog input, double-tap protection, `test/power_commands_test.dart`, and `kotlin.incremental=false` in `android/gradle.properties`.

---

## [1.0.0+1] - 2026-10-29

### UI, Icon, Telemetry & Reliability Refinements
- Standardized adaptive monochrome and notification icons from `assets/adaptive_icon.png` (`51%` monochrome, `90%` status bar notification icon) and colored launcher icons from `assets/app_icon.png` (`51%` adaptive foreground, `66%` legacy).
- Added `android/app/src/main/res/raw/keep.xml` and `isShrinkResources = false` so notification icons persist reliably in release builds.
- Added `flutter_svg` icon loading, fractional uptime decimal stripping, `Row`-based `MemoryArcWidget` layout, username-resolved SMB share ACLs, formatted operation dates in `PowerLogsSheet`, instant SMB share loading, streamlined Settings with neutral monochrome icons, and removed `network_interfaces_sheet.dart`.
- Added 12 feature/UI enhancements: `FrostedAppBar`, SMB share toggles, `SmbAclBottomSheet`, `PowerLogsSheet`, `UsersSheet`, pool warning threshold slider, `ActiveJobsSheet`, `BootPoolSheet`, `AppResourceUsageSheet`, `CollapsibleDashboardCard`, non-blurred `GlassCard`, and unified Server Management.
- Resolved startup black screen with immediate `runApp()`, global error handlers, deferred notification permission prompt, and KeyStore-resilient `FlutterSecureStorage`.
- Merged System & Settings into a unified 4-tab navigation shell, removed SMB file browser/credentials, added server-side alert dismissal/restoration, and added animated `RefreshActionButton`.

---

## [1.0.0] - 2026-10-28

### Added
- Initial **OnboardingScreen** setup wizard with dual LAN/VPN host configuration, API key or username/password auth, and connection test.
- Initial **NetworkInterfaceTelemetry** cards and split-per-ABI release APKs (`arm64-v8a`, `armeabi-v7a`, `x86_64`).

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/landscape_mode_provider.dart';
import '../../../core/providers/navigation_provider.dart';
import '../../../core/utils/format_utils.dart';
import '../../../core/widgets/app_modal_sheet.dart';
import '../../../core/widgets/frosted_app_bar.dart';
import '../../../core/widgets/refresh_action_button.dart';
import '../../../core/widgets/responsive_two_column_grid.dart';
import '../../../core/widgets/state_views.dart';
import '../../auth/models/server_profile.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/dashboard_widget_config.dart';
import '../models/telemetry_models.dart';
import '../providers/dashboard_layout_provider.dart';
import '../providers/telemetry_provider.dart';
import 'widgets/alerts_jobs_widget.dart';
import 'widgets/apps_usage_widget.dart';
import 'widgets/collapsible_dashboard_card.dart';
import 'widgets/cpu_widget.dart';
import 'widgets/dashboard_customizer_sheet.dart';
import 'widgets/disk_health_widget.dart';
import 'widgets/gpu_widget.dart';
import 'widgets/health_summary_sheet.dart';
import 'widgets/memory_arc_widget.dart';
import 'widgets/network_traffic_widget.dart';
import 'widgets/shares_services_widget.dart';
import 'widgets/storage_pools_summary_widget.dart';
import 'widgets/system_summary_widget.dart';
import 'widgets/ups_status_widget.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  void _showServerSwitcher(
    BuildContext context,
    WidgetRef ref,
    List<ServerProfile> servers,
    ServerProfile? activeServer,
  ) {
    showAppModalSheet<void>(
      context: context,
      builder: (ctx) {
        final colorScheme = Theme.of(ctx).colorScheme;
        return AppModalSheet(
          title: 'Switch Server',
          subtitle: '${servers.length} saved profiles',
          icon: Icons.dns_outlined,
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: servers.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
            itemBuilder: (_, index) {
              final profile = servers[index];
              final isSelected = profile.id == activeServer?.id;
              return ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                tileColor: isSelected
                    ? colorScheme.primaryContainer.withValues(alpha: 0.45)
                    : colorScheme.surfaceContainerHigh.withValues(alpha: 0.5),
                leading: Icon(
                  isSelected ? Icons.check_circle_rounded : Icons.dns_outlined,
                  color: isSelected
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
                title: Text(
                  profile.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  profile.hostForRoute(profile.activeRoute),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                ),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  if (!isSelected) {
                    await ref
                        .read(authStateProvider.notifier)
                        .setActiveServer(profile.id);
                    ref.read(telemetryProvider.notifier).fetchTelemetry();
                  }
                },
              );
            },
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasData = ref.watch(telemetryProvider.select((s) => s.hasValue));
    final isLoading = ref.watch(telemetryProvider.select((s) => s.isLoading));
    final error = ref.watch(telemetryProvider.select((s) => s.error));
    final overallHealth = ref.watch(
      telemetryProvider.select((s) => s.value?.overallHealth),
    );

    final hasGpu = ref.watch(
      telemetryProvider.select((s) => s.value?.gpuData != null),
    );
    final hasDiskTemps = ref.watch(
      telemetryProvider.select((s) => s.value?.diskTemps.isNotEmpty ?? false),
    );
    final hasApps = ref.watch(
      telemetryProvider.select((s) => s.value?.apps.isNotEmpty ?? false),
    );
    final hasPoolsOrBoot = ref.watch(
      telemetryProvider.select(
        (s) =>
            (s.value?.pools.isNotEmpty ?? false) ||
            s.value?.bootState != null,
      ),
    );
    final hasUps = ref.watch(
      telemetryProvider.select((s) => s.value?.upsData?.configured ?? false),
    );

    final layout = ref.watch(dashboardLayoutProvider);
    final servers = ref.watch(authStateProvider).value ?? const [];
    final activeServer = ref.watch(activeServerProvider);
    final isLandscapeLocked = ref.watch(landscapeModeProvider);
    final isLandscape = isLandscapeLocked ||
        MediaQuery.of(context).orientation == Orientation.landscape;
    final colorScheme = Theme.of(context).colorScheme;
    final topPadding = MediaQuery.of(context).padding.top + kToolbarHeight + 12;
    final bottomPadding = isLandscape ? 24.0 : 96.0;
    final canSwitchServer = servers.length >= 2;

    final visibleWidgets = layout.where((w) {
      if (!w.isVisible) return false;
      switch (w.type) {
        case DashboardWidgetType.gpuStatus:
          return hasGpu;
        case DashboardWidgetType.diskHealthIo:
          return hasDiskTemps;
        case DashboardWidgetType.appsUsage:
          return hasApps;
        case DashboardWidgetType.storagePools:
          return hasPoolsOrBoot;
        case DashboardWidgetType.upsStatus:
          return hasUps;
        default:
          return true;
      }
    }).toList(growable: false);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: FrostedAppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (overallHealth != null)
              Tooltip(
                message:
                    'System Health: ${healthLevelLabel(overallHealth)} — tap for summary',
                child: InkResponse(
                  radius: 18,
                  onTap: () {
                    final snap = ref.read(telemetryProvider).value;
                    if (snap != null) {
                      showHealthSummarySheet(context, snap);
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: healthLevelColor(overallHealth),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(width: 4),
            Flexible(
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: canSwitchServer
                    ? () => _showServerSwitcher(
                          context,
                          ref,
                          servers,
                          activeServer,
                        )
                    : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 4,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          activeServer?.name ?? 'NAS Dash',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (canSwitchServer) ...[
                        const SizedBox(width: 2),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        actions: [
          if (!isLandscape &&
              activeServer != null &&
              activeServer.secondaryHost?.isNotEmpty == true)
            IconButton(
              style: frostedAppBarActionStyle(
                context,
                isActive: activeServer.activeRoute == ActiveRoute.vpn,
              ),
              tooltip:
                  'Switch Route: ${activeServer.activeRoute == ActiveRoute.lan ? "LAN" : "VPN"}',
              icon: Icon(
                activeServer.activeRoute == ActiveRoute.lan
                    ? Icons.wifi_rounded
                    : Icons.vpn_lock_rounded,
                size: 19,
              ),
              onPressed: () {
                final next = activeServer.activeRoute == ActiveRoute.lan
                    ? ActiveRoute.vpn
                    : ActiveRoute.lan;
                ref
                    .read(authStateProvider.notifier)
                    .toggleRoute(activeServer.id, next);
                ref.read(telemetryProvider.notifier).fetchTelemetry();
              },
            ),
          IconButton(
            style: frostedAppBarActionStyle(context),
            tooltip: 'Customize Layout',
            icon: const Icon(Icons.dashboard_customize_rounded, size: 19),
            onPressed: () {
              showAppModalSheet<void>(
                context: context,
                builder: (_) => const DashboardCustomizerSheet(),
              );
            },
          ),
          RefreshActionButton(
            onRefresh: () =>
                ref.read(telemetryProvider.notifier).fetchTelemetry(),
          ),
        ],
      ),
      body: Builder(
        builder: (context) {
          if (!hasData && isLoading) {
            return SkeletonList(
              itemCount: 5,
              linesPerCard: 2,
              padding: EdgeInsets.fromLTRB(16, topPadding, 16, bottomPadding),
            );
          }

          if (!hasData && error != null) {
            return AppErrorState(
              title: 'Connection Failed',
              message: error.toString(),
              retryLabel: 'Retry Connection',
              onRetry: () =>
                  ref.read(telemetryProvider.notifier).fetchTelemetry(),
            );
          }

          if (isLandscape) {
            return RefreshIndicator(
              color: colorScheme.primary,
              edgeOffset: topPadding,
              onRefresh: () =>
                  ref.read(telemetryProvider.notifier).fetchTelemetry(),
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(16, topPadding, 16, bottomPadding),
                child: MasonryTwoColumnGrid(
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  children: visibleWidgets
                      .map((cfg) => _DashboardCardHost(
                            key: ValueKey(cfg.type),
                            config: cfg,
                          ))
                      .toList(growable: false),
                ),
              ),
            );
          }

          return RefreshIndicator(
            color: colorScheme.primary,
            edgeOffset: topPadding,
            onRefresh: () =>
                ref.read(telemetryProvider.notifier).fetchTelemetry(),
            child: ListView.separated(
              padding: EdgeInsets.fromLTRB(16, topPadding, 16, bottomPadding),
              itemCount: visibleWidgets.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final cfg = visibleWidgets[index];
                return _DashboardCardHost(
                  key: ValueKey(cfg.type),
                  config: cfg,
                );
              },
            ),
          );
        },
      ),
    );
  }
}

/// Watches only the narrow `.select(...)` slice required by [config.type] so
/// high-frequency telemetry ticks do not rebuild unaffected cards.
class _DashboardCardHost extends ConsumerWidget {
  final DashboardWidgetConfig config;

  const _DashboardCardHost({
    super.key,
    required this.config,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layoutNotifier = ref.read(dashboardLayoutProvider.notifier);
    final isCompact = config.size == WidgetCardSize.compact;
    final isCollapsed = config.isCollapsed;
    void onToggle() => layoutNotifier.toggleCollapsed(config.type);

    switch (config.type) {
      case DashboardWidgetType.systemSummary:
        final systemInfo = ref.watch(
          telemetryProvider.select((s) => s.value?.systemInfo),
        );
        final activeServer = ref.watch(activeServerProvider);
        if (systemInfo == null) return const SizedBox.shrink();
        final route = activeServer?.activeRoute ?? ActiveRoute.lan;
        final routeHost = (activeServer?.hostForRoute(route) ?? '')
            .replaceAll('https://', '')
            .replaceAll('http://', '');
        return CollapsibleDashboardCard(
          icon: Icons.dns_rounded,
          title: config.displayName,
          summary: '${systemInfo.hostname} • Up ${systemInfo.formattedUptime}',
          isCollapsed: isCollapsed,
          onToggleCollapse: onToggle,
          child: SystemSummaryWidget(
            systemInfo: systemInfo,
            activeRoute: route,
            routeHost: routeHost,
            isCompact: isCompact,
          ),
        );

      case DashboardWidgetType.cpuUsage:
        final cpuSlice = ref.watch(
          telemetryProvider.select(
            (s) => (
              usage: s.value?.cpuUsage,
              loadavg: s.value?.systemInfo.loadavg ?? const <double>[],
              perCoreUsageByKey:
                  s.value?.perCoreUsageByKey ?? const <String, double>{},
              history: s.value?.cpuHistory ?? const <double>[],
            ),
          ),
        );
        final load1m = cpuSlice.loadavg.isNotEmpty &&
                !cpuSlice.loadavg.first.isNaN &&
                !cpuSlice.loadavg.first.isInfinite
            ? cpuSlice.loadavg.first
            : null;
        final cpuSummary = load1m != null
            ? 'Load ${FormatUtils.formatPercent(cpuSlice.usage, decimals: 1)} • ${load1m.toStringAsFixed(2)}'
            : 'Load ${FormatUtils.formatPercent(cpuSlice.usage, decimals: 1)}';
        return CollapsibleDashboardCard(
          icon: Icons.speed_rounded,
          title: config.displayName,
          summary: cpuSummary,
          isCollapsed: isCollapsed,
          onToggleCollapse: onToggle,
          child: CpuWidget(
            cpuUsage: cpuSlice.usage,
            loadavg: cpuSlice.loadavg,
            perCoreUsageByKey: cpuSlice.perCoreUsageByKey,
            cpuHistory: cpuSlice.history,
            isCompact: isCompact,
            showThermalsOnly: false,
          ),
        );

      case DashboardWidgetType.cpuTemp:
        final tempSlice = ref.watch(
          telemetryProvider.select(
            (s) => (
              temp: s.value?.cpuTemp,
              perCoreTemps: s.value?.perCoreTemps ?? const <double>[],
              perCoreTempsByKey:
                  s.value?.perCoreTempsByKey ?? const <String, double>{},
            ),
          ),
        );
        return CollapsibleDashboardCard(
          icon: Icons.thermostat_rounded,
          title: config.displayName,
          summary: tempSlice.perCoreTempsByKey.isNotEmpty
              ? '${FormatUtils.formatTempC(tempSlice.temp)} • ${CpuWidget.formatSensorCountLabel(tempSlice.perCoreTempsByKey.keys)}'
              : FormatUtils.formatTempC(tempSlice.temp),
          isCollapsed: isCollapsed,
          onToggleCollapse: onToggle,
          child: CpuWidget(
            cpuTemp: tempSlice.temp,
            perCoreTemps: tempSlice.perCoreTemps,
            perCoreTempsByKey: tempSlice.perCoreTempsByKey,
            isCompact: isCompact,
            showThermalsOnly: true,
          ),
        );

      case DashboardWidgetType.memoryArc:
        final mem = ref.watch(
          telemetryProvider.select(
            (s) => (
              used: s.value?.ramUsedBytes,
              total: s.value?.ramTotalBytes ?? 0,
              free: s.value?.ramFreeBytes,
              cached: s.value?.ramCachedBuffersBytes,
              arcSize: s.value?.arcSizeBytes,
              arcFree: s.value?.arcFreeBytes,
              arcAvailable: s.value?.arcAvailableBytes,
              arcHit: s.value?.arcHitRatio,
              swapTotal: s.value?.swapTotalBytes,
              swapUsed: s.value?.swapUsedBytes,
              usedPct: s.value?.ramUsagePercent,
              ecc: s.value?.systemInfo.eccMemory ?? false,
              history: s.value?.ramHistory ?? const <double>[],
            ),
          ),
        );
        return CollapsibleDashboardCard(
          icon: Icons.memory_rounded,
          title: config.displayName,
          summary:
              '${FormatUtils.formatPercent(mem.usedPct, decimals: 1)} used • ARC hit ${FormatUtils.formatPercent(mem.arcHit, decimals: 1)}',
          isCollapsed: isCollapsed,
          onToggleCollapse: onToggle,
          child: MemoryArcWidget(
            ramUsedBytes: mem.used,
            ramTotalBytes: mem.total,
            ramFreeBytes: mem.free,
            ramCachedBuffersBytes: mem.cached,
            arcSizeBytes: mem.arcSize,
            arcFreeBytes: mem.arcFree,
            arcAvailableBytes: mem.arcAvailable,
            arcHitRatio: mem.arcHit,
            swapTotalBytes: mem.swapTotal,
            swapUsedBytes: mem.swapUsed,
            eccMemory: mem.ecc,
            ramHistory: mem.history,
            isCompact: isCompact,
          ),
        );

      case DashboardWidgetType.gpuStatus:
        final gpuData = ref.watch(
          telemetryProvider.select((s) => s.value?.gpuData),
        );
        if (gpuData == null) return const SizedBox.shrink();
        return CollapsibleDashboardCard(
          icon: Icons.videogame_asset_rounded,
          title: config.displayName,
          summary: gpuData.availableToHost ? 'Available to host' : 'Allocated',
          isCollapsed: isCollapsed,
          onToggleCollapse: onToggle,
          child: GpuWidget(
            gpuData: gpuData,
            isCompact: isCompact,
          ),
        );

      case DashboardWidgetType.storagePools:
        final poolSlice = ref.watch(
          telemetryProvider.select(
            (s) => (
              pools: s.value?.pools ?? const <Map<String, dynamic>>[],
              bootState: s.value?.bootState,
            ),
          ),
        );
        if (poolSlice.pools.isEmpty && poolSlice.bootState == null) {
          return const SizedBox.shrink();
        }
        return CollapsibleDashboardCard(
          icon: Icons.storage_rounded,
          title: config.displayName,
          summary:
              '${poolSlice.pools.length} pool${poolSlice.pools.length == 1 ? '' : 's'} monitored',
          isCollapsed: isCollapsed,
          onToggleCollapse: onToggle,
          onContentTap: () {
            ref.read(storageTabIndexProvider.notifier).state = 0;
            ref.read(appTabIndexProvider.notifier).state = 1;
          },
          child: StoragePoolsSummaryWidget(
            pools: poolSlice.pools,
            bootState: poolSlice.bootState,
            isCompact: isCompact,
          ),
        );

      case DashboardWidgetType.diskHealthIo:
        final diskTemps = ref.watch(
          telemetryProvider.select(
            (s) => s.value?.diskTemps ?? const <String, double>{},
          ),
        );
        if (diskTemps.isEmpty) return const SizedBox.shrink();
        final maxTemp = diskTemps.values.reduce((a, b) => a > b ? a : b);
        return CollapsibleDashboardCard(
          icon: Icons.disc_full_rounded,
          title: config.displayName,
          summary:
              '${diskTemps.length} drives • Max ${FormatUtils.formatTempC(maxTemp)}',
          isCollapsed: isCollapsed,
          onToggleCollapse: onToggle,
          onContentTap: () {
            ref.read(storageTabIndexProvider.notifier).state = 1;
            ref.read(appTabIndexProvider.notifier).state = 1;
          },
          child: DiskHealthWidget(
            diskTemps: diskTemps,
            isCompact: isCompact,
          ),
        );

      case DashboardWidgetType.networkTraffic:
        final net = ref.watch(
          telemetryProvider.select(
            (s) => (
              interfaces: s.value?.networkInterfaces ??
                  const <NetworkInterfaceTelemetry>[],
              rxHistory: s.value?.netRxHistory ?? const <double>[],
              txHistory: s.value?.netTxHistory ?? const <double>[],
              totalRx: s.value?.totalNetRxBytesPerSec,
              totalTx: s.value?.totalNetTxBytesPerSec,
            ),
          ),
        );
        return CollapsibleDashboardCard(
          icon: Icons.swap_vert_rounded,
          title: config.displayName,
          summary:
              '↓ ${FormatUtils.formatByteRate(net.totalRx)} • ↑ ${FormatUtils.formatByteRate(net.totalTx)}',
          isCollapsed: isCollapsed,
          onToggleCollapse: onToggle,
          child: NetworkTrafficWidget(
            interfaces: net.interfaces,
            netRxHistory: net.rxHistory,
            netTxHistory: net.txHistory,
            isCompact: isCompact,
          ),
        );

      case DashboardWidgetType.appsUsage:
        final apps = ref.watch(
          telemetryProvider.select(
            (s) => s.value?.apps ?? const <Map<String, dynamic>>[],
          ),
        );
        if (apps.isEmpty) return const SizedBox.shrink();
        final running = apps
            .where((a) => a['state']?.toString().toUpperCase() == 'RUNNING')
            .length;
        return CollapsibleDashboardCard(
          icon: Icons.apps_rounded,
          title: config.displayName,
          summary: '$running running / ${apps.length} total',
          isCollapsed: isCollapsed,
          onToggleCollapse: onToggle,
          onContentTap: () {
            ref.read(appTabIndexProvider.notifier).state = 2;
          },
          child: AppsUsageWidget(
            apps: apps,
            isCompact: isCompact,
          ),
        );

      case DashboardWidgetType.alertsJobs:
        final aj = ref.watch(
          telemetryProvider.select(
            (s) => (
              alerts: s.value?.alerts ?? const <Map<String, dynamic>>[],
              jobs: s.value?.jobs ?? const <Map<String, dynamic>>[],
            ),
          ),
        );
        final activeAlertCount =
            aj.alerts.where((a) => a['dismissed'] != true).length;
        final activeJobCount = aj.jobs.where((j) {
          final st = j['state']?.toString().toUpperCase();
          return st == 'RUNNING' || st == 'WAITING';
        }).length;
        return CollapsibleDashboardCard(
          icon: Icons.notifications_active_outlined,
          title: config.displayName,
          summary:
              '$activeAlertCount alert${activeAlertCount == 1 ? '' : 's'} • $activeJobCount job${activeJobCount == 1 ? '' : 's'}',
          isCollapsed: isCollapsed,
          onToggleCollapse: onToggle,
          headerActions: buildAlertsHeaderActions(
            context: context,
            ref: ref,
            alerts: aj.alerts,
          ),
          child: AlertsJobsWidget(
            alerts: aj.alerts,
            jobs: aj.jobs,
            isCompact: isCompact,
          ),
        );

      case DashboardWidgetType.sharesServices:
        final ss = ref.watch(
          telemetryProvider.select(
            (s) => (
              shares: s.value?.shares ?? const <Map<String, dynamic>>[],
              services: s.value?.services ?? const <ServiceItem>[],
            ),
          ),
        );
        final runningSvc = ss.services.where((s) => s.isRunning).length;
        return CollapsibleDashboardCard(
          icon: Icons.folder_shared_rounded,
          title: config.displayName,
          summary:
              '${ss.shares.length} share${ss.shares.length == 1 ? '' : 's'} • $runningSvc/${ss.services.length} services running',
          isCollapsed: isCollapsed,
          onToggleCollapse: onToggle,
          onContentTap: () {
            ref.read(appTabIndexProvider.notifier).state = 3;
          },
          child: SharesServicesWidget(
            shares: ss.shares,
            services: ss.services,
            isCompact: isCompact,
          ),
        );

      case DashboardWidgetType.upsStatus:
        final upsData = ref.watch(
          telemetryProvider.select((s) => s.value?.upsData),
        );
        if (upsData == null || !upsData.configured) {
          return const SizedBox.shrink();
        }
        return CollapsibleDashboardCard(
          icon: Icons.battery_charging_full_rounded,
          title: config.displayName,
          summary: upsData.batteryChargePercent != null
              ? 'Battery ${FormatUtils.formatPercent(upsData.batteryChargePercent, decimals: 0)}'
              : (upsData.identifier ?? 'Configured'),
          isCollapsed: isCollapsed,
          onToggleCollapse: onToggle,
          child: UpsStatusWidget(
            upsData: upsData,
            isCompact: isCompact,
          ),
        );
    }
  }
}

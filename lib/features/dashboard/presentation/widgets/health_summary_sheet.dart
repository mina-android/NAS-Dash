import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/format_utils.dart';
import '../../../../core/widgets/app_modal_sheet.dart';
import '../../models/telemetry_models.dart';

Future<void> showHealthSummarySheet(
  BuildContext context,
  TelemetrySnapshot snapshot,
) {
  return showAppModalSheet<void>(
    context: context,
    builder: (_) => HealthSummarySheet(snapshot: snapshot),
  );
}

Color healthLevelColor(HealthLevel level) {
  switch (level) {
    case HealthLevel.healthy:
      return AppColors.healthy;
    case HealthLevel.warning:
      return AppColors.warning;
    case HealthLevel.critical:
      return AppColors.critical;
  }
}

String healthLevelLabel(HealthLevel level) {
  switch (level) {
    case HealthLevel.healthy:
      return 'Healthy';
    case HealthLevel.warning:
      return 'Attention Needed';
    case HealthLevel.critical:
      return 'Critical';
  }
}

class HealthSummarySheet extends StatelessWidget {
  final TelemetrySnapshot snapshot;

  const HealthSummarySheet({
    super.key,
    required this.snapshot,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final health = snapshot.overallHealth;
    final statusColor = healthLevelColor(health);

    final activeAlerts =
        snapshot.alerts.where((a) => a['dismissed'] != true).toList();
    final healthyPools = snapshot.pools.where((p) {
      final s = (p['status']?.toString().toUpperCase() ?? '');
      return p['healthy'] != false && s == 'ONLINE';
    }).length;
    final maxPoolPct = snapshot.maxPoolUsagePercent;
    final maxDiskTemp = snapshot.maxDiskTemp;
    final runningServices =
        snapshot.services.where((s) => s.isRunning).length;
    final stoppedEnabledServices =
        snapshot.services.where((s) => s.enable && !s.isRunning).length;

    return AppModalSheet(
      title: 'System Health',
      subtitle:
          '${snapshot.systemInfo.hostname} • ${healthLevelLabel(health)}',
      icon: Icons.monitor_heart_outlined,
      scrollable: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: statusColor.withValues(alpha: 0.28),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: statusColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        healthLevelLabel(health),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: statusColor,
                        ),
                      ),
                      Text(
                        snapshot.lastRealtimeAt != null
                            ? 'Last updated ${FormatUtils.formatClock(snapshot.lastRealtimeAt!)}'
                            : 'Awaiting live telemetry',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _HealthSummaryRow(
            icon: Icons.storage_rounded,
            title: 'Storage Pools',
            value: snapshot.pools.isEmpty
                ? FormatUtils.placeholder
                : '$healthyPools / ${snapshot.pools.length} Online',
            detail: maxPoolPct != null
                ? 'Highest usage: ${FormatUtils.formatPercent(maxPoolPct, decimals: 1)}'
                : 'No pool capacity data',
            badgeColor: snapshot.pools.isEmpty
                ? colorScheme.onSurfaceVariant
                : healthyPools == snapshot.pools.length &&
                        (maxPoolPct == null || maxPoolPct < 85)
                    ? AppColors.healthy
                    : (healthyPools < snapshot.pools.length
                        ? AppColors.critical
                        : AppColors.warning),
          ),
          const SizedBox(height: 10),
          _HealthSummaryRow(
            icon: Icons.notifications_active_outlined,
            title: 'Active Alerts',
            value: activeAlerts.isEmpty
                ? 'None'
                : '${activeAlerts.length} Active',
            detail: activeAlerts.isEmpty
                ? 'No unacknowledged system alerts'
                : (activeAlerts.first['formatted']?.toString() ??
                    'Inspect Alerts card for details'),
            badgeColor: activeAlerts.isEmpty
                ? AppColors.healthy
                : activeAlerts.any((a) {
                    final l = a['level']?.toString().toUpperCase() ?? '';
                    return l == 'CRITICAL' || l == 'ALERT' || l == 'EMERGENCY';
                  })
                    ? AppColors.critical
                    : AppColors.warning,
          ),
          const SizedBox(height: 10),
          _HealthSummaryRow(
            icon: Icons.thermostat_rounded,
            title: 'Temperatures',
            value:
                'CPU ${FormatUtils.formatTempC(snapshot.cpuTemp)} • Max Disk ${FormatUtils.formatTempC(maxDiskTemp)}',
            detail: '${snapshot.diskTemps.length} drive sensor(s) reported',
            badgeColor: (snapshot.cpuTemp != null && snapshot.cpuTemp! >= 85) ||
                    (maxDiskTemp != null && maxDiskTemp >= 55)
                ? AppColors.critical
                : (snapshot.cpuTemp != null && snapshot.cpuTemp! >= 75) ||
                        (maxDiskTemp != null && maxDiskTemp >= 45)
                    ? AppColors.warning
                    : AppColors.healthy,
          ),
          const SizedBox(height: 10),
          _HealthSummaryRow(
            icon: Icons.miscellaneous_services_rounded,
            title: 'System Services',
            value: snapshot.services.isEmpty
                ? FormatUtils.placeholder
                : '$runningServices / ${snapshot.services.length} Running',
            detail: stoppedEnabledServices > 0
                ? '$stoppedEnabledServices auto-start service(s) stopped'
                : 'All auto-start services nominal',
            badgeColor: stoppedEnabledServices > 0
                ? AppColors.warning
                : snapshot.services.isEmpty
                    ? colorScheme.onSurfaceVariant
                    : AppColors.healthy,
          ),
        ],
      ),
    );
  }
}

class _HealthSummaryRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final String detail;
  final Color badgeColor;

  const _HealthSummaryRow({
    required this.icon,
    required this.title,
    required this.value,
    required this.detail,
    required this.badgeColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: colorScheme.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: badgeColor,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

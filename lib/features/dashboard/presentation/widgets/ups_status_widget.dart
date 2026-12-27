import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/format_utils.dart';
import '../../models/telemetry_models.dart';

class UpsStatusWidget extends StatelessWidget {
  final UpsData? upsData;
  final bool isCompact;

  const UpsStatusWidget({
    super.key,
    required this.upsData,
    this.isCompact = false,
  });

  ({String label, Color color, IconData icon}) _resolveStatus(
    String? rawStatus,
    ColorScheme colorScheme,
  ) {
    final normalized = rawStatus?.trim().toUpperCase() ?? '';
    if (normalized.isEmpty) {
      return (
        label: 'Configured',
        color: colorScheme.onSurfaceVariant,
        icon: Icons.power_rounded,
      );
    }
    if (normalized.contains('OB') || normalized.contains('DISCHRG')) {
      return (
        label: 'On Battery',
        color: AppColors.warning,
        icon: Icons.battery_alert_rounded,
      );
    }
    if (normalized.contains('LB') || normalized.contains('FAULT')) {
      return (
        label: normalized,
        color: AppColors.critical,
        icon: Icons.battery_0_bar_rounded,
      );
    }
    if (normalized.contains('OL')) {
      return (
        label: 'Online',
        color: AppColors.healthy,
        icon: Icons.power_rounded,
      );
    }
    return (
      label: rawStatus!.trim(),
      color: colorScheme.primary,
      icon: Icons.battery_std_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ups = upsData;
    if (ups == null || !ups.configured) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final statusInfo = _resolveStatus(ups.status, colorScheme);
    final batteryPct = ups.batteryChargePercent;
    final loadPct = ups.loadPercent;
    final runtime = ups.runtimeSeconds != null
        ? FormatUtils.formatUptimeSeconds(ups.runtimeSeconds)
        : FormatUtils.placeholder;

    final titleText = (ups.description != null && ups.description!.isNotEmpty)
        ? ups.description!
        : (ups.identifier ?? 'UPS Device');

    final batteryColor = batteryPct == null
        ? colorScheme.onSurfaceVariant
        : batteryPct <= 20
            ? AppColors.critical
            : batteryPct <= 50
                ? AppColors.warning
                : AppColors.healthy;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titleText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  if (ups.identifier != null &&
                      ups.identifier != titleText) ...[
                    const SizedBox(height: 1),
                    Text(
                      ups.identifier!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 11,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: statusInfo.color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: statusInfo.color.withValues(alpha: 0.28),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(statusInfo.icon, size: 13, color: statusInfo.color),
                  const SizedBox(width: 4),
                  Text(
                    statusInfo.label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: statusInfo.color,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _UpsMetricTile(
                label: 'Battery',
                value: FormatUtils.formatPercent(batteryPct, decimals: 0),
                accent: batteryColor,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _UpsMetricTile(
                label: 'Load',
                value: FormatUtils.formatPercent(loadPct, decimals: 0),
                accent: colorScheme.onSurface,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _UpsMetricTile(
                label: 'Runtime',
                value: runtime,
                accent: colorScheme.onSurface,
              ),
            ),
          ],
        ),
        if (!isCompact &&
            ((ups.driver != null && ups.driver!.isNotEmpty) ||
                (ups.port != null && ups.port!.isNotEmpty) ||
                (ups.mode != null && ups.mode!.isNotEmpty))) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (ups.mode != null && ups.mode!.isNotEmpty)
                _UpsMetaChip(label: 'Mode', value: ups.mode!.toUpperCase()),
              if (ups.driver != null && ups.driver!.isNotEmpty)
                _UpsMetaChip(label: 'Driver', value: ups.driver!),
              if (ups.port != null && ups.port!.isNotEmpty)
                _UpsMetaChip(label: 'Port', value: ups.port!),
            ],
          ),
        ],
      ],
    );
  }
}

class _UpsMetricTile extends StatelessWidget {
  final String label;
  final String value;
  final Color accent;

  const _UpsMetricTile({
    required this.label,
    required this.value,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: accent,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _UpsMetaChip extends StatelessWidget {
  final String label;
  final String value;

  const _UpsMetaChip({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '$label: $value',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11,
          color: colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

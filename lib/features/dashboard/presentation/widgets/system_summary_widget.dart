import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/format_utils.dart';
import '../../../auth/models/server_profile.dart';
import '../../models/telemetry_models.dart';

class SystemSummaryWidget extends StatelessWidget {
  final SystemInfoData systemInfo;
  final ActiveRoute activeRoute;
  final String routeHost;
  final bool isCompact;

  const SystemSummaryWidget({
    super.key,
    required this.systemInfo,
    required this.activeRoute,
    required this.routeHost,
    this.isCompact = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isLan = activeRoute == ActiveRoute.lan;
    final routeColor = isLan ? AppColors.healthy : colorScheme.primary;
    final routeLabel = routeHost.isNotEmpty
        ? '${isLan ? 'LAN' : 'VPN'} ($routeHost)'
        : (isLan ? 'LAN' : 'VPN');

    final loadAvgText = systemInfo.loadavg.isNotEmpty
        ? systemInfo.loadavg.map((e) => e.toStringAsFixed(2)).join(', ')
        : FormatUtils.placeholder;

    final hardwareText = (systemInfo.systemProduct != null &&
            systemInfo.systemProduct!.trim().isNotEmpty)
        ? systemInfo.systemProduct!.trim()
        : systemInfo.model.split('@').first.trim();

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
                    systemInfo.hostname.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  Text(
                    systemInfo.version,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: routeColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: routeColor.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isLan ? Icons.wifi_rounded : Icons.vpn_lock_rounded,
                      size: 13,
                      color: routeColor,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        routeLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: routeColor,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (!isCompact) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _InfoPill(
                  label: 'Hardware',
                  value: hardwareText.isNotEmpty
                      ? hardwareText
                      : FormatUtils.placeholder,
                  icon: Icons.computer_rounded,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _InfoPill(
                  label: 'Uptime',
                  value: systemInfo.formattedUptime,
                  icon: Icons.timer_outlined,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _InfoPill(
                  label: 'Cores / Threads',
                  value: systemInfo.cores > 0
                      ? '${systemInfo.physicalCores}C / ${systemInfo.cores}T'
                      : FormatUtils.placeholder,
                  icon: Icons.memory_rounded,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _InfoPill(
                  label: 'Load Average',
                  value: loadAvgText,
                  icon: Icons.speed_rounded,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _InfoPill extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;

  const _InfoPill({
    required this.label,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 13, color: colorScheme.onSurfaceVariant),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: colorScheme.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

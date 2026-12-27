import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';

class AppsUsageWidget extends StatelessWidget {
  final List<Map<String, dynamic>> apps;
  final bool isCompact;

  const AppsUsageWidget({
    super.key,
    required this.apps,
    this.isCompact = false,
  });

  @override
  Widget build(BuildContext context) {
    if (apps.isEmpty) return const SizedBox.shrink();

    final colorScheme = Theme.of(context).colorScheme;
    final runningCount = apps
        .where((a) => a['state']?.toString().toUpperCase() == 'RUNNING')
        .length;
    final upgradeCount =
        apps.where((a) => a['upgrade_available'] == true).length;

    final sorted = List<Map<String, dynamic>>.from(apps)
      ..sort((a, b) {
        final ar = a['state']?.toString().toUpperCase() == 'RUNNING' ? 0 : 1;
        final br = b['state']?.toString().toUpperCase() == 'RUNNING' ? 0 : 1;
        if (ar != br) return ar.compareTo(br);
        return (a['name']?.toString() ?? '')
            .compareTo(b['name']?.toString() ?? '');
      });

    final visible =
        isCompact && sorted.length > 6 ? sorted.sublist(0, 6) : sorted;
    final hidden = sorted.length - visible.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _CountChip(
              label: '$runningCount Running',
              color: AppColors.healthy,
            ),
            if (apps.length - runningCount > 0)
              _CountChip(
                label: '${apps.length - runningCount} Stopped',
                color: colorScheme.onSurfaceVariant,
              ),
            if (upgradeCount > 0)
              _CountChip(
                label: '$upgradeCount Update${upgradeCount == 1 ? '' : 's'}',
                color: AppColors.warning,
              ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ...visible.map((app) {
              final name = app['name']?.toString() ?? 'app';
              final isRunning =
                  app['state']?.toString().toUpperCase() == 'RUNNING';
              final hasUpgrade = app['upgrade_available'] == true;

              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: hasUpgrade
                        ? AppColors.warning.withValues(alpha: 0.45)
                        : colorScheme.outlineVariant.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isRunning
                            ? AppColors.healthy
                            : colorScheme.onSurfaceVariant
                                .withValues(alpha: 0.45),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                    if (hasUpgrade) ...[
                      const SizedBox(width: 5),
                      const Icon(
                        Icons.arrow_upward_rounded,
                        size: 12,
                        color: AppColors.warning,
                      ),
                    ],
                  ],
                ),
              );
            }),
            if (hidden > 0)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '+$hidden more',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _CountChip extends StatelessWidget {
  final String label;
  final Color color;

  const _CountChip({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/format_utils.dart';

class DiskHealthWidget extends StatelessWidget {
  final Map<String, double> diskTemps;
  final bool isCompact;

  const DiskHealthWidget({
    super.key,
    required this.diskTemps,
    this.isCompact = false,
  });

  @override
  Widget build(BuildContext context) {
    if (diskTemps.isEmpty) return const SizedBox.shrink();

    final colorScheme = Theme.of(context).colorScheme;
    final entries = diskTemps.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final visible = isCompact && entries.length > 6 ? entries.sublist(0, 6) : entries;
    final hidden = entries.length - visible.length;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ...visible.map((entry) {
          final disk = entry.key;
          final temp = entry.value;
          final isCritical = temp >= 55.0;
          final isWarm = temp >= 45.0;
          final accent = isCritical
              ? AppColors.critical
              : (isWarm ? AppColors.warning : AppColors.healthy);

          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isWarm || isCritical
                    ? accent.withValues(alpha: 0.5)
                    : colorScheme.outlineVariant.withValues(alpha: 0.25),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.disc_full_rounded,
                  size: 14,
                  color: isWarm || isCritical
                      ? accent
                      : colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Text(
                  disk.toUpperCase(),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    FormatUtils.formatTempC(temp),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: accent,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
        if (hidden > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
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
    );
  }
}

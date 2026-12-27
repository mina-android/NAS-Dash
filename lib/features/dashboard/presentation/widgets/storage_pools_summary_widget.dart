import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/format_utils.dart';
import '../../../storage/models/storage_models.dart';

class StoragePoolsSummaryWidget extends StatelessWidget {
  final List<Map<String, dynamic>> pools;
  final Map<String, dynamic>? bootState;
  final bool isCompact;

  const StoragePoolsSummaryWidget({
    super.key,
    required this.pools,
    this.bootState,
    this.isCompact = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    if (pools.isEmpty && bootState == null) return const SizedBox.shrink();

    final displayPools =
        isCompact && pools.length > 2 ? pools.sublist(0, 2) : pools;
    final hiddenPools = pools.length - displayPools.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...displayPools.asMap().entries.map((entry) {
          final rawPool = entry.value;
          final parsed = ZfsPool.fromJson(rawPool);
          final usableSize = (rawPool['usableSize'] as num?)?.toInt() ??
              parsed.usableSize;
          final usableAllocated =
              (rawPool['usableAllocated'] as num?)?.toInt() ??
                  parsed.usableAllocated;

          final ratio = usableSize > 0
              ? (usableAllocated / usableSize).clamp(0.0, 1.0)
              : 0.0;
          final pctText = FormatUtils.formatPercent(ratio * 100.0, decimals: 1);
          final statusColor = parsed.healthy && parsed.status.toUpperCase() == 'ONLINE'
              ? AppColors.healthy
              : (parsed.status.toUpperCase() == 'DEGRADED'
                  ? AppColors.warning
                  : AppColors.critical);
          final barColor = ratio >= 0.85
              ? AppColors.critical
              : (ratio >= 0.70 ? AppColors.warning : colorScheme.primary);

          return Padding(
            padding: EdgeInsets.only(
              bottom: entry.key == displayPools.length - 1 ? 0 : 12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        parsed.name.isNotEmpty ? parsed.name : 'pool',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        parsed.status.toUpperCase(),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: statusColor,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      pctText,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: barColor,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      parsed.topologySummary,
                      style: TextStyle(
                        fontSize: 11,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      '${FormatUtils.formatBytes(usableAllocated)} / ${FormatUtils.formatBytes(usableSize)}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: LinearProgressIndicator(
                    value: ratio,
                    backgroundColor: colorScheme.surfaceContainerHighest,
                    valueColor: AlwaysStoppedAnimation<Color>(barColor),
                    minHeight: 6,
                  ),
                ),
              ],
            ),
          );
        }),
        if (hiddenPools > 0) ...[
          const SizedBox(height: 8),
          Text(
            '+$hiddenPools more pool${hiddenPools == 1 ? '' : 's'} — tap to view all',
            style: TextStyle(
              fontSize: 11.5,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (bootState != null && !isCompact) ...[
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                Icons.system_update_alt_rounded,
                color: colorScheme.onSurfaceVariant,
                size: 16,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Boot Pool (${bootState?['name'] ?? 'boot-pool'})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _BootStatusBadge(
                status: bootState?['status']?.toString() ?? 'UNKNOWN',
              ),
            ],
          ),
          if (bootState?['scan'] is Map) ...[
            const SizedBox(height: 3),
            Text(
              'Scrub: ${(bootState!['scan'] as Map)['state']?.toString() ?? FormatUtils.placeholder}',
              style: TextStyle(
                fontSize: 11,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ],
    );
  }
}

class _BootStatusBadge extends StatelessWidget {
  final String status;

  const _BootStatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    final upper = status.toUpperCase();
    final isOnline = upper.contains('ONLINE');
    final color = isOnline ? AppColors.healthy : AppColors.warning;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        upper,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/format_utils.dart';

class MemoryArcWidget extends StatelessWidget {
  final int? ramUsedBytes;
  final int ramTotalBytes;
  final int? ramFreeBytes;
  final int? ramCachedBuffersBytes;
  final int? arcSizeBytes;
  final int? arcFreeBytes;
  final int? arcAvailableBytes;
  final double? arcHitRatio;
  final int? swapTotalBytes;
  final int? swapUsedBytes;
  final bool eccMemory;
  final List<double> ramHistory;
  final bool isCompact;

  const MemoryArcWidget({
    super.key,
    required this.ramUsedBytes,
    required this.ramTotalBytes,
    this.ramFreeBytes,
    this.ramCachedBuffersBytes,
    required this.arcSizeBytes,
    this.arcFreeBytes,
    this.arcAvailableBytes,
    required this.arcHitRatio,
    this.swapTotalBytes,
    this.swapUsedBytes,
    this.eccMemory = false,
    this.ramHistory = const [],
    this.isCompact = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final hasTotal = ramTotalBytes > 0;
    final usedBytes = ramUsedBytes;
    final arcBytes = arcSizeBytes;
    final cachedBytes = ramCachedBuffersBytes;

    final double? usedPct = (usedBytes != null && hasTotal)
        ? (usedBytes / ramTotalBytes * 100.0).clamp(0.0, 100.0)
        : null;

    final int? appsOsBytes = (usedBytes != null && arcBytes != null)
        ? (usedBytes - arcBytes).clamp(0, usedBytes)
        : usedBytes;

    final int? freeBytes = ramFreeBytes ??
        ((usedBytes != null && hasTotal)
            ? (ramTotalBytes - usedBytes).clamp(0, ramTotalBytes)
            : null);

    final double arcRatio = (arcBytes != null && hasTotal)
        ? (arcBytes / ramTotalBytes).clamp(0.0, 1.0)
        : 0.0;
    final double appsRatio = (appsOsBytes != null && hasTotal)
        ? (appsOsBytes / ramTotalBytes).clamp(0.0, 1.0)
        : 0.0;
    final double cachedRatio =
        (cachedBytes != null && cachedBytes > 0 && hasTotal)
            ? (cachedBytes / ramTotalBytes).clamp(0.0, 1.0)
            : 0.0;
    final double freeRatio =
        (1.0 - appsRatio - arcRatio - cachedRatio).clamp(0.0, 1.0);

    final int appsFlex = (appsRatio * 1000).round();
    final int arcFlex = (arcRatio * 1000).round();
    final int cachedFlex = (cachedRatio * 1000).round();
    final int freeFlex = (freeRatio * 1000).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              FormatUtils.formatPercent(usedPct, decimals: 1),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: colorScheme.primary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                usedBytes != null && hasTotal
                    ? '${FormatUtils.formatBytes(usedBytes)} / ${FormatUtils.formatBytes(ramTotalBytes)}'
                    : 'Used',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            if (eccMemory) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.healthy.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: AppColors.healthy.withValues(alpha: 0.28),
                  ),
                ),
                child: const Text(
                  'ECC',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: AppColors.healthy,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 9,
            child: (appsFlex + arcFlex + cachedFlex + freeFlex) <= 0
                ? Container(color: colorScheme.surfaceContainerHighest)
                : Row(
                    children: [
                      if (appsFlex > 0)
                        Expanded(
                          flex: appsFlex,
                          child: Container(color: colorScheme.primary),
                        ),
                      if (arcFlex > 0)
                        Expanded(
                          flex: arcFlex,
                          child: Container(color: AppColors.secondary),
                        ),
                      if (cachedFlex > 0)
                        Expanded(
                          flex: cachedFlex,
                          child: Container(color: AppColors.warning),
                        ),
                      if (freeFlex > 0)
                        Expanded(
                          flex: freeFlex,
                          child: Container(
                            color: colorScheme.surfaceContainerHighest,
                          ),
                        ),
                    ],
                  ),
          ),
        ),
        if (!isCompact && ramHistory.length >= 2) ...[
          const SizedBox(height: 12),
          _MemorySparkline(
            values: ramHistory,
            color: colorScheme.primary,
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _StatTile(
                color: colorScheme.primary,
                title: 'Apps / OS',
                value: FormatUtils.formatBytes(appsOsBytes),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _StatTile(
                color: AppColors.secondary,
                title: 'ZFS ARC',
                value: FormatUtils.formatBytes(arcBytes),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _StatTile(
                color: AppColors.healthy,
                title: 'ARC Hit',
                value: FormatUtils.formatPercent(arcHitRatio, decimals: 1),
              ),
            ),
          ],
        ),
        if (!isCompact) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _StatTile(
                  color: colorScheme.outline,
                  title: 'Total RAM',
                  value: hasTotal
                      ? FormatUtils.formatBytes(ramTotalBytes)
                      : FormatUtils.placeholder,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _StatTile(
                  color: AppColors.healthy,
                  title: 'Free RAM',
                  value: FormatUtils.formatBytes(freeBytes),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _StatTile(
                  color: AppColors.info,
                  title: 'ARC Free',
                  value: FormatUtils.formatBytes(
                    arcFreeBytes ?? arcAvailableBytes,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _MemorySparkline extends StatelessWidget {
  final List<double> values;
  final Color color;

  const _MemorySparkline({
    required this.values,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final spots = <FlSpot>[
      for (int i = 0; i < values.length; i++)
        FlSpot(i.toDouble(), values[i].clamp(0.0, 100.0)),
    ];
    final colorScheme = Theme.of(context).colorScheme;

    return RepaintBoundary(
      child: SizedBox(
        height: 58,
        child: LineChart(
          LineChartData(
            minX: 0,
            maxX: (values.length - 1).toDouble(),
            minY: 0,
            maxY: 100,
            gridData: const FlGridData(show: false),
            titlesData: const FlTitlesData(show: false),
            borderData: FlBorderData(show: false),
            lineTouchData: LineTouchData(
              touchTooltipData: LineTouchTooltipData(
                getTooltipColor: (_) => colorScheme.surfaceContainerHighest,
                tooltipBorderRadius: BorderRadius.circular(8),
                getTooltipItems: (touchedSpots) => touchedSpots
                    .map(
                      (s) => LineTooltipItem(
                        FormatUtils.formatPercent(s.y, decimals: 1),
                        TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: colorScheme.onSurface,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
            lineBarsData: [
              LineChartBarData(
                spots: spots,
                isCurved: true,
                preventCurveOverShooting: true,
                color: color,
                barWidth: 2.0,
                isStrokeCapRound: true,
                dotData: const FlDotData(show: false),
                belowBarData: BarAreaData(
                  show: true,
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      color.withValues(alpha: 0.24),
                      color.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ],
          ),
          duration: Duration.zero,
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final Color color;
  final String title;
  final String value;

  const _StatTile({
    required this.color,
    required this.title,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  title,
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
              fontWeight: FontWeight.w700,
              color: colorScheme.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/format_utils.dart';

class CpuWidget extends StatelessWidget {
  final double? cpuUsage;
  final double? cpuTemp;
  final List<double> perCoreTemps;
  final Map<String, double> perCoreTempsByKey;
  final Map<String, double> perCoreUsageByKey;
  final List<double> loadavg;
  final List<double> cpuHistory;
  final bool isCompact;
  final bool showThermalsOnly;

  const CpuWidget({
    super.key,
    this.cpuUsage,
    this.cpuTemp,
    this.perCoreTemps = const [],
    this.perCoreTempsByKey = const {},
    this.perCoreUsageByKey = const {},
    this.loadavg = const [],
    this.cpuHistory = const [],
    this.isCompact = false,
    this.showThermalsOnly = false,
  });

  static final RegExp _coreKeyRegex = RegExp(
    r'^(cpu|core)[ _]?\d+$',
    caseSensitive: false,
  );

  /// Formats a thermal sensor count label as `N core(s)` when keys represent
  /// numbered CPU cores (e.g. `cpu0..cpu7` or `core_0..core_7`), otherwise
  /// `N sensor(s)`.
  static String formatSensorCountLabel(Iterable<String> keys) {
    final keyList = keys.toList(growable: false);
    final count = keyList.length;
    if (count == 0) return '0 sensors';
    final allCores = keyList.every((k) => _coreKeyRegex.hasMatch(k.trim()));
    if (allCores) {
      return '$count ${count == 1 ? 'core' : 'cores'}';
    }
    return '$count ${count == 1 ? 'sensor' : 'sensors'}';
  }

  Color _usageColor(double? usage, ColorScheme colorScheme) {
    if (usage == null) return colorScheme.onSurfaceVariant;
    if (usage > 85) return AppColors.critical;
    if (usage >= 60) return AppColors.warning;
    return colorScheme.primary;
  }

  Color _tempColor(double? temp, ColorScheme colorScheme) {
    if (temp == null) return colorScheme.onSurfaceVariant;
    if (temp >= 85) return AppColors.critical;
    if (temp >= 75) return AppColors.warning;
    return AppColors.healthy;
  }

  String _tempStatusLabel(double? temp) {
    if (temp == null) return 'No sensor';
    if (temp >= 85) return 'Critical';
    if (temp >= 75) return 'Warm';
    return 'Normal';
  }

  String _formatCoreLabel(String rawKey) {
    final cleaned = rawKey.trim();
    if (cleaned.toLowerCase().startsWith('core_')) {
      return 'C${cleaned.substring(5)}';
    }
    if (cleaned.toLowerCase().startsWith('core ')) {
      return 'C${cleaned.substring(5)}';
    }
    if (cleaned.length > 12) {
      return '${cleaned.substring(0, 11)}…';
    }
    return cleaned;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    if (showThermalsOnly) {
      return _buildThermals(context, colorScheme);
    }
    return _buildLoad(context, colorScheme);
  }

  Widget _buildLoad(BuildContext context, ColorScheme colorScheme) {
    final theme = Theme.of(context);
    final usage = cpuUsage;
    final usageRatio = usage != null ? (usage / 100.0).clamp(0.0, 1.0) : 0.0;
    final usageColor = _usageColor(usage, colorScheme);

    final validLoadEntries = <(String, double)>[
      for (int i = 0; i < loadavg.length && i < 3; i++)
        if (!loadavg[i].isNaN && !loadavg[i].isInfinite && loadavg[i] >= 0)
          (const ['1m', '5m', '15m'][i], loadavg[i]),
    ];

    final coreUsageEntries = perCoreUsageByKey.entries.toList(growable: false);
    final displayCoreUsage = isCompact && coreUsageEntries.length > 6
        ? coreUsageEntries.sublist(0, 6)
        : coreUsageEntries;
    final remainingCores = coreUsageEntries.length - displayCoreUsage.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              FormatUtils.formatPercent(usage, decimals: 1),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: usageColor,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Overall Load',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            if (cpuHistory.length >= 2)
              Text(
                '${cpuHistory.length} samples',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: LinearProgressIndicator(
            value: usage != null ? usageRatio : 0.0,
            backgroundColor: colorScheme.surfaceContainerHighest,
            valueColor: AlwaysStoppedAnimation<Color>(usageColor),
            minHeight: 7,
          ),
        ),
        if (validLoadEntries.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final entry in validLoadEntries)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest
                        .withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${entry.$1} ',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        entry.$2.toStringAsFixed(2),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: colorScheme.onSurface,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
        if (!isCompact && cpuHistory.length >= 2) ...[
          const SizedBox(height: 12),
          _CpuSparkline(
            values: cpuHistory,
            color: usageColor,
          ),
        ],
        if (displayCoreUsage.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ...displayCoreUsage.map((entry) {
                final cColor = _usageColor(entry.value, colorScheme);
                final isElevated = entry.value >= 60;
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: isElevated
                        ? cColor.withValues(alpha: 0.14)
                        : colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${_formatCoreLabel(entry.key)}: ${FormatUtils.formatPercent(entry.value, decimals: 0)}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: isElevated ? cColor : colorScheme.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                );
              }),
              if (remainingCores > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest
                        .withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '+$remainingCores more',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildThermals(BuildContext context, ColorScheme colorScheme) {
    final theme = Theme.of(context);
    final temp = cpuTemp;
    final tColor = _tempColor(temp, colorScheme);
    final statusLabel = _tempStatusLabel(temp);

    final coreEntries = perCoreTempsByKey.isNotEmpty
        ? perCoreTempsByKey.entries.toList(growable: false)
        : perCoreTemps
            .asMap()
            .entries
            .map((e) => MapEntry('core_${e.key}', e.value))
            .toList(growable: false);

    final displayEntries =
        isCompact && coreEntries.length > 6 ? coreEntries.sublist(0, 6) : coreEntries;
    final remaining = coreEntries.length - displayEntries.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              FormatUtils.formatTempC(temp),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: tColor,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: tColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                statusLabel,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: tColor,
                ),
              ),
            ),
            const Spacer(),
            if (coreEntries.isNotEmpty)
              Flexible(
                child: Text(
                  formatSensorCountLabel(coreEntries.map((e) => e.key)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 11,
                    color: colorScheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
          ],
        ),
        if (displayEntries.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ...displayEntries.map((entry) {
                final cColor = _tempColor(entry.value, colorScheme);
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest
                        .withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${_formatCoreLabel(entry.key)}: ${FormatUtils.formatTempC(entry.value)}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: cColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                );
              }),
              if (remaining > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest
                        .withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '+$remaining more',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
        ] else if (temp == null) ...[
          const SizedBox(height: 6),
          Text(
            'No CPU temperature sensor reported by TrueNAS.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

class _CpuSparkline extends StatelessWidget {
  final List<double> values;
  final Color color;

  const _CpuSparkline({
    required this.values,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final spots = <FlSpot>[
      for (int i = 0; i < values.length; i++)
        FlSpot(i.toDouble(), values[i].clamp(0.0, 100.0)),
    ];
    final maxVal = values.reduce((a, b) => a > b ? a : b);
    final maxY = maxVal < 20 ? 25.0 : (maxVal * 1.15).clamp(25.0, 100.0);
    final colorScheme = Theme.of(context).colorScheme;

    return RepaintBoundary(
      child: SizedBox(
        height: 68,
        child: LineChart(
          LineChartData(
            minX: 0,
            maxX: (values.length - 1).toDouble(),
            minY: 0,
            maxY: maxY,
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
                barWidth: 2.2,
                isStrokeCapRound: true,
                dotData: const FlDotData(show: false),
                belowBarData: BarAreaData(
                  show: true,
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      color.withValues(alpha: 0.28),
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

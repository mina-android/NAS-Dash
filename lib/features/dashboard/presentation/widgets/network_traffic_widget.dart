import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/format_utils.dart';
import '../../models/telemetry_models.dart';

class NetworkTrafficWidget extends StatelessWidget {
  final List<NetworkInterfaceTelemetry> interfaces;
  final List<double> netRxHistory;
  final List<double> netTxHistory;
  final bool isCompact;

  const NetworkTrafficWidget({
    super.key,
    this.interfaces = const [],
    this.netRxHistory = const [],
    this.netTxHistory = const [],
    this.isCompact = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasChart = netRxHistory.length >= 2 || netTxHistory.length >= 2;

    if (interfaces.isEmpty && !hasChart) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(
          'No active interfaces detected.',
          style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 12),
        ),
      );
    }

    final displayIfaces =
        isCompact && interfaces.length > 2 ? interfaces.sublist(0, 2) : interfaces;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasChart) ...[
          _NetworkSparkline(
            rxHistory: netRxHistory,
            txHistory: netTxHistory,
            rxColor: AppColors.healthy,
            txColor: colorScheme.primary,
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const _LegendDot(color: AppColors.healthy, label: 'Rx (In)'),
              const SizedBox(width: 14),
              _LegendDot(color: colorScheme.primary, label: 'Tx (Out)'),
            ],
          ),
          if (displayIfaces.isNotEmpty) const SizedBox(height: 10),
        ],
        ...displayIfaces.asMap().entries.map((entry) {
          final iface = entry.value;
          final isLast = entry.key == displayIfaces.length - 1;
          final statusColor =
              iface.isLinkUp ? AppColors.healthy : AppColors.critical;

          return Container(
            margin: EdgeInsets.only(bottom: isLast ? 0 : 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.25),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      iface.name.toUpperCase(),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          iface.linkStatus,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: statusColor,
                          ),
                        ),
                      ),
                    ),
                    if (!isCompact && iface.ipAddress.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          iface.ipAddress,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: colorScheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          const Icon(
                            Icons.arrow_downward_rounded,
                            size: 14,
                            color: AppColors.healthy,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              iface.rxFormatted,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: colorScheme.onSurface,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Row(
                        children: [
                          Icon(
                            Icons.arrow_upward_rounded,
                            size: 14,
                            color: colorScheme.primary,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              iface.txFormatted,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: colorScheme.onSurface,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        }),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _NetworkSparkline extends StatelessWidget {
  final List<double> rxHistory;
  final List<double> txHistory;
  final Color rxColor;
  final Color txColor;

  const _NetworkSparkline({
    required this.rxHistory,
    required this.txHistory,
    required this.rxColor,
    required this.txColor,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final len = math.max(rxHistory.length, txHistory.length);
    if (len < 2) return const SizedBox.shrink();

    double maxRate = 1024.0;
    for (final v in rxHistory) {
      if (v > maxRate) maxRate = v;
    }
    for (final v in txHistory) {
      if (v > maxRate) maxRate = v;
    }

    LineChartBarData makeBar(List<double> values, Color color) {
      final spots = <FlSpot>[
        for (int i = 0; i < values.length; i++)
          FlSpot(i.toDouble(), math.max(0.0, values[i])),
      ];
      return LineChartBarData(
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
              color.withValues(alpha: 0.18),
              color.withValues(alpha: 0.0),
            ],
          ),
        ),
      );
    }

    return RepaintBoundary(
      child: SizedBox(
        height: 68,
        child: LineChart(
          LineChartData(
            minX: 0,
            maxX: (len - 1).toDouble(),
            minY: 0,
            maxY: maxRate * 1.18,
            gridData: const FlGridData(show: false),
            titlesData: const FlTitlesData(show: false),
            borderData: FlBorderData(show: false),
            lineTouchData: LineTouchData(
              touchTooltipData: LineTouchTooltipData(
                getTooltipColor: (_) => colorScheme.surfaceContainerHighest,
                tooltipBorderRadius: BorderRadius.circular(8),
                getTooltipItems: (spots) => spots
                    .map(
                      (s) => LineTooltipItem(
                        FormatUtils.formatByteRate(s.y),
                        TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: s.bar.color ?? colorScheme.onSurface,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
            lineBarsData: [
              if (rxHistory.length >= 2) makeBar(rxHistory, rxColor),
              if (txHistory.length >= 2) makeBar(txHistory, txColor),
            ],
          ),
          duration: Duration.zero,
        ),
      ),
    );
  }
}

import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/providers/aod_mode_provider.dart';
import '../../../../core/providers/landscape_mode_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/format_utils.dart';
import '../../../auth/models/server_profile.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../models/telemetry_models.dart';
import '../../providers/telemetry_provider.dart';
import 'health_summary_sheet.dart';

/// True-black (#000000) OLED Always-On Display overlay shown in Landscape
/// Dashboard mode after inactivity, honoring user night tint and tile choices.
class LandscapeAodOverlay extends ConsumerStatefulWidget {
  final VoidCallback onWake;

  const LandscapeAodOverlay({
    super.key,
    required this.onWake,
  });

  @override
  ConsumerState<LandscapeAodOverlay> createState() =>
      _LandscapeAodOverlayState();
}

class _LandscapeAodOverlayState extends ConsumerState<LandscapeAodOverlay> {
  static const List<Offset> _burnInShifts = [
    Offset(0, 0),
    Offset(6, -4),
    Offset(-6, -4),
    Offset(-6, 4),
    Offset(6, 4),
  ];

  int _shiftIndex = 0;
  Timer? _shiftTimer;

  @override
  void initState() {
    super.initState();
    _shiftTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (!mounted) return;
      setState(() {
        _shiftIndex = (_shiftIndex + 1) % _burnInShifts.length;
      });
    });
  }

  @override
  void dispose() {
    _shiftTimer?.cancel();
    super.dispose();
  }

  Color _baseTint(AodNightTint tint) {
    switch (tint) {
      case AodNightTint.neutral:
        return Colors.white;
      case AodNightTint.amber:
        return const Color(0xFFFFB74D);
      case AodNightTint.red:
        return const Color(0xFFFF6E6E);
    }
  }

  Color _statusDotColor(HealthLevel level, AodNightTint tint) {
    if (tint == AodNightTint.red) {
      return _baseTint(tint).withValues(alpha: level == HealthLevel.critical ? 0.9 : 0.6);
    }
    return healthLevelColor(level).withValues(alpha: 0.78);
  }

  @override
  Widget build(BuildContext context) {
    final telemetry = ref.watch(telemetryProvider).value;
    final deviceStatus = ref.watch(deviceTelemetryProvider);
    final activeServer = ref.watch(activeServerProvider);
    final aodState = ref.watch(aodModeProvider);

    final base = _baseTint(aodState.nightTint);
    final primaryInk = base.withValues(alpha: 0.74);
    final secondaryInk = base.withValues(alpha: 0.44);
    final mutedInk = base.withValues(alpha: 0.28);
    final tileFill = base.withValues(alpha: 0.025);
    final tileBorder = base.withValues(alpha: 0.08);

    final routeLabel =
        activeServer?.activeRoute == ActiveRoute.vpn ? 'VPN' : 'LAN';
    final shift = _burnInShifts[_shiftIndex];
    final dateStr = FormatUtils.formatDayDate(DateTime.now());
    final health = telemetry?.overallHealth ?? HealthLevel.healthy;

    final versionText = (telemetry != null &&
            telemetry.systemInfo.version != FormatUtils.placeholder)
        ? telemetry.systemInfo.version
        : FormatUtils.placeholder;
    final loadAvgText = (telemetry != null && telemetry.systemInfo.loadavg.isNotEmpty)
        ? 'Load ${telemetry.systemInfo.loadavg.map((e) => e.toStringAsFixed(2)).join(', ')}'
        : 'Load ${FormatUtils.placeholder}';

    final enabledTiles = aodState.enabledTiles;
    final tileWidgets = <Widget>[];

    if (enabledTiles.contains(AodMetricTile.cpu)) {
      tileWidgets.add(
        _AodTileCard(
          icon: Icons.speed_rounded,
          label: 'CPU',
          primaryValue: FormatUtils.formatPercent(telemetry?.cpuUsage, decimals: 1),
          secondaryValue: FormatUtils.formatTempC(telemetry?.cpuTemp),
          primaryInk: primaryInk,
          secondaryInk: secondaryInk,
          fill: tileFill,
          border: tileBorder,
        ),
      );
    }

    if (enabledTiles.contains(AodMetricTile.ram)) {
      tileWidgets.add(
        _AodTileCard(
          icon: Icons.memory_rounded,
          label: 'RAM & ARC',
          primaryValue:
              FormatUtils.formatPercent(telemetry?.ramUsagePercent, decimals: 1),
          secondaryValue:
              'ARC ${FormatUtils.formatBytes(telemetry?.arcSizeBytes)}',
          primaryInk: primaryInk,
          secondaryInk: secondaryInk,
          fill: tileFill,
          border: tileBorder,
        ),
      );
    }

    if (enabledTiles.contains(AodMetricTile.network)) {
      tileWidgets.add(
        _AodTileCard(
          icon: Icons.swap_vert_rounded,
          label: 'NETWORK',
          primaryValue:
              '↓ ${FormatUtils.formatByteRate(telemetry?.totalNetRxBytesPerSec)}',
          secondaryValue:
              '↑ ${FormatUtils.formatByteRate(telemetry?.totalNetTxBytesPerSec)}',
          primaryInk: primaryInk,
          secondaryInk: secondaryInk,
          fill: tileFill,
          border: tileBorder,
        ),
      );
    }

    if (enabledTiles.contains(AodMetricTile.poolUsage)) {
      final pools = telemetry?.pools ?? const [];
      final onlinePools = pools
          .where((p) =>
              p['healthy'] != false &&
              (p['status']?.toString().toUpperCase() ?? '') == 'ONLINE')
          .length;
      final maxPct = telemetry?.maxPoolUsagePercent;
      tileWidgets.add(
        _AodTileCard(
          icon: Icons.storage_rounded,
          label: 'POOLS',
          primaryValue: pools.isNotEmpty
              ? '$onlinePools/${pools.length} OK'
              : FormatUtils.placeholder,
          secondaryValue: maxPct != null
              ? 'Peak ${FormatUtils.formatPercent(maxPct, decimals: 0)}'
              : 'No pool data',
          primaryInk: primaryInk,
          secondaryInk: secondaryInk,
          accentColor: aodState.nightTint == AodNightTint.neutral &&
                  pools.isNotEmpty &&
                  onlinePools < pools.length
              ? AppColors.warning.withValues(alpha: 0.78)
              : null,
          fill: tileFill,
          border: tileBorder,
        ),
      );
    }

    if (enabledTiles.contains(AodMetricTile.maxDiskTemp)) {
      final maxDisk = telemetry?.maxDiskTemp;
      tileWidgets.add(
        _AodTileCard(
          icon: Icons.thermostat_rounded,
          label: 'DISK TEMP',
          primaryValue: FormatUtils.formatTempC(maxDisk),
          secondaryValue: telemetry != null
              ? '${telemetry.diskTemps.length} drives'
              : FormatUtils.placeholder,
          primaryInk: primaryInk,
          secondaryInk: secondaryInk,
          accentColor: aodState.nightTint == AodNightTint.neutral &&
                  maxDisk != null &&
                  maxDisk >= 45
              ? (maxDisk >= 55 ? AppColors.critical : AppColors.warning)
                  .withValues(alpha: 0.8)
              : null,
          fill: tileFill,
          border: tileBorder,
        ),
      );
    }

    if (enabledTiles.contains(AodMetricTile.runningApps)) {
      final totalApps = telemetry?.apps.length ?? 0;
      final runningApps = telemetry?.runningAppsCount ?? 0;
      tileWidgets.add(
        _AodTileCard(
          icon: Icons.apps_rounded,
          label: 'APPS',
          primaryValue: telemetry != null
              ? '$runningApps / $totalApps'
              : FormatUtils.placeholder,
          secondaryValue: 'Running',
          primaryInk: primaryInk,
          secondaryInk: secondaryInk,
          fill: tileFill,
          border: tileBorder,
        ),
      );
    }

    return Semantics(
      button: true,
      label: 'Always-on display. Tap anywhere to wake.',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onWake,
        onPanDown: (_) => widget.onWake(),
        child: Material(
          color: Colors.black,
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isCompactWidth = constraints.maxWidth < 680;
                final clockFontSize = isCompactWidth ? 46.0 : 62.0;
                final horizontalPad = isCompactWidth ? 18.0 : 28.0;
                final colCount = tileWidgets.length <= 2
                    ? (tileWidgets.isEmpty ? 1 : tileWidgets.length)
                    : (isCompactWidth ? 2 : (tileWidgets.length > 4 ? 3 : 2));

                return AnimatedPadding(
                  duration: const Duration(milliseconds: 800),
                  curve: Curves.easeInOut,
                  padding: EdgeInsets.fromLTRB(
                    horizontalPad + shift.dx,
                    16 + shift.dy,
                    horizontalPad - shift.dx,
                    14 - shift.dy,
                  ),
                  child: Column(
                    children: [
                      Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              flex: isCompactWidth ? 5 : 4,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      deviceStatus.formattedTime,
                                      style: TextStyle(
                                        fontSize: clockFontSize,
                                        height: 1.0,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -1.5,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                        color: primaryInk,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    dateStr,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: isCompactWidth ? 13.5 : 15,
                                      fontWeight: FontWeight.w500,
                                      color: secondaryInk,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          color: _statusDotColor(
                                            health,
                                            aodState.nightTint,
                                          ),
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          telemetry?.systemInfo.hostname ??
                                              activeServer?.name ??
                                              'TrueNAS',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                            color: primaryInk,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(color: tileBorder),
                                        ),
                                        child: Text(
                                          routeLabel,
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: secondaryInk,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    versionText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: secondaryInk,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    loadAvgText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: mutedInk,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        deviceStatus.isCharging
                                            ? Icons.battery_charging_full_rounded
                                            : Icons.battery_std_rounded,
                                        size: 15,
                                        color: deviceStatus.isCharging &&
                                                aodState.nightTint ==
                                                    AodNightTint.neutral
                                            ? AppColors.healthy
                                                .withValues(alpha: 0.7)
                                            : secondaryInk,
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        deviceStatus.batteryDisplay,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                          color: secondaryInk,
                                        ),
                                      ),
                                      if (telemetry != null) ...[
                                        const SizedBox(width: 12),
                                        Icon(
                                          Icons.schedule_rounded,
                                          size: 13,
                                          color: mutedInk,
                                        ),
                                        const SizedBox(width: 4),
                                        Flexible(
                                          child: Text(
                                            telemetry.systemInfo.formattedUptime,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: mutedInk,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            if (tileWidgets.isNotEmpty) ...[
                              SizedBox(width: isCompactWidth ? 14 : 24),
                              Expanded(
                                flex: 6,
                                child: LayoutBuilder(
                                  builder: (context, rightConstraints) {
                                    const spacing = 10.0;
                                    final itemWidth =
                                        (rightConstraints.maxWidth -
                                                spacing * (colCount - 1)) /
                                            colCount;
                                    return Center(
                                      child: Wrap(
                                        spacing: spacing,
                                        runSpacing: spacing,
                                        children: tileWidgets
                                            .map(
                                              (t) => SizedBox(
                                                width: itemWidth > 0
                                                    ? itemWidth
                                                    : rightConstraints.maxWidth,
                                                child: t,
                                              ),
                                            )
                                            .toList(),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      Text(
                        'Tap anywhere to wake',
                        style: TextStyle(
                          fontSize: 11,
                          letterSpacing: 0.4,
                          color: mutedInk,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _AodTileCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String primaryValue;
  final String secondaryValue;
  final Color primaryInk;
  final Color secondaryInk;
  final Color? accentColor;
  final Color fill;
  final Color border;

  const _AodTileCard({
    required this.icon,
    required this.label,
    required this.primaryValue,
    required this.secondaryValue,
    required this.primaryInk,
    required this.secondaryInk,
    this.accentColor,
    required this.fill,
    required this.border,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, size: 13, color: secondaryInk),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: secondaryInk,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            primaryValue,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: accentColor ?? primaryInk,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            secondaryValue,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              color: secondaryInk,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

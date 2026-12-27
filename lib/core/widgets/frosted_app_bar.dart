import 'dart:ui';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../features/auth/models/server_profile.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/dashboard/providers/telemetry_provider.dart';
import '../providers/landscape_mode_provider.dart';
import '../theme/app_colors.dart';

/// Shared pill style for [FrostedAppBar] action icons.
///
/// Renders a crisp 36×36 visual surface while keeping a **48×48dp** accessible
/// touch target via [MaterialTapTargetSize.padded].
ButtonStyle frostedAppBarActionStyle(
  BuildContext context, {
  bool isActive = false,
}) {
  final colorScheme = Theme.of(context).colorScheme;
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return IconButton.styleFrom(
    backgroundColor: isActive
        ? colorScheme.primaryContainer.withValues(alpha: 0.85)
        : colorScheme.surfaceContainerHighest
            .withValues(alpha: isDark ? 0.45 : 0.65),
    foregroundColor:
        isActive ? colorScheme.primary : colorScheme.onSurfaceVariant,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    ),
    minimumSize: const Size(36, 36),
    fixedSize: const Size(36, 36),
    tapTargetSize: MaterialTapTargetSize.padded,
    padding: EdgeInsets.zero,
  );
}

class FrostedAppBar extends ConsumerWidget implements PreferredSizeWidget {
  final Widget? title;
  final Widget? leading;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  final bool automaticallyImplyLeading;
  final bool showLandscapeToggle;

  /// Optional tap handler for the AppBar title (e.g. quick server switcher).
  /// When provided, the title becomes a pill button with a subtle dropdown chevron.
  final VoidCallback? onTitleTap;

  /// Explicitly forces the title dropdown chevron on or off when [onTitleTap]
  /// is supplied. Defaults to showing it whenever [onTitleTap] is non-null.
  final bool? showTitleChevron;

  const FrostedAppBar({
    super.key,
    this.title,
    this.leading,
    this.actions,
    this.bottom,
    this.automaticallyImplyLeading = true,
    this.showLandscapeToggle = true,
    this.onTitleTap,
    this.showTitleChevron,
  });

  @override
  Size get preferredSize =>
      Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0.0));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final isLandscapeLocked = ref.watch(landscapeModeProvider);
    final isLandscapeViewport = isLandscapeLocked ||
        MediaQuery.orientationOf(context) == Orientation.landscape;

    final trailingActions = <Widget>[
      ...?actions,
      if (showLandscapeToggle)
        IconButton(
          style: frostedAppBarActionStyle(context, isActive: isLandscapeLocked),
          tooltip: isLandscapeLocked
              ? 'Unlock Landscape Dashboard Mode'
              : 'Lock Landscape Dashboard Mode',
          icon: Icon(
            isLandscapeLocked
                ? Icons.screen_lock_landscape_rounded
                : Icons.screen_rotation_rounded,
            size: 19,
          ),
          onPressed: () {
            HapticFeedback.mediumImpact();
            ref.read(landscapeModeProvider.notifier).toggleLandscapeLock();
            ref.read(deviceTelemetryProvider.notifier).refresh();
          },
        ),
    ];

    final combinedActions = <Widget>[
      if (isLandscapeViewport) const _LandscapeStatusCluster(),
      if (isLandscapeViewport && trailingActions.isNotEmpty)
        const SizedBox(width: 2),
      ...trailingActions,
      SizedBox(width: isLandscapeViewport ? 6 : 2),
    ];

    Widget? resolvedTitle = title;
    if (title != null && onTitleTap != null) {
      resolvedTitle = _TappableAppBarTitle(
        onTap: onTitleTap!,
        forceShowChevron: showTitleChevron,
        child: title!,
      );
    }

    return AppBar(
      title: resolvedTitle,
      leading: leading,
      actions: combinedActions,
      bottom: bottom,
      automaticallyImplyLeading: automaticallyImplyLeading,
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      flexibleSpace: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            decoration: BoxDecoration(
              color: isDark
                  ? colorScheme.surfaceContainerLow.withValues(alpha: 0.72)
                  : colorScheme.surfaceContainerLowest.withValues(alpha: 0.82),
              border: Border(
                bottom: BorderSide(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : colorScheme.outlineVariant.withValues(alpha: 0.35),
                  width: 1.0,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TappableAppBarTitle extends ConsumerWidget {
  final VoidCallback onTap;
  final bool? forceShowChevron;
  final Widget child;

  const _TappableAppBarTitle({
    required this.onTap,
    required this.child,
    this.forceShowChevron,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasMultipleProfiles = ref.watch(
      authStateProvider.select((s) => (s.value?.length ?? 0) >= 2),
    );
    final showChevron = forceShowChevron ?? true;

    return Semantics(
      button: true,
      hint: hasMultipleProfiles ? 'Switch server profile' : 'Server details',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: child),
                if (showChevron) ...[
                  const SizedBox(width: 2),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Isolated landscape telemetry cluster so portrait AppBars never rebuild
/// every 15 seconds when device battery or clock ticks.
class _LandscapeStatusCluster extends ConsumerWidget {
  const _LandscapeStatusCluster();

  IconData _batteryIcon(DeviceTelemetryStatus status) {
    if (!status.hasBatteryReading) return Icons.battery_unknown_rounded;
    if (status.isCharging) return Icons.battery_charging_full_rounded;
    final level = status.batteryLevel;
    if (level >= 90) return Icons.battery_full_rounded;
    if (level >= 75) return Icons.battery_6_bar_rounded;
    if (level >= 60) return Icons.battery_5_bar_rounded;
    if (level >= 45) return Icons.battery_4_bar_rounded;
    if (level >= 30) return Icons.battery_3_bar_rounded;
    if (level >= 15) return Icons.battery_2_bar_rounded;
    return Icons.battery_alert_rounded;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final deviceStatus = ref.watch(deviceTelemetryProvider);
    final activeServer = ref.watch(activeServerProvider);

    final isLan = activeServer?.activeRoute != ActiveRoute.vpn;
    final routeLabel = isLan ? 'LAN' : 'VPN';
    final routeColor = isLan ? AppColors.healthy : colorScheme.primary;
    final hasSecondary = activeServer?.hasSecondaryHost == true;

    final batteryColor = !deviceStatus.hasBatteryReading
        ? colorScheme.onSurfaceVariant
        : (deviceStatus.batteryLevel <= 15 && !deviceStatus.isCharging
            ? AppColors.critical
            : (deviceStatus.isCharging
                ? AppColors.healthy
                : colorScheme.onSurfaceVariant));

    final batteryTooltip = !deviceStatus.hasBatteryReading
        ? 'Phone battery unavailable'
        : (deviceStatus.isCharging
            ? 'Phone battery ${deviceStatus.batteryDisplay}, charging'
            : 'Phone battery ${deviceStatus.batteryDisplay}');

    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 1. Connection Pill (LAN / VPN)
          if (activeServer != null) ...[
            Tooltip(
              message: hasSecondary
                  ? 'Connected via $routeLabel. Tap to switch route.'
                  : 'Connected via $routeLabel.',
              child: Semantics(
                button: hasSecondary,
                label: hasSecondary
                    ? 'Connected via $routeLabel, tap to switch route'
                    : 'Connected via $routeLabel',
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: hasSecondary
                        ? () {
                            HapticFeedback.lightImpact();
                            final next =
                                activeServer.activeRoute == ActiveRoute.lan
                                    ? ActiveRoute.vpn
                                    : ActiveRoute.lan;
                            ref
                                .read(authStateProvider.notifier)
                                .toggleRoute(activeServer.id, next);
                            ref
                                .read(telemetryProvider.notifier)
                                .fetchTelemetry();
                          }
                        : null,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: routeColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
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
                          const SizedBox(width: 4),
                          Text(
                            routeLabel,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: routeColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],

          // 2. Phone Battery Pill
          Tooltip(
            message: batteryTooltip,
            child: Semantics(
              label: batteryTooltip,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color:
                      colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _batteryIcon(deviceStatus),
                      size: 14,
                      color: batteryColor,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      deviceStatus.batteryDisplay,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),

          // 3. Desk Clock Time Pill
          Tooltip(
            message: 'Current time ${deviceStatus.formattedTime}',
            child: Semantics(
              label: 'Current time ${deviceStatus.formattedTime}',
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color:
                      colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.schedule_rounded,
                      size: 13,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      deviceStatus.formattedTime,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

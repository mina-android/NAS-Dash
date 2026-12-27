import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/providers/aod_mode_provider.dart';
import '../../../core/providers/landscape_mode_provider.dart';
import '../../../core/providers/server_connection_provider.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../core/utils/format_utils.dart';
import '../../../core/widgets/app_modal_sheet.dart';
import '../../../core/widgets/frosted_app_bar.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../core/widgets/refresh_action_button.dart';
import '../../../core/widgets/responsive_two_column_grid.dart';
import '../../apps/providers/apps_provider.dart';
import '../../auth/models/server_profile.dart';
import '../../auth/presentation/onboarding_screen.dart';
import '../../auth/providers/auth_provider.dart';
import '../../dashboard/models/telemetry_models.dart';
import '../../dashboard/providers/telemetry_provider.dart';
import '../../system/providers/system_provider.dart';
import 'widgets/active_jobs_sheet.dart';
import 'widgets/app_resource_usage_sheet.dart';
import 'widgets/boot_pool_sheet.dart';
import 'widgets/power_logs_sheet.dart';
import 'widgets/services_sheet.dart';
import 'widgets/smb_acl_bottom_sheet.dart';
import 'widgets/users_sheet.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen>
    with WidgetsBindingObserver {
  double _poolWarningThreshold = 85.0;
  bool _isDispatchingPower = false;
  late Future<bool> _notificationsEnabledFuture;
  late Future<String> _appVersionFuture;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _notificationsEnabledFuture =
        NotificationService.instance.areNotificationsEnabled();
    _appVersionFuture = getAppVersion();
    _loadPoolThreshold();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _refreshNotificationStatus();
    }
  }

  void _refreshNotificationStatus() {
    if (!mounted) return;
    setState(() {
      _notificationsEnabledFuture =
          NotificationService.instance.areNotificationsEnabled();
    });
  }

  Future<void> _loadPoolThreshold() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.get(kPoolWarningThresholdKey);
      double? saved;
      if (raw is double && raw.isFinite) {
        saved = raw;
      } else if (raw is int) {
        saved = raw.toDouble();
      }
      if (saved != null && mounted) {
        setState(() {
          _poolWarningThreshold = saved!.clamp(50.0, 99.0);
        });
      }
    } catch (_) {}
  }

  Future<void> _setPoolThreshold(double val) async {
    final clamped = val.clamp(50.0, 99.0).roundToDouble();
    setState(() => _poolWarningThreshold = clamped);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(kPoolWarningThresholdKey, clamped);
    } catch (_) {}
  }

  void _showSnackBar(String message, {Color? backgroundColor}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: backgroundColor),
    );
  }

  Future<void> _launchExternalUrl(String url) async {
    try {
      final uri = Uri.parse(url);
      final canLaunch = await canLaunchUrl(uri);
      if (!canLaunch) {
        _showSnackBar('Could not open link: $url', backgroundColor: AppColors.critical);
        return;
      }
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched) {
        _showSnackBar('Failed to launch browser for $url', backgroundColor: AppColors.critical);
      }
    } catch (e) {
      _showSnackBar('Could not open link: $e', backgroundColor: AppColors.critical);
    }
  }

  Future<void> _handleRefresh() async {
    _refreshNotificationStatus();
    await Future.wait([
      ref.read(authStateProvider.notifier).loadProfiles(),
      ref.read(systemProvider.notifier).fetchSystem(),
      ref.read(telemetryProvider.notifier).fetchTelemetry(),
    ]);
  }

  Future<bool> _showTypedPowerConfirmDialog({required bool isReboot}) async {
    final requiredWord = isReboot ? 'REBOOT' : 'SHUTDOWN';
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _TypedPowerConfirmDialog(
        isReboot: isReboot,
        requiredWord: requiredWord,
      ),
    );
    return confirmed == true;
  }

  Future<bool> _authenticateBiometrics({required bool isReboot}) async {
    final localAuth = LocalAuthentication();
    try {
      final canCheck =
          await localAuth.canCheckBiometrics || await localAuth.isDeviceSupported();
      if (!canCheck) {
        if (!mounted) return false;
        return await _showTypedPowerConfirmDialog(isReboot: isReboot);
      }
      return await localAuth.authenticate(
        localizedReason: isReboot
            ? 'Confirm device biometric or PIN to reboot TrueNAS'
            : 'Confirm device biometric or PIN to shut down TrueNAS',
        biometricOnly: false,
        sensitiveTransaction: true,
      );
    } on LocalAuthException catch (e) {
      if (e.code == LocalAuthExceptionCode.noBiometricsEnrolled ||
          e.code == LocalAuthExceptionCode.noCredentialsSet ||
          e.code == LocalAuthExceptionCode.uiUnavailable) {
        if (!mounted) return false;
        return await _showTypedPowerConfirmDialog(isReboot: isReboot);
      }
      if (e.code == LocalAuthExceptionCode.userCanceled ||
          e.code == LocalAuthExceptionCode.systemCanceled) {
        _showSnackBar('Authentication canceled. Power action aborted.');
        return false;
      }
      final detail = e.description ?? e.code.name;
      _showSnackBar(
        'Authentication failed: $detail',
        backgroundColor: AppColors.critical,
      );
      return false;
    } catch (e) {
      _showSnackBar(
        'Authentication error: $e',
        backgroundColor: AppColors.critical,
      );
      return false;
    }
  }

  Future<void> _confirmDeleteServer(ServerProfile profile) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Server?'),
        content: Text(
          'Remove "${profile.name}" (${profile.currentHost}) from NAS Dash? Stored credentials for this server will be deleted from this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.critical,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await ref.read(authStateProvider.notifier).deleteProfile(profile.id);
      _showSnackBar('Removed server "${profile.name}"');
    }
  }

  void _showPowerDialog(BuildContext context, bool isReboot) {
    if (_isDispatchingPower) return;
    final theme = Theme.of(context);
    final defaultReason = isReboot ? 'Rebooted via NAS Dash' : 'Shut down via NAS Dash';
    final reasonController = TextEditingController(text: defaultReason);

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(
              isReboot ? Icons.restart_alt : Icons.power_settings_new,
              color: theme.colorScheme.onSurface,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(isReboot ? 'Reboot Server?' : 'Shutdown Server?'),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isReboot
                  ? 'Are you sure you want to reboot the TrueNAS SCALE host? All active containers and shares will temporarily disconnect.'
                  : 'Are you sure you want to shut down the TrueNAS SCALE host? You will need physical, IPMI, or Wake-on-LAN access to turn it back on.',
              style: TextStyle(fontSize: 13, color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: reasonController,
              maxLength: 120,
              decoration: InputDecoration(
                labelText: 'Audit Reason (TrueNAS 25.04+)',
                hintText: defaultReason,
                counterText: '',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                isDense: true,
              ),
              style: const TextStyle(fontSize: 13),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.critical,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              final entered = reasonController.text.trim();
              final reason = entered.isEmpty ? defaultReason : entered;
              Navigator.pop(ctx);

              final authenticated = await _authenticateBiometrics(isReboot: isReboot);
              if (!authenticated || !mounted) return;

              setState(() => _isDispatchingPower = true);
              try {
                final result = isReboot
                    ? await ref.read(systemProvider.notifier).reboot(reason: reason)
                    : await ref.read(systemProvider.notifier).shutdown(reason: reason);
                if (result.ok) {
                  if (isReboot) {
                    ref.read(serverConnectionProvider.notifier).markRestarting();
                  } else {
                    ref.read(serverConnectionProvider.notifier).markShutDown();
                  }
                }
                _showSnackBar(
                  result.ok
                      ? 'Power command dispatched'
                      : 'Failed to dispatch command${result.errorMessage != null ? ': ${result.errorMessage}' : ''}',
                  backgroundColor: result.ok ? AppColors.healthy : AppColors.critical,
                );
              } finally {
                if (mounted) {
                  setState(() => _isDispatchingPower = false);
                }
              }
            },
            child: Text(isReboot ? 'Reboot' : 'Shutdown'),
          ),
        ],
      ),
    ).whenComplete(reasonController.dispose);
  }

  String _nightTintLabel(AodNightTint tint) {
    switch (tint) {
      case AodNightTint.neutral:
        return 'Neutral';
      case AodNightTint.amber:
        return 'Amber';
      case AodNightTint.red:
        return 'Red';
    }
  }

  String _metricTileLabel(AodMetricTile tile) {
    switch (tile) {
      case AodMetricTile.cpu:
        return 'CPU';
      case AodMetricTile.ram:
        return 'RAM';
      case AodMetricTile.network:
        return 'Net';
      case AodMetricTile.poolUsage:
        return 'Pools';
      case AodMetricTile.maxDiskTemp:
        return 'Disk Temp';
      case AodMetricTile.runningApps:
        return 'Apps';
    }
  }

  String _formatTimeoutLabel(int seconds) {
    if (seconds >= 60 && seconds % 60 == 0) {
      return seconds == 300 ? '5m' : '${seconds ~/ 60}m';
    }
    return '${seconds}s';
  }

  Widget _sectionLabel(String text, ColorScheme colorScheme) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
        color: colorScheme.onSurfaceVariant,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authStateProvider);
    final activeServer = ref.watch(activeServerProvider);
    final profiles = authState.value ?? const <ServerProfile>[];
    final sysState = ref.watch(systemProvider);
    final sysNotifier = ref.read(systemProvider.notifier);

    // Narrow selects so 1s realtime ticks don't rebuild all settings sections.
    final telemetryShares = ref.watch(
      telemetryProvider.select(
        (s) => s.value?.shares ?? const <Map<String, dynamic>>[],
      ),
    );
    final telemetryServices = ref.watch(
      telemetryProvider.select(
        (s) => s.value?.services ?? const <ServiceItem>[],
      ),
    );
    final telemetryIsLoading = ref.watch(
      telemetryProvider.select((s) => s.isLoading),
    );
    final truenasVersion = ref.watch(
      telemetryProvider.select((s) => s.value?.systemInfo.version),
    );

    final themeSettings = ref.watch(themeSettingsProvider);
    final themeNotifier = ref.read(themeSettingsProvider.notifier);
    final isLandscapeLocked = ref.watch(landscapeModeProvider);
    final aodState = ref.watch(aodModeProvider);
    final aodNotifier = ref.read(aodModeProvider.notifier);
    final isLandscape =
        isLandscapeLocked || MediaQuery.of(context).orientation == Orientation.landscape;
    final appsState = ref.watch(appsProvider);

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final iconColor = colorScheme.onSurfaceVariant;
    final mediaPaddingTop = MediaQuery.of(context).padding.top;
    final topPadding = mediaPaddingTop + kToolbarHeight + 12;
    final bottomPadding = isLandscape ? 24.0 : 96.0;

    final sysShares = sysState.value?.smbShares ?? const <Map<String, dynamic>>[];
    final smbShares = sysShares.isNotEmpty ? sysShares : telemetryShares;

    final sysServicesRaw = sysState.value?.services ?? const <Map<String, dynamic>>[];
    final services = sysServicesRaw.isNotEmpty
        ? sysServicesRaw.map(ServiceItem.fromJson).toList(growable: false)
        : telemetryServices;
    final runningServicesCount = services.where((s) => s.isRunning).length;

    final dimPercent = (aodState.dimFactor * 100).round();
    final dimmerPercent = ((1.0 - aodState.dimFactor) * 100).round();

    final sections = <Widget>[
      // 1. Unified Server Management Card
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: _sectionLabel(
                  'SERVER MANAGEMENT (${profiles.length})',
                  colorScheme,
                ),
              ),
              TextButton.icon(
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add Server'),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const OnboardingScreen(),
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          GlassCard(
            child: profiles.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Center(
                      child: Text(
                        'No servers configured. Tap "Add Server" to get started.',
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (activeServer != null) ...[
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: colorScheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Center(
                                child: Icon(Icons.dns_rounded, color: iconColor, size: 22),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          activeServer.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold,
                                            color: colorScheme.onSurface,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: colorScheme.surfaceContainerHighest,
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          'ACTIVE',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    activeServer.currentHost,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Edit Profile',
                                  icon: Icon(
                                    Icons.edit_outlined,
                                    size: 20,
                                    color: iconColor,
                                  ),
                                  onPressed: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => OnboardingScreen(
                                          initialProfile: activeServer,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                if (profiles.length > 1)
                                  PopupMenuButton<String>(
                                    tooltip: 'Server options',
                                    icon: Icon(
                                      Icons.more_vert,
                                      size: 18,
                                      color: iconColor,
                                    ),
                                    onSelected: (val) {
                                      if (val == 'delete') {
                                        _confirmDeleteServer(activeServer);
                                      }
                                    },
                                    itemBuilder: (_) => const [
                                      PopupMenuItem(
                                        value: 'delete',
                                        child: Text(
                                          'Delete Server',
                                          style: TextStyle(color: AppColors.critical),
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.shield_outlined, size: 14, color: iconColor),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Auth: ${activeServer.authType == AuthType.apiKey ? "API Key" : "Credentials (${activeServer.username})"}'
                                  '${activeServer.allowSelfSigned ? " • TLS Self-Signed" : ""}'
                                  '${(truenasVersion != null && truenasVersion.isNotEmpty && truenasVersion != FormatUtils.placeholder) ? " • $truenasVersion" : ""}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (activeServer.secondaryHost?.isNotEmpty == true) ...[
                          const SizedBox(height: 10),
                          const Divider(),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Route: ${activeServer.activeRoute == ActiveRoute.lan ? "Primary (LAN)" : "Secondary (VPN)"}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Switch(
                                value: activeServer.activeRoute == ActiveRoute.vpn,
                                onChanged: (val) {
                                  ref.read(authStateProvider.notifier).toggleRoute(
                                        activeServer.id,
                                        val ? ActiveRoute.vpn : ActiveRoute.lan,
                                      );
                                },
                              ),
                            ],
                          ),
                        ],
                      ],
                      if (profiles.length > 1) ...[
                        const SizedBox(height: 12),
                        const Divider(),
                        const SizedBox(height: 8),
                        Text(
                          'SWITCH SERVER',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 6),
                        ...profiles.where((p) => p.id != activeServer?.id).map((p) {
                          return Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            decoration: BoxDecoration(
                              color: colorScheme.surfaceContainerHighest
                                  .withValues(alpha: 0.4),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: colorScheme.outlineVariant
                                    .withValues(alpha: 0.3),
                              ),
                            ),
                            child: ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 0,
                              ),
                              leading: Icon(
                                Icons.dns_outlined,
                                color: iconColor,
                                size: 20,
                              ),
                              title: Text(
                                p.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                              subtitle: Text(
                                p.primaryHost,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  FilledButton.tonal(
                                    style: FilledButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 0,
                                      ),
                                    ),
                                    onPressed: () => ref
                                        .read(authStateProvider.notifier)
                                        .setActiveServer(p.id),
                                    child: const Text(
                                      'Switch',
                                      style: TextStyle(fontSize: 11),
                                    ),
                                  ),
                                  PopupMenuButton<String>(
                                    tooltip: 'Server options',
                                    icon: Icon(
                                      Icons.more_vert,
                                      size: 16,
                                      color: iconColor,
                                    ),
                                    onSelected: (val) {
                                      if (val == 'edit') {
                                        Navigator.of(context).push(
                                          MaterialPageRoute(
                                            builder: (_) => OnboardingScreen(
                                              initialProfile: p,
                                            ),
                                          ),
                                        );
                                      } else if (val == 'delete') {
                                        _confirmDeleteServer(p);
                                      }
                                    },
                                    itemBuilder: (_) => const [
                                      PopupMenuItem(
                                        value: 'edit',
                                        child: Text('Edit'),
                                      ),
                                      PopupMenuItem(
                                        value: 'delete',
                                        child: Text(
                                          'Delete',
                                          style: TextStyle(color: AppColors.critical),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                      ],
                    ],
                  ),
          ),
        ],
      ),

      // 2. SMB File Shares
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionLabel('SMB FILE SHARES', colorScheme),
          const SizedBox(height: 8),
          GlassCard(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(
                    children: [
                      Icon(
                        Icons.folder_shared_outlined,
                        color: iconColor,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Active File Shares',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (smbShares.isEmpty && (sysState.isLoading || telemetryIsLoading))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colorScheme.primary,
                        ),
                      ),
                    ),
                  )
                else if (smbShares.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Text(
                      'No SMB file shares configured on this TrueNAS host.',
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  ...smbShares.map((s) {
                    final id = (s['id'] as num?)?.toInt() ?? 0;
                    final name = s['name']?.toString() ?? 'share';
                    final enabled = s['enabled'] as bool? ?? true;
                    final path = s['path']?.toString() ?? '';

                    return Container(
                      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 4,
                        ),
                        leading: Icon(Icons.folder_outlined, color: iconColor),
                        title: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        subtitle: Text(
                          path,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'View ACL / Permissions',
                              icon: Icon(
                                Icons.security_outlined,
                                size: 20,
                                color: iconColor,
                              ),
                              onPressed: () {
                                showAppModalSheet(
                                  context: context,
                                  builder: (_) => SmbAclBottomSheet(
                                    shareName: name,
                                    sharePath: path,
                                    systemNotifier: sysNotifier,
                                    users: sysState.value?.users ?? const [],
                                    groups: sysState.value?.groups ?? const [],
                                  ),
                                );
                              },
                            ),
                            Switch(
                              value: enabled,
                              activeThumbColor: colorScheme.primary,
                              onChanged: (val) async {
                                final ok = await sysNotifier.toggleShare(id, val);
                                ref.read(telemetryProvider.notifier).fetchTelemetry();
                                _showSnackBar(
                                  ok
                                      ? 'Share "$name" ${val ? "enabled" : "disabled"}'
                                      : 'Failed to update share state',
                                  backgroundColor:
                                      ok ? AppColors.healthy : AppColors.critical,
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ),
        ],
      ),

      // 3. System Logs, Services & User Accounts
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionLabel('SYSTEM LOGS, SERVICES & ACCOUNTS', colorScheme),
          const SizedBox(height: 8),
          GlassCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                ListTile(
                  leading: Icon(
                    Icons.miscellaneous_services_outlined,
                    color: iconColor,
                    size: 22,
                  ),
                  title: const Text(
                    'System Services',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    services.isEmpty
                        ? 'Inspect SMB, SSH, NFS, S.M.A.R.T., Cron & UPS status'
                        : '$runningServicesCount of ${services.length} running (read-only)',
                    style: const TextStyle(fontSize: 11),
                  ),
                  trailing: Icon(Icons.chevron_right, size: 18, color: iconColor),
                  onTap: () {
                    showAppModalSheet(
                      context: context,
                      builder: (_) => ServicesSheet(
                        initialServices: services,
                        systemNotifier: sysNotifier,
                      ),
                    );
                  },
                ),
                const Divider(indent: 56),
                ListTile(
                  leading: Icon(
                    Icons.history_toggle_off_rounded,
                    color: iconColor,
                    size: 22,
                  ),
                  title: const Text(
                    'Host Power & Reboot History',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'Server restart, shutdown, and boot operation dates',
                    style: TextStyle(fontSize: 11),
                  ),
                  trailing: Icon(Icons.chevron_right, size: 18, color: iconColor),
                  onTap: () {
                    showAppModalSheet(
                      context: context,
                      builder: (_) => PowerLogsSheet(systemNotifier: sysNotifier),
                    );
                  },
                ),
                const Divider(indent: 56),
                ListTile(
                  leading: Icon(
                    Icons.manage_accounts_outlined,
                    color: iconColor,
                    size: 22,
                  ),
                  title: const Text(
                    'Created User Accounts',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    'Inspect non-system users, UIDs, and sudo privileges (${sysState.value?.users.length ?? 0} total)',
                    style: const TextStyle(fontSize: 11),
                  ),
                  trailing: Icon(Icons.chevron_right, size: 18, color: iconColor),
                  onTap: () {
                    showAppModalSheet(
                      context: context,
                      builder: (_) => UsersSheet(
                        users: sysState.value?.users ?? const [],
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),

      // 4. Advanced Controls & Telemetry
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionLabel('ADVANCED CONTROLS & TELEMETRY', colorScheme),
          const SizedBox(height: 8),
          GlassCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.storage_rounded, size: 18, color: iconColor),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Storage Pool Warning Alert',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${_poolWarningThreshold.round()}%',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Alerts fire both in-app and during 15-minute background checks when any pool reaches this capacity.',
                        style: TextStyle(
                          fontSize: 11,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      Slider(
                        value: _poolWarningThreshold,
                        min: 50.0,
                        max: 99.0,
                        divisions: 49,
                        label: '${_poolWarningThreshold.round()}%',
                        onChanged: _setPoolThreshold,
                      ),
                    ],
                  ),
                ),
                const Divider(),
                ListTile(
                  leading: Icon(Icons.pending_actions_rounded, color: iconColor),
                  title: const Text(
                    'Active Jobs & Tasks Monitor',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'Live view of running TrueNAS background tasks with abort',
                    style: TextStyle(fontSize: 11),
                  ),
                  trailing: Icon(Icons.chevron_right, size: 18, color: iconColor),
                  onTap: () {
                    showAppModalSheet(
                      context: context,
                      builder: (_) => ActiveJobsSheet(systemNotifier: sysNotifier),
                    );
                  },
                ),
                const Divider(indent: 56),
                ListTile(
                  leading: Icon(Icons.shield_outlined, color: iconColor),
                  title: const Text(
                    'OS Boot Pool & SSD Health',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'Boot drive status, member devices, and ZFS scrub health',
                    style: TextStyle(fontSize: 11),
                  ),
                  trailing: Icon(Icons.chevron_right, size: 18, color: iconColor),
                  onTap: () {
                    showAppModalSheet(
                      context: context,
                      builder: (_) => BootPoolSheet(systemNotifier: sysNotifier),
                    );
                  },
                ),
                const Divider(indent: 56),
                ListTile(
                  leading: Icon(Icons.apps_outlined, color: iconColor),
                  title: const Text(
                    'App Containers & Ports',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'Runtime state, versions, and mapped ports (no CPU/RAM stats API in 25.10.8)',
                    style: TextStyle(fontSize: 11),
                  ),
                  trailing: Icon(Icons.chevron_right, size: 18, color: iconColor),
                  onTap: () {
                    showAppModalSheet(
                      context: context,
                      builder: (_) => AppResourceUsageSheet(
                        apps: appsState.value ?? const [],
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),

      // 5. Host Power Management
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionLabel('HOST POWER CONTROLS', colorScheme),
          const SizedBox(height: 8),
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.power_settings_new, color: iconColor, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Host Power Management',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Fail-closed biometric / device lock guard (or typed confirmation when no lock is enrolled).',
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _isDispatchingPower
                            ? null
                            : () => _showPowerDialog(context, true),
                        icon: Icon(Icons.restart_alt, color: colorScheme.onSurface),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Reboot Host'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.critical,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: _isDispatchingPower
                            ? null
                            : () => _showPowerDialog(context, false),
                        icon: const Icon(
                          Icons.power_settings_new,
                          color: Colors.white,
                        ),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Shutdown'),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),

      // 6. Appearance & Theme Card
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionLabel('APPEARANCE & THEME', colorScheme),
          const SizedBox(height: 8),
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.palette_outlined, color: iconColor, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Theme Mode',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<ThemeMode>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      padding: WidgetStatePropertyAll(
                        EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                      ),
                    ),
                    segments: const [
                      ButtonSegment(
                        value: ThemeMode.system,
                        icon: Icon(Icons.brightness_auto, size: 16),
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('System', maxLines: 1),
                        ),
                      ),
                      ButtonSegment(
                        value: ThemeMode.light,
                        icon: Icon(Icons.light_mode, size: 16),
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Light', maxLines: 1),
                        ),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        icon: Icon(Icons.dark_mode, size: 16),
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Dark', maxLines: 1),
                        ),
                      ),
                    ],
                    selected: {themeSettings.themeMode},
                    onSelectionChanged: (set) {
                      themeNotifier.setThemeMode(set.first);
                    },
                  ),
                ),
                const SizedBox(height: 14),
                const Divider(),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Android Dynamic Colors (Material You)',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'Adapts UI palette to your Android 12+ wallpaper colors',
                    style: TextStyle(fontSize: 11),
                  ),
                  value: themeSettings.useDynamicColors,
                  onChanged: themeNotifier.setUseDynamicColors,
                ),
              ],
            ),
          ),
        ],
      ),

      // 7. Landscape Kiosk & AOD Settings Card
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionLabel('LANDSCAPE KIOSK & AOD', colorScheme),
          const SizedBox(height: 8),
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.screen_rotation_rounded, color: iconColor, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Desk Dashboard & Always-On Display',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Landscape Dashboard Lock (Kiosk Mode)',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'Locks orientation to landscape, keeps screen awake, and displays 2-column dashboard',
                    style: TextStyle(fontSize: 11),
                  ),
                  value: isLandscapeLocked,
                  onChanged: (val) =>
                      ref.read(landscapeModeProvider.notifier).setLandscapeLock(val),
                ),
                const Divider(),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Landscape Always-On Display (AOD)',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    'True-black OLED desk display after ${_formatTimeoutLabel(aodState.timeoutSeconds)} of inactivity',
                    style: const TextStyle(fontSize: 11),
                  ),
                  value: aodState.enabled,
                  onChanged: aodNotifier.setEnabled,
                ),
                const Divider(),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(Icons.timer_outlined, size: 16, color: iconColor),
                    const SizedBox(width: 6),
                    Text(
                      'Inactivity Timeout',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: AodModeState.allowedTimeoutSeconds.map((sec) {
                    return ChoiceChip(
                      label: Text(_formatTimeoutLabel(sec)),
                      selected: aodState.timeoutSeconds == sec,
                      visualDensity: VisualDensity.compact,
                      onSelected: aodState.enabled
                          ? (_) => aodNotifier.setTimeoutSeconds(sec)
                          : null,
                    );
                  }).toList(growable: false),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Icon(Icons.brightness_low_outlined, size: 16, color: iconColor),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'AOD Dimming',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '$dimPercent% ($dimmerPercent% dimmer)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: aodState.dimFactor.clamp(
                    AodModeState.minDimFactor,
                    AodModeState.maxDimFactor,
                  ),
                  min: AodModeState.minDimFactor,
                  max: AodModeState.maxDimFactor,
                  divisions: 17,
                  label: '$dimPercent% ($dimmerPercent% dimmer)',
                  onChanged: aodState.enabled ? aodNotifier.setDimFactor : null,
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(Icons.bedtime_outlined, size: 16, color: iconColor),
                    const SizedBox(width: 6),
                    Text(
                      'Night Tint',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: AodNightTint.values.map((tint) {
                    return ChoiceChip(
                      label: Text(_nightTintLabel(tint)),
                      selected: aodState.nightTint == tint,
                      visualDensity: VisualDensity.compact,
                      onSelected: aodState.enabled
                          ? (_) => aodNotifier.setNightTint(tint)
                          : null,
                    );
                  }).toList(growable: false),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Icon(Icons.grid_view_outlined, size: 16, color: iconColor),
                    const SizedBox(width: 6),
                    Text(
                      'AOD Metric Tiles',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: AodMetricTile.values.map((tile) {
                    return FilterChip(
                      label: Text(_metricTileLabel(tile)),
                      selected: aodState.enabledTiles.contains(tile),
                      visualDensity: VisualDensity.compact,
                      onSelected: aodState.enabled
                          ? (_) => aodNotifier.toggleMetricTile(tile)
                          : null,
                    );
                  }).toList(growable: false),
                ),
              ],
            ),
          ),
        ],
      ),

      // 8. System Notifications & Push Alerts Card
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionLabel('NOTIFICATIONS & ALERTS', colorScheme),
          const SizedBox(height: 8),
          GlassCard(
            child: FutureBuilder<bool>(
              future: _notificationsEnabledFuture,
              builder: (context, snapshot) {
                final enabled = snapshot.data ?? true;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.notifications_active_outlined,
                          color: iconColor,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Server Alerts Engine',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            enabled ? 'Allowed' : 'Permission Required',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Push notifications trigger via TrueNAS WebSocket alert event stream and 15-minute background workers.',
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        if (!enabled)
                          ElevatedButton.icon(
                            icon: const Icon(Icons.security, size: 16),
                            label: const Text('Grant Notification Access'),
                            onPressed: () async {
                              final granted = await NotificationService.instance
                                  .requestPermissions();
                              if (!mounted) return;
                              _refreshNotificationStatus();
                              _showSnackBar(
                                granted
                                    ? 'Notification permission granted!'
                                    : 'Please enable notifications in Android Settings.',
                              );
                            },
                          ),
                        ElevatedButton.icon(
                          icon: const Icon(Icons.send_outlined, size: 16),
                          label: const Text('Test Local Alert Notification'),
                          onPressed: () async {
                            await NotificationService.instance
                                .requestPermissions();
                            await NotificationService.instance
                                .showAlertNotification(
                              uuid: 'test_${DateTime.now().millisecondsSinceEpoch}',
                              title: 'Test Notification (INFO)',
                              body: 'NAS Dash alert notification channel is working correctly!',
                              level: 'INFO',
                              force: true,
                            );
                            if (!mounted) return;
                            _refreshNotificationStatus();
                            _showSnackBar(
                              'Test notification dispatched to status bar',
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),

      // 9. About Section
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionLabel('ABOUT', colorScheme),
          const SizedBox(height: 8),
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.dns, color: iconColor, size: 22),
                  ),
                  title: Text(
                    'NAS Dash',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  subtitle: Text(
                    'TrueNAS SCALE Dashboard & Control Panel',
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: FutureBuilder<String>(
                      future: _appVersionFuture,
                      builder: (_, snapshot) {
                        final version = snapshot.data ?? FormatUtils.placeholder;
                        return Text(
                          version,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                const Divider(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.person_outline, color: iconColor),
                  title: Text(
                    'Developer',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  subtitle: Text(
                    'Discover more projects by Mina Android',
                    style: TextStyle(
                      fontSize: 11,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  trailing: Icon(Icons.chevron_right, color: iconColor),
                  onTap: () {
                    showDialog<void>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text(
                          'Developer Info',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        content: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ListTile(
                              leading: Icon(Icons.code_rounded, color: iconColor),
                              title: const Text('GitHub Profile'),
                              subtitle: const Text(
                                'github.com/mina-android',
                                style: TextStyle(fontSize: 11),
                              ),
                              trailing: const Icon(Icons.open_in_new, size: 16),
                              onTap: () {
                                Navigator.pop(ctx);
                                _launchExternalUrl('https://github.com/mina-android');
                              },
                            ),
                            ListTile(
                              leading: Icon(Icons.language_rounded, color: iconColor),
                              title: const Text('Developer Website'),
                              subtitle: const Text(
                                'portfolio.minaashraf285.workers.dev',
                                style: TextStyle(fontSize: 11),
                              ),
                              trailing: const Icon(Icons.open_in_new, size: 16),
                              onTap: () {
                                Navigator.pop(ctx);
                                _launchExternalUrl(
                                  'https://portfolio.minaashraf285.workers.dev',
                                );
                              },
                            ),
                          ],
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Close'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                const Divider(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.code, color: iconColor),
                  title: Text(
                    'GitHub Repository',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  subtitle: Text(
                    'View source code and contribute',
                    style: TextStyle(
                      fontSize: 11,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  trailing: Icon(Icons.open_in_new, size: 16, color: iconColor),
                  onTap: () => _launchExternalUrl(
                    'https://github.com/mina-android/NAS-Dash',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ];

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: FrostedAppBar(
        title: const Text('System & Settings'),
        actions: [
          RefreshActionButton(onRefresh: _handleRefresh),
        ],
      ),
      body: RefreshIndicator(
        edgeOffset: mediaPaddingTop + kToolbarHeight,
        onRefresh: _handleRefresh,
        child: isLandscape
            ? SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(16, topPadding, 16, bottomPadding),
                child: MasonryTwoColumnGrid(
                  crossAxisSpacing: 14,
                  mainAxisSpacing: 20,
                  children: sections,
                ),
              )
            : ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(16, topPadding, 16, bottomPadding),
                itemCount: sections.length,
                separatorBuilder: (_, _) => const SizedBox(height: 20),
                itemBuilder: (_, index) => sections[index],
              ),
      ),
    );
  }
}

class _TypedPowerConfirmDialog extends StatefulWidget {
  final bool isReboot;
  final String requiredWord;

  const _TypedPowerConfirmDialog({
    required this.isReboot,
    required this.requiredWord,
  });

  @override
  State<_TypedPowerConfirmDialog> createState() =>
      _TypedPowerConfirmDialogState();
}

class _TypedPowerConfirmDialogState extends State<_TypedPowerConfirmDialog> {
  final TextEditingController _controller = TextEditingController();
  bool _matches = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Row(
        children: [
          Icon(
            Icons.verified_user_outlined,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          const Expanded(child: Text('Manual Confirmation Required')),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'This device has no biometric or screen lock available for verification. Type ${widget.requiredWord} exactly to confirm this power action.',
            style: TextStyle(
              fontSize: 13,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'Type ${widget.requiredWord}',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              isDense: true,
            ),
            onChanged: (value) {
              final next = value == widget.requiredWord;
              if (next != _matches) {
                setState(() => _matches = next);
              }
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.critical,
            foregroundColor: Colors.white,
          ),
          onPressed: _matches ? () => Navigator.pop(context, true) : null,
          child: Text(widget.isReboot ? 'Confirm Reboot' : 'Confirm Shutdown'),
        ),
      ],
    );
  }
}

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/app_modal_sheet.dart';
import '../../../../core/widgets/glass_card.dart';
import '../../../auth/models/server_profile.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../models/app_model.dart';
import '../../providers/apps_provider.dart';
import 'app_icon_widget.dart';

/// Resolves and validates a TrueNAS app portal URL.
///
/// Rewrites wildcard/loopback/blank hosts (`0.0.0.0`, `localhost`, `127.0.0.1`,
/// `::`, `::1`) to the active server's host on **both** LAN and VPN, and also
/// rewrites any host when connected over VPN with a secondary host configured.
/// Returns `null` if the URL is invalid or uses a non-http(s) scheme.
String? resolveAppPortalUrl(String rawUrl, ServerProfile? profile) {
  final trimmed = rawUrl.trim();
  if (trimmed.isEmpty) return null;

  final uri = Uri.tryParse(trimmed);
  if (uri == null) return null;

  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return null;

  if (profile == null) {
    return uri.host.isNotEmpty ? uri.toString() : null;
  }

  final activeUri = Uri.tryParse(profile.normalizedHttpUrl);
  if (activeUri == null || activeUri.host.isEmpty) {
    return uri.host.isNotEmpty ? uri.toString() : null;
  }

  final lowerHost = uri.host.toLowerCase().replaceAll('[', '').replaceAll(']', '');
  final isLocalOrBlank = lowerHost.isEmpty ||
      lowerHost == '0.0.0.0' ||
      lowerHost == 'localhost' ||
      lowerHost == '127.0.0.1' ||
      lowerHost == '::' ||
      lowerHost == '::1';

  final isVpnRewrite =
      profile.activeRoute == ActiveRoute.vpn && profile.hasSecondaryHost;

  if (isLocalOrBlank || isVpnRewrite) {
    return uri.replace(host: activeUri.host).toString();
  }

  return uri.toString();
}

/// Opens a resolved app portal URL in an external browser, displaying a
/// SnackBar if the URL is invalid or cannot be launched.
Future<void> launchAppPortal(
  BuildContext context,
  String rawUrl,
  ServerProfile? profile,
) async {
  final resolved = resolveAppPortalUrl(rawUrl, profile);
  if (resolved == null) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Invalid portal URL.'),
          backgroundColor: AppColors.critical,
        ),
      );
    }
    return;
  }

  final uri = Uri.tryParse(resolved);
  if (uri == null) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to parse portal URL.'),
          backgroundColor: AppColors.critical,
        ),
      );
    }
    return;
  }

  try {
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not open portal: $resolved'),
          backgroundColor: AppColors.critical,
        ),
      );
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to open portal: $e'),
          backgroundColor: AppColors.critical,
        ),
      );
    }
  }
}

/// Shared confirmation dialog before stopping a running TrueNAS app.
Future<bool> confirmAppStop(BuildContext context, String appName) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Stop $appName?'),
      content: Text(
        'Active connections and services provided by "$appName" will be interrupted until it is started again.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.critical,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Stop App'),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// Shared confirmation dialog before upgrading a TrueNAS app.
Future<bool> confirmAppUpgrade(
  BuildContext context, {
  required String appName,
  required String currentVersion,
  String? nextVersion,
}) async {
  final target = (nextVersion != null && nextVersion.isNotEmpty)
      ? 'from $currentVersion to $nextVersion'
      : 'to the latest available version';
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Upgrade $appName?'),
      content: Text(
        'This will upgrade "$appName" $target. The app will briefly restart during the update.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.warning,
            foregroundColor: Colors.black,
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Upgrade'),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// Displays a consistent SnackBar result message for an app lifecycle action.
void showAppActionResultSnackBar(
  BuildContext context, {
  required String appName,
  required String actionLabel,
  required AppActionResult result,
}) {
  if (!context.mounted) return;
  final String message;
  final Color bgColor;
  if (result.ok) {
    message = '$appName: $actionLabel completed';
    bgColor = AppColors.healthy;
  } else if (result.timedOut) {
    message =
        'Timed out waiting for $appName ($actionLabel)${result.jobId != null ? ' — job #${result.jobId}' : ''}. Check TrueNAS Jobs for status.';
    bgColor = AppColors.warning;
  } else {
    message =
        '$actionLabel failed: ${result.errorMessage ?? 'Unknown error'}';
    bgColor = AppColors.critical;
  }
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        message,
        style: TextStyle(
          color: bgColor == AppColors.warning ? Colors.black : Colors.white,
        ),
      ),
      backgroundColor: bgColor,
    ),
  );
}

Future<void> showAppDetailSheet(
  BuildContext context, {
  required TrueNasApp app,
}) {
  return showAppModalSheet<void>(
    context: context,
    builder: (_) => AppDetailSheet(initialApp: app),
  );
}

/// Tier 2 detail sheet for an installed TrueNAS app with lazy-loaded
/// `app.upgrade_summary`, exposed ports, portals, and lifecycle controls.
class AppDetailSheet extends ConsumerStatefulWidget {
  final TrueNasApp initialApp;

  const AppDetailSheet({super.key, required this.initialApp});

  @override
  ConsumerState<AppDetailSheet> createState() => _AppDetailSheetState();
}

class _AppDetailSheetState extends ConsumerState<AppDetailSheet> {
  AppUpgradeSummary? _summary;
  bool _loadingSummary = false;
  bool _summaryFailed = false;

  @override
  void initState() {
    super.initState();
    _loadUpgradeSummary();
  }

  Future<void> _loadUpgradeSummary() async {
    if (_loadingSummary) return;
    setState(() {
      _loadingSummary = true;
      _summaryFailed = false;
    });
    final summary = await ref
        .read(appsProvider.notifier)
        .fetchUpgradeSummary(widget.initialApp.name);
    if (!mounted) return;
    setState(() {
      _summary = summary;
      _loadingSummary = false;
      _summaryFailed = summary == null;
    });
  }

  Widget _buildSectionTitle(String title, IconData icon, ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(icon, size: 16, color: cs.onSurfaceVariant),
          const SizedBox(width: 8),
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: cs.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _copyPortalUrl(BuildContext context, String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Portal URL copied to clipboard')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final apps = ref.watch(appsProvider).value;
    final app = apps?.firstWhere(
          (a) => a.name == widget.initialApp.name,
          orElse: () => widget.initialApp,
        ) ??
        widget.initialApp;
    final activeJob = ref.watch(activeAppJobsProvider)[app.name];
    final activeServer = ref.watch(activeServerProvider);
    final notifier = ref.read(appsProvider.notifier);
    final colorScheme = Theme.of(context).colorScheme;
    final isBusy = activeJob != null;

    final currentVer =
        app.humanVersion.isNotEmpty ? app.humanVersion : app.version;
    final nextVer = _summary?.latestHumanVersion ??
        _summary?.latestVersion ??
        (app.upgradeHumanVersion?.isNotEmpty == true
            ? app.upgradeHumanVersion
            : app.upgradeVersion);
    final changelogText = _summary?.changelog ?? app.changelog;
    final effectivePortals = app.portals.isNotEmpty
        ? app.portals
        : (app.portalUrl != null ? {'Web UI': app.portalUrl!} : <String, String>{});

    return AppModalSheet(
      title: app.name,
      subtitle: currentVer.isNotEmpty ? 'Version $currentVer' : null,
      actions: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: app.isRunning
                ? AppColors.healthy.withValues(alpha: 0.15)
                : colorScheme.onSurfaceVariant.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            app.state,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color:
                  app.isRunning ? AppColors.healthy : colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
      scrollable: true,
      footer: _buildActionBar(
        context,
        app: app,
        currentVer: currentVer,
        nextVer: nextVer,
        activeJob: activeJob,
        isBusy: isBusy,
        notifier: notifier,
        colorScheme: colorScheme,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppIconWidget(
                app: app,
                serverBaseUrl: activeServer?.normalizedHttpUrl,
                size: 52,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      app.description?.isNotEmpty == true
                          ? app.description!
                          : 'No description provided for this application.',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'Current: ${currentVer.isNotEmpty ? currentVer : '—'}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: colorScheme.onSurface,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        if (app.upgradeAvailable &&
                            nextVer != null &&
                            nextVer != currentVer)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.warning.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: AppColors.warning.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Text(
                              'Latest: $nextVer',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppColors.warning,
                                fontFeatures: [FontFeature.tabularFigures()],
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
          if (activeJob != null) ...[
            const SizedBox(height: 14),
            GlassCard(
              padding: const EdgeInsets.all(12),
              borderRadius: 14,
              borderColor: colorScheme.primary.withValues(alpha: 0.35),
              child: Row(
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      activeJob.percent != null
                          ? '${activeJob.action.label} (${activeJob.percent!.round()}%)${activeJob.description != null ? ' — ${activeJob.description}' : ''}'
                          : '${activeJob.action.label}...',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (effectivePortals.isNotEmpty) ...[
            const SizedBox(height: 18),
            _buildSectionTitle('Web Portals', Icons.language_rounded, colorScheme),
            ...effectivePortals.entries.map((entry) {
              final resolved = resolveAppPortalUrl(entry.value, activeServer);
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: GlassCard(
                  padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                  borderRadius: 14,
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.key,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              resolved ?? entry.value,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Copy Portal URL',
                        icon: Icon(
                          Icons.copy_rounded,
                          size: 18,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        onPressed: () =>
                            _copyPortalUrl(context, resolved ?? entry.value),
                      ),
                      IconButton(
                        tooltip: 'Open Portal',
                        icon: Icon(
                          Icons.open_in_new_rounded,
                          size: 18,
                          color: colorScheme.primary,
                        ),
                        onPressed: () =>
                            launchAppPortal(context, entry.value, activeServer),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
          if (app.exposedPorts.isNotEmpty) ...[
            const SizedBox(height: 18),
            _buildSectionTitle(
              'Exposed Ports (${app.exposedPorts.length})',
              Icons.settings_ethernet_rounded,
              colorScheme,
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: app.exposedPorts.map((port) {
                final ipPrefix =
                    (port.hostIp != null && port.hostIp != '0.0.0.0')
                        ? '${port.hostIp}:'
                        : '';
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest
                        .withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$ipPrefix${port.displayLabel}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildSectionTitle(
                'Upgrade Summary & Changelog',
                Icons.system_update_alt_rounded,
                colorScheme,
              ),
              if (!_loadingSummary)
                TextButton.icon(
                  onPressed: _loadUpgradeSummary,
                  icon: const Icon(Icons.refresh_rounded, size: 15),
                  label: const Text('Refresh', style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                ),
            ],
          ),
          GlassCard(
            padding: const EdgeInsets.all(14),
            borderRadius: 16,
            child: _buildUpgradeSummaryContent(
              changelogText: changelogText,
              colorScheme: colorScheme,
            ),
          ),
          if (app.notes != null && app.notes!.isNotEmpty) ...[
            const SizedBox(height: 18),
            _buildSectionTitle('App Notes', Icons.notes_rounded, colorScheme),
            GlassCard(
              padding: const EdgeInsets.all(14),
              borderRadius: 16,
              child: SelectableText(
                app.notes!,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildUpgradeSummaryContent({
    required String? changelogText,
    required ColorScheme colorScheme,
  }) {
    if (_loadingSummary) {
      return Row(
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: colorScheme.primary,
            ),
          ),
          const SizedBox(width: 10),
          Text(
            'Loading upgrade summary from TrueNAS...',
            style: TextStyle(
              fontSize: 12,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      );
    }

    final versions = _summary?.availableVersions ?? const <String>[];
    if (_summaryFailed && changelogText == null && versions.isEmpty) {
      return Text(
        'Upgrade summary is unavailable right now.',
        style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
      );
    }

    if (versions.isEmpty && (changelogText == null || changelogText.isEmpty)) {
      return Text(
        'No upgrade notes available. This app appears to be up to date.',
        style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (versions.isNotEmpty) ...[
          Text(
            'Available Versions',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: versions
                .map(
                  (v) => Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      v,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.warning,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          if (changelogText != null && changelogText.isNotEmpty)
            const SizedBox(height: 12),
        ],
        if (changelogText != null && changelogText.isNotEmpty)
          SelectableText(
            changelogText,
            style: TextStyle(
              fontSize: 12,
              height: 1.45,
              color: colorScheme.onSurface,
            ),
          ),
      ],
    );
  }

  Widget _buildActionBar(
    BuildContext context, {
    required TrueNasApp app,
    required String currentVer,
    required String? nextVer,
    required AppJobProgress? activeJob,
    required bool isBusy,
    required AppsNotifier notifier,
    required ColorScheme colorScheme,
  }) {
    final isUpgrading = activeJob?.action == AppJobAction.upgrading;
    final isRestarting = activeJob?.action == AppJobAction.restarting;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          onPressed: isBusy
              ? null
              : () async {
                  if (app.isRunning) {
                    final ok = await confirmAppStop(context, app.name);
                    if (!ok || !context.mounted) return;
                  }
                  final result = app.isRunning
                      ? await notifier.stopApp(app.name)
                      : await notifier.startApp(app.name);
                  if (context.mounted) {
                    showAppActionResultSnackBar(
                      context,
                      appName: app.name,
                      actionLabel: app.isRunning ? 'Stop' : 'Start',
                      result: result,
                    );
                  }
                },
          icon: Icon(
            app.isRunning ? Icons.stop_rounded : Icons.play_arrow_rounded,
            size: 18,
            color: isBusy
                ? colorScheme.onSurfaceVariant
                : (app.isRunning ? AppColors.critical : AppColors.healthy),
          ),
          label: Text(app.isRunning ? 'Stop' : 'Start'),
        ),
        OutlinedButton.icon(
          onPressed: isBusy
              ? null
              : () async {
                  final result = await notifier.restartApp(app.name);
                  if (context.mounted) {
                    showAppActionResultSnackBar(
                      context,
                      appName: app.name,
                      actionLabel: 'Restart',
                      result: result,
                    );
                  }
                },
          icon: isRestarting
              ? SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: colorScheme.primary,
                  ),
                )
              : const Icon(Icons.restart_alt_rounded, size: 18),
          label: Text(isRestarting ? 'Restarting...' : 'Restart'),
        ),
        if (app.upgradeAvailable)
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.warning,
              foregroundColor: Colors.black,
              disabledBackgroundColor:
                  AppColors.warning.withValues(alpha: 0.55),
              disabledForegroundColor: Colors.black54,
            ),
            onPressed: isBusy
                ? null
                : () async {
                    final ok = await confirmAppUpgrade(
                      context,
                      appName: app.name,
                      currentVersion: currentVer,
                      nextVersion: nextVer,
                    );
                    if (!ok || !context.mounted) return;
                    final result = await notifier.upgradeApp(app.name);
                    if (context.mounted) {
                      showAppActionResultSnackBar(
                        context,
                        appName: app.name,
                        actionLabel: 'Upgrade',
                        result: result,
                      );
                    }
                  },
            icon: isUpgrading
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.black,
                    ),
                  )
                : const Icon(Icons.arrow_upward_rounded, size: 18),
            label: Text(
              isUpgrading
                  ? (activeJob?.percent != null
                      ? 'Upgrading ${activeJob!.percent!.round()}%'
                      : 'Upgrading...')
                  : 'Upgrade',
            ),
          ),
      ],
    );
  }
}

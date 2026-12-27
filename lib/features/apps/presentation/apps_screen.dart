import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/landscape_mode_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/frosted_app_bar.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../core/widgets/refresh_action_button.dart';
import '../../../core/widgets/state_views.dart';
import '../../auth/models/server_profile.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/app_model.dart';
import '../providers/apps_provider.dart';
import 'widgets/app_detail_sheet.dart';
import 'widgets/app_icon_widget.dart';

enum AppFilterMode { all, running, stopped, updates }

class AppsScreen extends ConsumerStatefulWidget {
  final bool showBackButton;
  const AppsScreen({super.key, this.showBackButton = false});

  @override
  ConsumerState<AppsScreen> createState() => _AppsScreenState();
}

class _AppsScreenState extends ConsumerState<AppsScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  AppFilterMode _filterMode = AppFilterMode.all;
  bool _isBatchUpgrading = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<TrueNasApp> _applyFilters(List<TrueNasApp> apps) {
    final query = _searchQuery.trim().toLowerCase();
    return apps.where((app) {
      final matchesFilter = switch (_filterMode) {
        AppFilterMode.all => true,
        AppFilterMode.running => app.isRunning,
        AppFilterMode.stopped => !app.isRunning,
        AppFilterMode.updates => app.upgradeAvailable,
      };
      if (!matchesFilter) return false;
      if (query.isEmpty) return true;
      return app.name.toLowerCase().contains(query) ||
          app.humanVersion.toLowerCase().contains(query) ||
          (app.description?.toLowerCase().contains(query) ?? false);
    }).toList();
  }

  Future<bool> _confirmUpgradeAll(List<TrueNasApp> upgradeableApps) async {
    final previewNames = upgradeableApps.take(6).map((a) => a.name).join(', ');
    final extra = upgradeableApps.length > 6
        ? ' and ${upgradeableApps.length - 6} more'
        : '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Upgrade ${upgradeableApps.length} apps?'),
        content: Text(
          'This will sequentially upgrade: $previewNames$extra. Each app will briefly restart during its update.',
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
            child: const Text('Upgrade All'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Widget _buildFilterHeader(
    List<TrueNasApp> apps,
    AppsNotifier notifier,
    ColorScheme colorScheme,
  ) {
    final runningCount = apps.where((a) => a.isRunning).length;
    final stoppedCount = apps.length - runningCount;
    final upgradeableApps = apps.where((a) => a.upgradeAvailable).toList();
    final updatesCount = upgradeableApps.length;

    final chips = <(AppFilterMode, String)>[
      (AppFilterMode.all, 'All (${apps.length})'),
      (AppFilterMode.running, 'Running ($runningCount)'),
      (AppFilterMode.stopped, 'Stopped ($stoppedCount)'),
      (AppFilterMode.updates, 'Updates ($updatesCount)'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _searchController,
          onChanged: (val) => setState(() => _searchQuery = val),
          decoration: InputDecoration(
            hintText: 'Search apps or version...',
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
            suffixIcon: _searchQuery.isNotEmpty
                ? IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () {
                      _searchController.clear();
                      setState(() => _searchQuery = '');
                    },
                  )
                : null,
            filled: true,
            fillColor: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            isDense: true,
          ),
          style: const TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              ...chips.map((entry) {
                final mode = entry.$1;
                final label = entry.$2;
                final selected = _filterMode == mode;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(label, style: const TextStyle(fontSize: 12)),
                    selected: selected,
                    onSelected: (_) => setState(() => _filterMode = mode),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                  ),
                );
              }),
              if (updatesCount > 0)
                ActionChip(
                  avatar: _isBatchUpgrading
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.black,
                          ),
                        )
                      : const Icon(
                          Icons.system_update_alt_rounded,
                          size: 16,
                          color: Colors.black,
                        ),
                  label: Text(
                    _isBatchUpgrading
                        ? 'Upgrading...'
                        : 'Upgrade All ($updatesCount)',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Colors.black,
                    ),
                  ),
                  backgroundColor: AppColors.warning,
                  disabledColor: AppColors.warning.withValues(alpha: 0.55),
                  side: BorderSide.none,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  visualDensity: VisualDensity.compact,
                  onPressed: _isBatchUpgrading
                      ? null
                      : () async {
                          final ok = await _confirmUpgradeAll(upgradeableApps);
                          if (!ok || !mounted) return;
                          setState(() => _isBatchUpgrading = true);
                          try {
                            final res = await notifier.upgradeAllApps(
                              upgradeableApps.map((a) => a.name).toList(),
                            );
                            if (mounted) {
                              final message = res.failed == 0
                                  ? 'Upgraded ${res.succeeded} app${res.succeeded == 1 ? '' : 's'}'
                                  : 'Upgraded ${res.succeeded}, failed ${res.failed}: ${res.errors.first}';
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(message),
                                  backgroundColor: res.failed == 0
                                      ? AppColors.healthy
                                      : AppColors.critical,
                                ),
                              );
                            }
                          } finally {
                            if (mounted) {
                              setState(() => _isBatchUpgrading = false);
                            }
                          }
                        },
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAppCard(
    BuildContext context,
    TrueNasApp app,
    ServerProfile? activeServer,
    AppsNotifier notifier,
    ColorScheme colorScheme,
    AppJobProgress? activeJob,
  ) {
    final currentVer =
        app.humanVersion.isNotEmpty ? app.humanVersion : app.version;
    final nextVer = app.upgradeHumanVersion?.isNotEmpty == true
        ? app.upgradeHumanVersion!
        : (app.upgradeVersion?.isNotEmpty == true ? app.upgradeVersion! : null);
    final isBusy = activeJob != null;
    final isUpgrading = activeJob?.action == AppJobAction.upgrading;
    final isRestarting = activeJob?.action == AppJobAction.restarting;

    return GlassCard(
      onTap: () => showAppDetailSheet(context, app: app),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              AppIconWidget(
                app: app,
                serverBaseUrl: activeServer?.normalizedHttpUrl,
                size: 40,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      app.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    if (app.upgradeAvailable &&
                        nextVer != null &&
                        nextVer != currentVer)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              currentVer,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: colorScheme.onSurfaceVariant,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.arrow_forward_rounded,
                            size: 11,
                            color: colorScheme.primary,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.warning.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color:
                                      AppColors.warning.withValues(alpha: 0.3),
                                ),
                              ),
                              child: Text(
                                nextVer,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.warning,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ),
                        ],
                      )
                    else
                      Text(
                        currentVer,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: colorScheme.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: app.isRunning
                      ? AppColors.healthy.withValues(alpha: 0.15)
                      : colorScheme.onSurfaceVariant.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  app.state,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: app.isRunning
                        ? AppColors.healthy
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // Start / Stop toggle (with confirmation on Stop)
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
                  app.isRunning ? Icons.stop : Icons.play_arrow,
                  size: 16,
                  color: isBusy
                      ? colorScheme.onSurfaceVariant
                      : (app.isRunning ? AppColors.critical : AppColors.healthy),
                ),
                label: Text(app.isRunning ? 'Stop' : 'Start'),
              ),

              // Restart button
              IconButton(
                tooltip: 'Restart ${app.name}',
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
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colorScheme.primary,
                        ),
                      )
                    : Icon(
                        Icons.restart_alt_rounded,
                        size: 20,
                        color: colorScheme.onSurfaceVariant,
                      ),
              ),

              // Upgrade button (with confirmation)
              if (app.upgradeAvailable)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.warning,
                    foregroundColor: Colors.black,
                    disabledBackgroundColor:
                        AppColors.warning.withValues(alpha: 0.6),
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
                      : const Icon(Icons.arrow_upward, size: 16),
                  label: Text(
                    isUpgrading
                        ? (activeJob?.percent != null
                            ? 'Upgrading ${activeJob!.percent!.round()}%'
                            : 'Upgrading...')
                        : 'Upgrade',
                  ),
                ),

              if (isBusy && !isUpgrading && !isRestarting)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colorScheme.primary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      activeJob.percent != null
                          ? '${activeJob.action.label} ${activeJob.percent!.round()}%'
                          : '${activeJob.action.label}...',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),

              // Portal launcher with LAN & VPN host rewriting
              if (app.portalUrl != null)
                IconButton(
                  tooltip: 'Open Web UI Portal',
                  icon: Icon(
                    Icons.open_in_new,
                    color: colorScheme.primary,
                  ),
                  onPressed: () =>
                      launchAppPortal(context, app.portalUrl!, activeServer),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appsState = ref.watch(appsProvider);
    final activeJobs = ref.watch(activeAppJobsProvider);
    final activeServer = ref.watch(activeServerProvider);
    final notifier = ref.read(appsProvider.notifier);
    final isLandscapeLocked = ref.watch(landscapeModeProvider);
    final isLandscape = isLandscapeLocked ||
        MediaQuery.of(context).orientation == Orientation.landscape;

    final colorScheme = Theme.of(context).colorScheme;
    final appBarHeight = MediaQuery.of(context).padding.top + kToolbarHeight;
    final topPadding = appBarHeight + 12;
    final bottomPadding = isLandscape ? 24.0 : 96.0;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: FrostedAppBar(
        title: const Text('Installed TrueNAS Apps'),
        leading: widget.showBackButton ? const BackButton() : null,
        actions: [
          RefreshActionButton(
            onRefresh: () => notifier.fetchApps(),
          ),
        ],
      ),
      body: appsState.when(
        loading: () => SkeletonList(
          itemCount: 4,
          linesPerCard: 2,
          padding: EdgeInsets.fromLTRB(16, topPadding, 16, bottomPadding),
        ),
        error: (err, _) => AppErrorState(
          title: 'Failed to load apps',
          message: err.toString(),
          onRetry: () => notifier.fetchApps(),
          padding: EdgeInsets.fromLTRB(24, topPadding, 24, bottomPadding),
        ),
        data: (apps) {
          if (apps.isEmpty) {
            return RefreshIndicator(
              edgeOffset: appBarHeight,
              onRefresh: () => notifier.fetchApps(),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(16, topPadding + 36, 16, bottomPadding),
                children: const [
                  AppEmptyState(
                    icon: Icons.apps_rounded,
                    title: 'No applications installed',
                    subtitle: 'Apps installed on TrueNAS will appear here.',
                  ),
                ],
              ),
            );
          }

          final filteredApps = _applyFilters(apps);
          final rowCount =
              isLandscape ? (filteredApps.length + 1) ~/ 2 : filteredApps.length;

          return RefreshIndicator(
            edgeOffset: appBarHeight,
            onRefresh: () => notifier.fetchApps(),
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(16, topPadding, 16, 12),
                  sliver: SliverToBoxAdapter(
                    child: _buildFilterHeader(apps, notifier, colorScheme),
                  ),
                ),
                if (filteredApps.isEmpty)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(16, 24, 16, bottomPadding),
                    sliver: SliverToBoxAdapter(
                      child: AppEmptyState(
                        icon: Icons.search_off_rounded,
                        title: 'No apps match your filter',
                        subtitle: 'Try clearing your search or changing filters.',
                        actionLabel: 'Clear filters',
                        actionIcon: Icons.clear_rounded,
                        onAction: () {
                          _searchController.clear();
                          setState(() {
                            _searchQuery = '';
                            _filterMode = AppFilterMode.all;
                          });
                        },
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, bottomPadding),
                    sliver: SliverList.separated(
                      itemCount: rowCount,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (context, rowIndex) {
                        if (!isLandscape) {
                          final app = filteredApps[rowIndex];
                          return _buildAppCard(
                            context,
                            app,
                            activeServer,
                            notifier,
                            colorScheme,
                            activeJobs[app.name],
                          );
                        }
                        final leftIndex = rowIndex * 2;
                        final rightIndex = leftIndex + 1;
                        final leftApp = filteredApps[leftIndex];
                        final rightApp = rightIndex < filteredApps.length
                            ? filteredApps[rightIndex]
                            : null;
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: _buildAppCard(
                                context,
                                leftApp,
                                activeServer,
                                notifier,
                                colorScheme,
                                activeJobs[leftApp.name],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: rightApp != null
                                  ? _buildAppCard(
                                      context,
                                      rightApp,
                                      activeServer,
                                      notifier,
                                      colorScheme,
                                      activeJobs[rightApp.name],
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

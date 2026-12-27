import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/app_modal_sheet.dart';
import '../../providers/telemetry_provider.dart';

/// Builds header actions intended for `CollapsibleDashboardCard.headerActions`
/// so Dismiss All & View Dismissed remain 100% clickable outside the collapse
/// tap target.
List<Widget> buildAlertsHeaderActions({
  required BuildContext context,
  required WidgetRef ref,
  required List<Map<String, dynamic>> alerts,
}) {
  final activeAlerts = alerts.where((a) => a['dismissed'] != true).toList();
  final dismissedAlerts = alerts.where((a) => a['dismissed'] == true).toList();

  return [
    if (activeAlerts.length > 1)
      TextButton(
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          minimumSize: const Size(0, 32),
        ),
        onPressed: () {
          final uuids = activeAlerts
              .map((a) => a['uuid']?.toString() ?? a['id']?.toString() ?? '')
              .where((u) => u.isNotEmpty)
              .toList();
          ref.read(telemetryProvider.notifier).dismissAllAlerts(uuids);
        },
        child: const Text(
          'Dismiss All',
          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
        ),
      ),
    if (dismissedAlerts.isNotEmpty)
      IconButton(
        tooltip: 'View Dismissed Alerts (${dismissedAlerts.length})',
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        icon: const Icon(Icons.archive_outlined, size: 18),
        onPressed: () =>
            showDismissedAlertsSheet(context, ref, dismissedAlerts),
      ),
  ];
}

Future<void> showDismissedAlertsSheet(
  BuildContext context,
  WidgetRef ref,
  List<Map<String, dynamic>> dismissedAlerts,
) {
  return showAppModalSheet<void>(
    context: context,
    builder: (ctx) {
      final colorScheme = Theme.of(ctx).colorScheme;
      return AppModalSheet(
        title: 'Dismissed Alerts',
        subtitle: '${dismissedAlerts.length} archived',
        icon: Icons.archive_outlined,
        child: dismissedAlerts.isEmpty
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(
                    'No dismissed alerts.',
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                ),
              )
            : ListView.separated(
                shrinkWrap: true,
                itemCount: dismissedAlerts.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final alert = dismissedAlerts[index];
                  final uuid = alert['uuid']?.toString() ??
                      alert['id']?.toString() ??
                      '';
                  final formatted =
                      alert['formatted']?.toString() ?? 'TrueNAS Alert';

                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHigh
                          .withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            formatted,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        TextButton.icon(
                          onPressed: uuid.isEmpty
                              ? null
                              : () async {
                                  await ref
                                      .read(telemetryProvider.notifier)
                                      .restoreAlert(uuid);
                                  if (ctx.mounted) Navigator.of(ctx).pop();
                                },
                          icon: const Icon(Icons.restore_rounded, size: 16),
                          label: const Text('Restore'),
                        ),
                      ],
                    ),
                  );
                },
              ),
      );
    },
  );
}

Future<void> showAllAlertsSheet(
  BuildContext context,
  WidgetRef ref,
  List<Map<String, dynamic>> activeAlerts,
) {
  return showAppModalSheet<void>(
    context: context,
    builder: (ctx) {
      final colorScheme = Theme.of(ctx).colorScheme;
      return AppModalSheet(
        title: 'Active Alerts',
        subtitle: '${activeAlerts.length} unacknowledged',
        icon: Icons.notifications_active_outlined,
        actions: [
          if (activeAlerts.length > 1)
            TextButton(
              onPressed: () {
                final uuids = activeAlerts
                    .map((a) =>
                        a['uuid']?.toString() ?? a['id']?.toString() ?? '')
                    .where((u) => u.isNotEmpty)
                    .toList();
                ref.read(telemetryProvider.notifier).dismissAllAlerts(uuids);
                Navigator.of(ctx).pop();
              },
              child: const Text('Dismiss All'),
            ),
        ],
        child: ListView.separated(
          shrinkWrap: true,
          itemCount: activeAlerts.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (_, index) {
            final alert = activeAlerts[index];
            final uuid =
                alert['uuid']?.toString() ?? alert['id']?.toString() ?? '';
            final formatted = alert['formatted']?.toString() ?? 'Alert';
            final level = alert['level']?.toString().toUpperCase() ?? 'INFO';
            final color = _alertColor(level);

            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: color.withValues(alpha: 0.28)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(Icons.info_outline_rounded, size: 16, color: color),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      formatted,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Dismiss alert',
                    icon: const Icon(Icons.close_rounded, size: 17),
                    visualDensity: VisualDensity.compact,
                    onPressed: uuid.isEmpty
                        ? null
                        : () {
                            ref
                                .read(telemetryProvider.notifier)
                                .dismissAlert(uuid);
                            Navigator.of(ctx).pop();
                          },
                  ),
                ],
              ),
            );
          },
        ),
      );
    },
  );
}

Future<void> showAllJobsSheet(
  BuildContext context,
  List<Map<String, dynamic>> jobs,
) {
  return showAppModalSheet<void>(
    context: context,
    builder: (ctx) {
      final colorScheme = Theme.of(ctx).colorScheme;
      return AppModalSheet(
        title: 'Background Jobs',
        subtitle: '${jobs.length} task(s)',
        icon: Icons.sync_rounded,
        child: jobs.isEmpty
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(
                    'No active jobs.',
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                ),
              )
            : ListView.separated(
                shrinkWrap: true,
                itemCount: jobs.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (_, index) {
                  final job = jobs[index];
                  return _JobRow(job: job);
                },
              ),
      );
    },
  );
}

Color _alertColor(String level) {
  if (level == 'CRITICAL' || level == 'ERROR' || level == 'ALERT' || level == 'EMERGENCY') {
    return AppColors.critical;
  }
  if (level == 'WARNING') {
    return AppColors.warning;
  }
  return AppColors.info;
}

class AlertsJobsWidget extends ConsumerWidget {
  final List<Map<String, dynamic>> alerts;
  final List<Map<String, dynamic>> jobs;
  final bool isCompact;

  const AlertsJobsWidget({
    super.key,
    required this.alerts,
    this.jobs = const [],
    this.isCompact = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;

    final activeAlerts = alerts.where((a) => a['dismissed'] != true).toList();
    final activeJobs = jobs.where((j) {
      final state = j['state']?.toString().toUpperCase();
      return state == 'RUNNING' || state == 'WAITING';
    }).toList();

    final maxAlerts = isCompact ? 2 : 4;
    final visibleAlerts = activeAlerts.take(maxAlerts).toList();
    final hiddenAlerts = activeAlerts.length - visibleAlerts.length;

    final maxJobs = isCompact ? 2 : 3;
    final visibleJobs = activeJobs.take(maxJobs).toList();
    final hiddenJobs = activeJobs.length - visibleJobs.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (activeAlerts.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                const Icon(
                  Icons.verified_outlined,
                  color: AppColors.healthy,
                  size: 16,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'No active system alerts. All services nominal.',
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          )
        else ...[
          ...visibleAlerts.map((alert) {
            final uuid =
                alert['uuid']?.toString() ?? alert['id']?.toString() ?? '';
            final formatted = alert['formatted']?.toString() ?? 'Alert';
            final level = alert['level']?.toString().toUpperCase() ?? 'INFO';
            final color = _alertColor(level);

            return Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.42),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: color.withValues(alpha: 0.28)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Icon(Icons.info_outline_rounded, size: 16, color: color),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      formatted,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Dismiss alert',
                    icon: const Icon(Icons.close_rounded, size: 16),
                    visualDensity: VisualDensity.compact,
                    onPressed: uuid.isEmpty
                        ? null
                        : () => ref
                            .read(telemetryProvider.notifier)
                            .dismissAlert(uuid),
                  ),
                ],
              ),
            );
          }),
          if (hiddenAlerts > 0)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                ),
                onPressed: () =>
                    showAllAlertsSheet(context, ref, activeAlerts),
                icon: const Icon(Icons.open_in_new_rounded, size: 14),
                label: Text(
                  '+$hiddenAlerts more alert${hiddenAlerts == 1 ? '' : 's'}',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
        ],
        if (activeJobs.isNotEmpty) ...[
          const SizedBox(height: 8),
          const Divider(height: 1),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(Icons.sync_rounded, color: colorScheme.primary, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Active Jobs (${activeJobs.length})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.primary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (hiddenJobs > 0)
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  ),
                  onPressed: () => showAllJobsSheet(context, activeJobs),
                  child: Text(
                    '+$hiddenJobs more',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ...visibleJobs.map((job) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _JobRow(job: job),
              )),
        ],
      ],
    );
  }
}

class _JobRow extends StatelessWidget {
  final Map<String, dynamic> job;

  const _JobRow({required this.job});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final method = job['method']?.toString() ?? 'Task';
    final state = job['state']?.toString().toUpperCase() ?? '';
    final progress = job['progress'] is Map
        ? Map<String, dynamic>.from(job['progress'] as Map)
        : null;
    final rawPercent = (progress?['percent'] as num?)?.toDouble();
    final percent = rawPercent?.clamp(0.0, 100.0);
    final rawDesc = progress?['description']?.toString().trim();
    final description = (rawDesc != null && rawDesc.isNotEmpty) ? rawDesc : method;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              percent != null ? '${percent.toStringAsFixed(0)}%' : state,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: colorScheme.primary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: percent != null ? (percent / 100.0) : null,
            backgroundColor: colorScheme.surfaceContainerHighest,
            valueColor: AlwaysStoppedAnimation<Color>(colorScheme.primary),
            minHeight: 6,
          ),
        ),
      ],
    );
  }
}

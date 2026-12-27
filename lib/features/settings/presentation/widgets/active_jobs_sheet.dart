import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/format_utils.dart';
import '../../../../core/widgets/app_modal_sheet.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../system/providers/system_provider.dart';

class ActiveJobsSheet extends StatefulWidget {
  final SystemNotifier systemNotifier;

  const ActiveJobsSheet({super.key, required this.systemNotifier});

  @override
  State<ActiveJobsSheet> createState() => _ActiveJobsSheetState();
}

class _ActiveJobsSheetState extends State<ActiveJobsSheet> {
  bool _loading = true;
  String? _error;
  int? _abortingJobId;
  List<Map<String, dynamic>> _jobs = const [];

  @override
  void initState() {
    super.initState();
    _loadJobs();
  }

  Future<void> _loadJobs() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final jobs = await widget.systemNotifier.fetchActiveJobs();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _jobs = jobs;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Failed to load background jobs: $e';
      });
    }
  }

  Future<void> _abortJob(int id) async {
    if (_abortingJobId != null) return;
    setState(() => _abortingJobId = id);
    try {
      final ok = await widget.systemNotifier.abortJob(id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ok ? 'Abort requested for job #$id' : 'Failed to abort job #$id'),
          backgroundColor: ok ? AppColors.healthy : AppColors.critical,
        ),
      );
      await _loadJobs();
    } finally {
      if (mounted) {
        setState(() => _abortingJobId = null);
      }
    }
  }

  Color _stateColor(String state, ColorScheme colorScheme) {
    switch (state.toUpperCase()) {
      case 'RUNNING':
        return colorScheme.primary;
      case 'SUCCESS':
        return AppColors.healthy;
      case 'FAILED':
      case 'ABORTED':
        return AppColors.critical;
      default:
        return AppColors.warning;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return AppModalSheet(
      title: 'Active Jobs & Tasks',
      subtitle: 'Live background jobs running or queued in TrueNAS middleware',
      icon: Icons.pending_actions_rounded,
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      actions: [
        IconButton(
          tooltip: 'Refresh jobs',
          icon: const Icon(Icons.refresh_rounded, size: 20),
          color: colorScheme.onSurfaceVariant,
          onPressed: _loading ? null : _loadJobs,
        ),
      ],
      child: _buildBody(colorScheme),
    );
  }

  Widget _buildBody(ColorScheme colorScheme) {
    if (_loading) {
      return const SkeletonList(
        itemCount: 3,
        linesPerCard: 2,
        showLeading: false,
        shrinkWrap: true,
        padding: EdgeInsets.symmetric(vertical: 4),
      );
    }

    if (_error != null) {
      return AppErrorState(
        title: 'Unable to load jobs',
        message: _error,
        onRetry: _loadJobs,
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
      );
    }

    if (_jobs.isEmpty) {
      return AppEmptyState(
        icon: Icons.task_alt_rounded,
        title: 'No background jobs',
        subtitle: 'No jobs are currently running or recently finished.',
        actionLabel: 'Refresh',
        actionIcon: Icons.refresh_rounded,
        onAction: _loadJobs,
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      itemCount: _jobs.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final job = _jobs[index];
        final id = (job['id'] as num?)?.toInt() ?? 0;
        final method = job['method']?.toString() ?? 'system.job';
        final state = job['state']?.toString().toUpperCase() ?? 'SUCCESS';
        final progress = job['progress'] is Map
            ? Map<String, dynamic>.from(job['progress'] as Map)
            : null;
        final rawPercent = (progress?['percent'] as num?)?.toDouble();
        final percent = rawPercent ?? (state == 'SUCCESS' ? 100.0 : 0.0);
        final desc = progress?['description']?.toString() ??
            job['description']?.toString() ??
            '';
        final isRunning = state == 'RUNNING';
        final badgeColor = _stateColor(state, colorScheme);
        final isAborting = _abortingJobId == id;

        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isRunning
                  ? colorScheme.primary.withValues(alpha: 0.35)
                  : colorScheme.outlineVariant.withValues(alpha: 0.3),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      id > 0 ? '#$id • $method' : method,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      state,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: badgeColor,
                      ),
                    ),
                  ),
                ],
              ),
              if (desc.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  desc,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant),
                ),
              ],
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (isRunning && percent <= 0)
                      ? null
                      : (percent / 100).clamp(0.0, 1.0),
                  backgroundColor: colorScheme.surfaceContainerHighest,
                  valueColor: AlwaysStoppedAnimation(badgeColor),
                  minHeight: 6,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Progress: ${FormatUtils.formatPercent(percent)}',
                      style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant),
                    ),
                  ),
                  if (isRunning && id > 0)
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: isAborting ? null : () => _abortJob(id),
                      child: Text(
                        isAborting ? 'Aborting...' : 'Abort Task',
                        style: const TextStyle(color: AppColors.critical, fontSize: 11),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

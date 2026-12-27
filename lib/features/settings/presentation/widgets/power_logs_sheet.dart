import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/format_utils.dart';
import '../../../../core/widgets/app_modal_sheet.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../system/providers/system_provider.dart';

class PowerLogsSheet extends StatefulWidget {
  final SystemNotifier systemNotifier;

  const PowerLogsSheet({super.key, required this.systemNotifier});

  @override
  State<PowerLogsSheet> createState() => _PowerLogsSheetState();
}

class _PowerLogsSheetState extends State<PowerLogsSheet> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _powerJobs = const [];

  @override
  void initState() {
    super.initState();
    _loadPowerHistory();
  }

  Future<void> _loadPowerHistory() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final jobs = await widget.systemNotifier.fetchPowerLogs();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _powerJobs = jobs;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Failed to load power history: $e';
      });
    }
  }

  String _formatJobDate(Map<String, dynamic> job) {
    final raw = job['time_started'] ?? job['time_finished'];
    if (raw == null) return FormatUtils.placeholder;

    DateTime? parsed;
    if (raw is Map && raw[r'$date'] != null) {
      parsed = _parseDynamicDate(raw[r'$date']);
    } else {
      parsed = _parseDynamicDate(raw);
    }

    if (parsed != null) {
      return FormatUtils.formatDateTime(parsed);
    }
    return raw.toString();
  }

  DateTime? _parseDynamicDate(dynamic value) {
    if (value is num) {
      final ms = value > 100000000000 ? value.toInt() : (value * 1000).toInt();
      return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
    }
    if (value is String && value.isNotEmpty) {
      final numVal = int.tryParse(value);
      if (numVal != null) {
        final ms = numVal > 100000000000 ? numVal : numVal * 1000;
        return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
      }
      return DateTime.tryParse(value)?.toLocal();
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return AppModalSheet(
      title: 'Host Power & Reboot History',
      subtitle: 'Recorded TrueNAS SCALE restarts, shutdown tasks, and boot events',
      icon: Icons.history_toggle_off_rounded,
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      actions: [
        IconButton(
          tooltip: 'Refresh power logs',
          icon: const Icon(Icons.refresh_rounded, size: 20),
          color: colorScheme.onSurfaceVariant,
          onPressed: _loading ? null : _loadPowerHistory,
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
        showLeading: true,
        shrinkWrap: true,
        padding: EdgeInsets.symmetric(vertical: 4),
      );
    }

    if (_error != null) {
      return AppErrorState(
        title: 'Unable to load power history',
        message: _error,
        onRetry: _loadPowerHistory,
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
      );
    }

    if (_powerJobs.isEmpty) {
      return AppEmptyState(
        icon: Icons.history_toggle_off_rounded,
        title: 'No power history found',
        subtitle: 'No power command or reboot jobs recorded in core tasks.',
        actionLabel: 'Refresh',
        actionIcon: Icons.refresh_rounded,
        onAction: _loadPowerHistory,
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      itemCount: _powerJobs.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final job = _powerJobs[index];
        final method = job['method']?.toString() ?? 'system.reboot';
        final state = job['state']?.toString().toUpperCase() ?? 'SUCCESS';
        final description = job['description']?.toString();
        final formattedDate = _formatJobDate(job);
        final lowerMethod = method.toLowerCase();
        final isShutdown = lowerMethod.contains('shutdown');
        final isBoot = lowerMethod.contains('boot');

        final title = isShutdown
            ? 'System Shutdown'
            : isBoot
                ? 'Host Boot / Power-On'
                : 'System Reboot';
        final isPositive = state == 'SUCCESS' || state == 'ONLINE';
        final statusColor = isPositive ? AppColors.healthy : AppColors.warning;

        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: colorScheme.outlineVariant.withValues(alpha: 0.3),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isShutdown
                      ? Icons.power_settings_new_rounded
                      : isBoot
                          ? Icons.bolt_rounded
                          : Icons.restart_alt_rounded,
                  size: 18,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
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
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            state,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: statusColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(
                          Icons.calendar_today_rounded,
                          size: 12,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            formattedDate,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      (description != null && description.isNotEmpty)
                          ? description
                          : 'Method: $method',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/app_modal_sheet.dart';
import '../../../../core/widgets/glass_card.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../dashboard/models/telemetry_models.dart';
import '../../../system/providers/system_provider.dart';

enum _ServiceFilter { all, running, stopped }

class ServicesSheet extends StatefulWidget {
  final List<ServiceItem> initialServices;
  final SystemNotifier? systemNotifier;

  const ServicesSheet({
    super.key,
    this.initialServices = const [],
    this.systemNotifier,
  });

  @override
  State<ServicesSheet> createState() => _ServicesSheetState();
}

class _ServicesSheetState extends State<ServicesSheet> {
  late List<ServiceItem> _services;
  bool _loading = false;
  String? _error;
  _ServiceFilter _filter = _ServiceFilter.all;

  @override
  void initState() {
    super.initState();
    _services = _sortServices(widget.initialServices);
    if (_services.isEmpty && widget.systemNotifier != null) {
      _refresh();
    }
  }

  List<ServiceItem> _sortServices(List<ServiceItem> input) {
    final sorted = List<ServiceItem>.from(input);
    sorted.sort((a, b) {
      if (a.isRunning != b.isRunning) {
        return a.isRunning ? -1 : 1;
      }
      return _displayName(a.service)
          .toLowerCase()
          .compareTo(_displayName(b.service).toLowerCase());
    });
    return sorted;
  }

  Future<void> _refresh() async {
    final notifier = widget.systemNotifier;
    if (notifier == null || _loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await notifier.fetchServices();
      if (!mounted) return;
      final parsed = raw.map(ServiceItem.fromJson).toList(growable: false);
      setState(() {
        _loading = false;
        _services = _sortServices(parsed);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Failed to load services: $e';
      });
    }
  }

  String _displayName(String raw) {
    final key = raw.trim().toLowerCase();
    switch (key) {
      case 'cifs':
        return 'SMB (CIFS)';
      case 'ssh':
        return 'SSH';
      case 'nfs':
        return 'NFS';
      case 'smartd':
        return 'S.M.A.R.T.';
      case 'ups':
        return 'UPS';
      case 'snmp':
        return 'SNMP';
      case 'ftp':
        return 'FTP';
      case 'iscsitarget':
        return 'iSCSI';
      case 'nvmet':
        return 'NVMe-oF';
      case 'cron':
        return 'Cron';
      case 'netdata':
        return 'Netdata';
      case 'syslog':
        return 'Syslog';
      default:
        if (raw.isEmpty) return 'Unknown';
        return raw[0].toUpperCase() + raw.substring(1);
    }
  }

  IconData _serviceIcon(String raw) {
    final key = raw.trim().toLowerCase();
    if (key.contains('cifs') || key.contains('smb')) return Icons.folder_shared_outlined;
    if (key.contains('ssh')) return Icons.terminal_rounded;
    if (key.contains('nfs')) return Icons.share_outlined;
    if (key.contains('smart')) return Icons.health_and_safety_outlined;
    if (key.contains('ups')) return Icons.battery_charging_full_outlined;
    if (key.contains('cron')) return Icons.schedule_rounded;
    if (key.contains('ftp')) return Icons.swap_vert_rounded;
    if (key.contains('iscsi') || key.contains('nvme')) return Icons.storage_rounded;
    if (key.contains('snmp')) return Icons.monitor_heart_outlined;
    return Icons.miscellaneous_services_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final runningCount = _services.where((s) => s.isRunning).length;

    return AppModalSheet(
      title: 'System Services',
      subtitle: _services.isEmpty
          ? 'Read-only TrueNAS SCALE service status'
          : '$runningCount of ${_services.length} running • Read-only status',
      icon: Icons.miscellaneous_services_outlined,
      contentPadding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
      actions: [
        if (widget.systemNotifier != null)
          IconButton(
            tooltip: 'Refresh services',
            icon: const Icon(Icons.refresh_rounded, size: 20),
            color: colorScheme.onSurfaceVariant,
            onPressed: _loading ? null : _refresh,
          ),
      ],
      child: _buildBody(colorScheme),
    );
  }

  Widget _buildBody(ColorScheme colorScheme) {
    if (_loading && _services.isEmpty) {
      return const SkeletonList(
        itemCount: 4,
        linesPerCard: 1,
        showLeading: true,
        shrinkWrap: true,
        padding: EdgeInsets.symmetric(vertical: 4),
      );
    }

    if (_error != null && _services.isEmpty) {
      return AppErrorState(
        title: 'Unable to load services',
        message: _error,
        onRetry: _refresh,
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
      );
    }

    final filtered = _services.where((s) {
      switch (_filter) {
        case _ServiceFilter.all:
          return true;
        case _ServiceFilter.running:
          return s.isRunning;
        case _ServiceFilter.stopped:
          return !s.isRunning;
      }
    }).toList(growable: false);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_services.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: Text('All (${_services.length})'),
                selected: _filter == _ServiceFilter.all,
                onSelected: (_) => setState(() => _filter = _ServiceFilter.all),
                visualDensity: VisualDensity.compact,
              ),
              ChoiceChip(
                label: Text('Running (${_services.where((s) => s.isRunning).length})'),
                selected: _filter == _ServiceFilter.running,
                onSelected: (_) => setState(() => _filter = _ServiceFilter.running),
                visualDensity: VisualDensity.compact,
              ),
              ChoiceChip(
                label: Text('Stopped (${_services.where((s) => !s.isRunning).length})'),
                selected: _filter == _ServiceFilter.stopped,
                onSelected: (_) => setState(() => _filter = _ServiceFilter.stopped),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        if (_loading)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: LinearProgressIndicator(minHeight: 2),
          ),
        Flexible(
          child: filtered.isEmpty
              ? AppEmptyState(
                  icon: Icons.miscellaneous_services_outlined,
                  title: _services.isEmpty ? 'No services reported' : 'No matching services',
                  subtitle: _services.isEmpty
                      ? 'TrueNAS did not return any system services.'
                      : 'Try switching the filter above.',
                  actionLabel: (_services.isEmpty && widget.systemNotifier != null)
                      ? 'Refresh'
                      : null,
                  actionIcon: Icons.refresh_rounded,
                  onAction: (_services.isEmpty && widget.systemNotifier != null)
                      ? _refresh
                      : null,
                  padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final item = filtered[index];
                    final label = _displayName(item.service);
                    final showRawKey = label.toLowerCase() != item.service.trim().toLowerCase();
                    final statusColor = item.isRunning
                        ? AppColors.healthy
                        : colorScheme.onSurfaceVariant;

                    return GlassCard(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: colorScheme.surfaceContainerHighest,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              _serviceIcon(item.service),
                              size: 18,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: colorScheme.onSurface,
                                  ),
                                ),
                                if (showRawKey)
                                  Text(
                                    item.service,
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
                          const SizedBox(width: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            alignment: WrapAlignment.end,
                            children: [
                              if (item.enable)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: colorScheme.surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    'Auto-Start',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: statusColor.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  item.isRunning ? 'Running' : 'Stopped',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: statusColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

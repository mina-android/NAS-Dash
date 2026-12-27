import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/format_utils.dart';
import '../../../../core/widgets/app_modal_sheet.dart';
import '../../../../core/widgets/glass_card.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../system/providers/system_provider.dart';

class BootPoolSheet extends StatefulWidget {
  final SystemNotifier systemNotifier;

  const BootPoolSheet({super.key, required this.systemNotifier});

  @override
  State<BootPoolSheet> createState() => _BootPoolSheetState();
}

class _BootPoolSheetState extends State<BootPoolSheet> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _bootState;

  @override
  void initState() {
    super.initState();
    _loadBootState();
  }

  Future<void> _loadBootState() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.systemNotifier.fetchBootState();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _bootState = data;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Failed to query boot pool state: $e';
      });
    }
  }

  DateTime? _parseTimestamp(dynamic raw) {
    if (raw == null) return null;
    if (raw is Map && raw[r'$date'] != null) {
      return _parseTimestamp(raw[r'$date']);
    }
    if (raw is num) {
      final ms = raw > 100000000000 ? raw.toInt() : (raw * 1000).toInt();
      return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
    }
    if (raw is String && raw.isNotEmpty) {
      final parsedInt = int.tryParse(raw);
      if (parsedInt != null) {
        final ms = parsedInt > 100000000000 ? parsedInt : parsedInt * 1000;
        return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
      }
      return DateTime.tryParse(raw)?.toLocal();
    }
    return null;
  }

  List<Map<String, dynamic>> _extractMemberDevices(Map<String, dynamic> state) {
    final devices = <Map<String, dynamic>>[];
    void walk(dynamic node) {
      if (node is List) {
        for (final item in node) {
          walk(item);
        }
      } else if (node is Map) {
        final map = Map<String, dynamic>.from(node);
        final children = map['children'];
        if (children is List && children.isNotEmpty) {
          walk(children);
        } else {
          final name = map['path']?.toString() ?? map['name']?.toString() ?? '';
          if (name.isNotEmpty) {
            devices.add(map);
          }
        }
      }
    }

    final groups = state['groups'];
    if (groups is Map && groups['data'] != null) {
      walk(groups['data']);
    } else if (state['topology'] is Map) {
      walk((state['topology'] as Map)['data']);
    }
    return devices;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return AppModalSheet(
      title: 'OS Boot Pool & SSD Health',
      subtitle: 'TrueNAS SCALE root boot drive status and ZFS scrub health',
      icon: Icons.shield_outlined,
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      actions: [
        IconButton(
          tooltip: 'Refresh boot pool',
          icon: const Icon(Icons.refresh_rounded, size: 20),
          color: colorScheme.onSurfaceVariant,
          onPressed: _loading ? null : _loadBootState,
        ),
      ],
      child: _buildBody(colorScheme),
    );
  }

  Widget _buildBody(ColorScheme colorScheme) {
    if (_loading) {
      return const SkeletonList(
        itemCount: 2,
        linesPerCard: 2,
        showLeading: true,
        shrinkWrap: true,
        padding: EdgeInsets.symmetric(vertical: 4),
      );
    }

    if (_error != null || _bootState == null) {
      return AppErrorState(
        title: 'Boot pool unavailable',
        message: _error ?? 'Unable to query boot pool state from TrueNAS.',
        onRetry: _loadBootState,
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
      );
    }

    final status = _bootState!['status']?.toString().toUpperCase() ?? FormatUtils.placeholder;
    final isHealthy = status == 'ONLINE';
    final statusColor = isHealthy ? AppColors.healthy : AppColors.critical;
    final scan = _bootState!['scan'] is Map
        ? Map<String, dynamic>.from(_bootState!['scan'] as Map)
        : null;
    final scanFunc = scan?['function']?.toString() ?? FormatUtils.placeholder;
    final scanState = scan?['state']?.toString() ?? FormatUtils.placeholder;
    final scanErrors = scan?['errors']?.toString() ?? '0';
    final scanEnd = _parseTimestamp(scan?['end_time']);
    final devices = _extractMemberDevices(_bootState!);

    return ListView(
      shrinkWrap: true,
      children: [
        GlassCard(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isHealthy ? Icons.check_circle_outline_rounded : Icons.warning_amber_rounded,
                  color: statusColor,
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Boot Pool: $status',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isHealthy
                          ? 'Operating normally without ZFS errors.'
                          : 'Attention needed on OS boot drives.',
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        GlassCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'ZFS Boot Scrub Status',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              _infoRow(colorScheme, 'Function', scanFunc),
              const SizedBox(height: 4),
              _infoRow(colorScheme, 'State', scanState),
              const SizedBox(height: 4),
              _infoRow(
                colorScheme,
                'Checksum Errors',
                scanErrors,
                valueColor: scanErrors == '0' ? AppColors.healthy : AppColors.critical,
              ),
              if (scanEnd != null) ...[
                const SizedBox(height: 4),
                _infoRow(
                  colorScheme,
                  'Last Scrub',
                  FormatUtils.formatDateTime(scanEnd),
                ),
              ],
            ],
          ),
        ),
        if (devices.isNotEmpty) ...[
          const SizedBox(height: 10),
          GlassCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Boot Devices (${devices.length})',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 8),
                ...devices.map((d) {
                  final name = d['path']?.toString() ?? d['name']?.toString() ?? 'device';
                  final devStatus = d['status']?.toString().toUpperCase() ?? FormatUtils.placeholder;
                  final devHealthy = devStatus == 'ONLINE';
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Icon(
                          Icons.sd_storage_outlined,
                          size: 16,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          devStatus,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: devHealthy ? AppColors.healthy : AppColors.warning,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _infoRow(
    ColorScheme colorScheme,
    String label,
    String value, {
    Color? valueColor,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: valueColor ?? colorScheme.onSurface,
            ),
          ),
        ),
      ],
    );
  }
}

import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../models/telemetry_models.dart';

class SharesServicesWidget extends StatelessWidget {
  final List<Map<String, dynamic>> shares;
  final List<ServiceItem> services;
  final bool isCompact;

  const SharesServicesWidget({
    super.key,
    required this.shares,
    this.services = const [],
    this.isCompact = false,
  });

  static const Set<String> _featuredServices = {
    'cifs',
    'smb',
    'ssh',
    'nfs',
    'smartd',
    'smart',
    'cron',
    'ups',
    'ftp',
    'iscsitarget',
  };

  String _serviceLabel(String raw) {
    switch (raw.toLowerCase()) {
      case 'cifs':
        return 'SMB';
      case 'smartd':
        return 'SMART';
      case 'iscsitarget':
        return 'iSCSI';
      case 'ssh':
      case 'nfs':
      case 'ups':
      case 'ftp':
        return raw.toUpperCase();
      case 'cron':
        return 'Cron';
      default:
        if (raw.isEmpty) return 'Service';
        return raw[0].toUpperCase() + raw.substring(1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final sortedServices = List<ServiceItem>.from(services)
      ..sort((a, b) {
        final af = _featuredServices.contains(a.service.toLowerCase()) ? 0 : 1;
        final bf = _featuredServices.contains(b.service.toLowerCase()) ? 0 : 1;
        if (af != bf) return af.compareTo(bf);
        if (a.isRunning != b.isRunning) return a.isRunning ? -1 : 1;
        return a.service.compareTo(b.service);
      });

    final displayServices = isCompact
        ? sortedServices
            .where((s) =>
                _featuredServices.contains(s.service.toLowerCase()) ||
                s.isRunning)
            .take(6)
            .toList()
        : sortedServices
            .where((s) =>
                _featuredServices.contains(s.service.toLowerCase()) ||
                s.isRunning ||
                s.enable)
            .toList();

    final visibleShares =
        isCompact && shares.length > 4 ? shares.sublist(0, 4) : shares;
    final hiddenShares = shares.length - visibleShares.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (displayServices.isNotEmpty) ...[
          Text(
            'Services',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: displayServices.map((svc) {
              final accent = svc.isRunning
                  ? AppColors.healthy
                  : colorScheme.onSurfaceVariant;
              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: svc.isRunning
                        ? AppColors.healthy.withValues(alpha: 0.3)
                        : colorScheme.outlineVariant.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: accent,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _serviceLabel(svc.service),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    if (svc.enable && !isCompact) ...[
                      const SizedBox(width: 4),
                      Icon(
                        Icons.autorenew_rounded,
                        size: 11,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ],
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
        ],
        Text(
          'SMB Shares',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        if (shares.isEmpty)
          Text(
            'No configured SMB shares.',
            style: TextStyle(
              fontSize: 12,
              color: colorScheme.onSurfaceVariant,
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ...visibleShares.map((s) {
                final name = s['name']?.toString() ?? 'share';
                final path = s['path']?.toString() ?? '';
                final enabled = s['enabled'] as bool? ?? true;

                return Container(
                  constraints: const BoxConstraints(maxWidth: 260),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest
                        .withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.folder_outlined,
                        size: 15,
                        color: enabled
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: colorScheme.onSurface,
                              ),
                            ),
                            if (!isCompact && path.isNotEmpty)
                              Text(
                                path,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }),
              if (hiddenShares > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest
                        .withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '+$hiddenShares more',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/format_utils.dart';
import '../../../../core/widgets/app_modal_sheet.dart';
import '../../../../core/widgets/glass_card.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../apps/models/app_model.dart';
import '../../../apps/presentation/widgets/app_icon_widget.dart';

class AppResourceUsageSheet extends StatelessWidget {
  final List<TrueNasApp> apps;

  const AppResourceUsageSheet({super.key, required this.apps});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final runningCount = apps.where((a) => a.isRunning).length;

    return AppModalSheet(
      title: 'App Containers & Ports',
      subtitle: apps.isEmpty
          ? 'Installed TrueNAS SCALE application metadata'
          : '$runningCount of ${apps.length} running • Versions & exposed ports',
      icon: Icons.apps_outlined,
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: apps.isEmpty
          ? const AppEmptyState(
              icon: Icons.apps_outlined,
              title: 'No applications installed',
              subtitle: 'Installed TrueNAS SCALE apps will appear here with their state, version, and ports.',
              padding: EdgeInsets.symmetric(vertical: 28, horizontal: 16),
            )
          : ListView.separated(
              shrinkWrap: true,
              itemCount: apps.length + 1,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: colorScheme.outlineVariant.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 16,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'TrueNAS SCALE 25.10.8 exposes app metadata, runtime state, versions, and mapped ports only. There is no per-container CPU or RAM stats API in 25.10.8.',
                            style: TextStyle(
                              fontSize: 11,
                              color: colorScheme.onSurfaceVariant,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }

                final app = apps[index - 1];
                final versionText = app.humanVersion.isNotEmpty
                    ? app.humanVersion
                    : (app.version.isNotEmpty ? app.version : FormatUtils.placeholder);
                final stateColor = app.isRunning
                    ? AppColors.healthy
                    : colorScheme.onSurfaceVariant;

                return GlassCard(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          AppIconWidget(app: app, size: 36),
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
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: colorScheme.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Version: $versionText',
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
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: stateColor.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  app.state.toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: stateColor,
                                  ),
                                ),
                              ),
                              if (app.upgradeAvailable) ...[
                                const SizedBox(height: 4),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: colorScheme.surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    'UPDATE',
                                    style: TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w700,
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (app.exposedPorts.isEmpty)
                        Text(
                          'No exposed host ports reported.',
                          style: TextStyle(
                            fontSize: 11,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        )
                      else
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: app.exposedPorts.map((port) {
                            final ipPrefix = (port.hostIp != null &&
                                    port.hostIp != '0.0.0.0' &&
                                    port.hostIp != '::')
                                ? '${port.hostIp}:'
                                : '';
                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: colorScheme.outlineVariant.withValues(alpha: 0.35),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.lan_outlined,
                                    size: 12,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '$ipPrefix${port.displayLabel}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: colorScheme.onSurface,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }).toList(growable: false),
                        ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

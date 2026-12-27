import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/widgets/app_modal_sheet.dart';
import '../../models/dashboard_widget_config.dart';
import '../../providers/dashboard_layout_provider.dart';
import '../../providers/telemetry_provider.dart';

class DashboardCustomizerSheet extends ConsumerWidget {
  const DashboardCustomizerSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final widgets = ref.watch(dashboardLayoutProvider);
    final layoutNotifier = ref.read(dashboardLayoutProvider.notifier);
    final upsConfigured = ref.watch(
      telemetryProvider.select(
        (async) => async.value?.upsData?.configured == true,
      ),
    );
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AppModalSheet(
      title: 'Customize Dashboard',
      subtitle: 'Drag to reorder, resize, or toggle visibility',
      icon: Icons.dashboard_customize_outlined,
      contentPadding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
      actions: [
        TextButton(
          onPressed: layoutNotifier.resetToDefaults,
          child: const Text('Reset'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => layoutNotifier.setAllCollapsed(false),
                icon: const Icon(Icons.unfold_more_rounded, size: 17),
                label: const Text('Expand All'),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => layoutNotifier.setAllCollapsed(true),
                icon: const Icon(Icons.unfold_less_rounded, size: 17),
                label: const Text('Collapse All'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Flexible(
            child: ReorderableListView.builder(
              shrinkWrap: true,
              buildDefaultDragHandles: false,
              itemCount: widgets.length,
              onReorderItem: (oldIndex, newIndex) {
                // DashboardLayoutNotifier.reorder expects pre-adjustment newIndex.
                final compatNewIndex =
                    oldIndex < newIndex ? newIndex + 1 : newIndex;
                layoutNotifier.reorder(oldIndex, compatNewIndex);
              },
              itemBuilder: (context, index) {
                final item = widgets[index];
                final isCompact = item.size == WidgetCardSize.compact;
                final isUnconfiguredUps =
                    item.type == DashboardWidgetType.upsStatus && !upsConfigured;

                return Container(
                  key: ValueKey(item.type),
                  margin: const EdgeInsets.symmetric(vertical: 3.5),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHigh
                        .withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
                    child: Row(
                      children: [
                        ReorderableDragStartListener(
                          index: index,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 8,
                            ),
                            child: Icon(
                              Icons.drag_indicator_rounded,
                              color: colorScheme.onSurfaceVariant,
                              size: 20,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                item.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: item.isVisible
                                      ? colorScheme.onSurface
                                      : colorScheme.onSurfaceVariant,
                                ),
                              ),
                              if (isUnconfiguredUps)
                                Text(
                                  '(No UPS detected)',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontSize: 11,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Tooltip(
                          message: isCompact
                              ? 'Switch to expanded view'
                              : 'Switch to compact view',
                          child: TextButton(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              minimumSize: const Size(0, 32),
                              backgroundColor: isCompact
                                  ? colorScheme.primaryContainer
                                      .withValues(alpha: 0.7)
                                  : colorScheme.surfaceContainerHighest
                                      .withValues(alpha: 0.6),
                              foregroundColor: isCompact
                                  ? colorScheme.primary
                                  : colorScheme.onSurfaceVariant,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            onPressed: () =>
                                layoutNotifier.toggleCardSize(item.type),
                            child: Text(
                              isCompact ? 'Compact' : 'Full',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Switch(
                          value: item.isVisible,
                          onChanged: (_) =>
                              layoutNotifier.toggleVisibility(item.type),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

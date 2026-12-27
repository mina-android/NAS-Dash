import 'package:material_ui/material_ui.dart';
import '../../../../core/widgets/glass_card.dart';

class CollapsibleDashboardCard extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String title;
  final String summary;
  final bool isCollapsed;
  final VoidCallback onToggleCollapse;
  final List<Widget>? headerActions;
  final VoidCallback? onContentTap;
  final EdgeInsetsGeometry contentPadding;
  final Widget child;

  const CollapsibleDashboardCard({
    super.key,
    required this.icon,
    this.iconColor,
    required this.title,
    required this.summary,
    required this.isCollapsed,
    required this.onToggleCollapse,
    this.headerActions,
    this.onContentTap,
    this.contentPadding = const EdgeInsets.fromLTRB(16, 12, 16, 16),
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hasActions = headerActions != null && headerActions!.isNotEmpty;

    final chevron = AnimatedRotation(
      turns: isCollapsed ? 0.0 : 0.5,
      duration: const Duration(milliseconds: 220),
      curve: Curves.fastOutSlowIn,
      child: Icon(
        Icons.expand_more_rounded,
        size: 20,
        color: colorScheme.onSurfaceVariant,
      ),
    );

    final headerRadius = isCollapsed
        ? BorderRadius.circular(20)
        : const BorderRadius.vertical(top: Radius.circular(20));

    final header = Row(
      children: [
        Expanded(
          child: Semantics(
            button: true,
            expanded: !isCollapsed,
            label: '$title, ${isCollapsed ? 'collapsed' : 'expanded'}',
            child: InkWell(
              borderRadius: hasActions
                  ? const BorderRadius.only(
                      topLeft: Radius.circular(20),
                      bottomLeft: Radius.circular(20),
                    )
                  : headerRadius,
              onTap: onToggleCollapse,
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 12, hasActions ? 6 : 12, 12),
                child: Row(
                  children: [
                    Icon(
                      icon,
                      color: iconColor ?? colorScheme.onSurfaceVariant,
                      size: 19,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colorScheme.onSurface,
                            ),
                          ),
                          if (summary.isNotEmpty) ...[
                            const SizedBox(height: 1),
                            Text(
                              summary,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 11.5,
                                color: colorScheme.onSurfaceVariant,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (!hasActions) ...[
                      const SizedBox(width: 6),
                      chevron,
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        if (hasActions) ...[
          Row(
            mainAxisSize: MainAxisSize.min,
            children: headerActions!,
          ),
          IconButton(
            tooltip: isCollapsed ? 'Expand $title' : 'Collapse $title',
            onPressed: onToggleCollapse,
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: const EdgeInsets.all(6),
            icon: chevron,
          ),
          const SizedBox(width: 6),
        ],
      ],
    );

    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(
          height: 1,
          thickness: 1,
          color: colorScheme.outlineVariant.withValues(alpha: 0.25),
        ),
        if (onContentTap != null)
          InkWell(
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(20),
            ),
            onTap: onContentTap,
            child: Padding(
              padding: contentPadding,
              child: child,
            ),
          )
        else
          Padding(
            padding: contentPadding,
            child: child,
          ),
      ],
    );

    return RepaintBoundary(
      child: GlassCard(
        borderRadius: 20.0,
        padding: EdgeInsets.zero,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20.0),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                AnimatedCrossFade(
                  firstChild: const SizedBox(width: double.infinity, height: 0),
                  secondChild: body,
                  crossFadeState: isCollapsed
                      ? CrossFadeState.showFirst
                      : CrossFadeState.showSecond,
                  duration: const Duration(milliseconds: 220),
                  sizeCurve: Curves.fastOutSlowIn,
                  firstCurve: Curves.easeOut,
                  secondCurve: Curves.easeIn,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

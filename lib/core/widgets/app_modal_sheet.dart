import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';

/// Displays a standardized Material 3 modal bottom sheet across NAS Dash.
///
/// Uses `colorScheme.surfaceContainer`, continuous 24dp top corners, and hides
/// the platform drag handle so [AppModalSheet] renders a single crisp centered
/// handle bar consistently on every sheet.
///
/// Keyboard insets (`viewInsets.bottom`) and [maxHeightFactor] are handled here
/// so inner [AppModalSheet] content stays visible above the soft keyboard
/// without overflowing.
Future<T?> showAppModalSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  double maxHeightFactor = 0.90,
  bool useRootNavigator = false,
  bool isDismissible = true,
  bool enableDrag = true,
}) {
  final colorScheme = Theme.of(context).colorScheme;

  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useRootNavigator: useRootNavigator,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    showDragHandle: false,
    backgroundColor: colorScheme.surfaceContainer,
    clipBehavior: Clip.antiAlias,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppTheme.cornerRadiusXl),
      ),
    ),
    builder: (sheetContext) {
      final mediaQuery = MediaQuery.of(sheetContext);
      final bottomInset = mediaQuery.viewInsets.bottom;
      final availableHeight = (mediaQuery.size.height - bottomInset)
          .clamp(0.0, mediaQuery.size.height);

      return Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: availableHeight * maxHeightFactor,
          ),
          child: builder(sheetContext),
        ),
      );
    },
  );
}

/// Reusable modal bottom sheet layout shell with a drag handle, monochrome icon
/// header, optional subtitle and trailing actions, close button, divider, and
/// flexible body.
///
/// When shown through [showAppModalSheet], keyboard insets and maximum height
/// are already constrained. If used directly with [showModalBottomSheet], set
/// [handleKeyboardInsets] to `true` and optionally pass [maxHeightFactor].
class AppModalSheet extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData? icon;
  final List<Widget>? actions;
  final Widget child;
  final Widget? footer;
  final EdgeInsetsGeometry contentPadding;
  final bool scrollable;
  final bool showCloseButton;
  final bool showDivider;
  final VoidCallback? onClose;
  final double? maxHeightFactor;
  final bool handleKeyboardInsets;

  const AppModalSheet({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.actions,
    required this.child,
    this.footer,
    this.contentPadding = const EdgeInsets.fromLTRB(20, 12, 20, 20),
    this.scrollable = false,
    this.showCloseButton = true,
    this.showDivider = true,
    this.onClose,
    this.maxHeightFactor,
    this.handleKeyboardInsets = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final mediaQuery = MediaQuery.of(context);

    final bodyContent = scrollable
        ? SingleChildScrollView(
            padding: contentPadding,
            child: child,
          )
        : Padding(
            padding: contentPadding,
            child: child,
          );

    Widget sheet = SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Drag handle
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 6),
              decoration: BoxDecoration(
                color: colorScheme.outlineVariant.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // Header row
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 12, 10),
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(
                    icon,
                    size: 22,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: colorScheme.onSurface,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                ...?actions,
                if (showCloseButton)
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    color: colorScheme.onSurfaceVariant,
                    tooltip: 'Close',
                    onPressed:
                        onClose ?? () => Navigator.of(context).maybePop(),
                  ),
              ],
            ),
          ),

          if (showDivider) const Divider(height: 1),

          // Main content
          Flexible(child: bodyContent),

          // Optional footer
          if (footer != null) ...[
            if (showDivider) const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: footer!,
            ),
          ],
        ],
      ),
    );

    if (maxHeightFactor != null) {
      final availableHeight = handleKeyboardInsets
          ? (mediaQuery.size.height - mediaQuery.viewInsets.bottom)
              .clamp(0.0, mediaQuery.size.height)
          : mediaQuery.size.height;
      sheet = ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: availableHeight * maxHeightFactor!,
        ),
        child: sheet,
      );
    }

    if (handleKeyboardInsets) {
      sheet = Padding(
        padding: EdgeInsets.only(bottom: mediaQuery.viewInsets.bottom),
        child: sheet,
      );
    }

    return sheet;
  }
}

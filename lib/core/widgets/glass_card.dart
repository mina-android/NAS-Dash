import 'package:material_ui/material_ui.dart';

/// High-performance modern card container designed for smooth 120Hz/60Hz scrolling.
/// Styled with Material 3 surface container colors, crisp rounded borders, and subtle outlines.
///
/// Deliberately avoids [BackdropFilter] blur so scrolling lists remain hardware-accelerated.
/// When [onTap] or [onLongPress] is provided, the background and border are painted via [Ink]
/// inside a transparent [Material] so touch ripples remain clearly visible above the card surface.
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color? color;
  final Color? borderColor;
  final Border? border;

  const GlassCard({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.borderRadius = 20.0,
    this.onTap,
    this.onLongPress,
    this.color,
    this.borderColor,
    this.border,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final defaultBg = color ??
        (isDark
            ? theme.colorScheme.surfaceContainerLow
            : theme.colorScheme.surfaceContainerLowest);

    final defaultBorder = border ??
        Border.all(
          color: borderColor ??
              (isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : theme.colorScheme.outlineVariant.withValues(alpha: 0.35)),
          width: 1.0,
        );

    final effectivePadding = padding ?? const EdgeInsets.all(16.0);
    final radius = BorderRadius.circular(borderRadius);
    final decoration = BoxDecoration(
      color: defaultBg,
      borderRadius: radius,
      border: defaultBorder,
    );

    final isInteractive = onTap != null || onLongPress != null;

    final Widget content = isInteractive
        ? Material(
            type: MaterialType.transparency,
            child: Ink(
              decoration: decoration,
              child: InkWell(
                borderRadius: radius,
                onTap: onTap,
                onLongPress: onLongPress,
                child: Padding(
                  padding: effectivePadding,
                  child: child,
                ),
              ),
            ),
          )
        : Container(
            padding: effectivePadding,
            decoration: decoration,
            child: child,
          );

    if (margin != null) {
      return Padding(padding: margin!, child: content);
    }
    return content;
  }
}

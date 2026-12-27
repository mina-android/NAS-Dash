import 'package:material_ui/material_ui.dart';
import 'glass_card.dart';

/// Standardized empty state view with a monochrome icon badge, title,
/// optional subtitle, and optional action button.
class AppEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry padding;

  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.action,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
    this.padding = const EdgeInsets.all(32),
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final resolvedAction = action ??
        (actionLabel != null && onAction != null
            ? (actionIcon != null
                ? FilledButton.tonalIcon(
                    onPressed: onAction,
                    icon: Icon(actionIcon, size: 18),
                    label: Text(actionLabel!),
                  )
                : FilledButton.tonal(
                    onPressed: onAction,
                    child: Text(actionLabel!),
                  ))
            : null);

    return Center(
      child: Padding(
        padding: padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Icon(
                icon,
                size: 32,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: colorScheme.onSurface,
              ),
              textAlign: TextAlign.center,
            ),
            if (subtitle != null && subtitle!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
            if (resolvedAction != null) ...[
              const SizedBox(height: 20),
              resolvedAction,
            ],
          ],
        ),
      ),
    );
  }
}

/// Standardized error state view with an error icon badge, title, concise
/// message, and optional retry button.
class AppErrorState extends StatelessWidget {
  final String title;
  final String? message;
  final VoidCallback? onRetry;
  final String retryLabel;
  final IconData icon;
  final EdgeInsetsGeometry padding;

  const AppErrorState({
    super.key,
    this.title = 'Something went wrong',
    this.message,
    this.onRetry,
    this.retryLabel = 'Retry',
    this.icon = Icons.error_outline_rounded,
    this.padding = const EdgeInsets.all(32),
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Center(
      child: Padding(
        padding: padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: colorScheme.errorContainer.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Icon(
                icon,
                size: 32,
                color: colorScheme.error,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: colorScheme.onSurface,
              ),
              textAlign: TextAlign.center,
            ),
            if (message != null && message!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                message!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
            if (onRetry != null) ...[
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(retryLabel),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Hardware-accelerated placeholder card using subtle opacity pulsing via
/// [FadeTransition] inside a [RepaintBoundary] (no shader/shimmer overhead).
///
/// Pass a shared [animation] when rendering multiple cards inside a list (or
/// use [SkeletonList]) so all cards share a single animation ticker.
class SkeletonCard extends StatefulWidget {
  final int lines;
  final double? height;
  final bool showLeading;
  final EdgeInsetsGeometry? margin;
  final EdgeInsetsGeometry? padding;
  final bool animate;
  final Animation<double>? animation;

  const SkeletonCard({
    super.key,
    this.lines = 3,
    this.height,
    this.showLeading = true,
    this.margin,
    this.padding,
    this.animate = true,
    this.animation,
  });

  @override
  State<SkeletonCard> createState() => _SkeletonCardState();
}

class _SkeletonCardState extends State<SkeletonCard>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  Animation<double>? _ownOpacity;

  bool get _shouldCreateOwnController =>
      widget.animation == null && widget.animate;

  @override
  void initState() {
    super.initState();
    _syncController();
  }

  @override
  void didUpdateWidget(covariant SkeletonCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation ||
        oldWidget.animate != widget.animate) {
      _syncController();
    }
  }

  void _syncController() {
    if (_shouldCreateOwnController) {
      if (_controller == null) {
        _controller = AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 1100),
        )..repeat(reverse: true);
        _ownOpacity = Tween<double>(begin: 0.45, end: 0.95).animate(
          CurvedAnimation(parent: _controller!, curve: Curves.easeInOut),
        );
      }
    } else {
      _controller?.dispose();
      _controller = null;
      _ownOpacity = null;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final barColor = isDark
        ? theme.colorScheme.surfaceContainerHighest
        : theme.colorScheme.surfaceContainerHigh;

    final body = _SkeletonCardBody(
      lines: widget.lines,
      height: widget.height,
      showLeading: widget.showLeading,
      barColor: barColor,
    );

    final effectiveAnimation = widget.animation ?? _ownOpacity;
    final animatedBody = effectiveAnimation != null
        ? FadeTransition(opacity: effectiveAnimation, child: body)
        : body;

    return RepaintBoundary(
      child: GlassCard(
        borderRadius: 20.0,
        margin: widget.margin,
        padding: widget.padding,
        child: animatedBody,
      ),
    );
  }
}

class _SkeletonCardBody extends StatelessWidget {
  final int lines;
  final double? height;
  final bool showLeading;
  final Color barColor;

  const _SkeletonCardBody({
    required this.lines,
    this.height,
    required this.showLeading,
    required this.barColor,
  });

  static const _lineWidthFactors = [0.55, 0.85, 0.70, 0.60, 0.90];

  @override
  Widget build(BuildContext context) {
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showLeading)
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: barColor,
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _bar(widthFactor: 0.55, height: 14),
                    const SizedBox(height: 8),
                    _bar(widthFactor: 0.35, height: 10),
                  ],
                ),
              ),
            ],
          ),
        if (showLeading && lines > 0) const SizedBox(height: 14),
        for (int i = 0; i < lines; i++) ...[
          _bar(
            widthFactor: _lineWidthFactors[i % _lineWidthFactors.length],
            height: i == 0 && !showLeading ? 14 : 11,
          ),
          if (i < lines - 1) const SizedBox(height: 10),
        ],
      ],
    );

    if (height != null) {
      return SizedBox(height: height, child: content);
    }
    return content;
  }

  Widget _bar({required double widthFactor, required double height}) {
    return FractionallySizedBox(
      widthFactor: widthFactor,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: barColor,
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    );
  }
}

/// Renders a list of [SkeletonCard] placeholders driven by a single shared
/// [AnimationController] for smooth, lightweight loading states.
class SkeletonList extends StatefulWidget {
  final int itemCount;
  final int linesPerCard;
  final bool showLeading;
  final double spacing;
  final EdgeInsetsGeometry padding;
  final bool shrinkWrap;
  final ScrollPhysics? physics;
  final bool animate;

  const SkeletonList({
    super.key,
    this.itemCount = 4,
    this.linesPerCard = 2,
    this.showLeading = true,
    this.spacing = 12.0,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    this.shrinkWrap = false,
    this.physics,
    this.animate = true,
  });

  @override
  State<SkeletonList> createState() => _SkeletonListState();
}

class _SkeletonListState extends State<SkeletonList>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  Animation<double>? _opacity;

  @override
  void initState() {
    super.initState();
    _syncController();
  }

  @override
  void didUpdateWidget(covariant SkeletonList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) {
      _syncController();
    }
  }

  void _syncController() {
    if (widget.animate) {
      if (_controller == null) {
        _controller = AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 1100),
        )..repeat(reverse: true);
        _opacity = Tween<double>(begin: 0.45, end: 0.95).animate(
          CurvedAnimation(parent: _controller!, curve: Curves.easeInOut),
        );
      }
    } else {
      _controller?.dispose();
      _controller = null;
      _opacity = null;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading',
      child: ListView.separated(
        padding: widget.padding,
        shrinkWrap: widget.shrinkWrap,
        physics: widget.physics,
        itemCount: widget.itemCount,
        separatorBuilder: (_, _) => SizedBox(height: widget.spacing),
        itemBuilder: (_, _) => SkeletonCard(
          lines: widget.linesPerCard,
          showLeading: widget.showLeading,
          animate: false,
          animation: _opacity,
        ),
      ),
    );
  }
}

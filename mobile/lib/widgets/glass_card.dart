import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// Glass surface. [accent] adds the soft cyan to orange edge.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.accent = false,
    this.selected = false,
    this.onTap,
  });

  final Widget child;
  final EdgeInsets padding;
  final bool accent;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final gradient = selected || (accent && p.isDark);
    final edge = selected ? 1.0 : 0.45;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: gradient ? null : p.border,
        gradient: gradient
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  AppColors.cyan.withValues(alpha: edge),
                  p.border,
                  p.border,
                  AppColors.orange.withValues(alpha: edge),
                ],
                stops: const [0.0, 0.35, 0.65, 1.0],
              )
            : null,
      ),
      child: Padding(
        padding: EdgeInsets.all(selected ? 1.5 : 1),
        child: Material(
          color: p.surface,
          borderRadius: BorderRadius.circular(15),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

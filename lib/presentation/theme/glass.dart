import 'dart:ui';

import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'dimens.dart';

/// 玻璃层级：收敛视觉噪音（NEW_UI P0-2）。
enum GlassLevel { surface, card, overlay }

/// 液态玻璃风格基元（DESIGN §1/§5）。毛玻璃 + 半透明 + 高光 + 圆角。
///
/// 无障碍（DESIGN §13.2）：文字层应叠加保证对比度的垫层；尊重系统
/// "减少透明度"开关时降级为实色。
class GlassPanel extends StatelessWidget {
  final Widget child;
  final double blur;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final Color? tint;
  final VoidCallback? onTap;
  final bool selected;
  final GlassLevel level;

  const GlassPanel({
    super.key,
    required this.child,
    this.blur = 18,
    this.radius = AppDimens.radiusCard,
    this.padding,
    this.tint,
    this.onTap,
    this.selected = false,
    this.level = GlassLevel.card,
  });

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.maybeOf(context);
    final reduceTransparency =
        (media?.accessibleNavigation ?? false) ||
        (media?.highContrast ?? false);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final primary = scheme.primary;

    final baseTint =
        tint ??
        (isDark
            ? Colors.white.withValues(
                alpha: level == GlassLevel.surface ? 0.05 : 0.07,
              )
            : Colors.white.withValues(
                alpha: level == GlassLevel.surface ? 0.32 : 0.42,
              ));
    final borderColor = Colors.white.withValues(alpha: isDark ? 0.12 : 0.6);

    final selectedFill = primary.withValues(alpha: isDark ? 0.10 : 0.07);
    final bgColor = reduceTransparency
        ? (isDark ? const Color(0xFF1E1E22) : Colors.white)
        : (selected ? Color.alphaBlend(selectedFill, baseTint) : baseTint);

    final useBlur = !reduceTransparency && level != GlassLevel.card;

    final useShadow = level != GlassLevel.surface;

    Widget content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: selected ? primary.withValues(alpha: 0.85) : borderColor,
          width: selected ? 1.5 : 1,
        ),
        boxShadow: useShadow
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? .20 : .055),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ]
            : null,
      ),
      child: child,
    );

    final clipped = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: useBlur
          ? BackdropFilter(
              filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
              child: content,
            )
          : content,
    );

    if (onTap == null) return clipped;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: clipped,
      ),
    );
  }
}

/// 背景渐变层，承托毛玻璃。设计稿 body 背景：纸色线性渐变底 +
/// 主色橙（左上）与 OSS 蓝（右上）两个径向光斑。
class AuroraBackground extends StatelessWidget {
  final Widget child;
  const AuroraBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final media = MediaQuery.maybeOf(context);
    final reduceTransparency =
        (media?.accessibleNavigation ?? false) ||
        (media?.highContrast ?? false);
    if (reduceTransparency) {
      return ColoredBox(color: scheme.surface, child: child);
    }
    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                // CSS 160deg 线性渐变（亮：paper→paperDeep；暗：surface→更深）。
                begin: const Alignment(-0.3, -0.95),
                end: const Alignment(0.3, 0.95),
                colors: [scheme.surface, scheme.surfaceContainerHighest],
              ),
            ),
          ),
        ),
        Positioned(
          top: -100,
          left: -80,
          child: _blob(scheme.primary, isDark ? .10 : .14, 300),
        ),
        Positioned(
          top: -80,
          right: -90,
          child: _blob(AppColors.ossBlue, isDark ? .14 : .12, 280),
        ),
        Positioned.fill(child: BackdropGroup(child: child)),
      ],
    );
  }

  Widget _blob(Color color, double alpha, double size) => IgnorePointer(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            color.withValues(alpha: alpha),
            color.withValues(alpha: 0),
          ],
        ),
      ),
    ),
  );
}

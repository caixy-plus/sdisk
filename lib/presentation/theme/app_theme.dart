import 'package:flutter/material.dart';

/// 东方纸墨 + Material 3 基础色（界面语义色随主题种子变化；业务语义色固定）。
class AppColors {
  static const paper = Color(0xFFF8F3EA);
  static const paperDeep = Color(0xFFEDE1CF);
  static const ink = Color(0xFF2F2925);
  static const mutedInk = Color(0xFF756B63);

  /// 业务语义色：不随用户主题色变化
  static const cinnabar = Color(0xFF9D4B3E);
  static const jade = Color(0xFF526F64);
  static const gold = Color(0xFFC59A54);
  static const orange = Color(0xFFF5731A);

  /// 盘类型装饰色（固定）
  static const ossBlue = Color(0xFF4A6FA5);
  static const lanTeal = Color(0xFF4A7C72);
  static const btPurple = Color(0xFF7B5E8A);
}

typedef ThemePreset = ({String name, Color color});

const kThemePresets = <ThemePreset>[
  (name: '亮橙', color: AppColors.orange),
  (name: '朱砂', color: AppColors.cinnabar),
  (name: '黛青', color: AppColors.jade),
  (name: '秋香', color: AppColors.gold),
  (name: '黛蓝', color: Color(0xFF3E5C76)),
  (name: '紫檀', color: Color(0xFF7B4B6E)),
];

extension AppPalette on BuildContext {
  ColorScheme get _scheme => Theme.of(this).colorScheme;
  Color get inkColor => _scheme.onSurface;
  Color get mutedInkColor => _scheme.onSurfaceVariant;
  Color get paperColor => _scheme.surface;
  Color get paperDeepColor => _scheme.surfaceContainerHighest;
  Color get brandColor => _scheme.primary;
}

ThemeData buildLightTheme([Color seed = AppColors.orange]) {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: seed,
        brightness: Brightness.light,
        surface: AppColors.paper,
      ).copyWith(
        onSurface: AppColors.ink,
        onSurfaceVariant: AppColors.mutedInk,
        surfaceContainerHighest: AppColors.paperDeep,
        outline: const Color(0xFFD8CFC0),
        error: AppColors.cinnabar,
      );
  return _buildTheme(scheme, const Color(0xFFFFFCF6));
}

ThemeData buildDarkTheme([Color seed = AppColors.orange]) {
  const surface = Color(0xFF26211B);
  const card = Color(0xFF2E2820);
  final hsl = HSLColor.fromColor(seed);
  // 设计稿 dark --orange #FF8A3D ≈ 默认亮橙 seed 取 0.62 亮度（#F78D45）。
  final primary = hsl
      .withLightness(0.62)
      .withSaturation(hsl.saturation.clamp(0.45, 1.0))
      .toColor();
  final scheme =
      ColorScheme.fromSeed(
        seedColor: seed,
        brightness: Brightness.dark,
        surface: surface,
      ).copyWith(
        primary: primary,
        onSurface: const Color(0xFFF0E9DD),
        onSurfaceVariant: const Color(0xFFA99D8E),
        surfaceContainerHighest: const Color(0xFF1E1A15),
        outline: const Color(0xFF4B4237),
        error: const Color(0xFFD07A6B),
      );
  return _buildTheme(scheme, card);
}

ThemeData _buildTheme(ColorScheme scheme, Color card) => ThemeData(
  useMaterial3: true,
  colorScheme: scheme,
  scaffoldBackgroundColor: scheme.surface,
  cardColor: card,
  fontFamilyFallback: const ['PingFang SC', 'Noto Sans CJK SC', 'sans-serif'],
  textTheme: TextTheme(
    titleLarge: TextStyle(
      fontSize: 18,
      fontWeight: FontWeight.w700,
      color: scheme.onSurface,
    ),
    titleMedium: TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w600,
      color: scheme.onSurface,
    ),
    titleSmall: TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: scheme.onSurface,
    ),
    bodyLarge: TextStyle(height: 1.45, fontSize: 15, color: scheme.onSurface),
    bodyMedium: TextStyle(height: 1.4, fontSize: 14, color: scheme.onSurface),
    labelSmall: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
  ),
  appBarTheme: AppBarTheme(
    centerTitle: false,
    elevation: 0,
    titleTextStyle: TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w700,
      color: scheme.onSurface,
    ),
  ),
  cardTheme: CardThemeData(
    color: card,
    elevation: 0,
    margin: EdgeInsets.zero,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: card,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide.none,
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: scheme.outline.withValues(alpha: .75)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: scheme.primary, width: 1.5),
    ),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
  ),
  snackBarTheme: SnackBarThemeData(
    behavior: SnackBarBehavior.floating,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
  ),
  dialogTheme: DialogThemeData(
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
  ),
  bottomSheetTheme: const BottomSheetThemeData(showDragHandle: true),
  navigationDrawerTheme: NavigationDrawerThemeData(
    backgroundColor: Colors.transparent,
    indicatorColor: scheme.primary.withValues(alpha: 0.14),
  ),
);

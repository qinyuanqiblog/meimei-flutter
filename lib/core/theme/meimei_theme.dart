import 'package:material_ui/material_ui.dart';

import '../adaptive/form_factor.dart';
import 'meimei_palette.dart';

ThemeData buildMeimeiTheme(AdaptiveMetrics metrics, [MeimeiPalette? palette]) {
  final colors = palette ?? MeimeiPalette.warmLight;
  final base = ColorScheme.fromSeed(
    seedColor: colors.accent,
    brightness: colors.brightness,
    primary: colors.accent,
    secondary: colors.accentSoft,
    surface: colors.bgPrimary,
    error: colors.error,
  );

  final textTheme = _scaledTextTheme(
    Typography.material2021(platform: TargetPlatform.android).black,
    metrics.densityScale,
  );

  return ThemeData(
    useMaterial3: true,
    extensions: [colors],
    colorScheme: base.copyWith(
      surface: colors.bgPrimary,
      onSurface: colors.textPrimary,
      onSurfaceVariant: colors.textSecondary,
    ),
    scaffoldBackgroundColor: colors.bgPrimary,
    textTheme: textTheme,
    appBarTheme: AppBarTheme(
      backgroundColor: colors.bgPrimary,
      foregroundColor: colors.textPrimary,
      elevation: 0,
      centerTitle: metrics.formFactor == AppFormFactor.phone,
      titleTextStyle: textTheme.titleLarge?.copyWith(
        color: colors.textPrimary,
        fontWeight: FontWeight.w600,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.bgPrimary,
      indicatorColor: colors.accentSoft.withValues(alpha: 0.35),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 11 * metrics.densityScale,
          color: selected ? colors.accent : colors.textSecondary,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return IconThemeData(
          size: 24 * metrics.densityScale,
          color: selected ? colors.accent : colors.textSecondary,
        );
      }),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: colors.bgSecondary,
      selectedIconTheme: IconThemeData(
        color: colors.accent,
        size: 28 * metrics.densityScale,
      ),
      unselectedIconTheme: IconThemeData(
        color: colors.textSecondary,
        size: 26 * metrics.densityScale,
      ),
      selectedLabelTextStyle: TextStyle(
        color: colors.accent,
        fontSize: 13 * metrics.densityScale,
        fontWeight: FontWeight.w600,
      ),
      unselectedLabelTextStyle: TextStyle(
        color: colors.textSecondary,
        fontSize: 12 * metrics.densityScale,
      ),
      indicatorColor: colors.accentSoft.withValues(alpha: 0.3),
      minWidth: metrics.formFactor == AppFormFactor.tv ? 96 : 72,
      minExtendedWidth: metrics.formFactor == AppFormFactor.tv ? 220 : 180,
    ),
    cardTheme: CardThemeData(
      color: colors.bgCard,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.border, width: 0.5),
      ),
    ),
    focusColor: colors.accent.withValues(alpha: 0.25),
    highlightColor: colors.accentSoft.withValues(alpha: 0.2),
  );
}

TextTheme _scaledTextTheme(TextTheme base, double scale) {
  if ((scale - 1.0).abs() < 0.01) return base;
  TextStyle? s(TextStyle? style) =>
      style?.copyWith(fontSize: (style.fontSize ?? 14) * scale);
  return base.copyWith(
    displayLarge: s(base.displayLarge),
    displayMedium: s(base.displayMedium),
    displaySmall: s(base.displaySmall),
    headlineLarge: s(base.headlineLarge),
    headlineMedium: s(base.headlineMedium),
    headlineSmall: s(base.headlineSmall),
    titleLarge: s(base.titleLarge),
    titleMedium: s(base.titleMedium),
    titleSmall: s(base.titleSmall),
    bodyLarge: s(base.bodyLarge),
    bodyMedium: s(base.bodyMedium),
    bodySmall: s(base.bodySmall),
    labelLarge: s(base.labelLarge),
    labelMedium: s(base.labelMedium),
    labelSmall: s(base.labelSmall),
  );
}

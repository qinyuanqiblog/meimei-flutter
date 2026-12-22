import 'package:material_ui/material_ui.dart';

/// Cinema palette aligned with meimei-client `src/config/themes`.
@immutable
class MeimeiPalette extends ThemeExtension<MeimeiPalette> {
  const MeimeiPalette({
    required this.id,
    required this.name,
    required this.brightness,
    required this.bgPrimary,
    required this.bgSecondary,
    required this.bgCard,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.accentSoft,
    required this.border,
    required this.error,
  });

  final String id;
  final String name;
  final Brightness brightness;
  final Color bgPrimary;
  final Color bgSecondary;
  final Color bgCard;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color accent;
  final Color accentSoft;
  final Color border;
  final Color error;

  static const warmLight = MeimeiPalette(
    id: 'warm-light',
    name: '清新暖阳',
    brightness: Brightness.light,
    bgPrimary: Color(0xFFF8EFE0),
    bgSecondary: Color(0xFFF0E8E0),
    bgCard: Color(0xFFFFFFFF),
    textPrimary: Color(0xFF2D2320),
    textSecondary: Color(0xFF8B7355),
    textTertiary: Color(0xFFB8A898),
    accent: Color(0xFFE88F9B),
    accentSoft: Color(0xFFF5B5BC),
    border: Color(0xFFF0E8E2),
    error: Color(0xFFE88F9B),
  );

  static const darkGold = MeimeiPalette(
    id: 'dark-gold',
    name: '暗夜流光',
    brightness: Brightness.dark,
    bgPrimary: Color(0xFF0A0A0F),
    bgSecondary: Color(0xFF1A1A2E),
    bgCard: Color(0xFF1F2937),
    textPrimary: Color(0xFFFFFFFF),
    textSecondary: Color(0xFFD1D5DB),
    textTertiary: Color(0xFF9CA3AF),
    accent: Color(0xFFFBBF24),
    accentSoft: Color(0xFFF472B6),
    border: Color(0xFF374151),
    error: Color(0xFFEF4444),
  );

  static const coolBlue = MeimeiPalette(
    id: 'cool-blue',
    name: '清爽海洋',
    brightness: Brightness.light,
    bgPrimary: Color(0xFFF0F9FF),
    bgSecondary: Color(0xFFFFFFFF),
    bgCard: Color(0xFFFFFFFF),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF475569),
    textTertiary: Color(0xFF94A3B8),
    accent: Color(0xFF3B82F6),
    accentSoft: Color(0xFFEC4899),
    border: Color(0xFFE0F2FE),
    error: Color(0xFFEF4444),
  );

  static const all = [warmLight, darkGold, coolBlue];

  static MeimeiPalette byId(String id) {
    for (final item in all) {
      if (item.id == id) return item;
    }
    return warmLight;
  }

  static MeimeiPalette of(BuildContext context) {
    return Theme.of(context).extension<MeimeiPalette>() ?? warmLight;
  }

  @override
  MeimeiPalette copyWith({
    String? id,
    String? name,
    Brightness? brightness,
    Color? bgPrimary,
    Color? bgSecondary,
    Color? bgCard,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? accent,
    Color? accentSoft,
    Color? border,
    Color? error,
  }) {
    return MeimeiPalette(
      id: id ?? this.id,
      name: name ?? this.name,
      brightness: brightness ?? this.brightness,
      bgPrimary: bgPrimary ?? this.bgPrimary,
      bgSecondary: bgSecondary ?? this.bgSecondary,
      bgCard: bgCard ?? this.bgCard,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      accent: accent ?? this.accent,
      accentSoft: accentSoft ?? this.accentSoft,
      border: border ?? this.border,
      error: error ?? this.error,
    );
  }

  @override
  MeimeiPalette lerp(ThemeExtension<MeimeiPalette>? other, double t) {
    if (other is! MeimeiPalette) return this;
    return t < 0.5 ? this : other;
  }
}

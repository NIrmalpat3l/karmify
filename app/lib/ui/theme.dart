import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Karmify palette: near-black ground, one lime accent, coral only for
/// money you owe.
class K {
  static const bg = Color(0xFF0F100D);
  static const surface = Color(0xFF1A1B17);
  static const chip = Color(0xFF24251F);
  static const row = Color(0xFF1F201C);
  static const line = Color(0xFF2A2B26);
  static const line2 = Color(0xFF3A3B35);
  static const text = Color(0xFFF2F1EA);
  static const muted = Color(0xFF9C9A8F);
  static const faint = Color(0xFF6F6E66);
  static const lime = Color(0xFFD4FF3A);
  static const coral = Color(0xFFFF8A6B);
  static const blue = Color(0xFF8EC5FF);

  static const avatars = [
    Color(0xFF8EC5FF),
    Color(0xFFFFB86B),
    Color(0xFFC9A7FF),
    Color(0xFF6BE3C1),
    Color(0xFFFF9EC7),
    Color(0xFFF2D46B),
    Color(0xFFA5E3FF),
    Color(0xFFE8E6DC),
  ];
  static Color avatar(int i) => avatars[i % avatars.length];

  /// Shades for the "who owes you" bar on the lime card.
  static const barShades = [Color(0xFF0F100D), Color(0xFF3D4A10), Color(0xFF6B7F1E), Color(0xFF9DB82B)];
}

/// Tests have no internet to fetch the fonts from, so they use the default.
@visibleForTesting
bool plainFonts = false;

TextStyle _font(String family, {double? fontSize, FontWeight? fontWeight, Color? color, double? letterSpacing, double? height}) => plainFonts
    ? TextStyle(fontSize: fontSize, fontWeight: fontWeight, color: color, letterSpacing: letterSpacing, height: height)
    : GoogleFonts.getFont(family, fontSize: fontSize, fontWeight: fontWeight, color: color, letterSpacing: letterSpacing, height: height);

TextStyle display(double size, {FontWeight weight = FontWeight.w800, Color color = K.text}) =>
    _font('Bricolage Grotesque',
        fontSize: size, fontWeight: weight, color: color, letterSpacing: -size * 0.035, height: 1.05);

TextStyle mono(double size, {FontWeight weight = FontWeight.w600, Color color = K.text}) =>
    _font('JetBrains Mono', fontSize: size, fontWeight: weight, color: color);

TextStyle body(double size, {FontWeight weight = FontWeight.w400, Color color = K.text, double? height}) =>
    _font('Inter Tight', fontSize: size, fontWeight: weight, color: color, height: height);

ThemeData karmifyTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: K.bg,
    colorScheme: const ColorScheme.dark(
      primary: K.lime,
      onPrimary: K.bg,
      surface: K.surface,
      onSurface: K.text,
      error: K.coral,
    ),
    textTheme: GoogleFonts.getTextTheme('Inter Tight', base.textTheme).apply(bodyColor: K.text, displayColor: K.text),
    textSelectionTheme: const TextSelectionThemeData(cursorColor: K.lime, selectionColor: Color(0x55D4FF3A), selectionHandleColor: K.lime),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: K.text,
      contentTextStyle: body(14, weight: FontWeight.w600, color: K.bg),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: K.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
  );
}

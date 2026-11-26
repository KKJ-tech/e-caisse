import 'package:flutter/material.dart';

// Palette reprise de la maquette
const ink = Color(0xFF172724);
const muted = Color(0xFF687571);
const cream = Color(0xFFF8F5ED);
const paper = Color(0xFFFFFDF8);
const green = Color(0xFF0F604E);
const greenDark = Color(0xFF0A493C);
const lime = Color(0xFFD9F26B);
const line = Color(0xFFE9E6DC);
const orange = Color(0xFFEA7852);

// Teintes secondaires
const softGreen = Color(0xFFE7F0DD);
const softSand = Color(0xFFF3F1EA);
const workspace = Color(0xFFF6F4ED);
const danger = Color(0xFFBD5D49);
const cameraBg = Color(0xFF11231F);
const cashBg = Color(0xFFFFF0D5);
const cashFg = Color(0xFF97681C);

TextStyle _serif(double size, double lh, {double ls = 0}) => TextStyle(
    fontFamily: 'DmSerif', fontSize: size, height: lh / size, letterSpacing: ls, color: ink);

TextStyle _sans(double size, double lh, int w, {double ls = 0}) => TextStyle(
    fontFamily: 'Manrope', fontSize: size, height: lh / size, letterSpacing: ls, color: ink,
    fontWeight: FontWeight.values[(w ~/ 100) - 1],
    fontVariations: [FontVariation('wght', w.toDouble())]);

/// Styles de texte (équivalents de AppTypography). Tailles en points logiques = dp/sp d'Android.
class Txt {
  static final displayLarge = _serif(42, 44, ls: -0.8);
  static final displayMedium = _serif(36, 39);
  static final displaySmall = _serif(30, 34);
  static final headlineLarge = _serif(28, 32);
  static final headlineMedium = _serif(25, 29);
  static final headlineSmall = _serif(22, 26);
  static final titleLarge = _serif(22, 26);
  static final titleMedium = _sans(16, 22, 700);
  static final titleSmall = _sans(14, 20, 700);
  static final bodyLarge = _sans(16, 24, 500);
  static final bodyMedium = _sans(14, 20, 500);
  static final bodySmall = _sans(12, 17, 500);
  static final labelLarge = _sans(14, 20, 800);
  static final labelMedium = _sans(12, 16, 700);
  static final labelSmall = _sans(11, 14, 800, ls: 1.3);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.light(
    primary: green, onPrimary: Colors.white, primaryContainer: softGreen, onPrimaryContainer: green,
    secondary: lime, onSecondary: green, tertiary: orange, surface: paper, onSurface: ink,
    surfaceContainerHighest: softSand, onSurfaceVariant: muted, outline: line, error: danger,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: paper,
    fontFamily: 'Manrope',
    textTheme: TextTheme(
      bodyMedium: Txt.bodyMedium, bodyLarge: Txt.bodyLarge, bodySmall: Txt.bodySmall,
      titleMedium: Txt.titleMedium, titleSmall: Txt.titleSmall, labelLarge: Txt.labelLarge,
    ),
    splashFactory: InkRipple.splashFactory,
  );
}

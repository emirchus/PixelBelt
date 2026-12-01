import 'package:flutter/material.dart';

class V {
  static const bg = Color(0xFF000000);
  static const surface = Color(0xFF0A0A0A);
  static const border = Color(0xFF262626);
  static const borderHi = Color(0xFF454545);
  static const text = Color(0xFFEDEDED);
  static const muted = Color(0xFFA1A1A1);
  static const dim = Color(0xFF6B6B6B);
  static const blue = Color(0xFF0070F3);
  static const green = Color(0xFF50E3C2);
  static const red = Color(0xFFFF4D4D);
}

ThemeData vercelTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: V.bg,
    colorScheme: const ColorScheme.dark(
      primary: V.text,
      onPrimary: V.bg,
      surface: V.surface,
      onSurface: V.text,
      outline: V.border,
    ),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    textTheme: base.textTheme.apply(
      fontFamily: 'GeistPixelSquare',
      bodyColor: V.text,
      displayColor: V.text,
    ),
    primaryTextTheme: base.primaryTextTheme.apply(
      fontFamily: 'GeistPixelSquare',
      bodyColor: V.text,
      displayColor: V.text,
    ),
    dividerColor: V.border,
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: V.bg,
      hintStyle: const TextStyle(color: V.dim),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: const BorderSide(color: V.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: const BorderSide(color: V.text, width: 1),
      ),
    ),
  );
}

const label = TextStyle(
  fontSize: 12,
  color: V.muted,
  fontWeight: FontWeight.w500,
  letterSpacing: 0.2,
);

BoxDecoration card({bool hi = false}) => BoxDecoration(
  color: V.surface,
  borderRadius: BorderRadius.circular(8),
  border: Border.all(color: hi ? V.borderHi : V.border),
);

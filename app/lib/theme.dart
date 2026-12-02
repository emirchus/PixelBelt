import 'package:flutter/material.dart';

/// Paleta del ícono: chasis de acero sobre negro azulado,
/// pantalla cian → magenta y corazón pixel.
class V {
  static const bg = Color(0xFF07060F);
  static const surface = Color(0xFF12111C);
  static const border = Color(0xFF2C2E3C);
  static const borderHi = Color(0xFF52586C);
  static const text = Color(0xFFF4F6FB);
  static const muted = Color(0xFFA3ABBD);
  static const dim = Color(0xFF6E7588);

  static const cyan = Color(0xFF3AD4FF);
  static const blue = Color(0xFF3B78FF);
  static const magenta = Color(0xFFE14CFF);
  static const heart = Color(0xFFFF3D6E);

  /// Señal viva: las ondas del corazón. Los call sites usan este nombre.
  static const green = cyan;
  static const red = heart;
}

ThemeData pixelTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  const scheme = ColorScheme.dark(
    primary: V.cyan,
    onPrimary: Color(0xFF041018),
    secondary: V.magenta,
    onSecondary: Color(0xFF1A0618),
    tertiary: V.heart,
    onTertiary: V.text,
    error: V.heart,
    onError: V.text,
    surface: V.surface,
    onSurface: V.text,
    outline: V.border,
    outlineVariant: V.borderHi,
  );

  final text = base.textTheme.apply(
    fontFamily: 'Silkscreen',
    bodyColor: V.text,
    displayColor: V.text,
  );

  return base.copyWith(
    scaffoldBackgroundColor: V.bg,
    canvasColor: V.bg,
    colorScheme: scheme,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    focusColor: V.cyan,
    textTheme: text,
    primaryTextTheme: text,
    iconTheme: const IconThemeData(color: V.text),
    dividerColor: V.border,
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: V.surface,
      dragHandleColor: V.borderHi,
      dragHandleSize: Size(36, 4),
    ),
    dividerTheme: const DividerThemeData(
      color: V.border,
      thickness: 1,
      space: 1,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: V.cyan),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: V.surface,
      contentTextStyle: text.bodyMedium,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: V.border),
      ),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: V.cyan,
      inactiveTrackColor: V.border,
      thumbColor: V.text,
      overlayColor: Color(0x1F3AD4FF),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? V.bg : V.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? V.cyan : V.border,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: V.text,
        foregroundColor: V.bg,
        disabledBackgroundColor: V.border,
        disabledForegroundColor: V.dim,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        textStyle: const TextStyle(
          fontFamily: 'Silkscreen',
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: V.text,
        side: const BorderSide(color: V.borderHi),
        textStyle: const TextStyle(
          fontFamily: 'Silkscreen',
          fontWeight: FontWeight.w700,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: V.muted),
    ),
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
        borderSide: const BorderSide(color: V.cyan, width: 1),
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

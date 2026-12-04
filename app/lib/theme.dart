import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' as m;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:una/una.dart';

/// Paleta del ícono: chasis de acero sobre negro azulado,
/// pantalla cian → magenta y corazón pixel. Con modo claro: mismos acentos,
/// más oscuros para leerse sobre fondo claro.
///
/// Son getters (no `const`): leen [brightness], que fija la raíz de la app.
/// Al cambiar de modo la raíz reconstruye todo el árbol ([rebuildAll]).
/// En Android la app usa Material 3 (widgets de `material_ui`); en iOS y macOS,
/// `una` con Liquid Glass.
bool get isMaterial =>
    defaultTargetPlatform != TargetPlatform.iOS &&
    defaultTargetPlatform != TargetPlatform.macOS;

/// Esquema Material 3 de la marca: semilla cian, tonos generados por M3.
m.ColorScheme m3Scheme(Brightness b) => m.ColorScheme.fromSeed(
  seedColor: const Color(0xFF3AD4FF),
  brightness: b,
);

class V {
  static Brightness brightness = Brightness.dark;
  static m.ColorScheme _m3 = m3Scheme(Brightness.dark);
  static bool get _d => brightness == Brightness.dark;

  /// Fija el modo; en Android la paleta sale del esquema Material 3.
  static void setBrightness(Brightness b) {
    brightness = b;
    _m3 = m3Scheme(b);
  }

  static Color get bg =>
      isMaterial ? _m3.surface : (_d ? const Color(0xFF07060F) : const Color(0xFFF4F5FA));
  static Color get surface => isMaterial
      ? _m3.surfaceContainer
      : (_d ? const Color(0xFF12111C) : const Color(0xFFFFFFFF));
  static Color get border => isMaterial
      ? _m3.outlineVariant
      : (_d ? const Color(0xFF2C2E3C) : const Color(0xFFD8DCE7));
  static Color get borderHi => isMaterial
      ? _m3.outline
      : (_d ? const Color(0xFF52586C) : const Color(0xFFA4ABBF));
  static Color get text => isMaterial
      ? _m3.onSurface
      : (_d ? const Color(0xFFF4F6FB) : const Color(0xFF0E1220));
  static Color get muted => isMaterial
      ? _m3.onSurfaceVariant
      : (_d ? const Color(0xFFA3ABBD) : const Color(0xFF525A70));
  static Color get dim => isMaterial
      ? _m3.onSurfaceVariant.withValues(alpha: 0.7)
      : (_d ? const Color(0xFF6E7588) : const Color(0xFF7C8398));

  static Color get cyan => isMaterial
      ? _m3.primary
      : (_d ? const Color(0xFF3AD4FF) : const Color(0xFF0888BC));
  static Color get blue => isMaterial
      ? _m3.tertiary
      : (_d ? const Color(0xFF3B78FF) : const Color(0xFF2556D8));
  static Color get magenta => isMaterial
      ? _m3.secondary
      : (_d ? const Color(0xFFE14CFF) : const Color(0xFFB026D4));
  static Color get heart => isMaterial
      ? _m3.error
      : (_d ? const Color(0xFFFF3D6E) : const Color(0xFFDC2250));

  /// Señal viva: las ondas del corazón. Los call sites usan este nombre.
  static Color get green => cyan;
  static Color get red => heart;
}

/// Marca todo el árbol para reconstruir (conserva el estado), para que los
/// widgets que leen [V] tomen la paleta nueva.
void rebuildAll(BuildContext context) {
  void visit(Element e) {
    e.markNeedsBuild();
    e.visitChildren(visit);
  }

  (context as Element).visitChildren(visit);
}

/// Tema Material 3 (Android): esquema por semilla, tipografía de la marca.
m.ThemeData materialTheme(Brightness b) => m.ThemeData(
  useMaterial3: true,
  colorScheme: m3Scheme(b),
  fontFamily: 'Silkscreen',
);

UnaThemeData pixelTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final base = dark
      ? const SlateColorScheme.dark()
      : const SlateColorScheme.light();
  return UnaThemeData(
    brightness: b,
    style: StyleTokens.fluid,
    colorScheme: base.copyWith(
      background: V.bg,
      foreground: V.text,
      card: V.surface,
      cardForeground: V.text,
      popover: V.surface,
      popoverForeground: V.text,
      primary: V.text,
      primaryForeground: V.bg,
      secondary: V.surface,
      secondaryForeground: V.text,
      muted: V.border,
      mutedForeground: V.muted,
      accent: V.surface,
      accentForeground: V.text,
      destructive: V.heart,
      destructiveForeground: dark ? V.text : const Color(0xFFFFFFFF),
      border: V.border,
      input: V.border,
      ring: V.cyan,
      tint: V.cyan,
    ),
    textTheme: UnaTextTheme(family: 'Silkscreen'),
    liquidGlass: const LiquidGlassTheme(mode: LiquidGlassMode.auto),
  );
}

TextStyle get label => TextStyle(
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

/// Las barras de vidrio de [HomeScreen] flotan sobre el contenido: el scaffold
/// agranda `MediaQuery.padding` con su alto. Los scrolls suman el de arriba
/// para empezar bajo la barra (y pasar por debajo al scrollear), y lo fijo de
/// abajo (botón de enviar) suma el de abajo para no quedar tapado.
EdgeInsets insetTop(BuildContext context, EdgeInsets base) =>
    base.copyWith(top: base.top + MediaQuery.paddingOf(context).top);

EdgeInsets insetBottom(BuildContext context, EdgeInsets base) =>
    base.copyWith(bottom: base.bottom + MediaQuery.paddingOf(context).bottom);

/// Apaisado y de poca altura (celu girado): los paneles van lado a lado.
bool isLandscape(BuildContext context) {
  final s = MediaQuery.sizeOf(context);
  return s.width > s.height && s.height < 600;
}

/// Modo de la app: sigue al sistema, o claro / oscuro fijo (se guarda).
enum AppMode { system, light, dark }

class ThemeController extends ValueNotifier<AppMode> {
  ThemeController() : super(AppMode.system);
  static const _key = 'app_mode';

  Future<void> load() async {
    final name = (await SharedPreferences.getInstance()).getString(_key);
    value = AppMode.values.firstWhere(
      (m) => m.name == name,
      orElse: () => AppMode.system,
    );
  }

  /// sistema → claro → oscuro → sistema.
  void cycle() {
    value = AppMode.values[(value.index + 1) % AppMode.values.length];
    SharedPreferences.getInstance().then((p) => p.setString(_key, value.name));
  }
}

final themeController = ThemeController();

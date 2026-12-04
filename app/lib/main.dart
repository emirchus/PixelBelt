import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:una/una.dart' show LiquidGlass;

import 'screens/boot_screen.dart';
import 'theme.dart';
import 'ui/adaptive.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!isMaterial) await LiquidGlass.initialize(); // shaders antes del 1er frame
  await themeController.load();
  runApp(const PixelBeltApp());
}

class PixelBeltApp extends StatefulWidget {
  const PixelBeltApp({super.key});

  @override
  State<PixelBeltApp> createState() => _PixelBeltAppState();
}

class _PixelBeltAppState extends State<PixelBeltApp>
    with WidgetsBindingObserver {
  Brightness _resolve() => switch (themeController.value) {
    AppMode.light => Brightness.light,
    AppMode.dark => Brightness.dark,
    AppMode.system => PlatformDispatcher.instance.platformBrightness,
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    themeController.addListener(_apply);
    V.setBrightness(_resolve());
    _chrome();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    themeController.removeListener(_apply);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() => _apply();

  void _chrome() {
    final dark = V.brightness == Brightness.dark;
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: const Color(0x00000000),
        statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        statusBarBrightness: dark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: V.bg,
        systemNavigationBarIconBrightness: dark
            ? Brightness.light
            : Brightness.dark,
      ),
    );
  }

  // Cambia la paleta y reconstruye todo el árbol sin perder estado (la
  // conexión BLE vive en un State).
  void _apply() {
    final next = _resolve();
    if (next == V.brightness && mounted) {
      setState(() {});
      return;
    }
    V.setBrightness(next);
    _chrome();
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) rebuildAll(context);
    });
  }

  @override
  Widget build(BuildContext context) =>
      AdaptiveApp(mode: themeController.value, home: const BootScreen());
}

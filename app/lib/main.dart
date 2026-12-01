import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/boot_screen.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Color(0x00000000),
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: Color(0xFF000000),
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const PixelBeltApp());
}

class PixelBeltApp extends StatelessWidget {
  const PixelBeltApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'PixelBelt',
    debugShowCheckedModeBanner: false,
    theme: vercelTheme(),
    home: const BootScreen(),
  );
}

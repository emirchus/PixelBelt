import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/home_screen.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
  runApp(const HebillaApp());
}

class HebillaApp extends StatelessWidget {
  const HebillaApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Hebilla',
    debugShowCheckedModeBanner: false,
    theme: vercelTheme(),
    home: const HomeScreen(),
  );
}

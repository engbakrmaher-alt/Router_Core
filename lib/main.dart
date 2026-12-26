import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'screens/login_screen.dart';
import 'storage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final storage = await AppStorage.open();
  runApp(RouterControlApp(storage: storage));
}

class AppColors {
  static const bg = Color(0xFF12151C);
  static const card = Color(0xFF1C212B);
  static const accent = Color(0xFF5FB8A6);
  static const danger = Color(0xFFE0566B);
  static const warning = Color(0xFFE9B25A);
  static const muted = Color(0xFF8A93A3);
}

class RouterControlApp extends StatelessWidget {
  final AppStorage storage;
  const RouterControlApp({super.key, required this.storage});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.accent,
      brightness: Brightness.dark,
    ).copyWith(surface: AppColors.bg, primary: AppColors.accent, error: AppColors.danger);

    return MaterialApp(
      title: 'راوتري',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: AppColors.bg,
        cardTheme: const CardThemeData(
          color: AppColors.card,
          elevation: 0,
          margin: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(20))),
        ),
        appBarTheme: const AppBarTheme(backgroundColor: AppColors.bg, centerTitle: false),
        inputDecorationTheme: const InputDecorationTheme(
          filled: true,
          fillColor: AppColors.card,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(16)),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      home: LoginScreen(storage: storage),
    );
  }
}

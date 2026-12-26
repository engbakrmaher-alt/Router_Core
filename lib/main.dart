import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'screens/login_screen.dart';
import 'storage.dart';
import 'ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: AppColors.bg,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  final storage = await AppStorage.open();
  runApp(RouterCoreApp(storage: storage));
}

class RouterCoreApp extends StatelessWidget {
  final AppStorage storage;
  const RouterCoreApp({super.key, required this.storage});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.gold,
      brightness: Brightness.dark,
    ).copyWith(
      surface: AppColors.bg,
      primary: AppColors.gold,
      onPrimary: AppColors.bg,
      secondary: AppColors.goldLight,
      error: AppColors.danger,
    );

    final base = ThemeData(useMaterial3: true, colorScheme: scheme, fontFamily: 'Tajawal');

    return MaterialApp(
      title: 'Router Core',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: base.copyWith(
        scaffoldBackgroundColor: AppColors.bg,
        textTheme: base.textTheme.apply(
          bodyColor: AppColors.text,
          displayColor: AppColors.text,
          fontFamily: 'Tajawal',
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: false,
          foregroundColor: AppColors.text,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: AppColors.card,
          labelStyle: const TextStyle(color: AppColors.muted),
          prefixIconColor: AppColors.gold,
          suffixIconColor: AppColors.muted,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide(color: AppColors.gold.withValues(alpha: 0.18)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: const BorderSide(color: AppColors.gold, width: 1.4),
          ),
        ),
        switchTheme: SwitchThemeData(
          thumbColor: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.selected) ? AppColors.bg : AppColors.muted),
          trackColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.selected) ? AppColors.gold : AppColors.card),
          trackOutlineColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.selected) ? AppColors.gold : AppColors.muted.withValues(alpha: 0.5)),
        ),
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: AppColors.cardHi,
          contentTextStyle: const TextStyle(color: AppColors.text, fontFamily: 'Tajawal'),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: AppColors.gold.withValues(alpha: 0.25)),
          ),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: AppColors.cardHi,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        ),
        tabBarTheme: const TabBarThemeData(
          labelColor: AppColors.bg,
          unselectedLabelColor: AppColors.muted,
          dividerColor: Colors.transparent,
          labelStyle: TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w800),
          unselectedLabelStyle: TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w500),
        ),
      ),
      home: LoginScreen(storage: storage),
    );
  }
}

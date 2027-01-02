import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'l10n.dart';
import 'platform_bits.dart';
import 'prefs.dart';
import 'screens/lock_screen.dart';
import 'screens/login_screen.dart';
import 'screens/wizard_screen.dart';
import 'storage.dart';
import 'ui.dart';

/// Kept for older code: same notifier as [Prefs.themeMode].
ValueNotifier<ThemeMode> get themeMode => Prefs.themeMode;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final storage = await AppStorage.open();
  Prefs.load(storage);
  applySecureScreen(Prefs.secureScreen);
  runApp(RouterCoreApp(storage: storage));
}

ThemeData buildTheme(Palette p, Brightness b, [String font = 'Tajawal']) {
  final scheme = ColorScheme.fromSeed(seedColor: p.primary, brightness: b).copyWith(
    surface: p.bg,
    primary: p.primary,
    onPrimary: Colors.white,
    secondary: p.accent,
    error: p.danger,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, fontFamily: 'Tajawal', brightness: b);
  return base.copyWith(
    visualDensity: Prefs.compact.value ? VisualDensity.compact : VisualDensity.standard,
    extensions: [p],
    scaffoldBackgroundColor: p.bg,
    textTheme: base.textTheme.apply(bodyColor: p.text, displayColor: p.text, fontFamily: 'Tajawal'),
    appBarTheme: AppBarTheme(
      backgroundColor: p.header,
      foregroundColor: p.onHeader,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      systemOverlayStyle: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.card,
      labelStyle: TextStyle(color: p.muted),
      prefixIconColor: p.primary,
      suffixIconColor: p.muted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: p.border)),
      focusedBorder:
          OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: p.primary, width: 1.5)),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.accent : p.muted.withValues(alpha: 0.35)),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: p.header,
      contentTextStyle: const TextStyle(color: Colors.white, fontFamily: 'Tajawal'),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.header,
        foregroundColor: Colors.white,
        textStyle: const TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w700),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: p.card,
      selectedColor: p.accentSoft,
      side: BorderSide(color: p.border),
      labelStyle: TextStyle(color: p.text, fontFamily: 'Tajawal'),
    ),
    dividerColor: p.border,
  );
}

class RouterCoreApp extends StatelessWidget {
  final AppStorage storage;
  const RouterCoreApp({super.key, required this.storage});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([Prefs.themeMode, Prefs.themeId, appLang, Prefs.reduceMotion, Prefs.compact]),
      builder: (context, _) {
        final spec = kThemes[Prefs.themeId.value] ?? kThemes['forest']!;
        return MaterialApp(
          title: 'Router Core',
          debugShowCheckedModeBanner: false,
          locale: Locale(appLang.value),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          themeMode: Prefs.themeMode.value,
          theme: buildTheme(spec.light, Brightness.light),
          darkTheme: buildTheme(spec.dark, Brightness.dark),
          themeAnimationDuration: Prefs.reduceMotion.value ? Duration.zero : const Duration(milliseconds: 200),
          builder: (context, child) => Prefs.reduceMotion.value
              ? MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!)
              : child!,
          home: LockGate(child: Prefs.onboarded ? LoginScreen(storage: storage) : SetupWizard(storage: storage)),
        );
      },
    );
  }
}

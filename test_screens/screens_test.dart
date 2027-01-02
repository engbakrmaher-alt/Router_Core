// Renders the main screens with demo data and saves PNG pictures under
// build/screens, so the look can be checked against the design. It never
// fails on looks; layout errors are printed.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:router_control/l10n.dart';
import 'package:router_control/main.dart';
import 'package:router_control/prefs.dart';
import 'package:router_control/router/demo_adapter.dart';
import 'package:router_control/router/safe_router.dart';
import 'package:router_control/screens/common.dart';
import 'package:router_control/screens/dashboard_screen.dart';
import 'package:router_control/screens/devices_screen.dart';
import 'package:router_control/screens/ribbon.dart';
import 'package:router_control/screens/security_screen.dart';
import 'package:router_control/screens/settings_screen.dart';
import 'package:router_control/screens/speed_test_screen.dart';
import 'package:router_control/state.dart';
import 'package:router_control/storage.dart';
import 'package:router_control/ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _fonts() async {
  final t = FontLoader('Tajawal')
    ..addFont(rootBundle.load('assets/fonts/Tajawal-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Tajawal-Bold.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Tajawal-ExtraBold.ttf'));
  await t.load();
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null) {
    final f = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (f.existsSync()) {
      final icons = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.view(f.readAsBytesSync().buffer)));
      await icons.load();
    }
  }
}

void main() {
  late AppState state;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({'appearance': '{"theme":"ribbon","design":"ribbon","onboarded":true}'});
    final storage = await AppStorage.open();
    Prefs.load(storage);
    appLang.value = 'ar';
    await _fonts();
    state = AppState(router: SafeRouter(DemoAdapter()), storage: storage, onSessionLost: (_) {}, onAlert: (_) {});
  });

  Future<void> shot(WidgetTester t, String name, Size size, Widget page) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(() => state.refresh());
    final key = GlobalKey();
    await t.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        theme: buildTheme(Palette.ribbon, Brightness.light),
        home: AppScope(state: state, child: page),
      ),
    ));
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    final err = t.takeException();
    if (err != null) debugPrint('LAYOUT PROBLEM in $name: $err');
    await t.runAsync(() async {
      final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await b.toImage();
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      File('build/screens/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  Widget shell(int tab, Widget body) => RibbonFrame(shell: true, selectedTab: tab, onTab: (_) {}, body: body);

  const pc = Size(1440, 1320), phone = Size(450, 2270), phoneShort = Size(450, 940);

  testWidgets('home computer', (t) async => shot(t, 'pc-01-home', pc, shell(0, DashboardScreen(onOpenTab: (_) {}))));
  testWidgets('home phone', (t) async => shot(t, 'mob-01-home', phone, shell(0, DashboardScreen(onOpenTab: (_) {}))));
  testWidgets('devices computer', (t) async => shot(t, 'pc-02-devices', const Size(1440, 1050), shell(1, DevicesScreen())));
  testWidgets('devices phone', (t) async => shot(t, 'mob-02-devices', phoneShort, shell(1, DevicesScreen())));
  testWidgets('security phone', (t) async => shot(t, 'mob-05-security', phone, shell(4, SecurityScreen())));
  testWidgets('menu phone', (t) async => shot(t, 'mob-31-menu', const Size(450, 2150), const AllSectionsScreen()));
  testWidgets('security computer', (t) async => shot(t, 'pc-05-security', const Size(1440, 1200), shell(4, SecurityScreen())));
  testWidgets('settings computer', (t) async => shot(t, 'pc-30-settings', const Size(1440, 1400), SettingsScreen()));
  testWidgets('speed computer', (t) async => shot(t, 'pc-11-speed', const Size(1440, 1050), SpeedTestScreen()));
}

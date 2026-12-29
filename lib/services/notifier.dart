import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../l10n.dart';

/// System notifications (phone notification bar / Windows action center).
/// They show while the app is running, also when it is in the background.
class Notifier {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static int _id = 0;

  static Future<void> init() async {
    if (_ready) return;
    try {
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      const windows = WindowsInitializationSettings(
        appName: 'Router Core',
        appUserModelId: 'com.bakr.routercore',
        guid: '6c1f3b5e-8d2a-4f7e-9b41-2e7a5c9d0f13',
      );
      await _plugin.initialize(InitializationSettings(android: android, windows: windows));
      if (Platform.isAndroid) {
        await _plugin
            .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
            ?.requestNotificationsPermission();
      }
      _ready = true;
    } catch (_) {
      // Notifications are optional; the in-app banner still works.
    }
  }

  static Future<void> show(String title, String body, {String channel = 'alerts'}) async {
    if (!_ready) return;
    try {
      await _plugin.show(
        _id++ % 1000,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            channel,
            channel == 'usage' ? tr('استهلاك الباقة') : tr('تنبيهات الشبكة'),
            importance: Importance.high,
            priority: Priority.high,
          ),
          windows: WindowsNotificationDetails(),
        ),
      );
    } catch (_) {}
  }
}

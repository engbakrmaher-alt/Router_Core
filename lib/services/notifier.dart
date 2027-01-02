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

  /// [cfg] comes from the notification settings:
  /// lockPreview (show text on the lock screen), critSound, vib_<channel>.
  static Future<void> show(String title, String body, {String channel = 'alerts', Map<String, dynamic> cfg = const {}}) async {
    if (!_ready) return;
    try {
      final vibrate = cfg['vib_$channel'] != false;
      final sound = channel != 'critical' || cfg['critSound'] != false;
      final id = '$channel${vibrate ? '' : '_nv'}${sound ? '' : '_ns'}';
      final name = switch (channel) {
        'usage' => tr('استهلاك الباقة'),
        'critical' => L('تنبيهات حرجة', 'Critical alerts'),
        _ => tr('تنبيهات الشبكة'),
      };
      final hide = cfg['lockPreview'] != true;
      await _plugin.show(
        _id++ % 1000,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            id,
            name,
            importance: channel == 'critical' ? Importance.max : Importance.high,
            priority: Priority.high,
            enableVibration: vibrate,
            playSound: sound,
            visibility: hide ? NotificationVisibility.private : NotificationVisibility.public,
          ),
          windows: WindowsNotificationDetails(),
        ),
      );
    } catch (_) {}
  }
}

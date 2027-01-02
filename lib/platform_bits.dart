import 'package:flutter/services.dart';

/// Android: hides the app preview in the recent-apps list and blocks
/// screenshots when on. Other platforms ignore it.
Future<void> applySecureScreen(bool on) async {
  try {
    await const MethodChannel('rc/widget').invokeMethod('secure', on);
  } catch (_) {}
}

/// When true the app makes no internet calls of its own (updates, speed
/// tests, Telegram, webhooks). Set from the privacy center.
class NetGate {
  static bool offline = false;
  static String get reason => 'Offline mode is on (Privacy center)';
}

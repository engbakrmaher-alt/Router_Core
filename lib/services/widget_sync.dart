import 'dart:io';

import 'package:flutter/services.dart';

import '../state.dart';
import '../storage.dart';
import '../ui.dart' show fmtBytes, fmtRate;
import '../l10n.dart';

/// Feeds the Android home-screen widget (speed, devices, usage).
class WidgetSync {
  static DateTime _last = DateTime(2000);
  static const _channel = MethodChannel('rc/widget');

  static Future<void> push({
    required AppStorage storage,
    required SpeedSample speed,
    required int devices,
    required bool healthy,
    required double used,
    required double quotaGb,
  }) async {
    if (!Platform.isAndroid) return;
    final now = DateTime.now();
    if (now.difference(_last).inSeconds < 30) return; // don't wake the launcher too often
    _last = now;
    try {
      await storage.setRaw('rc_status', healthy ? tr('الشبكة سليمة') : tr('محتاجة نظرة'));
      await storage.setRaw('rc_devices', trf('{0} جهاز متصل', [devices]));
      await storage.setRaw('rc_speed', '⬇ ${fmtRate(speed.down)}   ⬆ ${fmtRate(speed.up)}');
      await storage.setRaw(
          'rc_usage', quotaGb > 0 ? trf('الباقة: {0} من {1} ج.ب', [fmtBytes(used), quotaGb.toStringAsFixed(0)]) : trf('الباقة: {0}', [fmtBytes(used)]));
      final h = now.hour.toString().padLeft(2, '0');
      final m = now.minute.toString().padLeft(2, '0');
      await storage.setRaw('rc_time', trf('آخر تحديث {0}:{1}', [h, m]));
      await _channel.invokeMethod('update');
    } catch (_) {}
  }
}

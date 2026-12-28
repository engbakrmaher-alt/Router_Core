import 'dart:io';

import 'package:flutter/services.dart';

import '../state.dart';
import '../storage.dart';
import '../ui.dart' show fmtBytes, fmtRate;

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
      await storage.setRaw('rc_status', healthy ? 'الشبكة سليمة' : 'محتاجة نظرة');
      await storage.setRaw('rc_devices', '$devices جهاز متصل');
      await storage.setRaw('rc_speed', '⬇ ${fmtRate(speed.down)}   ⬆ ${fmtRate(speed.up)}');
      await storage.setRaw(
          'rc_usage', quotaGb > 0 ? 'الباقة: ${fmtBytes(used)} من ${quotaGb.toStringAsFixed(0)} ج.ب' : 'الباقة: ${fmtBytes(used)}');
      final h = now.hour.toString().padLeft(2, '0');
      final m = now.minute.toString().padLeft(2, '0');
      await storage.setRaw('rc_time', 'آخر تحديث $h:$m');
      await _channel.invokeMethod('update');
    } catch (_) {}
  }
}

import 'dart:io';

import 'package:home_widget/home_widget.dart';

import '../state.dart';
import '../ui.dart' show fmtBytes, fmtRate;

/// Feeds the Android home-screen widget (speed, devices, usage).
class WidgetSync {
  static DateTime _last = DateTime(2000);

  static Future<void> push({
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
      await HomeWidget.saveWidgetData<String>('rc_status', healthy ? 'الشبكة سليمة' : 'محتاجة نظرة');
      await HomeWidget.saveWidgetData<String>('rc_devices', '$devices جهاز متصل');
      await HomeWidget.saveWidgetData<String>('rc_speed', '⬇ ${fmtRate(speed.down)}   ⬆ ${fmtRate(speed.up)}');
      await HomeWidget.saveWidgetData<String>(
          'rc_usage', quotaGb > 0 ? 'الباقة: ${fmtBytes(used)} من ${quotaGb.toStringAsFixed(0)} ج.ب' : 'الباقة: ${fmtBytes(used)}');
      final h = now.hour.toString().padLeft(2, '0');
      final m = now.minute.toString().padLeft(2, '0');
      await HomeWidget.saveWidgetData<String>('rc_time', 'آخر تحديث $h:$m');
      await HomeWidget.updateWidget(androidName: 'RouterWidgetProvider');
    } catch (_) {}
  }
}

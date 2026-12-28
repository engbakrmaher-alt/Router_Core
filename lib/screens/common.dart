import 'package:flutter/material.dart';

import '../router/router_adapter.dart';
import '../state.dart';
import '../ui.dart';

/// Gives every screen under the shell access to [AppState] and rebuilds
/// them when it changes.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
  static AppState read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

/// Picks an icon from the device's hostname.
IconData deviceIcon(String hostname, String iface) {
  final h = hostname.toLowerCase();
  if (h.contains('iphone') || h.contains('android') || h.contains('galaxy') || h.contains('redmi') ||
      h.contains('oppo') || h.contains('vivo') || h.contains('realme') || h.contains('phone') ||
      h.contains('huawei') || h.contains('honor') || h.contains('infinix') || h.contains('pixel') ||
      RegExp(r'^sm-|^cph|^rmx|^m\d{4}').hasMatch(h)) {
    return Icons.smartphone_rounded;
  }
  if (h.contains('ipad') || h.contains('tab')) return Icons.tablet_mac_rounded;
  if (h.contains('tv') || h.contains('chromecast') || h.contains('roku') || h.contains('shield')) return Icons.tv_rounded;
  if (h.contains('watch')) return Icons.watch_rounded;
  if (h.contains('print') || h.contains('hp') || h.contains('epson') || h.contains('canon')) return Icons.print_rounded;
  if (h.contains('cam') || h.contains('ipc')) return Icons.videocam_rounded;
  if (h.contains('playstation') || h.contains('ps4') || h.contains('ps5') || h.contains('xbox')) {
    return Icons.sports_esports_rounded;
  }
  if (h.contains('desktop') || h.contains('pc') || h.contains('laptop') || h.contains('macbook') ||
      h.contains('-win') || iface == 'lan') {
    return Icons.laptop_mac_rounded;
  }
  return Icons.devices_other_rounded;
}

String fmtDuration(Duration d) {
  if (d.inMinutes < 60) return '${d.inMinutes} دقيقة';
  final h = d.inHours;
  return h == 1 ? 'ساعة' : (h == 2 ? 'ساعتين' : '$h ساعات');
}

String fmtClock(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final m = t.minute.toString().padLeft(2, '0');
  return '$h:$m ${t.hour < 12 ? 'ص' : 'م'}';
}

String fmtMinutes(int minutes) => fmtClock(DateTime(2000, 1, 1, minutes ~/ 60, minutes % 60));

String fmtAgo(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'دلوقتي';
  if (d.inMinutes < 60) return 'من ${d.inMinutes} د';
  if (d.inHours < 24) return 'من ${d.inHours} س';
  return '${t.day}/${t.month} ${fmtClock(t)}';
}

const kDayNames = {1: 'اتنين', 2: 'تلات', 3: 'أربع', 4: 'خميس', 5: 'جمعة', 6: 'سبت', 7: 'حد'};

String fmtDays(List<int> days) {
  final s = days.toSet();
  if (s.length == 7) return 'كل يوم';
  if (s.containsAll([7, 1, 2, 3, 4]) && s.length == 5) return 'أيام الدراسة (حد - خميس)';
  if (s.containsAll([5, 6]) && s.length == 2) return 'الويك إند';
  final order = [6, 7, 1, 2, 3, 4, 5];
  return [for (final d in order) if (s.contains(d)) kDayNames[d]].join('، ');
}

Future<bool?> confirmDialog(BuildContext context, String title, String body, {String ok = 'أيوه', bool danger = false}) {
  final p = context.pal;
  return showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      content: Text(body, style: const TextStyle(height: 1.55)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('لأ')),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: p.danger) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(ok),
        ),
      ],
    ),
  );
}

void snack(BuildContext context, String msg, {bool error = false}) {
  final m = ScaffoldMessenger.maybeOf(context);
  m?.hideCurrentSnackBar();
  m?.showSnackBar(SnackBar(content: Text(msg), backgroundColor: error ? context.pal.danger : null));
}

/// Blocks or unblocks with the safety checks and messages every screen uses.
Future<void> toggleDevice(BuildContext context, AppState s, String mac, bool block, {Duration? pauseFor}) async {
  final d = s.devices.where((x) => x.mac == mac).firstOrNull;
  if (block && d != null && s.isMine(d)) {
    final ok = await confirmDialog(
      context,
      'ده جهازك',
      'لو قطعت النت عن الجهاز ده، التطبيق مش هيقدر يوصل للراوتر تاني غير من جهاز تاني. متأكد؟',
      danger: true,
    );
    if (ok != true) return;
  }
  try {
    await s.setBlocked(mac, block, pauseFor: pauseFor);
    if (context.mounted) {
      snack(context, block ? (pauseFor != null ? 'النت موقوف لمدة ${fmtDuration(pauseFor)}' : 'تم قطع النت') : 'النت رجع');
    }
  } on RouterException catch (e) {
    if (context.mounted) snack(context, e.message, error: true);
  } catch (e) {
    if (context.mounted) snack(context, 'حصل خطأ: $e', error: true);
  }
}

/// The green top area with rounded content sheet under it, used by tab pages.
class TabPage extends StatelessWidget {
  final String title;
  final List<Widget> actions;
  final List<Widget> children;
  final Future<void> Function()? onRefresh;
  final Widget? header; // extra content inside the green area

  const TabPage({
    super.key,
    required this.title,
    this.actions = const [],
    required this.children,
    this.onRefresh,
    this.header,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final list = ListView(
      padding: const EdgeInsets.only(bottom: 30),
      physics: const AlwaysScrollableScrollPhysics(),
      children: children,
    );
    return Scaffold(
      backgroundColor: p.header,
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(mainAxisSize: MainAxisSize.min, children: [
          const RouterCoreLogo(size: 30),
          const SizedBox(width: 8),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
        ]),
        actions: actions,
      ),
      body: Column(children: [
        if (header != null) header!,
        Expanded(
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
            child: Container(
              color: p.bg,
              child: onRefresh == null
                  ? list
                  : RefreshIndicator(color: p.primary, onRefresh: onRefresh!, child: list),
            ),
          ),
        ),
      ]),
    );
  }
}

import 'package:flutter/material.dart';

import '../router/router_adapter.dart';
import '../state.dart';
import '../l10n.dart';
import '../prefs.dart';
import '../services/oui.dart';
import '../ui.dart';
import 'destinations.dart';

/// Gives every screen under the shell access to [AppState] and rebuilds
/// them when it changes.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
  static AppState read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

/// Icons the user can pick for a device.
const kDeviceIcons = [
  Icons.smartphone_rounded, Icons.tablet_mac_rounded, Icons.laptop_mac_rounded, Icons.desktop_windows_rounded,
  Icons.tv_rounded, Icons.sports_esports_rounded, Icons.watch_rounded, Icons.print_rounded, Icons.videocam_rounded,
  Icons.speaker_rounded, Icons.lightbulb_rounded, Icons.router_rounded, Icons.child_care_rounded, Icons.work_rounded,
  Icons.home_rounded, Icons.devices_other_rounded,
];

/// Device icon: the user's choice first, then the name, then the maker.
IconData iconFor(AppState s, String mac, [String? hostname, String iface = '']) {
  final c = s.customIcons[mac];
  if (c != null && c >= 0 && c < kDeviceIcons.length) return kDeviceIcons[c];
  final host = hostname ?? s.devices.where((d) => d.mac == mac).map((d) => d.hostname).firstOrNull ?? '';
  final byName = deviceIcon(host, iface);
  if (byName != Icons.devices_other_rounded) return byName;
  final v = (Oui.vendor(mac) ?? '').toLowerCase();
  if (Oui.isRandom(mac)) return Icons.smartphone_rounded;
  if (['apple', 'samsung', 'xiaomi', 'huawei', 'oppo', 'oneplus', 'vivo', 'transsion'].contains(v)) return Icons.smartphone_rounded;
  if (['intel', 'realtek', 'lenovo', 'hp', 'dell', 'asus', 'gigabyte'].contains(v)) return Icons.laptop_mac_rounded;
  if (v.contains('tv') || ['vestel', 'lg', 'sony', 'amazon', 'google', 'apple tv'].contains(v)) return Icons.tv_rounded;
  if (['espressif', 'tuya', 'philips hue'].contains(v)) return Icons.lightbulb_rounded;
  if (['nintendo', 'microsoft'].contains(v)) return Icons.sports_esports_rounded;
  if (['tp-link', 'd-link', 'tenda', 'zlt', 'routerboard'].contains(v)) return Icons.router_rounded;
  return byName;
}

/// "Phone • Samsung" style type line.
String kindLabel(IconData i) {
  final m = <IconData, String>{
    Icons.smartphone_rounded: L('موبايل', 'Phone'),
    Icons.tablet_mac_rounded: L('تابلت', 'Tablet'),
    Icons.laptop_mac_rounded: L('كمبيوتر', 'Computer'),
    Icons.desktop_windows_rounded: L('كمبيوتر', 'Computer'),
    Icons.tv_rounded: L('تلفزيون', 'TV'),
    Icons.sports_esports_rounded: L('جهاز ألعاب', 'Game console'),
    Icons.watch_rounded: L('ساعة', 'Watch'),
    Icons.print_rounded: L('طابعة', 'Printer'),
    Icons.videocam_rounded: L('كاميرا', 'Camera'),
    Icons.lightbulb_rounded: L('جهاز ذكي', 'Smart device'),
    Icons.router_rounded: L('راوتر أو مقوي', 'Router/extender'),
  };
  return m[i] ?? L('جهاز', 'Device');
}

/// Hides most of an address when privacy mode is on.
String shownMac(String mac) => Prefs.privacy.value ? '${mac.substring(0, 8)}:••:••:••' : mac;
String shownIp(String ip) {
  if (!Prefs.privacy.value) return ip;
  final p = ip.split('.');
  return p.length == 4 ? '${p[0]}.${p[1]}.•.${p[3]}' : '•••';
}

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
  if (d.inMinutes < 60) return trf('{0} دقيقة', [d.inMinutes]);
  final h = d.inHours;
  return h == 1 ? tr('ساعة') : (h == 2 ? tr('ساعتين') : trf('{0} ساعات', [h]));
}

String fmtClock(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final m = t.minute.toString().padLeft(2, '0');
  return digits('$h:$m ${t.hour < 12 ? tr('ص') : tr('م')}');
}

String fmtMinutes(int minutes) => fmtClock(DateTime(2000, 1, 1, minutes ~/ 60, minutes % 60));

String fmtAgo(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return tr('دلوقتي');
  if (d.inMinutes < 60) return trf('من {0} د', [d.inMinutes]);
  if (d.inHours < 24) return trf('من {0} س', [d.inHours]);
  return '${t.day}/${t.month} ${fmtClock(t)}';
}

Map<int, String> get kDayNames => {1: tr('اتنين'), 2: tr('تلات'), 3: tr('أربع'), 4: tr('خميس'), 5: tr('جمعة'), 6: tr('سبت'), 7: tr('حد')};

String fmtDays(List<int> days) {
  final s = days.toSet();
  if (s.length == 7) return tr('كل يوم');
  if (s.containsAll([7, 1, 2, 3, 4]) && s.length == 5) return tr('أيام الدراسة (حد - خميس)');
  if (s.containsAll([5, 6]) && s.length == 2) return tr('الويك إند');
  final order = [6, 7, 1, 2, 3, 4, 5];
  return [for (final d in order) if (s.contains(d)) kDayNames[d]].join(tr('، '));
}

Future<bool?> confirmDialog(BuildContext context, String title, String body, {String? ok, bool danger = false}) {
  ok ??= tr('أيوه');
  final p = context.pal;
  return showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title, style: TextStyle(fontWeight: FontWeight.w800)),
      content: Text(body, style: TextStyle(height: 1.55)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('لأ'))),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: p.danger) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(ok!),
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
      tr('ده جهازك'),
      tr('لو قطعت النت عن الجهاز ده، التطبيق مش هيقدر يوصل للراوتر تاني غير من جهاز تاني. متأكد؟'),
      danger: true,
    );
    if (ok != true) return;
  }
  try {
    await s.setBlocked(mac, block, pauseFor: pauseFor);
    if (context.mounted) {
      snack(context, block ? (pauseFor != null ? trf('النت موقوف لمدة {0}', [fmtDuration(pauseFor)]) : tr('تم قطع النت')) : tr('النت رجع'));
    }
  } on RouterException catch (e) {
    if (context.mounted) snack(context, e.message, error: true);
  } catch (e) {
    if (context.mounted) snack(context, trf('حصل خطأ: {0}', [e]), error: true);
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
      padding: EdgeInsets.only(bottom: 30),
      physics: AlwaysScrollableScrollPhysics(),
      children: children,
    );
    return Scaffold(
      backgroundColor: p.header,
      appBar: AppBar(
        titleSpacing: ShellNav.wide ? 20 : 4,
        leading: ShellNav.wide
            ? null
            : IconButton(tooltip: L('القائمة', 'Menu'), icon: Icon(Icons.menu_rounded), onPressed: () => ShellNav.openMenu?.call()),
        automaticallyImplyLeading: false,
        title: Row(mainAxisSize: MainAxisSize.min, children: [
          if (!ShellNav.wide) ...[RouterCoreLogo(size: 30), SizedBox(width: 8)],
          Text(title, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
        ]),
        actions: actions,
      ),
      body: Column(children: [
        if (header != null) header!,
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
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

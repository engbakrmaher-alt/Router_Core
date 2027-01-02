import 'package:flutter/material.dart';

import '../extras.dart';
import '../l10n.dart';
import '../prefs.dart';
import '../state.dart';
import '../ui.dart';
import 'common.dart';

/// Change window and emergency changes, experimental features, display
/// density, alert sound and vibration, and integration switches.
class AdvancedControlScreen extends StatefulWidget {
  const AdvancedControlScreen({super.key});
  @override
  State<AdvancedControlScreen> createState() => _AdvancedControlScreenState();
}

class _AdvancedControlScreenState extends State<AdvancedControlScreen> {
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final w = Extras.changeWindow(s);
    final from = (w['from'] as num?)?.toInt() ?? 0, to = (w['to'] as num?)?.toInt() ?? 6 * 60;
    final days = [for (final d in (w['days'] as List? ?? const [1, 2, 3, 4, 5, 6, 7])) (d as num).toInt()];
    final emergencyUntil = (w['emergencyUntil'] as num?)?.toInt() ?? 0;
    final emergency = emergencyUntil > DateTime.now().millisecondsSinceEpoch;
    final n = s.storage.readObject('notifCfg');
    final integ = s.storage.readObject('integrations');

    Future<void> saveW(Map<String, dynamic> v) async {
      await Extras.setChangeWindow(s, v);
      setState(() {});
    }

    Widget sw(String t, String sub, bool v, ValueChanged<bool> on) => SwitchListTile(
          value: v,
          title: Text(t, style: TextStyle(fontWeight: FontWeight.w700, color: p.text)),
          subtitle: sub.isEmpty ? null : Text(sub, style: TextStyle(color: p.muted, fontSize: 12.5)),
          onChanged: on,
        );

    return SubPage(
      title: L('التحكم المتقدم', 'Advanced control'),
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        SectionTitle(L('فترة التغييرات المسموحة', 'Change window')),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            sw(L('اسمح بتغيير إعدادات الراوتر في فترة محددة بس', 'Allow router setting changes only in a window'),
                L('الواي فاي وDHCP والمواقع والريستارت. قطع الأجهزة والمواعيد مش بيتأثروا.', 'Wi-Fi, DHCP, sites and restarts. Blocking and schedules are not affected.'), w['on'] == true, (v) => saveW({...w, 'on': v})),
            if (w['on'] == true) ...[
              ListTile(
                title: Text(L('من', 'From')),
                trailing: Text(fmtMinutes(from), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                onTap: () async {
                  final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: from ~/ 60, minute: from % 60));
                  if (t != null) await saveW({...w, 'from': t.hour * 60 + t.minute});
                },
              ),
              ListTile(
                title: Text(L('لحد', 'To')),
                trailing: Text(fmtMinutes(to), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                onTap: () async {
                  final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: to ~/ 60, minute: to % 60));
                  if (t != null) await saveW({...w, 'to': t.hour * 60 + t.minute});
                },
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Wrap(spacing: 4, children: [
                  for (final d in [6, 7, 1, 2, 3, 4, 5])
                    FilterChip(
                      label: Text(kDayNames[d] ?? ''),
                      selected: days.contains(d),
                      onSelected: (v) => saveW({...w, 'days': v ? [...days, d] : (days.toList()..remove(d))}),
                    ),
                ]),
              ),
              ListTile(
                leading: Icon(Icons.warning_amber_rounded, color: emergency ? p.warning : p.muted),
                title: Text(emergency ? L('تغيير طارئ مفتوح لحد ${fmtClock(DateTime.fromMillisecondsSinceEpoch(emergencyUntil))}', 'Emergency change open until ${fmtClock(DateTime.fromMillisecondsSinceEpoch(emergencyUntil))}') : L('تغيير طارئ', 'Emergency change')),
                subtitle: Text(L('يفتح ساعة واحدة، وبيتسجل مع السبب عشان تراجعه بعدين.', 'Opens for one hour and is logged with the reason for later review.')),
                onTap: emergency
                    ? null
                    : () async {
                        final ctl = TextEditingController();
                        final why = await showDialog<String>(
                          context: context,
                          builder: (c) => AlertDialog(
                            title: Text(L('سبب التغيير الطارئ', 'Reason for the emergency change')),
                            content: TextField(controller: ctl, autofocus: true),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(c), child: Text(L('إلغاء', 'Cancel'))),
                              FilledButton(onPressed: () => Navigator.pop(c, ctl.text.trim()), child: Text(L('افتح', 'Open'))),
                            ],
                          ),
                        );
                        if (why == null || why.isEmpty) return;
                        await Extras.emergency(s, why);
                        setState(() {});
                      },
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(Extras.changeBlocked(s) == null ? L('✓ التغيير مسموح دلوقتي', '✓ Changes allowed now') : L('✗ التغيير مقفول دلوقتي', '✗ Changes blocked now'),
                    style: TextStyle(color: Extras.changeBlocked(s) == null ? p.primary : p.warning, fontWeight: FontWeight.w700)),
              ),
            ],
          ]),
        ),
        SectionTitle(L('الميزات التجريبية', 'Experimental features')),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (final f in Extras.kFlags.entries)
              sw(L(f.value.$1, f.value.$2), L('تجريبية: لو عملت مشكلة اقفلها من هنا من غير ما تمسح التطبيق', 'Experimental: if it causes trouble, turn it off here without removing the app'),
                  Extras.flag(s, f.key), (v) async {
                await Extras.setFlag(s, f.key, v);
                setState(() {});
              }),
          ]),
        ),
        SectionTitle(L('الشكل', 'Display')),
        AppCard(
          padding: EdgeInsets.zero,
          child: sw(L('عرض مضغوط', 'Compact view'), L('عناصر أصغر وجداول أكثف، مع مساحة لمس كفاية.', 'Smaller items and denser tables, still easy to tap.'), Prefs.compact.value, (v) async {
            Prefs.compact.value = v;
            await Prefs.save();
            setState(() {});
          }),
        ),
        SectionTitle(L('صوت واهتزاز التنبيهات', 'Alert sound and vibration')),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            sw(L('صوت للتنبيهات الحرجة', 'Sound for critical alerts'), L('انقطاع النت وتنبيهات الأمان. حتى في ساعات الهدوء.', 'Internet outages and security alerts, even in quiet hours.'), n['critSound'] != false, (v) async {
              await s.storage.writeObject('notifCfg', {...n, 'critSound': v});
              setState(() {});
            }),
            for (final c in [('critical', L('الحرجة', 'Critical')), ('alerts', L('الشبكة', 'Network')), ('usage', L('الاستهلاك', 'Usage'))])
              sw(L('اهتزاز: ${c.$2}', 'Vibrate: ${c.$2}'), '', n['vib_${c.$1}'] != false, (v) async {
                await s.storage.writeObject('notifCfg', {...n, 'vib_${c.$1}': v});
                setState(() {});
              }),
          ]),
        ),
        SectionTitle(L('الربط الخارجي', 'Integrations')),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            sw(L('وقّف كل الربط مؤقتاً', 'Pause all integrations'), L('الـ Webhooks بتقف من مكان واحد.', 'Webhooks stop from one place.'), s.api.paused, (v) async {
              await s.api.setPaused(v);
              setState(() {});
            }),
            sw(L('الواجهة المحلية للجهاز ده بس', 'Local API for this device only'),
                L('بتسمع على 127.0.0.1 بدل الشبكة كلها. شغّلها تاني عشان التغيير يتطبق.', 'Listens on 127.0.0.1 instead of the whole network. Restart it to apply.'), integ['localOnly'] == true, (v) async {
              await s.storage.writeObject('integrations', {...integ, 'localOnly': v});
              if (s.api.running) {
                await s.api.stop();
                await s.api.start();
              }
              setState(() {});
            }),
            if (s.api.running)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(L('لوحة للمتصفح على الشبكة: /dashboard?token=مفتاحك', 'Browser page on the network: /dashboard?token=your-key'), style: TextStyle(color: p.muted, fontSize: 12)),
              ),
          ]),
        ),
      ]),
    );
  }
}

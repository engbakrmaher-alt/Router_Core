import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../extras.dart';
import '../l10n.dart';
import '../platform_bits.dart';
import '../prefs.dart';
import '../state.dart';
import '../ui.dart';
import 'common.dart';

/// What the app keeps, what it sends, and the switches for all of it.
class PrivacyCenterScreen extends StatefulWidget {
  const PrivacyCenterScreen({super.key});
  @override
  State<PrivacyCenterScreen> createState() => _PrivacyCenterScreenState();
}

const _kept = {
  'history': ('عشان الرسومات والإحصائيات والتوقعات', 'For charts, statistics and forecasts'),
  'events': ('عشان تشوف اللي حصل وتتابعه', 'So you can review what happened'),
  'snapshots': ('عشان ترجع إعدادات الراوتر لو تغيير بوّظ حاجة (آخر 10 بس)', 'To undo a bad router change (last 10 only)'),
  'speedTests': ('عشان تقارن بسرعة العقد', 'To compare with your contracted speed'),
  'ipHist': ('عشان تعرف لو جهاز غيّر عنوانه', 'To see when a device changed its address'),
  'wanLog': ('عشان تعرف لو الشركة غيّرت عنوانك', 'To see when the provider changed your address'),
};

class _PrivacyCenterScreenState extends State<PrivacyCenterScreen> {
  Future<void> _clear(AppState s, String key, String name) async {
    final n = s.storage.readList(key).length;
    final ok = await confirmDialog(
        context,
        L('امسح $name؟', 'Clear $name?'),
        L('هيتمسح ${n > 0 ? '$n سجل' : 'كل المحفوظ'} في "$name" من الجهاز ده بس. ملاحظاتك على الأجهزة والأيام مش هتتمسح.',
            'This removes ${n > 0 ? '$n records' : 'everything saved'} in "$name" from this device only. Your device and day notes stay.'),
        danger: true,
        ok: L('امسح', 'Clear'));
    if (ok != true) return;
    if (key == 'history') {
      await s.history.clear();
    } else {
      await s.storage.writeList(key, []);
      await s.storage.writeObject(key, {});
    }
    if (key == 'events') await s.clearEvents();
    setState(() {});
    if (mounted) snack(context, L('اتمسح', 'Cleared'));
  }

  Future<void> _exportMine(AppState s) async {
    final st = s.storage;
    final data = {
      'app': 'Router Core',
      'kind': 'personal-data',
      'saved': DateTime.now().toIso8601String(),
      'deviceNames': s.aliases,
      'deviceNotes': st.readObject('devNotes'),
      'deviceTags': st.readObject('devTags'),
      'profiles': st.readList('profiles'),
      'equipment': s.equipment.all,
      'tickets': s.tickets.all,
      'contacts': s.contacts.all,
      'payments': [for (final x in s.payments.all) {...x}..remove('receipt')],
      'sites': st.readObject('siteMeta'),
      'chartNotes': st.readObject('chartNotes'),
      'handover': st.readList('handover'),
    };
    final bytes = Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent('  ').convert(data)));
    final path = await FilePicker.platform.saveFile(fileName: 'RouterCore-my-data.json', bytes: bytes);
    if (path != null && !Platform.isAndroid && !Platform.isIOS) await File(path).writeAsBytes(bytes);
    if (path != null && mounted) snack(context, L('اتحفظت', 'Saved'));
  }

  Future<void> _resetUi() async {
    final ok = await confirmDialog(context, L('رجّع شكل التطبيق للأصل؟', 'Reset the look?'),
        L('الثيم واللغة وترتيب الرئيسية والكثافة هيرجعوا زي الأول. بيانات الشبكة والأجهزة والقواعد مش هتتلمس.', 'Theme, language, home layout and density go back to defaults. Network data, devices and rules are untouched.'));
    if (ok != true) return;
    Prefs.themeMode.value = ThemeMode.light;
    Prefs.themeId.value = 'forest';
    Prefs.highContrast.value = false;
    Prefs.reduceMotion.value = false;
    Prefs.compact.value = false;
    Prefs.railExpanded.value = true;
    await Prefs.save();
    if (!mounted) return;
    final s = AppScope.read(context);
    await s.storage.writeObject('home', {});
    if (mounted) snack(context, L('رجع للأصل', 'Reset done'));
  }

  String _policyText(AppState s) {
    final b = StringBuffer('Router Core — ${L('سياسة البيانات', 'Data policy')}\n\n');
    b.writeln(L('مكان الحفظ: الجهاز ده بس. مفيش حساب ولا سيرفر.', 'Stored on this device only. No account, no server.'));
    b.writeln(L('مدة الاحتفاظ: ${Prefs.retentionDays} يوم للجلسات والتنبيهات.', 'Retention: ${Prefs.retentionDays} days for sessions and alerts.'));
    for (final e in _kept.entries) {
      b.writeln('• ${Extras.kCategories[e.key]?.$1 ?? e.key}: ${L(e.value.$1, e.value.$2)}');
    }
    b.writeln(L('\nمش بنجمع: المواقع اللي بتفتحها، محتوى رسايلك، أماكنك، أو أي حاجة ترجع لشخص.', '\nNot collected: sites you visit, message contents, locations, or anything identifying a person.'));
    b.writeln(L('الباسوردات في مخزن الجهاز المشفّر، ومش بتدخل النسخ الاحتياطية ولا التقارير.', 'Passwords live in the device\'s encrypted store and never enter backups or reports.'));
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final notif = s.storage.readObject('notifCfg');
    final c = Extras.collect(s);
    final paused = Extras.collectionPaused(s);
    final sizes = [for (final k in Extras.kCategories.keys) (k, Extras.sizeOf(s, k))]..sort((a, b) => b.$2.compareTo(a.$2));
    final used = {for (final l in s.api.log) '${l['who']}'};
    final unused = [for (final t in s.api.tokens) if (!used.contains('${t['name']}')) t];
    final refused = Extras.refused(s);
    final actions = Extras.actions(s);

    Widget sw(String t, String sub, bool v, ValueChanged<bool> on) => SwitchListTile(
          value: v,
          title: Text(t, style: TextStyle(fontWeight: FontWeight.w700, color: p.text)),
          subtitle: Text(sub, style: TextStyle(color: p.muted, fontSize: 12.5)),
          onChanged: on,
        );

    return SubPage(
      title: L('الخصوصية والبيانات', 'Privacy & data'),
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        SectionTitle(L('الاتصال بالخدمات الخارجية', 'Outside connections')),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            sw(L('وضع بدون خدمات خارجية', 'No outside services'),
                L('يوقف التحديثات واختبارات السرعة وتليجرام والـ Webhooks. التحكم في الراوتر بيفضل شغال.', 'Stops updates, speed tests, Telegram and webhooks. Router control keeps working.'),
                Extras.offline(s), (v) async {
              await Extras.setOffline(s, v);
              setState(() {});
            }),
          ]),
        ),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(L('الاتصالات اللي التطبيق ممكن يعملها:', 'Connections the app may make:'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
            const SizedBox(height: 6),
            for (final x in [
              ('${s.router.host}', L('الراوتر نفسه: قراءة الحالة والتحكم', 'The router itself: status and control')),
              ('api.github.com', L('التحقق من التحديثات (لما تضغط أو مرة في اليوم)', 'Update checks (when you tap, or once a day)')),
              ('speed.cloudflare.com', L('اختبار السرعة لما تبدأه', 'Speed test when you start it')),
              ('1.1.1.1 / 8.8.8.8', L('فحص النت شغال ولا لأ، ومعمل الاستجابة', 'Internet check and the latency lab')),
              ('api.telegram.org', L('لو فعّلت التحكم من بره البيت', 'Only if you turn on remote control')),
              (L('روابط Webhook بتاعتك', 'Your webhook URLs'), L('لو أضفتها في الربط', 'Only if you add them')),
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 2, child: Text(x.$1, textDirection: TextDirection.ltr, style: TextStyle(fontWeight: FontWeight.w700, color: p.text, fontSize: 12.5))),
                  Expanded(flex: 3, child: Text(x.$2, style: TextStyle(color: p.muted, fontSize: 12.5))),
                ]),
              ),
          ]),
        ),
        SectionTitle(L('الشاشة والتنبيهات', 'Screen and notifications')),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            sw(L('اعرض نص التنبيه على شاشة القفل', 'Show alert text on the lock screen'),
                L('مقفولة من الأول: بيظهر "في تنبيه" بس لحد ما تفتح الموبايل.', 'Off by default: only "new alert" shows until you unlock.'),
                notif['lockPreview'] == true, (v) async {
              await s.storage.writeObject('notifCfg', {...notif, 'lockPreview': v});
              setState(() {});
            }),
            if (Platform.isAndroid)
              sw(L('اخفي التطبيق في قائمة التطبيقات الأخيرة', 'Hide the app in recent apps'),
                  L('ومنع لقطات الشاشة جوه التطبيق.', 'Also blocks screenshots inside the app.'), Prefs.secureScreen, (v) async {
                Prefs.secureScreen = v;
                await Prefs.save();
                await applySecureScreen(v);
                setState(() {});
              }),
          ]),
        ),
        SectionTitle(L('جمع البيانات', 'Data collection')),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            ListTile(
              leading: Icon(paused ? Icons.pause_circle_rounded : Icons.play_circle_rounded, color: paused ? p.warning : p.primary),
              title: Text(paused ? L('التسجيل واقف', 'Recording is paused') : L('التسجيل شغال', 'Recording is on'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
              subtitle: Text(
                  paused
                      ? (c['pausedUntil'] != null
                          ? L('لحد ${fmtClock(DateTime.fromMillisecondsSinceEpoch((c['pausedUntil'] as num).toInt()))}', 'Until ${fmtClock(DateTime.fromMillisecondsSinceEpoch((c['pausedUntil'] as num).toInt()))}')
                          : L('لحد ما ترجّعه', 'Until you resume'))
                      : L('الجلسات والإشارة بتتسجل. الاستهلاك بيتحسب دايماً عشان الباقة.', 'Sessions and signal are recorded. Usage is always counted for the plan.'),
                  style: TextStyle(color: p.muted, fontSize: 12.5)),
              trailing: PopupMenuButton<int>(
                icon: const Icon(Icons.more_vert),
                onSelected: (h) async {
                  if (h == 0) {
                    await s.storage.writeObject('collect', {...c, 'paused': false, 'pausedUntil': null});
                  } else {
                    await s.storage.writeObject('collect', {
                      ...c,
                      'paused': true,
                      'pausedUntil': h < 0 ? null : DateTime.now().add(Duration(hours: h)).millisecondsSinceEpoch,
                    });
                  }
                  setState(() {});
                },
                itemBuilder: (_) => [
                  if (paused) PopupMenuItem(value: 0, child: Text(L('رجّع التسجيل', 'Resume'))),
                  PopupMenuItem(value: 1, child: Text(L('وقّف ساعة', 'Pause 1 hour'))),
                  PopupMenuItem(value: 24, child: Text(L('وقّف يوم', 'Pause 1 day'))),
                  PopupMenuItem(value: -1, child: Text(L('وقّف لحد ما أرجّعه', 'Pause until I resume'))),
                ],
              ),
            ),
            sw(L('سجّل الإشارة', 'Record signal history'), L('قوة وجودة إشارة الشريحة كل فترة.', 'SIM signal power and quality over time.'), Extras.collectSignal(s), (v) async {
              await s.storage.writeObject('collect', {...c, 'signal': v});
              setState(() {});
            }),
          ]),
        ),
        SectionTitle(L('المساحة المستخدمة', 'Storage used')),
        AppCard(
          child: Column(children: [
            for (final x in sizes)
              if (x.$2 > 2)
                Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(L(Extras.kCategories[x.$1]!.$1, Extras.kCategories[x.$1]!.$2), style: TextStyle(color: p.text, fontWeight: FontWeight.w700)),
                      if (_kept[x.$1] != null) Text(L(_kept[x.$1]!.$1, _kept[x.$1]!.$2), style: TextStyle(color: p.muted, fontSize: 11.5)),
                    ]),
                  ),
                  Text(fmtBytes(x.$2.toDouble()), style: TextStyle(color: x.$2 > 200000 ? p.warning : p.muted, fontSize: 12.5)),
                  IconButton(tooltip: L('امسح', 'Clear'), onPressed: () => _clear(s, x.$1, L(Extras.kCategories[x.$1]!.$1, Extras.kCategories[x.$1]!.$2)), icon: Icon(Icons.cleaning_services_outlined, color: p.muted, size: 20)),
                ]),
            Text(L('الأكبر فوق. مدة الاحتفاظ العامة ${Prefs.retentionDays} يوم (من الإعدادات).', 'Largest first. General retention is ${Prefs.retentionDays} days (in Settings).'),
                style: TextStyle(color: p.muted, fontSize: 11.5)),
          ]),
        ),
        SectionTitle(L('بياناتك', 'Your data')),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            ListTile(
              leading: Icon(Icons.download_rounded, color: p.primary),
              title: Text(L('نزّل نسخة من البيانات اللي كتبتها', 'Download the data you entered')),
              subtitle: Text(L('أسامي الأجهزة والملاحظات والوسوم والجرد والتذاكر، ملف JSON مرتب.', 'Device names, notes, tags, inventory and tickets, as a tidy JSON file.')),
              onTap: () => _exportMine(s),
            ),
            ListTile(
              leading: Icon(Icons.policy_outlined, color: p.primary),
              title: Text(L('انسخ سياسة البيانات كنص', 'Copy the data policy as text')),
              onTap: () {
                Clipboard.setData(ClipboardData(text: _policyText(s)));
                snack(context, L('اتنسخت', 'Copied'));
              },
            ),
            ListTile(
              leading: Icon(Icons.format_paint_outlined, color: p.primary),
              title: Text(L('رجّع شكل التطبيق للأصل', 'Reset the look only')),
              subtitle: Text(L('من غير ما يمسح بيانات الشبكة', 'Without touching network data')),
              onTap: _resetUi,
            ),
          ]),
        ),
        SectionTitle(L('المواقع المحفوظة', 'Saved sites')),
        AppCard(
          child: Column(children: [
            if (s.storage.routers.isEmpty) Text(L('مفيش راوترات محفوظة غير الحالي.', 'No saved routers other than this one.'), style: TextStyle(color: p.muted)),
            for (final r in s.storage.routers)
              Row(children: [
                Expanded(child: Text('${r['name']} (${r['host']})', style: TextStyle(color: p.text))),
                TextButton(
                  onPressed: r['host'] == s.router.host
                      ? null
                      : () async {
                          final ok = await confirmDialog(context, L('انسى الموقع ده؟', 'Forget this site?'),
                              L('هيتمسح الراوتر ${r['host']} وباسورده وبيانات الموقع بتاعته بس. المواقع التانية مش هتتأثر.', 'Removes router ${r['host']}, its password and its site details only. Other sites are not affected.'),
                              danger: true);
                          if (ok != true) return;
                          await s.storage.removeRouter('${r['host']}');
                          final meta = s.storage.readObject('siteMeta')..remove(r['host']);
                          await s.storage.writeObject('siteMeta', meta);
                          setState(() {});
                        },
                  child: Text(L('انسى', 'Forget')),
                ),
              ]),
          ]),
        ),
        SectionTitle(L('مفاتيح الربط', 'Access keys')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                unused.isEmpty
                    ? L('كل المفاتيح اتستخدمت قبل كده.', 'Every key has been used.')
                    : L('${unused.length} مفتاح عمره ما اتستخدم: ${unused.map((x) => x['name']).join('، ')}. لو مش محتاجهم الغيهم.', '${unused.length} keys were never used: ${unused.map((x) => x['name']).join(', ')}. Revoke them if not needed.'),
                style: TextStyle(color: unused.isEmpty ? p.muted : p.warning)),
            if (s.api.tokens.isNotEmpty)
              TextButton.icon(
                onPressed: () async {
                  final ok = await confirmDialog(context, L('الغي كل المفاتيح؟', 'Revoke every key?'),
                      L('مفيد لو هتنقل إدارة الشبكة لجهاز تاني. أي نظام بيستخدمها هيقف لحد ما تعمل مفتاح جديد.', 'Useful when moving management to a new device. Anything using them stops until you make a new key.'),
                      danger: true);
                  if (ok != true) return;
                  for (final t in s.api.tokens) {
                    await s.api.revoke('${t['id']}');
                  }
                  setState(() {});
                },
                icon: const Icon(Icons.key_off_rounded),
                label: Text(L('الغي كل المفاتيح', 'Revoke all keys')),
              ),
          ]),
        ),
        SectionTitle(L('العمليات المرفوضة', 'Refused actions')),
        AppCard(
          child: refused.isEmpty
              ? Text(L('مفيش.', 'None.'), style: TextStyle(color: p.muted))
              : Column(children: [
                  for (final r in refused.take(15))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        SizedBox(width: 74, child: Text(fmtAgo(DateTime.fromMillisecondsSinceEpoch((r['at'] as num).toInt())), style: TextStyle(color: p.muted, fontSize: 11.5))),
                        Expanded(child: Text('${r['what']}: ${r['why']}', style: TextStyle(color: p.text, fontSize: 12.5))),
                      ]),
                    ),
                ]),
        ),
        SectionTitle(L('آخر التغييرات اللي اتعملت', 'Recent changes made')),
        AppCard(
          child: actions.isEmpty
              ? Text(L('مفيش.', 'None.'), style: TextStyle(color: p.muted))
              : Column(children: [
                  for (final r in actions.take(15))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(children: [
                        SizedBox(width: 74, child: Text(fmtAgo(DateTime.fromMillisecondsSinceEpoch((r['at'] as num).toInt())), style: TextStyle(color: p.muted, fontSize: 11.5))),
                        if (r['kind'] == 'emergency') Icon(Icons.warning_amber_rounded, size: 16, color: p.warning),
                        Expanded(child: Text('${r['text']}', style: TextStyle(color: p.text, fontSize: 12.5))),
                      ]),
                    ),
                ]),
        ),
      ]),
    );
  }
}

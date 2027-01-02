import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../extras.dart';
import '../l10n.dart';
import '../records.dart';
import '../services/history.dart';
import '../state.dart';
import '../ui.dart';
import 'common.dart';

/// Site details (type, short name, hours, reference device, notes) and the
/// daily routine: start/end checklists, critical devices, shift handover.
class WorkdayScreen extends StatefulWidget {
  const WorkdayScreen({super.key});
  @override
  State<WorkdayScreen> createState() => _WorkdayScreenState();
}

class _WorkdayScreenState extends State<WorkdayScreen> {
  late Map<String, dynamic> _site;
  final _short = TextEditingController();
  final _note = TextEditingController();
  final _reason = TextEditingController();
  final _handover = TextEditingController();

  static List<String> get _defaultStart => [
        L('النت شغال والإشارة كويسة', 'Internet up and signal good'),
        L('مفيش أجهزة غريبة', 'No unknown devices'),
        L('أجهزة الشغل المهمة متصلة', 'Critical work devices online'),
        L('الباقة كفاية للنهارده', 'Enough data left for today'),
      ];
  static List<String> get _defaultEnd => [
        L('اكتب ملاحظات التسليم', 'Write handover notes'),
        L('اقفل أي تذكرة اتحلت', 'Close any solved ticket'),
        L('اتأكد إن مفيش تحميل كبير شغال', 'No big download left running'),
      ];

  @override
  void initState() {
    super.initState();
    final s = AppScope.read(context);
    _site = Extras.site(s);
    _short.text = '${_site['short'] ?? ''}';
    _note.text = '${_site['note'] ?? ''}';
    _reason.text = '${_site['reason'] ?? ''}';
  }

  Future<void> _saveSite(AppState s) async {
    _site['short'] = _short.text.trim();
    _site['note'] = _note.text.trim();
    _site['reason'] = _reason.text.trim();
    await Extras.setSite(s, _site);
    if (mounted) snack(context, L('اتحفظ', 'Saved'));
    setState(() {});
  }

  List<String> _items(AppState s, String which) {
    final c = s.storage.readObject('dayChecklists');
    final l = [for (final x in (c[which] as List? ?? const [])) '$x'];
    return l.isEmpty ? (which == 'start' ? _defaultStart : _defaultEnd) : l;
  }

  Set<String> _done(AppState s, String which) {
    final c = s.storage.readObject('dayChecks');
    if (c['day'] != History.dayKey(DateTime.now())) return {};
    return {for (final x in (c[which] as List? ?? const [])) '$x'};
  }

  Future<void> _toggle(AppState s, String which, String item, bool v) async {
    final c = s.storage.readObject('dayChecks');
    final today = History.dayKey(DateTime.now());
    final fresh = c['day'] == today ? c : <String, dynamic>{'day': today};
    final set = {for (final x in (fresh[which] as List? ?? const [])) '$x'};
    if (v) {
      set.add(item);
    } else {
      set.remove(item);
    }
    fresh[which] = set.toList();
    await s.storage.writeObject('dayChecks', fresh);
    setState(() {});
  }

  Future<void> _editList(AppState s, String which) async {
    final ctl = TextEditingController(text: _items(s, which).join('\n'));
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(L('بند في كل سطر', 'One item per line')),
        content: TextField(controller: ctl, maxLines: 8),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L('إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(L('احفظ', 'Save'))),
        ],
      ),
    );
    if (ok != true) return;
    final c = s.storage.readObject('dayChecklists');
    c[which] = [for (final l in ctl.text.split('\n')) if (l.trim().isNotEmpty) l.trim()];
    await s.storage.writeObject('dayChecklists', c);
    setState(() {});
  }

  String _handoverReport(AppState s) {
    final crit = Extras.macsWithTag(s, 'critical');
    final online = {for (final d in s.online) d.mac};
    final open = [for (final t in s.tickets.all) if (t['closed'] == null) t];
    final since = DateTime.now().subtract(const Duration(hours: 12));
    final issues = [for (final e in s.events) if (e.at.isAfter(since) && (e.kind == 'outage' || e.kind == 'security' || e.kind == 'config' || e.kind == 'conflict')) e];
    final b = StringBuffer();
    b.writeln('${L('تسليم الوردية', 'Shift handover')} • ${Extras.siteShort(s).isEmpty ? s.router.modelName : Extras.siteShort(s)} • ${fmtClock(DateTime.now())}');
    b.writeln('${L('النت', 'Internet')}: ${s.internetOk == true ? L('شغال', 'up') : L('فيه مشكلة', 'problem')} • ${L('الأجهزة', 'devices')}: ${s.online.length} • ${L('التوفر 7 أيام', '7-day availability')}: ${s.availability().toStringAsFixed(1)}%');
    if (crit.isNotEmpty) b.writeln('${L('أجهزة الشغل المهمة', 'Critical devices')}: ${crit.where(online.contains).length}/${crit.length} ${L('متصلة', 'online')}');
    b.writeln('${L('آخر 12 ساعة', 'Last 12 hours')}: ${issues.isEmpty ? L('مفيش مشاكل', 'no issues') : issues.take(5).map((e) => e.text).join(' | ')}');
    if (open.isNotEmpty) b.writeln('${L('تذاكر مفتوحة', 'Open tickets')}: ${open.map((t) => '#${t['ref'] ?? ''} ${t['title'] ?? ''}').join('، ')}');
    if (_handover.text.trim().isNotEmpty) b.writeln('${L('ملاحظات', 'Notes')}: ${_handover.text.trim()}');
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final crit = Extras.macsWithTag(s, 'critical').toList();
    final online = {for (final d in s.online) d.mac};
    final upCount = crit.where(online.contains).length;
    final notes = Records(s.storage, 'handover', max: 200).all;
    final now = DateTime.now();
    final wFrom = (_site['workFrom'] as num?)?.toInt(), wTo = (_site['workTo'] as num?)?.toInt();
    final inHours = Extras.inWindow(now.hour * 60 + now.minute, wFrom, wTo);
    final known = <String>{...s.devices.map((d) => d.mac), ...s.known};

    Widget checklist(String which, String title) {
      final done = _done(s, which);
      final items = _items(s, which);
      return Column(children: [
        SectionTitle(title, trailing: TextButton(onPressed: () => _editList(s, which), child: Text(L('تعديل', 'Edit')))),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (final i in items)
              CheckboxListTile(dense: true, value: done.contains(i), title: Text(i, style: TextStyle(color: p.text)), onChanged: (v) => _toggle(s, which, i, v == true)),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Text(L('${done.length} من ${items.length}', '${done.length} of ${items.length}'), style: TextStyle(color: p.muted, fontSize: 12)),
            ),
          ]),
        ),
      ]);
    }

    return SubPage(
      title: L('يوم الشغل والموقع', 'Workday & site'),
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        SectionTitle(L('بيانات الموقع', 'Site details')),
        AppCard(
          child: Column(children: [
            TextField(controller: _short, decoration: InputDecoration(labelText: L('اسم قصير (بيظهر في التنبيهات)', 'Short name (shown in alerts)'), hintText: L('المكتب', 'Office'))),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(child: Text(L('نوع الشبكة', 'Network type'), style: TextStyle(color: p.text))),
              DropdownButton<String>(
                value: '${_site['type'] ?? 'home'}',
                items: [for (final t in ['home', 'work', 'test']) DropdownMenuItem(value: t, child: Text(Extras.siteTypeName(t)))],
                onChanged: (v) => setState(() => _site['type'] = v),
              ),
            ]),
            Row(children: [
              Expanded(child: Text(L('جهاز مرجعي للقياسات', 'Reference device for measurements'), style: TextStyle(color: p.text))),
              DropdownButton<String>(
                value: known.contains(_site['ref']) ? '${_site['ref']}' : null,
                hint: Text(L('مش محدد', 'Not set')),
                items: [for (final m in known) DropdownMenuItem(value: m, child: Text(s.nameOf(m), overflow: TextOverflow.ellipsis))],
                onChanged: (v) => setState(() => _site['ref'] = v),
              ),
            ]),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(L('ساعات الشغل', 'Working hours')),
              subtitle: Text(wFrom == null || wTo == null ? L('مش محددة', 'Not set') : '${fmtMinutes(wFrom)} - ${fmtMinutes(wTo)}${inHours ? L(' (دلوقتي وقت شغل)', ' (now in hours)') : ''}'),
              trailing: const Icon(Icons.schedule_rounded),
              onTap: () async {
                final a = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 9, minute: 0), helpText: L('البداية', 'Start'));
                if (a == null || !context.mounted) return;
                final b = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 17, minute: 0), helpText: L('النهاية', 'End'));
                if (b == null) return;
                setState(() {
                  _site['workFrom'] = a.hour * 60 + a.minute;
                  _site['workTo'] = b.hour * 60 + b.minute;
                });
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _site['temp'] == true,
              title: Text(L('موقع مؤقت أو موسمي', 'Temporary or seasonal site')),
              onChanged: (v) => setState(() => _site['temp'] = v),
            ),
            TextField(controller: _reason, decoration: InputDecoration(labelText: L('ليه اخترنا الموديل ده هنا؟ (اختياري)', 'Why this model here? (optional)'))),
            TextField(controller: _note, maxLines: 2, decoration: InputDecoration(labelText: L('ملاحظة عامة على الرئيسية (زي: صيانة شغالة)', 'Public note on Home (e.g. maintenance in progress)'))),
            const SizedBox(height: 10),
            PrimaryButton(label: L('احفظ', 'Save'), onPressed: () => _saveSite(s)),
          ]),
        ),
        SectionTitle(L('أجهزة الشغل المهمة', 'Critical work devices')),
        AppCard(
          child: crit.isEmpty
              ? Text(L('حط وسم "شغل مهم" على الأجهزة المهمة من صفحة الجهاز.', 'Tag important devices "Critical" from the device page.'), style: TextStyle(color: p.muted))
              : Column(children: [
                  Row(children: [
                    Icon(upCount == crit.length ? Icons.check_circle_rounded : Icons.warning_rounded, color: upCount == crit.length ? p.primary : p.warning),
                    const SizedBox(width: 8),
                    Text(L('$upCount من ${crit.length} متصلين', '$upCount of ${crit.length} online'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                  ]),
                  const SizedBox(height: 6),
                  for (final m in crit)
                    Row(children: [
                      Icon(Icons.circle, size: 10, color: online.contains(m) ? p.primary : p.danger),
                      const SizedBox(width: 8),
                      Expanded(child: Text(s.nameOf(m), style: TextStyle(color: p.text))),
                      Text(online.contains(m) ? L('متصل', 'online') : L('مش متصل', 'offline'), style: TextStyle(color: p.muted, fontSize: 12)),
                    ]),
                ]),
        ),
        checklist('start', L('قايمة بداية اليوم', 'Start-of-day checklist')),
        checklist('end', L('قايمة آخر اليوم', 'End-of-day checklist')),
        SectionTitle(L('تسليم الوردية', 'Shift handover')),
        AppCard(
          child: Column(children: [
            TextField(controller: _handover, maxLines: 3, decoration: InputDecoration(labelText: L('ملاحظات للي بعدك', 'Notes for the next person'))),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: PrimaryButton(
                  label: L('انسخ تقرير التسليم', 'Copy handover report'),
                  icon: Icons.copy_rounded,
                  onPressed: () async {
                    final t = _handoverReport(s);
                    await Clipboard.setData(ClipboardData(text: t));
                    await Records(s.storage, 'handover', max: 200).add({'text': t});
                    _handover.clear();
                    if (context.mounted) snack(context, L('اتنسخ واتسجل', 'Copied and logged'));
                    setState(() {});
                  },
                ),
              ),
            ]),
          ]),
        ),
        if (notes.isNotEmpty) ...[
          SectionTitle(L('سجل التسليم', 'Handover log')),
          for (final n in notes.take(10))
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(fmtAgo(DateTime.fromMillisecondsSinceEpoch((n['created'] as num).toInt())), style: TextStyle(color: p.muted, fontSize: 12)),
                Text('${n['text']}', style: TextStyle(color: p.text, height: 1.45)),
              ]),
            ),
        ],
        SectionTitle(L('المواقع المؤرشفة', 'Archived sites')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(L('الأرشفة بتخفي الموقع من شاشة الدخول من غير ما تمسح سجلاته.', 'Archiving hides a site from the login screen without deleting its records.'), style: TextStyle(color: p.muted, fontSize: 12.5)),
            for (final r in s.storage.routers)
              Row(children: [
                Expanded(child: Text('${r['name']} (${r['host']})', style: TextStyle(color: p.text))),
                Builder(builder: (_) {
                  final meta = Extras.site(s, '${r['host']}');
                  final archived = meta['archived'] == true;
                  return TextButton(
                    onPressed: r['host'] == s.router.host
                        ? null
                        : () async {
                            await Extras.setSite(s, {...meta, 'archived': !archived}, '${r['host']}');
                            setState(() {});
                          },
                    child: Text(archived ? L('رجّعه', 'Restore') : L('أرشف', 'Archive')),
                  );
                }),
              ]),
          ]),
        ),
      ]),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n.dart';
import '../services/rules_engine.dart';
import '../state.dart';
import '../ui.dart';
import 'common.dart';

String _hm(int m) => '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

String describeTrigger(Map<String, dynamic> r) {
  final t = Map<String, dynamic>.from(r['trigger'] as Map? ?? const {});
  final type = '${t['type']}';
  final base = RulesEngine.triggerName(type);
  return switch (type) {
    'sinrBelow' || 'rsrpBelow' || 'usageAbove' || 'devicesAbove' => '$base ${t['value'] ?? 0}',
    'time' => '$base ${_hm((t['minute'] as num?)?.toInt() ?? 0)}',
    'noEvent' => '$base: ${t['kind']} / ${t['minutes']} ${L('دقيقة', 'min')}',
    _ => base,
  };
}

String modeName(String m) => switch (m) {
      'confirm' => L('يستنى موافقتك', 'Asks you first'),
      'recommend' => L('اقتراح بس', 'Suggestion only'),
      _ => L('ينفذ على طول', 'Runs at once'),
    };

/// Advanced automation: rules with conditions, approvals, chains, a log
/// and a safe test against sample situations.
class AutomationsScreen extends StatefulWidget {
  const AutomationsScreen({super.key});
  @override
  State<AutomationsScreen> createState() => _AutomationsScreenState();
}

class _AutomationsScreenState extends State<AutomationsScreen> {
  Future<void> _edit(AppState s, [Map<String, dynamic>? r]) async {
    final out = await Navigator.of(context).push<Map<String, dynamic>>(
        MaterialPageRoute(builder: (_) => AppScope(state: s, child: RuleEditor(rule: r == null ? null : Map<String, dynamic>.from(r)))));
    if (out == null) return;
    await RulesEngine.save(s, out);
    setState(() {});
  }

  Future<void> _test(AppState s, Map<String, dynamic> r) async {
    final now = DateTime.now();
    final online = {for (final d in s.online) d.mac};
    final cases = <(String, RuleCtx)>[
      (L('النت فصل', 'Internet dropped'), RuleCtx(prevInternet: true, internet: false, online: online, now: now)),
      (L('النت رجع', 'Internet came back'), RuleCtx(prevInternet: false, internet: true, online: online, now: now)),
      (L('جهاز جديد دخل', 'A new device joined'), RuleCtx(internet: true, prevInternet: true, newMacs: {'02:00:00:00:00:01'}, online: online, now: now)),
      (L('إشارة ضعيفة (SINR -3، RSRP -118)', 'Weak signal (SINR -3, RSRP -118)'), RuleCtx(internet: true, prevInternet: true, sinr: -3, rsrp: -118, online: online, now: now)),
      (L('استهلاك 8000 ميجا النهارده', '8000 MB used today'), RuleCtx(internet: true, prevInternet: true, usedTodayMb: 8000, online: online, now: now)),
      (L('الساعة 11 بالليل', 'It is 11 PM'), RuleCtx(internet: true, prevInternet: true, online: online, now: DateTime(now.year, now.month, now.day, 23))),
    ];
    final p = context.pal;
    Widget caseTile(String label, RuleCtx ctx) {
      final hit = RulesEngine.triggerHit(r, ctx);
      final (ok, why) = RulesEngine.conditions(r, ctx);
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(hit && ok ? Icons.play_circle_fill_rounded : Icons.pause_circle_outline_rounded, color: hit && ok ? p.primary : p.muted),
        title: Text(label, style: TextStyle(color: p.text)),
        subtitle: Text(
            hit ? (ok ? L('هتشتغل: ${RulesEngine.describeActions(r)}', 'Would run: ${RulesEngine.describeActions(r)}') : why.join('\n')) : L('السبب ده مش هيشغّلها', 'This does not trigger it'),
            style: TextStyle(color: p.muted, fontSize: 12.5)),
      );
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(20), children: [
          Text(L('تجربة "${r['name']}" على مواقف تجريبية', 'Testing "${r['name']}" on sample situations'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: p.text)),
          Text(L('مفيش أي أمر بيتنفذ هنا.', 'Nothing is executed here.'), style: TextStyle(color: p.muted, fontSize: 12.5)),
          const SizedBox(height: 10),
          for (final x in cases) caseTile(x.$1, x.$2),
        ]),
      ),
    );
  }

  Future<void> _import(AppState s) async {
    final d = await Clipboard.getData('text/plain');
    final text = d?.text ?? '';
    if (text.isEmpty) {
      if (mounted) snack(context, L('انسخ ملف القواعد الأول', 'Copy a rules file first'), error: true);
      return;
    }
    try {
      final (n, needs) = await RulesEngine.import(s, text);
      if (!mounted) return;
      await confirmDialog(
          context,
          L('اتضافت $n قاعدة', '$n rules added'),
          L('كلها مقفولة لحد ما تراجعها.${needs.isEmpty ? '' : '\nمحتاجة تعديل عشان أجهزتها مش على الشبكة دي: ${needs.join('، ')}'}',
              'All are off until you review them.${needs.isEmpty ? '' : '\nNeed editing because their devices are not on this network: ${needs.join(', ')}'}'),
          ok: L('تمام', 'OK'));
      setState(() {});
    } catch (e) {
      if (mounted) snack(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final rules = RulesEngine.rules(s);
    final log = RulesEngine.log(s);
    final pending = RulesEngine.pending;
    return SubPage(
      title: L('الأتمتة المتقدمة', 'Advanced automation'),
      actions: [
        PopupMenuButton<String>(
          onSelected: (v) async {
            if (v == 'export') {
              await Clipboard.setData(ClipboardData(text: RulesEngine.export(rules)));
              if (context.mounted) snack(context, L('اتنسخت. الصقها في التطبيق على الراوتر التاني.', 'Copied. Paste it in the app on the other router.'));
            } else if (v == 'import') {
              await _import(s);
            } else if (v == 'clearLog') {
              await s.storage.writeList('rulesLog', []);
              setState(() {});
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(value: 'export', child: Text(L('انسخ القواعد لراوتر تاني', 'Copy rules for another router'))),
            PopupMenuItem(value: 'import', child: Text(L('الصق قواعد من راوتر تاني', 'Paste rules from another router'))),
            PopupMenuItem(value: 'clearLog', child: Text(L('امسح السجل', 'Clear the log'))),
          ],
        ),
      ],
      body: ListView(padding: const EdgeInsets.only(bottom: 90), children: [
        PageHeading(L('الأتمتة', 'Automation'), L('لو حصل كذا، وتحققت الشروط دي، اعمل كذا. تقدر تخليها تستنى موافقتك.', 'If this happens and these hold, do that. It can wait for your OK.'),
            highlight: L('المتقدمة', 'rules')),
        AppCard(
          padding: EdgeInsets.zero,
          child: SwitchListTile(
            value: !s.automationPaused,
            title: Text(L('القواعد شغالة', 'Rules are running'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
            subtitle: Text(L('لو قفلتها، كل القواعد والمواعيد بتقف من غير ما تتمسح.', 'Turning off pauses every rule and schedule without deleting them.'), style: TextStyle(color: p.muted, fontSize: 12.5)),
            onChanged: (v) async {
              await s.setAutomationPaused(!v);
              setState(() {});
            },
          ),
        ),
        if (pending.isNotEmpty) ...[
          SectionTitle(L('مستنية أو شغالة دلوقتي', 'Waiting or running now')),
          for (final run in pending)
            AppCard(
              borderColor: p.accent,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${run.rule['name']}', style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                Text(RulesEngine.describeActions(run.rule), style: TextStyle(color: p.muted, fontSize: 12.5)),
                if (run.running)
                  Text(L('شغالة: خطوة ${run.step + 1}', 'Running: step ${run.step + 1}'), style: TextStyle(color: p.primary, fontWeight: FontWeight.w700))
                else if (!run.needsOk && DateTime.now().isBefore(run.at))
                  Text(L('هتبدأ ${fmtClock(run.at)}', 'Starts at ${fmtClock(run.at)}'), style: TextStyle(color: p.warning)),
                Row(children: [
                  if (run.needsOk && !run.running)
                    FilledButton(
                      onPressed: () {
                        RulesEngine.pending.remove(run);
                        RulesEngine.execute(s, PendingRun(run.rule, run.why, needsOk: false, at: DateTime.now()));
                        setState(() {});
                      },
                      child: Text(L('نفّذ', 'Run')),
                    ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () {
                      run.cancelled = true;
                      if (!run.running) RulesEngine.pending.remove(run);
                      setState(() {});
                    },
                    child: Text(run.running ? L('وقّف الباقي', 'Stop the rest') : L('الغي', 'Cancel')),
                  ),
                ]),
              ]),
            ),
        ],
        SectionTitle(L('القواعد', 'Rules')),
        if (rules.isEmpty)
          AppCard(child: Text(L('مفيش قواعد. اضغط + واعمل أول قاعدة (مثلاً: لو النت فصل، ابعتلي على تليجرام).', 'No rules yet. Tap + to make one (e.g. if the internet drops, message me on Telegram).'), style: TextStyle(color: p.muted))),
        for (final r in rules)
          AppCard(
            onTap: () => _edit(s, r),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${r['name']}', style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                  Text('${describeTrigger(r)} ← ${RulesEngine.describeActions(r)}', style: TextStyle(color: p.muted, fontSize: 12.5)),
                  Text(
                      '${modeName('${r['mode'] ?? 'run'}')} • ${L('آخر مرة', 'last')}: ${r['lastHit'] == null ? L('لسه', 'never') : fmtAgo(DateTime.fromMillisecondsSinceEpoch((r['lastHit'] as num).toInt()))}',
                      style: TextStyle(color: p.muted, fontSize: 11.5)),
                  if (RulesEngine.unsupported(r, s.router) != null)
                    Text('⚠️ ${RulesEngine.unsupported(r, s.router)}', style: TextStyle(color: p.warning, fontSize: 12)),
                ]),
              ),
              Switch(
                value: r['on'] != false,
                onChanged: (v) async {
                  r['on'] = v;
                  await RulesEngine.save(s, r);
                  setState(() {});
                },
              ),
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'test') await _test(s, r);
                  if (v == 'copy') {
                    final c = Map<String, dynamic>.from(r)
                      ..remove('id')
                      ..remove('runs')
                      ..remove('lastHit')
                      ..['name'] = '${r['name']} (2)';
                    await RulesEngine.save(s, c);
                  }
                  if (v == 'delete' && context.mounted) {
                    final ok = await confirmDialog(context, L('امسح القاعدة؟', 'Delete the rule?'), '${r['name']}', danger: true);
                    if (ok == true) await RulesEngine.remove(s, '${r['id']}');
                  }
                  setState(() {});
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'test', child: Text(L('جرّبها على بيانات تجريبية', 'Test on sample data'))),
                  PopupMenuItem(value: 'copy', child: Text(L('اعمل نسخة', 'Duplicate'))),
                  PopupMenuItem(value: 'delete', child: Text(L('امسح', 'Delete'))),
                ],
              ),
            ]),
          ),
        SectionTitle(L('سجل التنفيذ', 'Run log')),
        AppCard(
          child: log.isEmpty
              ? Text(L('لسه مفيش.', 'Nothing yet.'), style: TextStyle(color: p.muted))
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final x in log.take(30))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${x['rule']} • ${fmtAgo(DateTime.fromMillisecondsSinceEpoch((x['at'] as num).toInt()))}', style: TextStyle(fontWeight: FontWeight.w700, color: p.text, fontSize: 12.5)),
                        Text('${x['result']}', style: TextStyle(color: p.text, fontSize: 12.5)),
                        for (final w in (x['why'] as List? ?? const [])) Text('$w', style: TextStyle(color: p.muted, fontSize: 11.5)),
                      ]),
                    ),
                ]),
        ),
      ]),
    );
  }
}

/// Full-page editor for one rule.
class RuleEditor extends StatefulWidget {
  final Map<String, dynamic>? rule;
  const RuleEditor({super.key, this.rule});
  @override
  State<RuleEditor> createState() => _RuleEditorState();
}

class _RuleEditorState extends State<RuleEditor> {
  late final Map<String, dynamic> r;
  late final TextEditingController _name;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    r = widget.rule ??
        {
          'name': L('قاعدة جديدة', 'New rule'),
          'on': true,
          'trigger': {'type': 'wanDown'},
          'conds': <Map<String, dynamic>>[],
          'logic': 'all',
          'minSamples': 1,
          'maxPerDay': 5,
          'mode': 'run',
          'delaySec': 0,
          'stopOnFail': true,
          'actions': [
            {'type': 'notify', 'text': L('النت فصل', 'Internet is down')}
          ],
        };
    r['conds'] = [for (final x in (r['conds'] as List? ?? const [])) if (x is Map) Map<String, dynamic>.from(x)];
    r['actions'] = [for (final x in (r['actions'] as List? ?? const [])) if (x is Map) Map<String, dynamic>.from(x)];
    r['trigger'] = Map<String, dynamic>.from(r['trigger'] as Map? ?? const {'type': 'wanDown'});
    _name = TextEditingController(text: '${r['name']}');
  }

  List<Map<String, dynamic>> get _conds => (r['conds'] as List).cast<Map<String, dynamic>>();
  List<Map<String, dynamic>> get _actions => (r['actions'] as List).cast<Map<String, dynamic>>();
  Map<String, dynamic> get _t => r['trigger'] as Map<String, dynamic>;

  void _set(VoidCallback f) => setState(() {
        f();
        _dirty = true;
      });

  Future<int?> _time(int initial) async {
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: initial ~/ 60, minute: initial % 60));
    return t == null ? null : t.hour * 60 + t.minute;
  }

  Future<(String, String)?> _device(AppState s) async {
    final macs = <String>{...s.devices.map((d) => d.mac), ...s.known};
    return showDialog<(String, String)>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(L('اختار جهاز', 'Pick a device')),
        children: [
          for (final m in macs)
            SimpleDialogOption(onPressed: () => Navigator.pop(c, (m, s.nameOf(m))), child: Text(s.nameOf(m))),
        ],
      ),
    );
  }

  Future<void> _addCond(AppState s) async {
    final type = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(title: Text(L('شرط جديد', 'New condition')), children: [
        SimpleDialogOption(onPressed: () => Navigator.pop(c, 'hours'), child: Text(L('في وقت معيّن', 'Within hours'))),
        SimpleDialogOption(onPressed: () => Navigator.pop(c, 'days'), child: Text(L('في أيام معيّنة', 'On certain days'))),
        SimpleDialogOption(onPressed: () => Navigator.pop(c, 'online'), child: Text(L('جهاز متصل', 'A device is online'))),
        SimpleDialogOption(onPressed: () => Navigator.pop(c, 'offline'), child: Text(L('جهاز مش متصل', 'A device is offline'))),
        SimpleDialogOption(onPressed: () => Navigator.pop(c, 'internet'), child: Text(L('النت شغال', 'Internet is up'))),
      ]),
    );
    if (type == null) return;
    final c = <String, dynamic>{'type': type};
    if (type == 'hours') {
      final f = await _time(22 * 60);
      if (f == null) return;
      final t = await _time(6 * 60);
      if (t == null) return;
      c['from'] = f;
      c['to'] = t;
    } else if (type == 'days') {
      c['days'] = [6, 7, 1, 2, 3];
    } else if (type == 'online' || type == 'offline') {
      final d = await _device(s);
      if (d == null) return;
      c['mac'] = d.$1;
      c['name'] = d.$2;
    }
    _set(() => _conds.add(c));
  }

  Future<void> _addAction(AppState s) async {
    final type = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(title: Text(L('خطوة جديدة', 'New step')), children: [
        for (final a in RulesEngine.kActions) SimpleDialogOption(onPressed: () => Navigator.pop(c, a), child: Text(RulesEngine.actionName(a))),
      ]),
    );
    if (type == null) return;
    final a = <String, dynamic>{'type': type};
    if (type == 'block' || type == 'unblock') {
      final d = await _device(s);
      if (d == null) return;
      a['mac'] = d.$1;
      a['name'] = d.$2;
    } else if (type == 'wait') {
      a['seconds'] = 30;
    } else if (type == 'notify' || type == 'telegram') {
      a['text'] = '';
    }
    _set(() => _actions.add(a));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final type = '${_t['type']}';
    final needsValue = const {'sinrBelow', 'rsrpBelow', 'usageAbove', 'devicesAbove'}.contains(type);

    Widget dd<T>(String label, T value, List<(T, String)> items, ValueChanged<T> on) => Row(children: [
          Expanded(child: Text(label, style: TextStyle(color: p.text))),
          DropdownButton<T>(
            value: value,
            items: [for (final i in items) DropdownMenuItem<T>(value: i.$1, child: Text(i.$2))],
            onChanged: (v) {
              if (v != null) _set(() => on(v));
            },
          ),
        ]);

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final save = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(L('فيه تعديلات ما اتحفظتش', 'Unsaved changes')),
            content: Text(L('تحفظها قبل ما تخرج؟', 'Save them before leaving?')),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L('اتجاهلها', 'Discard'))),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(L('احفظ', 'Save'))),
            ],
          ),
        );
        if (!context.mounted || save == null) return;
        r['name'] = _name.text.trim().isEmpty ? L('قاعدة', 'Rule') : _name.text.trim();
        Navigator.of(context).pop(save ? r : null);
      },
      child: SubPage(
        title: widget.rule == null ? L('قاعدة جديدة', 'New rule') : L('تعديل القاعدة', 'Edit rule'),
        actions: [
          TextButton(
            onPressed: () {
              r['name'] = _name.text.trim().isEmpty ? L('قاعدة', 'Rule') : _name.text.trim();
              _dirty = false;
              Navigator.of(context).pop(r);
            },
            child: Text(L('احفظ', 'Save'), style: TextStyle(color: p.onHeader, fontWeight: FontWeight.w800)),
          ),
        ],
        body: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
          AppCard(child: TextField(controller: _name, onChanged: (_) => _dirty = true, decoration: InputDecoration(labelText: L('اسم القاعدة', 'Rule name')))),
          SectionTitle(L('لو حصل', 'When')),
          AppCard(
            child: Column(children: [
              DropdownButton<String>(
                isExpanded: true,
                value: type,
                items: [for (final t in RulesEngine.kTriggers) DropdownMenuItem(value: t, child: Text(RulesEngine.triggerName(t)))],
                onChanged: (v) => _set(() => r['trigger'] = <String, dynamic>{'type': v ?? 'wanDown'}),
              ),
              if (needsValue)
                TextFormField(
                  key: ValueKey(type),
                  initialValue: '${_t['value'] ?? (type == 'sinrBelow' ? 0 : type == 'rsrpBelow' ? -110 : type == 'usageAbove' ? 3000 : 10)}',
                  keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true),
                  decoration: InputDecoration(
                      labelText: L('القيمة', 'Value'),
                      helperText: switch (type) {
                        'sinrBelow' => L('مثال: 0 (أقل من صفر يعني إشارة سيئة)', 'e.g. 0 (below zero is bad)'),
                        'rsrpBelow' => L('مثال: -110', 'e.g. -110'),
                        'usageAbove' => L('بالميجا، مثال: 3000', 'In MB, e.g. 3000'),
                        _ => null,
                      }),
                  onChanged: (v) {
                    _t['value'] = num.tryParse(v) ?? 0;
                    _dirty = true;
                  },
                ),
              if (type == 'time')
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(L('الساعة', 'Time')),
                  trailing: Text(_hm((_t['minute'] as num?)?.toInt() ?? 0), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                  onTap: () async {
                    final m = await _time((_t['minute'] as num?)?.toInt() ?? 0);
                    if (m != null) _set(() => _t['minute'] = m);
                  },
                ),
              if (type == 'noEvent') ...[
                dd<String>(L('الحدث', 'Event'), '${_t['kind'] ?? 'new'}', [
                  ('new', L('جهاز جديد', 'New device')),
                  ('outage', L('انقطاع', 'Outage')),
                  ('block', L('قطع جهاز', 'Block')),
                  ('info', L('أي معلومة', 'Any info')),
                ], (v) => _t['kind'] = v),
                dd<int>(L('خلال', 'Within'), (_t['minutes'] as num?)?.toInt() ?? 60, [
                  (30, L('نص ساعة', '30 min')),
                  (60, L('ساعة', '1 hour')),
                  (360, L('6 ساعات', '6 hours')),
                  (1440, L('يوم', '1 day')),
                ], (v) => _t['minutes'] = v),
              ],
              dd<int>(L('لازم يتكرر كام قراءة ورا بعض', 'Readings in a row needed'), (r['minSamples'] as num?)?.toInt() ?? 1,
                  [for (final n in [1, 2, 3, 5, 10]) (n, '$n')], (v) => r['minSamples'] = v),
            ]),
          ),
          SectionTitle(L('وكان', 'And'),
              trailing: TextButton.icon(onPressed: () => _addCond(s), icon: const Icon(Icons.add_rounded), label: Text(L('شرط', 'Condition')))),
          AppCard(
            child: Column(children: [
              if (_conds.length > 1)
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(value: 'all', label: Text(L('كل الشروط', 'All conditions'))),
                    ButtonSegment(value: 'any', label: Text(L('أي شرط', 'Any condition'))),
                  ],
                  selected: {'${r['logic'] ?? 'all'}'},
                  onSelectionChanged: (v) => _set(() => r['logic'] = v.first),
                ),
              if (_conds.isEmpty) Text(L('مفيش شروط. هتشتغل كل ما السبب يحصل.', 'No conditions. It runs every time the trigger happens.'), style: TextStyle(color: p.muted)),
              for (var i = 0; i < _conds.length; i++)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(switch ('${_conds[i]['type']}') {
                    'hours' => L('من ${_hm((_conds[i]['from'] as num).toInt())} لـ ${_hm((_conds[i]['to'] as num).toInt())}', 'From ${_hm((_conds[i]['from'] as num).toInt())} to ${_hm((_conds[i]['to'] as num).toInt())}'),
                    'days' => fmtDays([for (final d in _conds[i]['days'] as List) (d as num).toInt()]),
                    'online' => L('${_conds[i]['name']} متصل', '${_conds[i]['name']} is online'),
                    'offline' => L('${_conds[i]['name']} مش متصل', '${_conds[i]['name']} is offline'),
                    _ => L('النت شغال', 'Internet is up'),
                  }),
                  subtitle: _conds[i]['type'] == 'days'
                      ? Wrap(spacing: 4, children: [
                          for (final d in [6, 7, 1, 2, 3, 4, 5])
                            FilterChip(
                              label: Text(kDayNames[d] ?? ''),
                              selected: (_conds[i]['days'] as List).contains(d),
                              onSelected: (v) => _set(() {
                                final l = [for (final x in _conds[i]['days'] as List) (x as num).toInt()];
                                if (v) {
                                  l.add(d);
                                } else {
                                  l.remove(d);
                                }
                                _conds[i]['days'] = l;
                              }),
                            ),
                        ])
                      : null,
                  trailing: IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => _set(() => _conds.removeAt(i))),
                ),
            ]),
          ),
          SectionTitle(L('اعمل', 'Then'),
              trailing: TextButton.icon(onPressed: () => _addAction(s), icon: const Icon(Icons.add_rounded), label: Text(L('خطوة', 'Step')))),
          AppCard(
            child: Column(children: [
              for (var i = 0; i < _actions.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    CircleAvatar(radius: 12, backgroundColor: p.accentSoft, child: Text('${i + 1}', style: TextStyle(fontSize: 12, color: p.primary))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: switch ('${_actions[i]['type']}') {
                        'notify' || 'telegram' => TextFormField(
                            initialValue: '${_actions[i]['text'] ?? ''}',
                            decoration: InputDecoration(labelText: RulesEngine.actionName('${_actions[i]['type']}')),
                            onChanged: (v) {
                              _actions[i]['text'] = v;
                              _dirty = true;
                            },
                          ),
                        'wait' => dd<int>(RulesEngine.actionName('wait'), (_actions[i]['seconds'] as num?)?.toInt() ?? 30,
                            [(10, '10s'), (30, '30s'), (60, '1m'), (300, '5m'), (600, '10m')], (v) => _actions[i]['seconds'] = v),
                        _ => Text('${RulesEngine.actionName('${_actions[i]['type']}')}${_actions[i]['name'] != null ? ': ${_actions[i]['name']}' : ''}', style: TextStyle(color: p.text)),
                      },
                    ),
                    IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => _set(() => _actions.removeAt(i))),
                  ]),
                ),
              if (_actions.length > 1)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: r['stopOnFail'] != false,
                  title: Text(L('وقّف الباقي لو خطوة فشلت', 'Stop the rest if a step fails')),
                  onChanged: (v) => _set(() => r['stopOnFail'] = v),
                ),
            ]),
          ),
          SectionTitle(L('طريقة التنفيذ', 'How it runs')),
          AppCard(
            child: Column(children: [
              dd<String>(L('الوضع', 'Mode'), '${r['mode'] ?? 'run'}', [for (final m in ['run', 'confirm', 'recommend']) (m, modeName(m))], (v) => r['mode'] = v),
              dd<int>(L('استنى قبل ما تبدأ', 'Wait before starting'), (r['delaySec'] as num?)?.toInt() ?? 0,
                  [(0, L('على طول', 'No wait')), (30, '30s'), (60, '1m'), (300, '5m'), (900, '15m')], (v) => r['delaySec'] = v),
              dd<int>(L('أقصى عدد مرات في اليوم', 'Max runs per day'), (r['maxPerDay'] as num?)?.toInt() ?? 5, [for (final n in [1, 2, 3, 5, 10, 20]) (n, '$n')], (v) => r['maxPerDay'] = v),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(L('ميعاد مراجعة القاعدة', 'Review date')),
                subtitle: Text(r['review'] == null ? L('مش محدد', 'Not set') : fmtDate(DateTime.fromMillisecondsSinceEpoch((r['review'] as num).toInt()))),
                trailing: const Icon(Icons.event_rounded),
                onTap: () async {
                  final d = await showDatePicker(
                      context: context, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 730)), initialDate: DateTime.now().add(const Duration(days: 90)));
                  if (d != null) _set(() => r['review'] = d.millisecondsSinceEpoch);
                },
              ),
              Text(L('الانتظار بيخليك تلغي التنفيذ قبل ما يبدأ من شاشة الأتمتة.', 'A wait lets you cancel from the Automation screen before it starts.'),
                  style: TextStyle(color: p.muted, fontSize: 12)),
            ]),
          ),
        ]),
      ),
    );
  }
}

String fmtDate(DateTime d) => '${d.day}/${d.month}/${d.year}';

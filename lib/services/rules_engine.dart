import 'dart:async';
import 'dart:convert';

import '../l10n.dart';
import '../router/router_adapter.dart';
import '../state.dart';
import 'history.dart';

/// What the engine looks at on each tick. Built from the app state, or by
/// hand for the "test this rule" screen.
class RuleCtx {
  final bool? internet;
  final bool? prevInternet;
  final Set<String> online;
  final Set<String> newMacs;
  final int? sinr;
  final int? rsrp;
  final double usedTodayMb;
  final DateTime now;
  final List<AppEvent> events;
  final bool maintenanceJustEnded;
  const RuleCtx({
    this.internet,
    this.prevInternet,
    this.online = const {},
    this.newMacs = const {},
    this.sinr,
    this.rsrp,
    this.usedTodayMb = 0,
    required this.now,
    this.events = const [],
    this.maintenanceJustEnded = false,
  });
}

/// Advanced automation: a trigger, optional conditions (all / any), a mode
/// (run, ask first, or only recommend) and a chain of actions.
///
/// Rule JSON:
/// {id, name, on, trigger:{type, value, kind, minutes}, conds:[{type, from, to, days, mac}],
///  logic:'all'|'any', minSamples, maxPerDay, mode:'run'|'confirm'|'recommend',
///  delaySec, stopOnFail, actions:[{type, text, mac, seconds}], review, lastHit, created}
class RulesEngine {
  static const kTriggers = ['wanDown', 'wanUp', 'newDevice', 'sinrBelow', 'rsrpBelow', 'usageAbove', 'time', 'noEvent', 'maintEnd', 'devicesAbove'];
  static const kActions = ['notify', 'telegram', 'block', 'unblock', 'wait', 'reboot'];

  static String triggerName(String t) => switch (t) {
        'wanDown' => L('النت فصل', 'Internet went down'),
        'wanUp' => L('النت رجع (بداية اتصال WAN)', 'Internet came back (WAN up)'),
        'newDevice' => L('جهاز جديد اتصل', 'A new device joined'),
        'sinrBelow' => L('جودة الإشارة SINR أقل من', 'Signal quality SINR below'),
        'rsrpBelow' => L('قوة الإشارة RSRP أقل من', 'Signal power RSRP below'),
        'usageAbove' => L('استهلاك النهارده أكتر من (ميجا)', 'Usage today above (MB)'),
        'time' => L('ميعاد ثابت كل يوم', 'A fixed time each day'),
        'noEvent' => L('ما حصلش حدث خلال فترة', 'Something did NOT happen within a window'),
        'maintEnd' => L('فترة الصيانة خلصت', 'Maintenance window ended'),
        'devicesAbove' => L('عدد الأجهزة أكتر من', 'More devices than'),
        _ => t,
      };

  static String actionName(String a) => switch (a) {
        'notify' => L('تنبيه على الجهاز', 'Notification'),
        'telegram' => L('رسالة تليجرام', 'Telegram message'),
        'block' => L('اقطع النت عن جهاز', 'Block a device'),
        'unblock' => L('رجّع النت لجهاز', 'Unblock a device'),
        'wait' => L('استنى', 'Wait'),
        'reboot' => L('ريستارت الراوتر', 'Restart the router'),
        _ => a,
      };

  static List<Map<String, dynamic>> rules(AppState s) => s.storage.readList('rules2');
  static Future<void> save(AppState s, Map<String, dynamic> r) async {
    final l = rules(s);
    r['id'] ??= '${DateTime.now().microsecondsSinceEpoch}';
    r['created'] ??= DateTime.now().millisecondsSinceEpoch;
    final i = l.indexWhere((x) => x['id'] == r['id']);
    if (i < 0) {
      l.add(r);
    } else {
      l[i] = r;
    }
    await s.storage.writeList('rules2', l);
  }

  static Future<void> remove(AppState s, String id) async => s.storage.writeList('rules2', rules(s)..removeWhere((x) => x['id'] == id));

  static List<Map<String, dynamic>> log(AppState s) => s.storage.readList('rulesLog');
  static Future<void> _log(AppState s, Map<String, dynamic> r, String result, List<String> why) async {
    final l = log(s)..insert(0, {'at': DateTime.now().millisecondsSinceEpoch, 'rule': r['name'], 'result': result, 'why': why});
    if (l.length > 200) l.removeRange(200, l.length);
    await s.storage.writeList('rulesLog', l);
  }

  // ---------------------------------------------------------- pure checks

  static bool triggerHit(Map<String, dynamic> r, RuleCtx c) {
    final t = Map<String, dynamic>.from(r['trigger'] as Map? ?? const {});
    final v = (t['value'] as num?)?.toDouble() ?? 0;
    switch ('${t['type']}') {
      case 'wanDown':
        return c.prevInternet == true && c.internet == false;
      case 'wanUp':
        return c.prevInternet == false && c.internet == true;
      case 'newDevice':
        return c.newMacs.isNotEmpty;
      case 'sinrBelow':
        return c.sinr != null && c.sinr! < v;
      case 'rsrpBelow':
        return c.rsrp != null && c.rsrp! < v;
      case 'usageAbove':
        return c.usedTodayMb > v;
      case 'devicesAbove':
        return c.online.length > v;
      case 'time':
        final m = (t['minute'] as num?)?.toInt() ?? 0;
        return c.now.hour * 60 + c.now.minute == m;
      case 'maintEnd':
        return c.maintenanceJustEnded;
      case 'noEvent':
        final kind = '${t['kind'] ?? 'new'}';
        final minutes = (t['minutes'] as num?)?.toInt() ?? 60;
        final since = c.now.subtract(Duration(minutes: minutes));
        return !c.events.any((e) => e.kind == kind && e.at.isAfter(since));
    }
    return false;
  }

  /// (passed, lines saying which conditions held and which didn't).
  static (bool, List<String>) conditions(Map<String, dynamic> r, RuleCtx c) {
    final conds = [for (final x in (r['conds'] as List? ?? const [])) if (x is Map) Map<String, dynamic>.from(x)];
    if (conds.isEmpty) return (true, [L('مفيش شروط إضافية', 'No extra conditions')]);
    final lines = <String>[];
    final results = <bool>[];
    for (final x in conds) {
      final (ok, text) = _cond(x, c);
      results.add(ok);
      lines.add('${ok ? '✓' : '✗'} $text');
    }
    final any = r['logic'] == 'any';
    return (any ? results.any((e) => e) : results.every((e) => e), lines);
  }

  static (bool, String) _cond(Map<String, dynamic> x, RuleCtx c) {
    switch ('${x['type']}') {
      case 'hours':
        final f = (x['from'] as num?)?.toInt() ?? 0, t = (x['to'] as num?)?.toInt() ?? 0;
        final m = c.now.hour * 60 + c.now.minute;
        final ok = f <= t ? m >= f && m < t : m >= f || m < t;
        return (ok, L('الوقت بين ${_hm(f)} و ${_hm(t)}', 'Time between ${_hm(f)} and ${_hm(t)}'));
      case 'days':
        final days = [for (final d in (x['days'] as List? ?? const [])) (d as num).toInt()];
        return (days.contains(c.now.weekday), L('اليوم من الأيام المختارة', 'Today is one of the chosen days'));
      case 'online':
        return (c.online.contains(x['mac']), L('الجهاز ${x['name'] ?? x['mac']} متصل', 'Device ${x['name'] ?? x['mac']} is online'));
      case 'offline':
        return (!c.online.contains(x['mac']), L('الجهاز ${x['name'] ?? x['mac']} مش متصل', 'Device ${x['name'] ?? x['mac']} is offline'));
      case 'internet':
        return (c.internet == true, L('النت شغال', 'Internet is up'));
    }
    return (false, '${x['type']}');
  }

  static String _hm(int m) => '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

  /// Rules that can't work on this router (missing feature).
  static String? unsupported(Map<String, dynamic> r, RouterAdapter router) {
    for (final a in (r['actions'] as List? ?? const [])) {
      final t = a is Map ? '${a['type']}' : '';
      if ((t == 'block' || t == 'unblock') && !router.supports(Feature.block)) return L('الراوتر مش بيدعم قطع النت', 'This router can\'t block devices');
      if (t == 'reboot' && !router.supports(Feature.reboot)) return L('الراوتر مش بيدعم الريستارت من التطبيق', 'This router can\'t be restarted from the app');
    }
    final trig = '${(r['trigger'] as Map?)?['type']}';
    if ((trig == 'sinrBelow' || trig == 'rsrpBelow') && !router.supports(Feature.signal)) return L('الراوتر مش بيدي قراءات الإشارة', 'This router gives no signal readings');
    return null;
  }

  // ---------------------------------------------------------- running

  static final Map<String, int> _samples = {};
  static bool? _prevInternet;
  static Set<String> _seenNew = {};
  static bool _wasInMaint = false;
  static int _lastTimeTick = -1;
  static final List<PendingRun> pending = [];
  static bool _busy = false;

  static RuleCtx ctxOf(AppState s) {
    final newMacs = {for (final d in s.devices) if (s.isNew(d.mac)) d.mac}..removeAll(_seenNew);
    final maint = _inMaintenance(s);
    return RuleCtx(
      internet: s.internetOk,
      prevInternet: _prevInternet,
      online: {for (final d in s.online) d.mac},
      newMacs: newMacs,
      sinr: s.signal?.sinr,
      rsrp: s.signal?.rsrp,
      usedTodayMb: s.usedToday / 1048576,
      now: DateTime.now(),
      events: s.events,
      maintenanceJustEnded: _wasInMaint && !maint,
    );
  }

  static bool _inMaintenance(AppState s) {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final m in s.storage.readList('maint')) {
      final f = (m['from'] as num?)?.toInt() ?? 0, t = (m['to'] as num?)?.toInt() ?? 0;
      if (now >= f && now < t) return true;
    }
    return false;
  }

  static bool _primed = false;

  static Future<void> tick(AppState s) async {
    if (_busy || s.automationPaused) return;
    if (!_primed) {
      // first look: remember the current state without firing anything
      _primed = true;
      _seenNew = {for (final d in s.devices) if (s.isNew(d.mac)) d.mac};
      _prevInternet = s.internetOk;
      _wasInMaint = _inMaintenance(s);
      return;
    }
    final list = rules(s);
    final c = ctxOf(s);
    final minuteNow = c.now.hour * 60 + c.now.minute;
    final newMinute = minuteNow != _lastTimeTick;
    _busy = true;
    try {
      for (final r in list) {
        if (r['on'] == false) continue;
        final trig = '${(r['trigger'] as Map?)?['type']}';
        if (trig == 'time' && !newMinute) continue;
        final hit = triggerHit(r, c);
        final id = '${r['id']}';
        _samples[id] = hit ? (_samples[id] ?? 0) + 1 : 0;
        if (!hit) continue;
        final need = (r['minSamples'] as num?)?.toInt() ?? 1;
        if (_samples[id]! < need) continue;
        // level triggers fire once, then wait until the value recovers
        if (_samples[id]! > need && trig != 'newDevice') continue;
        final (ok, why) = conditions(r, c);
        if (!ok) {
          await _log(s, r, L('ما اتنفذتش: الشروط مش متحققة', 'Skipped: conditions not met'), why);
          continue;
        }
        final bad = unsupported(r, s.router);
        if (bad != null) {
          await _log(s, r, L('مش هتشتغل: $bad', 'Cannot run: $bad'), why);
          continue;
        }
        final day = History.dayKey(c.now);
        final runs = r['runs'] is Map ? Map<String, dynamic>.from(r['runs'] as Map) : <String, dynamic>{};
        final today = runs['day'] == day ? (runs['n'] as num?)?.toInt() ?? 0 : 0;
        final maxDay = (r['maxPerDay'] as num?)?.toInt() ?? 5;
        if (today >= maxDay) {
          await _log(s, r, L('وقفت: وصلت للحد اليومي ($maxDay)', 'Held: daily limit reached ($maxDay)'), why);
          continue;
        }
        r['runs'] = {'day': day, 'n': today + 1};
        r['lastHit'] = c.now.millisecondsSinceEpoch;
        await save(s, r);
        final mode = '${r['mode'] ?? 'run'}';
        if (mode == 'recommend') {
          final msg = L('اقتراح من القاعدة "${r['name']}": ${describeActions(r)}', 'Suggestion from rule "${r['name']}": ${describeActions(r)}');
          s.addEvent('info', msg);
          await _log(s, r, L('اقتراح بس', 'Suggestion only'), why);
          continue;
        }
        final run = PendingRun(r, why, needsOk: mode == 'confirm', at: c.now.add(Duration(seconds: (r['delaySec'] as num?)?.toInt() ?? 0)));
        pending.add(run);
        if (run.needsOk) {
          s.push('schedule', L('قاعدة مستنية موافقتك', 'A rule is waiting for you'), L('"${r['name']}" عايزة تنفذ: ${describeActions(r)}', '"${r['name']}" wants to: ${describeActions(r)}'));
          s.addEvent('info', L('القاعدة "${r['name']}" مستنية موافقتك من شاشة الأتمتة', 'Rule "${r['name']}" is waiting for your OK in Automation'));
        }
      }
      _seenNew = {..._seenNew, ...c.newMacs};
      _prevInternet = c.internet;
      _wasInMaint = _inMaintenance(s);
      _lastTimeTick = minuteNow;
      for (final p in [...pending]) {
        if (!p.needsOk && !p.cancelled && !p.running && !DateTime.now().isBefore(p.at)) unawaited(execute(s, p));
      }
    } finally {
      _busy = false;
    }
  }

  static String describeActions(Map<String, dynamic> r) => [
        for (final a in (r['actions'] as List? ?? const []))
          if (a is Map) '${actionName('${a['type']}')}${a['name'] != null ? ' (${a['name']})' : ''}${a['type'] == 'wait' ? ' ${a['seconds']}s' : ''}'
      ].join(' ← ');

  /// Runs the chain; stops at the first failing step when asked to.
  static Future<void> execute(AppState s, PendingRun p) async {
    p.running = true;
    final r = p.rule;
    final actions = [for (final a in (r['actions'] as List? ?? const [])) if (a is Map) Map<String, dynamic>.from(a)];
    final results = <String>[];
    for (var i = 0; i < actions.length; i++) {
      if (p.cancelled) {
        results.add(L('اتلغت', 'cancelled'));
        break;
      }
      p.step = i;
      s.poke();
      final a = actions[i];
      try {
        switch ('${a['type']}') {
          case 'notify':
            s.push('schedule', '${r['name']}', '${a['text'] ?? ''}');
            s.addEvent('info', '${r['name']}: ${a['text'] ?? ''}');
          case 'telegram':
            s.remote.notify('${r['name']}: ${a['text'] ?? ''}');
          case 'block':
            if (s.neverBlock.contains(a['mac'])) throw L('الجهاز متعلّم "مهم" ومينفعش يتقطع', 'The device is marked essential');
            await s.setBlocked('${a['mac']}', true);
          case 'unblock':
            await s.setBlocked('${a['mac']}', false);
          case 'wait':
            await Future<void>.delayed(Duration(seconds: ((a['seconds'] as num?)?.toInt() ?? 5).clamp(1, 600)));
          case 'reboot':
            await s.router.reboot();
        }
        results.add('✓ ${actionName('${a['type']}')}');
      } catch (e) {
        results.add('✗ ${actionName('${a['type']}')}: $e');
        if (r['stopOnFail'] != false) break;
      }
    }
    p.running = false;
    pending.remove(p);
    await _log(s, r, results.join(' • '), p.why);
    s.poke();
  }

  static String export(List<Map<String, dynamic>> list) => const JsonEncoder.withIndent('  ').convert({'app': 'Router Core', 'rules': list});

  /// Imports rules from another router. Returns (imported, names of rules
  /// whose devices are not on this network and need editing).
  static Future<(int, List<String>)> import(AppState s, String text) async {
    final j = jsonDecode(text);
    if (j is! Map || j['rules'] is! List) throw L('ده مش ملف قواعد من Router Core', 'Not a Router Core rules file');
    final here = {for (final d in s.devices) d.mac, ...s.known};
    final needs = <String>[];
    var n = 0;
    for (final x in j['rules'] as List) {
      if (x is! Map) continue;
      final r = Map<String, dynamic>.from(x)
        ..remove('id')
        ..remove('runs')
        ..remove('lastHit')
        ..['on'] = false;
      final macs = [
        for (final a in (r['actions'] as List? ?? const [])) if (a is Map && a['mac'] != null) '${a['mac']}',
        for (final c in (r['conds'] as List? ?? const [])) if (c is Map && c['mac'] != null) '${c['mac']}',
      ];
      if (macs.any((m) => !here.contains(m))) needs.add('${r['name']}');
      await save(s, r);
      n++;
    }
    return (n, needs);
  }
}

class PendingRun {
  final Map<String, dynamic> rule;
  final List<String> why;
  final bool needsOk;
  final DateTime at;
  bool cancelled = false;
  bool running = false;
  int step = 0;
  PendingRun(this.rule, this.why, {required this.needsOk, required this.at});
}

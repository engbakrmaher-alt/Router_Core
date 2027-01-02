import 'dart:async';

import 'l10n.dart';
import 'platform_bits.dart';
import 'router/router_adapter.dart';
import 'router/safe_router.dart';
import 'services/history.dart';
import 'services/insights.dart';
import 'services/probe.dart';
import 'services/rules_engine.dart';
import 'state.dart';

/// Device tags, notes, IP history, site details, feature flags, change
/// windows and the checks that run after every refresh. Everything is
/// kept on this device in the app's own storage.
class Extras {
  // ------------------------------------------------------------ tags

  static const kTagPresets = ['work', 'study', 'fun', 'guest', 'kids', 'smart', 'critical'];
  static String tagName(String t) => switch (t) {
        'work' => L('شغل', 'Work'),
        'study' => L('مذاكرة', 'Study'),
        'fun' => L('ترفيه', 'Fun'),
        'guest' => L('ضيف', 'Guest'),
        'kids' => L('أطفال', 'Kids'),
        'smart' => L('جهاز ذكي', 'Smart device'),
        'critical' => L('شغل مهم', 'Critical'),
        _ => t,
      };

  static Map<String, dynamic> _o(AppState s, String k) => s.storage.readObject(k);
  static Future<void> _w(AppState s, String k, Map<String, dynamic> v) => s.storage.writeObject(k, v);

  /// Tags still valid now: [{t, until?}].
  static List<Map<String, dynamic>> tagsOf(AppState s, String mac) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return [
      for (final x in (_o(s, 'devTags')[mac] as List? ?? const []))
        if (x is Map && ((x['until'] as num?)?.toInt() ?? now + 1) > now) Map<String, dynamic>.from(x)
    ];
  }

  static Future<void> addTag(AppState s, String mac, String tag, {DateTime? until}) async {
    final all = _o(s, 'devTags');
    final list = [for (final x in tagsOf(s, mac)) if (x['t'] != tag) x];
    list.add({'t': tag, if (until != null) 'until': until.millisecondsSinceEpoch});
    all[mac] = list;
    await _w(s, 'devTags', all);
  }

  static Future<void> removeTag(AppState s, String mac, String tag) async {
    final all = _o(s, 'devTags');
    all[mac] = [for (final x in tagsOf(s, mac)) if (x['t'] != tag) x];
    await _w(s, 'devTags', all);
  }

  static Set<String> macsWithTag(AppState s, String tag) =>
      {for (final e in _o(s, 'devTags').keys) if (tagsOf(s, e).any((x) => x['t'] == tag)) e};

  static Set<String> allTags(AppState s) => {for (final k in _o(s, 'devTags').keys) for (final x in tagsOf(s, k)) '${x['t']}'};

  /// Imports tags from {mac: [tag,...]}; returns (added, conflicts).
  static Future<(int, List<String>)> importTags(AppState s, Map<String, dynamic> j) async {
    var added = 0;
    final conflicts = <String>[];
    for (final e in j.entries) {
      final mac = tryMac(e.key);
      if (mac == null || e.value is! List) {
        conflicts.add(e.key);
        continue;
      }
      final have = {for (final x in tagsOf(s, mac)) '${x['t']}'};
      for (final t in e.value as List) {
        if (have.contains('$t')) {
          conflicts.add('$mac: $t');
        } else {
          await addTag(s, mac, '$t');
          added++;
        }
      }
    }
    return (added, conflicts);
  }

  // ------------------------------------------------------------ notes

  static String note(AppState s, String mac) => '${_o(s, 'devNotes')[mac] ?? ''}';
  static Future<void> setNote(AppState s, String mac, String text) async {
    final n = _o(s, 'devNotes');
    if (text.trim().isEmpty) {
      n.remove(mac);
    } else {
      n[mac] = text.trim();
    }
    await _w(s, 'devNotes', n);
  }

  // ------------------------------------------------------------ IP history

  static List<Map<String, dynamic>> ipHistory(AppState s, String mac) =>
      [for (final x in (_o(s, 'ipHist')[mac] as List? ?? const [])) if (x is Map) Map<String, dynamic>.from(x)];

  static Future<void> _trackIps(AppState s) async {
    final h = _o(s, 'ipHist');
    var changed = false;
    for (final d in s.devices) {
      final list = [for (final x in (h[d.mac] as List? ?? const [])) if (x is Map) Map<String, dynamic>.from(x)];
      if (list.isNotEmpty && list.last['ip'] == d.ip) continue;
      list.add({'ip': d.ip, 'at': DateTime.now().millisecondsSinceEpoch});
      if (list.length > 20) list.removeRange(0, list.length - 20);
      h[d.mac] = list;
      changed = true;
    }
    if (changed) await _w(s, 'ipHist', h);
  }

  // ------------------------------------------------------------ merge / split

  /// {secondMac: primaryMac} — records the user joined by hand.
  static Map<String, String> merges(AppState s) => {for (final e in _o(s, 'merges').entries) e.key: '${e.value}'};
  static String primaryOf(AppState s, String mac) => merges(s)[mac] ?? mac;
  static Set<String> mergedInto(AppState s, String primary) => {for (final e in merges(s).entries) if (e.value == primary) e.key};

  static Future<void> merge(AppState s, String primary, String other) async {
    if (primary == other) return;
    final m = _o(s, 'merges');
    m[other] = primary;
    for (final e in m.entries.toList()) {
      if (e.value == other) m[e.key] = primary;
    }
    await _w(s, 'merges', m);
    s.addEvent('info', L('اتدمج سجل ${s.nameOf(other)} مع ${s.nameOf(primary)}', 'Merged ${s.nameOf(other)} into ${s.nameOf(primary)}'));
  }

  /// Undoes a merge. Sessions were never touched, so nothing is lost.
  static Future<void> split(AppState s, String other) async {
    final m = _o(s, 'merges')..remove(other);
    await _w(s, 'merges', m);
  }

  // ------------------------------------------------------------ smart devices

  /// {important, offlineMin, maintFrom, maintTo, fw, power, conn, support}
  static Map<String, dynamic> smart(AppState s, String mac) => Map<String, dynamic>.from(_o(s, 'smartDev')[mac] as Map? ?? const {});
  static Future<void> setSmart(AppState s, String mac, Map<String, dynamic> v) async {
    final all = _o(s, 'smartDev');
    all[mac] = v;
    await _w(s, 'smartDev', all);
  }

  static bool inWindow(int nowMin, int? from, int? to) {
    if (from == null || to == null) return false;
    return from <= to ? nowMin >= from && nowMin < to : nowMin >= from || nowMin < to;
  }

  static final Set<String> _smartWarned = {};

  static void _smartOffline(AppState s) {
    final now = DateTime.now();
    final nowMin = now.hour * 60 + now.minute;
    final online = {for (final d in s.online) d.mac};
    for (final e in _o(s, 'smartDev').entries) {
      final v = e.value is Map ? e.value as Map : const {};
      if (v['important'] != true) continue;
      if (inWindow(nowMin, (v['maintFrom'] as num?)?.toInt(), (v['maintTo'] as num?)?.toInt())) continue;
      if (online.contains(e.key)) {
        _smartWarned.remove(e.key);
        continue;
      }
      final last = s.history.sessionsOf(e.key).firstOrNull?.end;
      if (last == null) continue;
      final gone = now.difference(DateTime.fromMillisecondsSinceEpoch(last)).inMinutes;
      final limit = (v['offlineMin'] as num?)?.toInt() ?? 30;
      if (gone >= limit && _smartWarned.add(e.key)) {
        final msg = L('الجهاز المهم "${s.nameOf(e.key)}" مش متصل بقاله $gone دقيقة', 'Important device "${s.nameOf(e.key)}" has been offline for $gone minutes');
        s.addEvent('info', msg);
        s.push('newDevice', L('جهاز مهم اختفى', 'Important device offline'), msg);
      }
    }
  }

  // ------------------------------------------------------------ sites

  /// {type: home|work|test, ref: mac, reason, workFrom, workTo, note, temp, archived, short}
  static Map<String, dynamic> site(AppState s, [String? host]) =>
      Map<String, dynamic>.from(_o(s, 'siteMeta')[host ?? s.router.host] as Map? ?? const {});
  static Future<void> setSite(AppState s, Map<String, dynamic> v, [String? host]) async {
    final all = _o(s, 'siteMeta');
    all[host ?? s.router.host] = v;
    await _w(s, 'siteMeta', all);
  }

  static String siteTypeName(String? t) => switch (t) {
        'work' => L('شغل', 'Work'),
        'test' => L('شبكة تجارب', 'Test network'),
        _ => L('بيت', 'Home'),
      };

  /// Short label used as a prefix in notifications ("[Office] ...").
  static String siteShort(AppState s) => '${site(s)['short'] ?? ''}'.trim();

  // ------------------------------------------------------------ feature flags

  static const kFlags = {
    'latencyLab': ('معمل الاستجابة', 'Latency lab'),
    'rules2': ('الأتمتة المتقدمة', 'Advanced automation'),
    'dnsCompare': ('مقارنة خوادم DNS', 'DNS server comparison'),
    'signalSpots': ('قياس أماكن الراوتر', 'Router placement survey'),
  };
  static bool flag(AppState s, String name) => _o(s, 'flags')[name] != false;
  static Future<void> setFlag(AppState s, String name, bool on) async => _w(s, 'flags', {..._o(s, 'flags'), name: on});

  // ------------------------------------------------------------ change window

  /// {on, from, to, days:[1..7], emergencyUntil}
  static Map<String, dynamic> changeWindow(AppState s) => _o(s, 'changeWindow');
  static Future<void> setChangeWindow(AppState s, Map<String, dynamic> v) => _w(s, 'changeWindow', v);

  /// Null when a change is allowed now, otherwise the reason.
  static String? changeBlocked(AppState s, [DateTime? at]) {
    final w = changeWindow(s);
    if (w['on'] != true) return null;
    final now = at ?? DateTime.now();
    if (((w['emergencyUntil'] as num?)?.toInt() ?? 0) > now.millisecondsSinceEpoch) return null;
    final days = [for (final d in (w['days'] as List? ?? const [1, 2, 3, 4, 5, 6, 7])) (d as num).toInt()];
    final m = now.hour * 60 + now.minute;
    if (days.contains(now.weekday) && inWindow(m, (w['from'] as num?)?.toInt(), (w['to'] as num?)?.toInt())) return null;
    return L('التغييرات مسموحة بس في الفترة اللي حددتها (${_hm((w['from'] as num?)?.toInt() ?? 0)} - ${_hm((w['to'] as num?)?.toInt() ?? 0)}). لو الموضوع طارئ فعّل "تغيير طارئ" من الإعدادات.',
        'Changes are only allowed in your window (${_hm((w['from'] as num?)?.toInt() ?? 0)} - ${_hm((w['to'] as num?)?.toInt() ?? 0)}). For an emergency, turn on "Emergency change" in Settings.');
  }

  static String _hm(int m) => '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

  /// Opens a one-hour emergency window; it is logged for later review.
  static Future<void> emergency(AppState s, String reason) async {
    await setChangeWindow(s, {...changeWindow(s), 'emergencyUntil': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch});
    await logAction(s, 'emergency', reason);
    s.addEvent('security', L('تغيير طارئ اتفتح لمدة ساعة: $reason', 'Emergency change opened for one hour: $reason'));
  }

  // ------------------------------------------------------------ refused / audit log

  static List<Map<String, dynamic>> refused(AppState s) => s.storage.readList('refusedOps');
  static Future<void> logRefused(AppState s, String what, String why) async {
    final l = refused(s)..insert(0, {'at': DateTime.now().millisecondsSinceEpoch, 'what': what, 'why': why});
    if (l.length > 100) l.removeRange(100, l.length);
    await s.storage.writeList('refusedOps', l);
  }

  static List<Map<String, dynamic>> actions(AppState s) => s.storage.readList('actionLog');
  static Future<void> logAction(AppState s, String kind, String text) async {
    final l = actions(s)..insert(0, {'at': DateTime.now().millisecondsSinceEpoch, 'kind': kind, 'text': text});
    if (l.length > 200) l.removeRange(200, l.length);
    await s.storage.writeList('actionLog', l);
  }

  /// Connects the router wrapper to the change window and refusal log.
  static void attach(AppState s) {
    NetGate.offline = offline(s);
    final r = s.router;
    if (r is! SafeRouter) return;
    r.gate = () => changeBlocked(s);
    r.onRefused = (what, why) => unawaited(logRefused(s, what, why));
    r.onDone = (what) => unawaited(logAction(s, 'change', what));
  }

  // ------------------------------------------------------------ data collection

  /// {paused, signal:false to stop signal history}
  static Map<String, dynamic> collect(AppState s) => _o(s, 'collect');
  static bool collectionPaused(AppState s) {
    final c = collect(s);
    final until = (c['pausedUntil'] as num?)?.toInt();
    if (until != null && until < DateTime.now().millisecondsSinceEpoch) return false;
    return c['paused'] == true;
  }

  static bool collectSignal(AppState s) => collect(s)['signal'] != false;

  // ------------------------------------------------------------ offline mode

  /// When on, the app makes no internet calls of its own (updates, speed
  /// tests, Telegram, webhooks). Local router control keeps working.
  static bool offline(AppState s) => _o(s, 'privacy2')['offline'] == true;
  static Future<void> setOffline(AppState s, bool v) {
    NetGate.offline = v;
    return _w(s, 'privacy2', {..._o(s, 'privacy2'), 'offline': v});
  }

  // ------------------------------------------------------------ baseline

  static Map<String, dynamic> baseline(AppState s) => _o(s, 'netBaseline');

  /// Gateway latency before the first admin change, so later changes can be
  /// compared with how the network was.
  static Future<void> ensureBaseline(AppState s) async {
    if (baseline(s).isNotEmpty) return;
    await saveBaseline(s, auto: true);
  }

  static Future<Map<String, dynamic>> saveBaseline(AppState s, {bool auto = false}) async {
    final g = await Probe.tcpSeries(s.router.host, 80, count: 5, warmup: 1, gap: const Duration(milliseconds: 150));
    final sum = summarize(g);
    final b = {
      'at': DateTime.now().millisecondsSinceEpoch,
      'auto': auto,
      'gatewayMs': sum.median,
      'gatewayP95': sum.p95,
      'rsrp': s.signal?.rsrp,
      'sinr': s.signal?.sinr,
      'devices': s.online.length,
    };
    await _w(s, 'netBaseline', b);
    return b;
  }

  // ------------------------------------------------------------ checks after each refresh

  static DateTime? _lastOk;
  static bool _staleWarned = false;
  static String? _lastOperator;
  static double? _lastFlow;
  static bool? _lastInternet;

  /// Called on every refresh, also when it failed.
  static void tick(AppState s) {
    final now = DateTime.now();
    if (s.error == null) {
      _lastOk = now;
      _staleWarned = false;
    } else if (_lastOk != null && now.difference(_lastOk!).inMinutes >= 10 && !_staleWarned) {
      _staleWarned = true;
      final msg = L('القراءات وقفت: آخر قراءة سليمة من ${now.difference(_lastOk!).inMinutes} دقيقة', 'Readings stopped: the last good reading was ${now.difference(_lastOk!).inMinutes} minutes ago');
      s.addEvent('info', msg);
      s.push('outage', L('مصدر القياسات وقف', 'Measurements stopped'), msg);
    }
    unawaited(RulesEngine.tick(s));
  }

  static DateTime? get lastGoodReading => _lastOk;

  /// Called after a successful refresh.
  static void afterRefresh(AppState s) {
    unawaited(_trackIps(s));
    _smartOffline(s);
    _operator(s);
    _counter(s);
    _outageSignal(s);
    _reviewRules(s);
  }

  static void _operator(AppState s) {
    final op = s.status?.operatorName.trim() ?? '';
    if (op.isEmpty) return;
    final saved = '${_o(s, 'lineInfo')['operator'] ?? ''}';
    _lastOperator ??= saved.isEmpty ? op : saved;
    if (op != _lastOperator) {
      final msg = L('مزود الخدمة اتغيّر من $_lastOperator لـ $op', 'Provider changed from $_lastOperator to $op');
      s.addEvent('config', msg);
      s.push('configChange', L('تغيير في الخط', 'Line changed'), msg);
      _lastOperator = op;
    }
    if (saved != op) unawaited(_w(s, 'lineInfo', {..._o(s, 'lineInfo'), 'operator': op}));
  }

  /// Logs when the router's own counter goes back (restart or reset).
  static void _counter(AppState s) {
    final f = s.signal?.flowDownMb;
    if (f == null || f <= 0) return;
    if (_lastFlow != null && f + 1 < _lastFlow!) {
      final l = s.storage.readList('counterLog')
        ..insert(0, {'at': DateTime.now().millisecondsSinceEpoch, 'before': _lastFlow, 'after': f});
      if (l.length > 50) l.removeRange(50, l.length);
      unawaited(s.storage.writeList('counterLog', l));
      s.addEvent('info', L('عداد الراوتر اتصفّر (ريستارت أو إعادة ضبط). التطبيق كمّل الحساب من آخر قراءة.', 'The router counter reset (restart). The app continued from the last reading.'));
    }
    _lastFlow = f;
  }

  /// Saves the signal at the moment the internet drops (for cellular lines).
  static void _outageSignal(AppState s) {
    final ok = s.internetOk;
    if (ok == null) return;
    if (_lastInternet == true && ok == false) {
      final l = s.storage.readList('outageSignal')
        ..insert(0, {'at': DateTime.now().millisecondsSinceEpoch, 'rsrp': s.signal?.rsrp, 'sinr': s.signal?.sinr, 'rsrq': s.signal?.rsrq, 'type': s.signal?.networkType});
      if (l.length > 100) l.removeRange(100, l.length);
      unawaited(s.storage.writeList('outageSignal', l));
    }
    _lastInternet = ok;
  }

  static DateTime _lastReview = DateTime(2000);
  static void _reviewRules(AppState s) {
    if (DateTime.now().difference(_lastReview).inHours < 12) return;
    _lastReview = DateTime.now();
    for (final r in RulesEngine.rules(s)) {
      final review = (r['review'] as num?)?.toInt();
      final last = (r['lastHit'] as num?)?.toInt() ?? (r['created'] as num?)?.toInt() ?? 0;
      final stale = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(last)).inDays >= 30;
      final due = review != null && review < DateTime.now().millisecondsSinceEpoch;
      if ((stale || due) && r['reviewWarned'] != History.dayKey(DateTime.now())) {
        r['reviewWarned'] = History.dayKey(DateTime.now());
        unawaited(RulesEngine.save(s, r));
        s.addEvent('info', due
            ? L('ميعاد مراجعة القاعدة "${r['name']}" جه', 'Time to review the rule "${r['name']}"')
            : L('القاعدة "${r['name']}" ما اشتغلتش من شهر. لسه محتاجها؟', 'The rule "${r['name']}" hasn\'t run in a month. Still needed?'));
      }
    }
  }

  // ------------------------------------------------------------ storage sizes

  static const kCategories = {
    'history': ('سجل الاستهلاك والإشارة والجلسات', 'Usage, signal and sessions'),
    'events': ('التنبيهات', 'Alerts'),
    'snapshots': ('نسخ إعدادات الراوتر', 'Router snapshots'),
    'speedTests': ('اختبارات السرعة', 'Speed tests'),
    'dnsTests': ('اختبارات DNS', 'DNS tests'),
    'latencyRuns': ('معمل الاستجابة', 'Latency lab'),
    'reports': ('التقارير', 'Reports'),
    'rulesLog': ('سجل الأتمتة', 'Automation log'),
    'ipHist': ('سجل عناوين الأجهزة', 'Device IP history'),
    'wanLog': ('سجل العنوان الخارجي', 'WAN IP log'),
    'apiLog': ('سجل الربط', 'Integration log'),
    'actionLog': ('سجل العمليات', 'Action log'),
    'refusedOps': ('العمليات المرفوضة', 'Refused actions'),
    'signalSpots': ('قياسات الأماكن', 'Placement survey'),
    'handover': ('ملاحظات التسليم', 'Handover notes'),
  };

  static int sizeOf(AppState s, String key) {
    final l = s.storage.readList(key);
    if (l.isNotEmpty) return l.toString().length;
    return s.storage.readObject(key).toString().length;
  }
}

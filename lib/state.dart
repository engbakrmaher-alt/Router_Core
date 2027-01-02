import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'router/router_adapter.dart';
import 'services/api_server.dart';
import 'services/history.dart';
import 'services/notifier.dart';
import 'services/telegram.dart';
import 'services/widget_sync.dart';
import 'storage.dart';
import 'l10n.dart';
import 'prefs.dart';
import 'records.dart';
import 'router/safe_router.dart';
import 'services/router_backup.dart';
import 'package:crypto/crypto.dart';
import 'dart:convert';
import 'extras.dart';

/// One family member / group of devices with its own schedules.
class Profile {
  String id;
  String name;
  int avatar; // index into kAvatars
  List<String> macs;
  List<Schedule> schedules;
  bool paused;
  int dailyMinutes; // 0 = no limit
  int extraUntil = 0; // ms: temporary exception until this time

  Profile({
    required this.id,
    required this.name,
    this.avatar = 0,
    List<String>? macs,
    List<Schedule>? schedules,
    this.paused = false,
    this.dailyMinutes = 0,
  })  : macs = macs ?? [],
        schedules = schedules ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'avatar': avatar,
        'macs': macs,
        'schedules': [for (final s in schedules) s.toJson()],
        'paused': paused,
        'dailyMinutes': dailyMinutes,
        'extraUntil': extraUntil,
      };

  static Profile fromJson(Map<String, dynamic> j) => Profile(
        id: '${j['id']}',
        name: '${j['name'] ?? ''}',
        avatar: (j['avatar'] as num?)?.toInt() ?? 0,
        macs: [for (final m in (j['macs'] as List? ?? [])) '$m'],
        schedules: [
          for (final s in (j['schedules'] as List? ?? []))
            if (s is Map) Schedule.fromJson(Map<String, dynamic>.from(s))
        ],
        paused: j['paused'] == true,
        dailyMinutes: (j['dailyMinutes'] as num?)?.toInt() ?? 0,
      )..extraUntil = (j['extraUntil'] as num?)?.toInt() ?? 0;
}

/// Internet off between [start] and [end] (minutes of the day) on [days]
/// (1 = Monday ... 7 = Sunday). Crossing midnight is allowed (22:00 → 07:00).
class Schedule {
  String name;
  List<int> days;
  int start;
  int end;
  bool enabled;
  bool holidayOff; // skipped on days marked as holidays
  String? from; // yyyy-mm-dd, optional date range (e.g. a trip)
  String? to;

  Schedule({required this.name, required this.days, required this.start, required this.end, this.enabled = true, this.holidayOff = false, this.from, this.to});

  Map<String, dynamic> toJson() =>
      {'name': name, 'days': days, 'start': start, 'end': end, 'enabled': enabled, 'holidayOff': holidayOff, 'from': from, 'to': to};

  static Set<String> holidays = {};

  static String _key(DateTime t) => '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

  /// Start minute of the next activation today, for the "5 minutes left" warning.
  bool startsWithin(DateTime t, int minutes) {
    if (!enabled || start == end || !days.contains(t.weekday) || !_dateOk(t)) return false;
    final m = t.hour * 60 + t.minute;
    return start > m && start - m <= minutes;
  }

  bool _dateOk(DateTime t) {
    final k = _key(t);
    if (from != null && from!.isNotEmpty && k.compareTo(from!) < 0) return false;
    if (to != null && to!.isNotEmpty && k.compareTo(to!) > 0) return false;
    if (holidayOff && holidays.contains(k)) return false;
    return true;
  }

  static Schedule fromJson(Map<String, dynamic> j) => Schedule(
        name: '${j['name'] ?? ''}',
        days: [for (final d in (j['days'] as List? ?? [])) (d as num).toInt()],
        start: (j['start'] as num?)?.toInt() ?? 0,
        end: (j['end'] as num?)?.toInt() ?? 0,
        enabled: j['enabled'] != false,
        holidayOff: j['holidayOff'] == true,
        from: j['from'] as String?,
        to: j['to'] as String?,
      );

  bool activeAt(DateTime t) {
    if (!enabled || start == end) return false;
    final base = start < end || t.hour * 60 + t.minute >= start ? t : t.subtract(const Duration(days: 1));
    if (!_dateOk(base)) return false;
    final m = t.hour * 60 + t.minute;
    if (start < end) return days.contains(t.weekday) && m >= start && m < end;
    // Crosses midnight: the evening part belongs to today, the morning part to yesterday.
    if (m >= start) return days.contains(t.weekday);
    final yesterday = t.weekday == 1 ? 7 : t.weekday - 1;
    return m < end && days.contains(yesterday);
  }
}

class AppEvent {
  final DateTime at;
  final String kind; // new, block, unblock, schedule, info
  final String text;
  bool read;
  AppEvent(this.at, this.kind, this.text, {this.read = false});

  /// 0 = info, 1 = warning, 2 = critical
  int get level => switch (kind) {
        'new' || 'config' || 'conflict' => 1,
        'outage' || 'security' => 2,
        _ => 0,
      };

  Map<String, dynamic> toJson() => {'at': at.millisecondsSinceEpoch, 'kind': kind, 'text': text, 'read': read};
  static AppEvent fromJson(Map<String, dynamic> j) => AppEvent(
      DateTime.fromMillisecondsSinceEpoch((j['at'] as num?)?.toInt() ?? 0), '${j['kind']}', '${j['text']}',
      read: j['read'] == true);
}

class SpeedSample {
  final double down; // bits per second
  final double up;
  SpeedSample(this.down, this.up);
}

/// Everything the screens show, refreshed from the router every few seconds.
class AppState extends ChangeNotifier {
  final RouterAdapter router;
  final AppStorage storage;
  final void Function(String message) onSessionLost;
  final void Function(String message) onAlert;

  AppState({required this.router, required this.storage, required this.onSessionLost, required this.onAlert}) {
    aliases = storage.aliases;
    known = storage.knownMacs;
    pauses = storage.pauses;
    profiles = [for (final p in storage.readList('profiles')) Profile.fromJson(p)];
    events = [for (final e in storage.readList('events')) AppEvent.fromJson(e)];
    _scheduleBlocked = (storage.readObject('schedBlocked')['macs'] as List? ?? []).map((e) => '$e').toSet();
    history = History(storage);
    remote = TelegramRemote(this);
    Schedule.holidays = holidays;
    final r = router;
    if (r is SafeRouter) {
      r.beforeRisky = () async {
        await takeSnapshot(L('قبل تغيير', 'Before a change'));
        try {
          await Extras.ensureBaseline(this);
        } catch (_) {}
      };
    }
    Extras.attach(this);
  }

  late final api = ApiServer(this);
  late final speedTests = Records(storage, 'speedTests', max: 200);
  late final equipment = Records(storage, 'equipment');
  late final tickets = Records(storage, 'tickets');
  late final contacts = Records(storage, 'contacts');
  late final payments = Records(storage, 'payments');
  late final addons = Records(storage, 'addons');
  late final services = Records(storage, 'services');
  late final manuals = Records(storage, 'manuals');

  late final History history;
  late final TelegramRemote remote;

  // ---- data
  RouterStatus? status;
  Map<String, StationInfo> stations = {};
  final Map<String, List<int>> rssiHistory = {};
  Set<String> get favorites => {for (final e in (storage.readObject('favs')['macs'] as List? ?? const [])) '$e'};
  Map<String, int> get customIcons =>
      {for (final e in storage.readObject('icons').entries) e.key: (e.value as num).toInt()};
  SystemInfo? system;
  bool? internetOk; // null = not checked yet
  DateTime? internetCheckedAt;
  SignalInfo? signal;
  List<ConnectedDevice> devices = [];
  Set<String> blocked = {};
  Set<String> known = {};
  Map<String, String> aliases = {};
  Map<String, int> pauses = {};
  Set<String> myIps = {};
  List<Profile> profiles = [];
  List<AppEvent> events = [];
  final List<SpeedSample> speedHistory = [];
  SpeedSample speed = SpeedSample(0, 0);
  WanTraffic? _lastTraffic;
  Set<String> _scheduleBlocked = {};
  final Set<String> working = {};

  bool loading = true;
  String? error;
  bool _refreshing = false;
  Timer? _fast;
  Timer? _slow;
  bool _disposed = false;

  // ---------------------------------------------------------------- life

  void start() {
    Notifier.init();
    if (remote.enabled) remote.start();
    _loadMyIps();
    refresh();
    _startTimers();
  }

  bool background = false;

  void _startTimers() {
    _fast?.cancel();
    _slow?.cancel();
    final slowEvery = background ? 60 : (Prefs.lowData ? 45 : 15);
    if (!background) _fast = Timer.periodic(Duration(seconds: Prefs.lowData ? 15 : 3), (_) => _tickSpeed());
    _slow = Timer.periodic(Duration(seconds: slowEvery), (_) => _slowTick());
  }

  /// Slower refresh in the background and on metered connections.
  void setBackground(bool v) {
    if (background == v) return;
    background = v;
    _startTimers();
  }

  void applyDataMode() => _startTimers();

  int _errorStreak = 0;
  int _skip = 0;

  /// Backs off after repeated failures: 1, 2, 4, 8 ticks.
  void _slowTick() {
    if (_skip > 0) {
      _skip--;
      return;
    }
    refresh(silent: true);
  }

  DateTime? lastSuccess;

  void stop() {
    _fast?.cancel();
    _slow?.cancel();
    remote.stop();
    api.stop();
    history.save();
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Lets helpers outside this class ask the screens to redraw.
  void poke() => _notify();

  Future<void> _loadMyIps() async {
    try {
      final ifaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      myIps = {for (final i in ifaces) for (final a in i.addresses) a.address};
      _notify();
    } catch (_) {}
  }

  /// Runs [action]; logs in again once with the saved password if the
  /// session ended. A refused login is never retried.
  Future<T> guarded<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on RouterException catch (e) {
      if (e.kind != RouterErrorKind.notAuthorized) rethrow;
      final pass = await storage.readPassword();
      if (pass == null || pass.isEmpty) {
        stop();
        onSessionLost(tr('الجلسة انتهت. ادخل تاني.'));
        rethrow;
      }
      await router.login(storage.username, pass);
      return await action();
    }
  }

  // ------------------------------------------------------------- refresh

  Future<void> refresh({bool silent = false}) async {
    if (_refreshing) return;
    _refreshing = true;
    if (!silent) {
      error = null;
      _notify();
    }
    try {
      await guarded(() async {
        await _restoreExpiredPauses();
        final r = await Future.wait([router.status(), router.devices(), router.blockedMacs()]);
        status = r[0] as RouterStatus;
        final list = r[1] as List<ConnectedDevice>;
        blocked = r[2] as Set<String>;
        await _checkNewDevices(list);
        devices = list;
        try {
          signal = await router.signal();
          _updateUsage();
        } catch (_) {}
        try {
          system = await router.systemInfo();
        } catch (_) {}
        if (router.supports(Feature.stations)) {
          try {
            stations = {for (final st in await router.stations()) st.mac: st};
            for (final st in stations.values) {
              if (st.rssi == null) continue;
              final l = rssiHistory.putIfAbsent(st.mac, () => []);
              l.add(st.rssi!);
              if (l.length > 240) l.removeAt(0);
            }
          } catch (_) {}
        }
        await _autoRules(list);
        await _enforceSchedules();
      });
      _afterRefresh();
      unawaited(_checkInternet());
      error = null;
      _errorStreak = 0;
      lastSuccess = DateTime.now();
    } on RouterException catch (e) {
      error = e.message;
      _errorStreak++;
      _skip = math.min(8, 1 << math.min(_errorStreak - 1, 3)) - 1;
    } catch (e) {
      error = trf('حصل خطأ: {0}', [e]);
    } finally {
      _refreshing = false;
      loading = false;
      try {
        Extras.tick(this);
      } catch (_) {}
      _notify();
    }
  }

  Future<void> _checkInternet() async {
    bool ok;
    try {
      final r = await InternetAddress.lookup('one.one.one.one').timeout(Duration(seconds: 5));
      ok = r.isNotEmpty;
    } catch (_) {
      ok = false;
    }
    if (internetOk == true && !ok) {
      addEvent('outage', tr('النت فصل'));
      history.outageStart();
      push('outage', L('النت فصل', 'Internet down'), L('الراوتر شغال بس مفيش نت', 'The router is up but there is no internet'));
    }
    if (internetOk == false && ok) {
      history.outageEnd();
      final o = history.outages.isEmpty ? null : history.outages.last;
      addEvent('outage', o == null ? tr('النت رجع') : L('النت رجع بعد ${o.length.inMinutes} دقيقة', 'Internet back after ${o.length.inMinutes} min'));
    }
    if (internetOk == null && !ok) history.outageStart();
    internetOk = ok;
    internetCheckedAt = DateTime.now();
    _notify();
  }

  /// Remaining quota in bytes (null when no plan is set).
  double? get remainingBytes {
    final q = totalQuotaGb;
    if (q <= 0) return null;
    final r = q * 1024 * 1024 * 1024 - planUsedBytes;
    return r < 0 ? 0 : r;
  }

  /// Main plan plus add-on bundles that haven't expired.
  double get totalQuotaGb {
    final now = DateTime.now().millisecondsSinceEpoch;
    var extra = 0.0;
    for (final a in addons.all) {
      if (((a['expires'] as num?)?.toInt() ?? 0) > now) extra += (a['gb'] as num?)?.toDouble() ?? 0;
    }
    return storage.quotaGb + extra;
  }

  Set<String> get excludedDays => {for (final e in (storage.readObject('excluded')['days'] as List? ?? const [])) '$e'};
  Future<void> setExcludedDays(Set<String> d) async => storage.writeObject('excluded', {'days': d.toList()});

  /// Usage that counts against the plan (days the provider doesn't count removed).
  double get planUsedBytes {
    var v = usedBytes;
    for (final d in excludedDays) {
      final dt = DateTime.tryParse(d);
      if (dt != null && !dt.isBefore(periodStart) && dt.isBefore(periodEnd)) v -= history.daily[d] ?? 0;
    }
    return v < 0 ? 0 : v;
  }

  int get daysToRenewal => periodEnd.difference(DateTime.now()).inDays + 1;

  Future<void> _tickSpeed() async {
    if (_refreshing) return;
    try {
      final t = await router.traffic();
      _logWan(t.wanIp);
      wanUptime = t.uptimeSeconds > 0 ? t.uptimeSeconds : null;
      final prev = _lastTraffic;
      _lastTraffic = t;
      if (prev != null) {
        final secs = t.at.difference(prev.at).inMilliseconds / 1000;
        if (secs > 0.5 && t.rxBytes >= prev.rxBytes && t.txBytes >= prev.txBytes) {
          speed = SpeedSample((t.rxBytes - prev.rxBytes) * 8 / secs, (t.txBytes - prev.txBytes) * 8 / secs);
          speedHistory.add(speed);
          if (speedHistory.length > 40) speedHistory.removeAt(0);
          _notify();
        }
      }
    } catch (_) {
      // Speed is a nice-to-have; the 15 s refresh reports real problems.
    }
  }

  Future<void> _checkNewDevices(List<ConnectedDevice> list) async {
    if (!storage.hasKnownList) {
      await storage.addKnown(list.map((d) => d.mac));
      known = storage.knownMacs;
      return;
    }
    final fresh = [for (final d in list) if (!known.contains(d.mac)) d];
    final seen = devices.map((d) => d.mac).toSet();
    for (final d in fresh) {
      if (seen.contains(d.mac)) continue; // already announced this run
      addEvent('new', trf('جهاز جديد اتصل: {0} ({1})', [nameOf(d.mac, d.hostname), d.ip]));
      if (storage.newDeviceAlerts && notifyOn('newDevice')) {
        final msg = trf('جهاز جديد اتصل بالشبكة: {0} ({1})', [nameOf(d.mac, d.hostname), d.ip]);
        onAlert(msg);
        push('newDevice', tr('جهاز جديد على الشبكة'), msg);
        remote.notify(msg);
      }
    }
  }

  Future<void> _restoreExpiredPauses() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final e in Map<String, int>.from(pauses).entries) {
      if (e.value <= now) {
        await router.unblock(e.key);
        await storage.clearPause(e.key);
        addEvent('unblock', trf('انتهى الإيقاف المؤقت: {0}', [nameOf(e.key)]));
      }
    }
    pauses = storage.pauses;
  }

  // ------------------------------------------------------------ helpers

  String nameOf(String mac, [String? hostname]) {
    final n = _rawName(mac, hostname);
    if (!Prefs.privacy.value || n.isEmpty) return n;
    return '${String.fromCharCode(n.runes.first)}•••';
  }

  String _rawName(String mac, [String? hostname]) {
    final a = aliases[mac];
    if (a != null && a.isNotEmpty) return a;
    hostname ??= devices.where((d) => d.mac == mac).map((d) => d.hostname).firstOrNull;
    if (hostname != null && hostname.isNotEmpty && hostname != '*') return hostname;
    return tr('جهاز غير معروف');
  }

  bool isMine(ConnectedDevice d) => myIps.contains(d.ip);
  bool isNew(String mac) => !known.contains(mac);
  List<ConnectedDevice> get online => [for (final d in devices) if (!blocked.contains(d.mac)) d];
  int get unknownCount => devices.where((d) => isNew(d.mac)).length;

  /// 0..100 overall score for the home "health" card.
  int get healthScore {
    var score = 100;
    final lvl = status?.signalLevel ?? signal?.level ?? 0;
    score -= (5 - lvl.clamp(0, 5)) * 8;
    score -= unknownCount * 10;
    if (status?.simReady == false) score -= 30;
    if (error != null) score -= 40;
    return score.clamp(0, 100);
  }

  void addEvent(String kind, String text) {
    final ev = AppEvent(DateTime.now(), kind, text);
    events.insert(0, ev);
    api.onEvent(ev);
    if (events.length > 100) events.removeRange(100, events.length);
    storage.writeList('events', [for (final e in events) e.toJson()]);
    _notify();
  }

  Future<void> clearEvents() async {
    events.clear();
    await storage.writeList('events', []);
    _notify();
  }

  Future<void> rename(String mac, String name) async {
    await storage.setAlias(mac, name);
    aliases = storage.aliases;
    _notify();
  }

  Future<void> markKnown(Iterable<String> macs) async {
    await storage.addKnown(macs);
    known = storage.knownMacs;
    _notify();
  }

  // ------------------------------------------------------------ actions

  Future<void> setBlocked(String mac, bool block, {Duration? pauseFor}) async {
    working.add(mac);
    _notify();
    try {
      await guarded(() async {
        if (block) {
          await router.block(mac);
          if (pauseFor != null) await storage.setPause(mac, DateTime.now().add(pauseFor));
        } else {
          await router.unblock(mac);
          await storage.clearPause(mac);
          _scheduleBlocked.remove(mac);
          await _saveScheduleBlocked();
        }
      });
      pauses = storage.pauses;
      addEvent(block ? 'block' : 'unblock', '${block ? tr('تم قطع النت عن') : tr('رجع النت لـ')} ${nameOf(mac)}');
      if (block) {
        blocked = {...blocked, mac};
      } else {
        blocked = {...blocked}..remove(mac);
      }
    } finally {
      working.remove(mac);
      _notify();
    }
  }

  // ---------------------------------------------------------- profiles

  Future<void> saveProfiles() async {
    await storage.writeList('profiles', [for (final p in profiles) p.toJson()]);
    _notify();
  }

  Future<void> _saveScheduleBlocked() =>
      storage.writeObject('schedBlocked', {'macs': _scheduleBlocked.toList()});

  /// Macs that should be off right now because of a profile pause or schedule.
  Set<String> get wantedOff {
    final now = DateTime.now();
    final out = <String>{};
    for (final p in profiles) {
      if (p.extraUntil > now.millisecondsSinceEpoch) continue;
      if (p.paused || p.schedules.any((s) => s.activeAt(now)) || overQuota(p)) out.addAll(p.macs);
    }
    out.removeAll(neverBlock);
    return out;
  }

  String? activeRuleFor(Profile p) {
    if (p.paused) return tr('موقوف يدوي');
    if (overQuota(p)) return L('خلص وقته النهارده', 'Daily time used up');
    final now = DateTime.now();
    for (final s in p.schedules) {
      if (s.activeAt(now)) return s.name;
    }
    return null;
  }

  /// Minutes the profile's devices were online today (the longest device).
  int minutesToday(Profile p) {
    final start = DateTime.now();
    final from = DateTime(start.year, start.month, start.day).millisecondsSinceEpoch;
    var best = 0;
    for (final mac in p.macs) {
      var ms = 0;
      for (final se in history.sessions) {
        if (se.mac != mac || se.end < from) continue;
        ms += se.end - (se.start < from ? from : se.start);
      }
      if (ms > best) best = ms;
    }
    return best ~/ 60000;
  }

  bool overQuota(Profile p) => p.dailyMinutes > 0 && minutesToday(p) >= p.dailyMinutes;

  /// Blocks what the schedules want off and gives back only what the
  /// schedules themselves took, never a device the user blocked by hand.
  Future<void> _enforceSchedules() async {
    if (automationPaused) return;
    _countdowns();
    final want = wantedOff;
    var changed = false;
    for (final mac in want) {
      if (blocked.contains(mac)) continue;
      if (myIps.isNotEmpty && devices.any((d) => d.mac == mac && isMine(d))) continue; // never cut ourselves
      try {
        await router.block(mac);
        blocked = {...blocked, mac};
        _scheduleBlocked.add(mac);
        changed = true;
        addEvent('schedule', trf('الجدول قطع النت عن {0}', [nameOf(mac)]));
      } catch (_) {}
    }
    for (final mac in _scheduleBlocked.toList()) {
      if (want.contains(mac)) continue;
      try {
        await router.unblock(mac);
        blocked = {...blocked}..remove(mac);
        _scheduleBlocked.remove(mac);
        changed = true;
        addEvent('schedule', trf('الجدول رجّع النت لـ {0}', [nameOf(mac)]));
      } catch (_) {}
    }
    if (changed) await _saveScheduleBlocked();
  }

  Future<void> applySchedulesNow() async {
    await guarded(_enforceSchedules);
    _notify();
  }

  // -------------------------------------------------------- data usage

  /// Usage this billing period, from the router's own counter (cmd 205).
  /// The counter can reset when the router restarts, so we keep a running
  /// total of what we've seen.
  double usedBytes = 0;

  void _updateUsage() {
    final sig = signal;
    final u = storage.readObject('usage');
    final period = _periodStart().millisecondsSinceEpoch;
    var base = (u['period'] == period) ? ((u['acc'] as num?)?.toDouble() ?? 0) : 0.0;
    var last = (u['period'] == period) ? ((u['last'] as num?)?.toDouble() ?? -1) : -1.0;
    if (sig == null) {
      usedBytes = base;
      return;
    }
    final now = (sig.flowDownMb + sig.flowUpMb) * 1024 * 1024;
    if (last < 0) {
      last = now; // first reading of this period: start counting from here
    } else if (now >= last) {
      base += now - last;
      last = now;
    } else {
      base += now; // router counter reset
      last = now;
    }
    storage.writeObject('usage', {'period': period, 'acc': base, 'last': last});
    usedBytes = base;
  }

  DateTime _periodStart() {
    final now = DateTime.now();
    final day = storage.billingDay.clamp(1, 28);
    var start = DateTime(now.year, now.month, day);
    if (start.isAfter(now)) start = DateTime(now.year, now.month - 1, day);
    return start;
  }

  DateTime get periodStart => _periodStart();
  DateTime get periodEnd {
    final s = _periodStart();
    return DateTime(s.year, s.month + 1, s.day);
  }

  Future<void> resetUsage() async {
    await storage.writeObject('usage', {});
    usedBytes = 0;
    _updateUsage();
    _notify();
  }

  // ----------------------------------------------- after each refresh

  double get usedToday {
    final today = History.dayKey(DateTime.now());
    final o = storage.readObject('dayBase');
    if (o['day'] != today) {
      storage.writeObject('dayBase', {'day': today, 'base': usedBytes});
      return 0;
    }
    final v = usedBytes - ((o['base'] as num?)?.toDouble() ?? 0);
    return v < 0 ? 0 : v;
  }

  void _afterRefresh() {
    if (error != null) return;
    history.addUsage(usedBytes);
    _checkConflicts();
    _fingerprint();
    _weeklySummary();
    _prune();
    _anomaly();
    unawaited(_watchConfig());
    if (!Extras.collectionPaused(this)) {
      final sig = Extras.collectSignal(this);
      history.record(
        online: online.map((d) => d.mac).toSet(),
        signalLevel: sig ? status?.signalLevel ?? signal?.level : null,
        rsrp: sig ? signal?.rsrp : null,
        usedTodayBytes: usedToday,
      );
    }
    try {
      Extras.afterRefresh(this);
    } catch (_) {}
    _usageAlerts();
    WidgetSync.push(
      storage: storage,
      speed: speed,
      devices: online.length,
      healthy: healthScore >= 70,
      used: usedBytes,
      quotaGb: storage.quotaGb,
    );
  }

  void _usageAlerts() {
    _billReminder();
    _certReminders();
    final q = totalQuotaGb;
    if (q <= 0) return;
    final ratio = planUsedBytes / (q * 1024 * 1024 * 1024);
    final o = storage.readObject('usageAlert');
    final period = periodStart.millisecondsSinceEpoch;
    final sent = o['period'] == period ? ((o['level'] as num?)?.toInt() ?? 0) : 0;
    final level = ratio >= 1 ? 100 : (ratio >= 0.8 ? 80 : 0);
    if (level > sent) {
      storage.writeObject('usageAlert', {'period': period, 'level': level});
      final msg = level == 100 ? tr('الباقة خلصت حسب عدّاد التطبيق') : trf('استهلكت 80% من الباقة ({0})', [fmtBytesShort(usedBytes)]);
      addEvent('info', msg);
      push('usage', tr('استهلاك الباقة'), msg);
      remote.notify(msg);
      onAlert(msg);
    }
  }

  static String fmtBytesShort(double b) => trf('{0} جيجا', [(b / (1024 * 1024 * 1024)).toStringAsFixed(1)]);

  // ------------------------------------------------ device extras

  Future<void> toggleFavorite(String mac) async {
    final f = favorites;
    f.contains(mac) ? f.remove(mac) : f.add(mac);
    await storage.writeObject('favs', {'macs': f.toList()});
    _notify();
  }

  Future<void> setIcon(String mac, int? index) async {
    final m = storage.readObject('icons');
    index == null ? m.remove(mac) : m[mac] = index;
    await storage.writeObject('icons', m);
    _notify();
  }

  /// Known devices that are not connected now, with when they were last seen.
  List<(String mac, DateTime lastSeen)> get offlineKnown {
    final online = devices.map((d) => d.mac).toSet();
    final last = <String, int>{};
    for (final se in history.sessions) {
      if (online.contains(se.mac)) continue;
      if ((last[se.mac] ?? 0) < se.end) last[se.mac] = se.end;
    }
    final out = [for (final e in last.entries) (e.key, DateTime.fromMillisecondsSinceEpoch(e.value))];
    out.sort((a, b) => b.$2.compareTo(a.$2));
    return out;
  }

  /// How long the device has been connected in its current session.
  Duration? connectedFor(String mac) {
    final st = stations[mac]?.connectedSeconds;
    if (st != null && st > 0) return Duration(seconds: st);
    final se = history.sessions.lastWhere((x) => x.mac == mac, orElse: () => Session('', 0, 0));
    if (se.mac != mac) return null;
    return Duration(milliseconds: se.end - se.start);
  }

  // ------------------------------------------------ notifications

  static const notifyTypes = ['newDevice', 'usage', 'outage', 'configChange', 'schedule', 'anomaly'];
  bool notifyOn(String type) => storage.readObject('notif')[type] != false;
  Future<void> setNotify(String type, bool on) async {
    final m = storage.readObject('notif')..[type] = on;
    await storage.writeObject('notif', m);
    _notify();
  }

  // ------------------------------------------------ limits & forecast

  double get dailyLimitGb => (storage.readObject('limits')['daily'] as num?)?.toDouble() ?? 0;
  Future<void> setDailyLimit(double gb) async {
    final m = storage.readObject('limits')..['daily'] = gb;
    await storage.writeObject('limits', m);
    _notify();
  }

  double get averageDaily => history.averageDaily(days: 7);

  /// Date the plan runs out at the current daily average (null = unknown).
  DateTime? get depletionDate {
    final rem = remainingBytes;
    final avg = averageDaily > 0 ? averageDaily : (usedBytes / math.max(1, DateTime.now().difference(periodStart).inDays + 1));
    if (rem == null || avg <= 0) return null;
    return DateTime.now().add(Duration(minutes: (rem / avg * 24 * 60).round()));
  }

  /// Daily amount that would make the plan last until renewal.
  double? get suggestedDaily {
    final rem = remainingBytes;
    if (rem == null) return null;
    return rem / math.max(1, daysToRenewal);
  }

  void _anomaly() {
    final today = usedToday;
    final avg = averageDaily;
    final o = storage.readObject('anomaly');
    final day = History.dayKey(DateTime.now());
    final limit = dailyLimitGb * 1024 * 1024 * 1024;
    if (limit > 0 && today >= limit && o['limitDay'] != day) {
      storage.writeObject('anomaly', {...o, 'limitDay': day});
      final msg = L('عديت الحد اليومي (${AppState.fmtBytesShort(today)})', 'Daily limit reached (${AppState.fmtBytesShort(today)})');
      addEvent('info', msg);
      push('usage', L('الحد اليومي', 'Daily limit'), msg);
    }
    if (avg > 0 && today > avg * 2.5 && today > 500 * 1024 * 1024 && o['day'] != day) {
      storage.writeObject('anomaly', {...storage.readObject('anomaly'), 'day': day});
      final msg = L('استهلاك النهارده أعلى من العادي بكتير (${AppState.fmtBytesShort(today)} مقابل متوسط ${AppState.fmtBytesShort(avg)})',
          'Today\'s usage is far above normal (${AppState.fmtBytesShort(today)} vs ${AppState.fmtBytesShort(avg)} average)');
      addEvent('info', msg);
      push('anomaly', L('استهلاك غير عادي', 'Unusual usage'), msg);
    }
  }

  // ------------------------------------------------ automatic rules

  bool get autoBlockUnknown => storage.readObject('rules')['blockUnknown'] == true;
  Future<void> setAutoBlockUnknown(bool v) async {
    await storage.writeObject('rules', {...storage.readObject('rules'), 'blockUnknown': v});
    _notify();
  }

  Future<void> _autoRules(List<ConnectedDevice> list) async {
    if (!autoBlockUnknown) return;
    for (final d in list) {
      if (!isNew(d.mac) || blocked.contains(d.mac) || isMine(d)) continue;
      try {
        await router.block(d.mac);
        blocked = {...blocked, d.mac};
        addEvent('block', L('قاعدة تلقائية حظرت جهاز غريب: ${nameOf(d.mac, d.hostname)}', 'Auto rule blocked an unknown device: ${nameOf(d.mac, d.hostname)}'));
      } catch (_) {}
    }
  }

  // ------------------------------------------------ router change monitor

  DateTime _lastConfigCheck = DateTime(2000);

  /// Every 10 minutes compares Wi-Fi and filter settings with the last
  /// snapshot; a change the app didn't make is reported.
  Future<void> _watchConfig() async {
    if (DateTime.now().difference(_lastConfigCheck).inMinutes < 10) return;
    _lastConfigCheck = DateTime.now();
    final snap = <String, dynamic>{};
    try {
      final w = await router.wifiSettings();
      snap['wifi'] = '${w.ssid}|${w.authType}|${w.hidden}|${w.enabled}|${w.password.hashCode}';
    } catch (_) {}
    try {
      final u = await router.urlRules();
      snap['url'] = (u.map((r) => r.url).toList()..sort()).join(',');
    } catch (_) {}
    if (snap.isEmpty) return;
    final old = storage.readObject('cfgSnap');
    if (old.isNotEmpty && storage.readObject('cfgSelf')['until'] is num &&
        DateTime.now().millisecondsSinceEpoch < (storage.readObject('cfgSelf')['until'] as num)) {
      await storage.writeObject('cfgSnap', snap);
      return;
    }
    final changed = [
      if (old['wifi'] != null && old['wifi'] != snap['wifi']) L('إعدادات الواي فاي', 'Wi-Fi settings'),
      if (old['url'] != null && old['url'] != snap['url']) L('قايمة المواقع المحجوبة', 'blocked sites list'),
    ];
    await storage.writeObject('cfgSnap', snap);
    if (changed.isEmpty) return;
    final msg = L('حد غيّر ${changed.join(' و')} في الراوتر من بره التطبيق', 'Someone changed ${changed.join(' and ')} on the router outside the app');
    addEvent('config', msg);
    push('configChange', L('تغيير في إعدادات الراوتر', 'Router settings changed'), msg);
    remote.notify(msg);
  }

  /// Call before the app itself changes router settings, so the monitor
  /// doesn't report our own change.
  void markSelfChange() {
    storage.writeObject('cfgSelf', {'until': DateTime.now().add(const Duration(minutes: 15)).millisecondsSinceEpoch});
  }

  // ------------------------------------------------ notifications routing

  final Map<String, DateTime> _lastPush = {};
  final Map<String, int> _grouped = {};

  /// Sends a system notification unless the type is off, snoozed, or it is
  /// quiet time (critical alerts still come). Similar alerts within a minute
  /// are merged into one.
  void push(String type, String title, String body) {
    if (!notifyOn(type)) return;
    final short = Extras.siteShort(this);
    if (short.isNotEmpty) title = '[$short] $title';
    final n = storage.readObject('notifCfg');
    final now = DateTime.now();
    final snooze = (n['snooze'] as num?)?.toInt() ?? 0;
    if (now.millisecondsSinceEpoch < snooze) return;
    final critical = type == 'outage' || type == 'security';
    if (!critical && inQuietHours(now)) return;
    final last = _lastPush[type];
    if (last != null && now.difference(last).inSeconds < 60) {
      _grouped[type] = (_grouped[type] ?? 1) + 1;
      Notifier.show(title, L('${_grouped[type]} تنبيهات من النوع ده آخر دقيقة. آخرها: $body', '${_grouped[type]} alerts of this kind in the last minute. Latest: $body'));
      return;
    }
    _grouped[type] = 1;
    _lastPush[type] = now;
    Notifier.show(title, body,
        channel: critical ? 'critical' : (type == 'usage' || type == 'anomaly' ? 'usage' : 'alerts'),
        cfg: storage.readObject('notifCfg'));
  }

  (int, int)? get quietHours {
    final n = storage.readObject('notifCfg');
    if (n['qFrom'] == null) return null;
    return ((n['qFrom'] as num).toInt(), (n['qTo'] as num).toInt());
  }

  Future<void> setQuietHours((int, int)? q) async {
    final n = storage.readObject('notifCfg');
    if (q == null) {
      n.remove('qFrom');
      n.remove('qTo');
    } else {
      n['qFrom'] = q.$1;
      n['qTo'] = q.$2;
    }
    await storage.writeObject('notifCfg', n);
    _notify();
  }

  bool inQuietHours(DateTime t) {
    final q = quietHours;
    if (q == null) return false;
    final m = t.hour * 60 + t.minute;
    return q.$1 < q.$2 ? (m >= q.$1 && m < q.$2) : (m >= q.$1 || m < q.$2);
  }

  Future<void> snoozeAlerts(Duration d) async {
    final n = storage.readObject('notifCfg')..['snooze'] = DateTime.now().add(d).millisecondsSinceEpoch;
    await storage.writeObject('notifCfg', n);
    _notify();
  }

  int get unread => events.where((e) => !e.read).length;

  Future<void> markAllRead() async {
    for (final e in events) {
      e.read = true;
    }
    await storage.writeList('events', [for (final e in events) e.toJson()]);
    _notify();
  }

  // ------------------------------------------------ exceptions & automation

  Set<String> get neverBlock => {for (final e in (storage.readObject('neverBlock')['macs'] as List? ?? const [])) '$e'};
  Future<void> toggleNeverBlock(String mac) async {
    final n = neverBlock;
    n.contains(mac) ? n.remove(mac) : n.add(mac);
    await storage.writeObject('neverBlock', {'macs': n.toList()});
    _notify();
  }

  bool get automationPaused => storage.readObject('rules')['paused'] == true;
  Future<void> setAutomationPaused(bool v) async {
    await storage.writeObject('rules', {...storage.readObject('rules'), 'paused': v});
    addEvent('schedule', v ? L('اتوقفت كل القواعد التلقائية مؤقتاً', 'All automation paused') : L('القواعد التلقائية رجعت تشتغل', 'Automation resumed'));
    _notify();
  }

  Set<String> get holidays => {for (final e in (storage.readObject('holidays')['days'] as List? ?? const [])) '$e'};
  Future<void> setHolidays(Set<String> d) async {
    await storage.writeObject('holidays', {'days': (d.toList()..sort())});
    Schedule.holidays = d;
    _notify();
  }

  Future<void> giveExtraTime(Profile p, Duration d) async {
    p.extraUntil = DateTime.now().add(d).millisecondsSinceEpoch;
    await saveProfiles();
    addEvent('schedule', L('${p.name} أخد وقت إضافي ${d.inMinutes} دقيقة', '${p.name} got ${d.inMinutes} extra minutes'));
    await applySchedulesNow();
  }

  final Set<String> _warned = {};

  /// Warns 5 minutes before a schedule cuts the internet.
  void _countdowns() {
    final now = DateTime.now();
    for (final p in profiles) {
      for (final sc in p.schedules) {
        final key = '${p.id}|${sc.name}|${History.dayKey(now)}';
        if (sc.startsWithin(now, 5) && _warned.add(key)) {
          final msg = L('النت هيتقفل عن "${p.name}" بعد 5 دقايق (${sc.name})', 'Internet for "${p.name}" goes off in 5 minutes (${sc.name})');
          addEvent('schedule', msg);
          push('schedule', L('قرّب الوقت يخلص', 'Time almost up'), msg);
        }
      }
    }
  }

  /// Schedules of one profile that overlap each other.
  List<(Schedule, Schedule)> conflictsOf(Profile p) {
    final out = <(Schedule, Schedule)>[];
    bool overlap(Schedule a, Schedule b) {
      if (!a.days.any(b.days.contains)) return false;
      List<(int, int)> span(Schedule s) => s.start < s.end ? [(s.start, s.end)] : [(s.start, 1440), (0, s.end)];
      for (final x in span(a)) {
        for (final y in span(b)) {
          if (x.$1 < y.$2 && y.$1 < x.$2) return true;
        }
      }
      return false;
    }

    for (var i = 0; i < p.schedules.length; i++) {
      for (var j = i + 1; j < p.schedules.length; j++) {
        if (overlap(p.schedules[i], p.schedules[j])) out.add((p.schedules[i], p.schedules[j]));
      }
    }
    return out;
  }

  DateTime _lastWeekly = DateTime(2000);

  /// Sunday evening: short summary of each profile's time online to the
  /// guardian's Telegram (times only, never browsing content).
  void _weeklySummary() {
    final now = DateTime.now();
    if (now.weekday != 7 || now.hour < 20) return;
    final key = History.dayKey(now);
    if (storage.readObject('weekly')['day'] == key || now.difference(_lastWeekly).inHours < 1) return;
    _lastWeekly = now;
    storage.writeObject('weekly', {'day': key});
    if (profiles.isEmpty) return;
    final t = history.onlineTime(days: 7);
    final b = StringBuffer(L('📊 ملخص الأسبوع للعيلة\n', '📊 Weekly family summary\n'));
    for (final p in profiles) {
      var ms = Duration.zero;
      for (final m in p.macs) {
        final d = t[m];
        if (d != null && d > ms) ms = d;
      }
      b.writeln('• ${p.name}: ${L('${ms.inHours} ساعة', '${ms.inHours} h')}');
    }
    remote.notify(b.toString());
  }

  // ------------------------------------------------ network checks

  List<(String ip, List<String> macs)> ipConflicts = [];
  LanConfig? lan;
  int? get poolSize {
    final l = lan;
    if (l == null) return null;
    final a = int.tryParse(l.start.split('.').last), b = int.tryParse(l.end.split('.').last);
    return a == null || b == null ? null : b - a + 1;
  }

  bool _poolWarned = false;

  void _checkConflicts() {
    final by = <String, List<String>>{};
    for (final d in devices) {
      by.putIfAbsent(d.ip, () => []).add(d.mac);
    }
    final now = [for (final e in by.entries) if (e.value.length > 1) (e.key, e.value)];
    if (now.isNotEmpty && ipConflicts.isEmpty) {
      addEvent('conflict', L('تعارض عناوين: ${now.first.$1} مستخدم من ${now.first.$2.length} أجهزة', 'IP conflict: ${now.first.$1} used by ${now.first.$2.length} devices'));
    }
    ipConflicts = now;
    if (lan == null && router.supports(Feature.lan)) {
      unawaited(() async {
        try {
          lan = await router.lanConfig();
        } catch (_) {}
      }());
    }
    final size = poolSize;
    if (size != null && size > 0 && devices.length >= size * 0.9 && !_poolWarned) {
      _poolWarned = true;
      final msg = L('عناوين DHCP قربت تخلص: ${devices.length} من $size', 'DHCP pool almost full: ${devices.length} of $size');
      addEvent('conflict', msg);
      push('configChange', L('عناوين الشبكة', 'Network addresses'), msg);
    }
  }

  List<Map<String, dynamic>> get wanLog => storage.readList('wanLog');
  String currentWanIp = '';
  int? wanUptime;

  void _logWan(String ip) {
    if (ip.isEmpty || ip == currentWanIp) return;
    currentWanIp = ip;
    final log = wanLog;
    if (log.isNotEmpty && log.first['ip'] == ip) return;
    log.insert(0, {'ip': ip, 'at': DateTime.now().millisecondsSinceEpoch});
    if (log.length > 100) log.removeRange(100, log.length);
    storage.writeList('wanLog', log);
  }

  /// 'private' (10/172.16/192.168), 'cgnat' (100.64/10), 'public'.
  static String ipKind(String ip) {
    final p = ip.split('.').map(int.tryParse).toList();
    if (p.length != 4 || p.contains(null)) return 'unknown';
    if (p[0] == 10 || (p[0] == 172 && p[1]! >= 16 && p[1]! <= 31) || (p[0] == 192 && p[1] == 168)) return 'private';
    if (p[0] == 100 && p[1]! >= 64 && p[1]! <= 127) return 'cgnat';
    return 'public';
  }

  /// Remembers the router's model and firmware; a different device at the
  /// same address raises a warning before admin data is sent again.
  String? identityWarning;

  void _fingerprint() {
    final sys = system;
    if (sys == null) return;
    final fp = '${sys.maker}|${sys.model}';
    final key = 'fp@${router.host}';
    final old = storage.readObject('fingerprints')[key];
    if (old == null) {
      storage.writeObject('fingerprints', {...storage.readObject('fingerprints'), key: fp});
    } else if (old != fp && identityWarning == null) {
      identityWarning = L('الجهاز اللي على ${router.host} مش نفس الراوتر اللي اتسجل قبل كده ($old ← $fp). اتأكد إنك على الشبكة الصح.',
          'The device at ${router.host} is not the router saved before ($old → $fp). Make sure you are on the right network.');
      addEvent('security', identityWarning!);
      push('security', L('راوتر مختلف', 'Different router'), identityWarning!);
    }
  }

  Future<void> trustCurrentRouter() async {
    final sys = system;
    if (sys == null) return;
    await storage.writeObject('fingerprints', {...storage.readObject('fingerprints'), 'fp@${router.host}': '${sys.maker}|${sys.model}'});
    identityWarning = null;
    _notify();
  }

  DateTime _lastPrune = DateTime(2000);

  void _prune() {
    if (DateTime.now().difference(_lastPrune).inHours < 6) return;
    _lastPrune = DateTime.now();
    final cut = DateTime.now().subtract(Duration(days: Prefs.retentionDays)).millisecondsSinceEpoch;
    history.sessions.removeWhere((x) => x.end < cut);
    history.outages.removeWhere((o) => (o.end ?? o.start) < cut && Prefs.retentionDays < 400);
    events.removeWhere((e) => e.at.millisecondsSinceEpoch < cut);
  }

  // ------------------------------------------------ snapshots (auto backups)

  List<Map<String, dynamic>> get snapshots => storage.readList('snapshots');

  static String checksum(Map<String, dynamic> data) => sha256.convert(utf8.encode(jsonEncode(data))).toString();

  /// Saves the readable router settings before a risky change. Keeps 10.
  Future<void> takeSnapshot(String reason) async {
    final data = await RouterBackup.collect(this);
    final list = snapshots;
    list.insert(0, {'at': DateTime.now().millisecondsSinceEpoch, 'reason': reason, 'data': data, 'sum': checksum(data)});
    if (list.length > 10) list.removeRange(10, list.length);
    await storage.writeList('snapshots', list);
  }

  bool snapshotValid(Map<String, dynamic> snap) =>
      snap['data'] is Map && checksum(Map<String, dynamic>.from(snap['data'] as Map)) == snap['sum'];

  /// Differences between two snapshots, one line each.
  static List<String> diff(Map<String, dynamic> a, Map<String, dynamic> b) {
    final out = <String>[];
    final names = {'wifi': L('الواي فاي', 'Wi-Fi'), 'urls': L('المواقع المحجوبة', 'Blocked sites'), 'leases': L('العناوين الثابتة', 'Fixed IPs'),
      'restart': L('الريستارت', 'Restart'), 'lan': 'DHCP/DNS', 'blocked': L('المحظورين', 'Blocked devices')};
    for (final k in names.keys) {
      final x = jsonEncode(a[k]), y = jsonEncode(b[k]);
      if (x != y) out.add(names[k]!);
    }
    return out;
  }

  // ------------------------------------------------ speed tests history

  double get contractedMbps => (storage.readObject('plan2')['speed'] as num?)?.toDouble() ?? 0;
  Future<void> setContractedMbps(double v) async => storage.writeObject('plan2', {...storage.readObject('plan2'), 'speed': v});

  /// Share of tests that reached at least 80% of the contracted speed.
  double? get speedCompliance {
    final c = contractedMbps;
    final t = speedTests.all;
    if (c <= 0 || t.isEmpty) return null;
    return t.where((x) => ((x['down'] as num?) ?? 0) >= c * 0.8).length / t.length * 100;
  }

  // ------------------------------------------------ availability

  /// Percent of the last [days] days the internet was available.
  double availability({int days = 7}) {
    final total = Duration(days: days).inMinutes;
    return (1 - history.downtime(days: days).inMinutes / total).clamp(0, 1) * 100;
  }

  /// Mean time to recover from an outage.
  Duration? get mttr {
    final done = history.outages.where((o) => o.end != null).toList();
    if (done.isEmpty) return null;
    return Duration(milliseconds: done.fold<int>(0, (a, o) => a + o.length.inMilliseconds) ~/ done.length);
  }

  /// Outages by hour of day (which hours fail most).
  List<int> get outageHours {
    final h = List<int>.filled(24, 0);
    for (final o in history.outages) {
      h[DateTime.fromMillisecondsSinceEpoch(o.start).hour]++;
    }
    return h;
  }

  /// Local problem (router unreachable) vs provider problem (router fine, no internet).
  String get outageCause {
    if (error != null) return L('مشكلة محلية: التطبيق مش واصل للراوتر', 'Local problem: the app can\'t reach the router');
    if (internetOk == false) return L('مشكلة من الشركة أو الشريحة: الراوتر شغال بس مفيش نت', 'Provider or SIM problem: router is fine but there\'s no internet');
    return L('مفيش مشكلة دلوقتي', 'No problem right now');
  }

  /// Router clock minus this device's clock (null when unknown).
  Duration? get clockSkew {
    final t = DateTime.tryParse((signal?.routerTime ?? '').replaceFirst(' ', 'T'));
    if (t == null) return null;
    return t.difference(DateTime.now());
  }

  // ------------------------------------------------ reminders

  void _billReminder() {
    final b = storage.readObject('bill');
    final day = (b['day'] as num?)?.toInt();
    if (day == null) return;
    final now = DateTime.now();
    var due = DateTime(now.year, now.month, day);
    if (due.isBefore(DateTime(now.year, now.month, now.day))) due = DateTime(now.year, now.month + 1, day);
    final left = due.difference(DateTime(now.year, now.month, now.day)).inDays;
    final key = History.dayKey(due);
    if (left <= 2 && b['sent'] != key) {
      storage.writeObject('bill', {...b, 'sent': key});
      final msg = L('ميعاد دفع فاتورة النت بعد $left يوم (${due.day}/${due.month})', 'Internet bill due in $left days (${due.day}/${due.month})');
      addEvent('info', msg);
      push('usage', L('تذكير بالفاتورة', 'Bill reminder'), msg);
    }
  }

  void _certReminders() {
    final now = DateTime.now();
    for (final x in services.all) {
      final exp = DateTime.fromMillisecondsSinceEpoch((x['expires'] as num?)?.toInt() ?? 0);
      final left = exp.difference(now).inDays;
      if (left <= 14 && x['warned'] != true) {
        x['warned'] = true;
        services.put(x);
        final msg = L('شهادة ${x['host']}:${x['port']} هتنتهي بعد $left يوم', 'Certificate of ${x['host']}:${x['port']} expires in $left days');
        addEvent('security', msg);
        push('configChange', L('شهادة قربت تنتهي', 'Certificate expiring'), msg);
      }
    }
    for (final e in equipment.all) {
      final next = (e['nextMaint'] as num?)?.toInt();
      if (next != null && next < now.millisecondsSinceEpoch && e['maintWarned'] != true) {
        e['maintWarned'] = true;
        equipment.put(e);
        final msg = L('ميعاد صيانة "${e['name']}" جه', 'Maintenance due for "${e['name']}"');
        addEvent('info', msg);
        push('schedule', L('صيانة', 'Maintenance'), msg);
      }
    }
  }

  /// Official counter reading the user typed (GB) and when.
  Map<String, dynamic> get officialReading => storage.readObject('official');
}

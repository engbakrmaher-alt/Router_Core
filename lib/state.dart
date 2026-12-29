import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'router/router_adapter.dart';
import 'services/history.dart';
import 'services/notifier.dart';
import 'services/telegram.dart';
import 'services/widget_sync.dart';
import 'storage.dart';
import 'l10n.dart';

/// One family member / group of devices with its own schedules.
class Profile {
  String id;
  String name;
  int avatar; // index into kAvatars
  List<String> macs;
  List<Schedule> schedules;
  bool paused;
  int dailyMinutes; // 0 = no limit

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
      );
}

/// Internet off between [start] and [end] (minutes of the day) on [days]
/// (1 = Monday ... 7 = Sunday). Crossing midnight is allowed (22:00 → 07:00).
class Schedule {
  String name;
  List<int> days;
  int start;
  int end;
  bool enabled;

  Schedule({required this.name, required this.days, required this.start, required this.end, this.enabled = true});

  Map<String, dynamic> toJson() => {'name': name, 'days': days, 'start': start, 'end': end, 'enabled': enabled};

  static Schedule fromJson(Map<String, dynamic> j) => Schedule(
        name: '${j['name'] ?? ''}',
        days: [for (final d in (j['days'] as List? ?? [])) (d as num).toInt()],
        start: (j['start'] as num?)?.toInt() ?? 0,
        end: (j['end'] as num?)?.toInt() ?? 0,
        enabled: j['enabled'] != false,
      );

  bool activeAt(DateTime t) {
    if (!enabled || start == end) return false;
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
  AppEvent(this.at, this.kind, this.text);

  Map<String, dynamic> toJson() => {'at': at.millisecondsSinceEpoch, 'kind': kind, 'text': text};
  static AppEvent fromJson(Map<String, dynamic> j) =>
      AppEvent(DateTime.fromMillisecondsSinceEpoch((j['at'] as num?)?.toInt() ?? 0), '${j['kind']}', '${j['text']}');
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
  }

  late final History history;
  late final TelegramRemote remote;

  // ---- data
  RouterStatus? status;
  Map<String, StationInfo> stations = {};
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
    _fast = Timer.periodic(Duration(seconds: 3), (_) => _tickSpeed());
    _slow = Timer.periodic(Duration(seconds: 15), (_) => refresh(silent: true));
  }

  void stop() {
    _fast?.cancel();
    _slow?.cancel();
    remote.stop();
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
          } catch (_) {}
        }
        await _autoRules(list);
        await _enforceSchedules();
      });
      _afterRefresh();
      unawaited(_checkInternet());
      error = null;
    } on RouterException catch (e) {
      error = e.message;
    } catch (e) {
      error = trf('حصل خطأ: {0}', [e]);
    } finally {
      _refreshing = false;
      loading = false;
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
      if (notifyOn('outage')) Notifier.show(L('النت فصل', 'Internet down'), L('الراوتر شغال بس مفيش نت', 'The router is up but there is no internet'));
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
    final q = storage.quotaGb;
    if (q <= 0) return null;
    final r = q * 1024 * 1024 * 1024 - usedBytes;
    return r < 0 ? 0 : r;
  }

  int get daysToRenewal => periodEnd.difference(DateTime.now()).inDays + 1;

  Future<void> _tickSpeed() async {
    if (_refreshing) return;
    try {
      final t = await router.traffic();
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
        Notifier.show(tr('جهاز جديد على الشبكة'), msg);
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
    events.insert(0, AppEvent(DateTime.now(), kind, text));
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
      if (p.paused || p.schedules.any((s) => s.activeAt(now)) || overQuota(p)) out.addAll(p.macs);
    }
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
    _anomaly();
    unawaited(_watchConfig());
    history.record(
      online: online.map((d) => d.mac).toSet(),
      signalLevel: status?.signalLevel ?? signal?.level,
      rsrp: signal?.rsrp,
      usedTodayBytes: usedToday,
    );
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
    final q = storage.quotaGb;
    if (q <= 0) return;
    final ratio = usedBytes / (q * 1024 * 1024 * 1024);
    final o = storage.readObject('usageAlert');
    final period = periodStart.millisecondsSinceEpoch;
    final sent = o['period'] == period ? ((o['level'] as num?)?.toInt() ?? 0) : 0;
    final level = ratio >= 1 ? 100 : (ratio >= 0.8 ? 80 : 0);
    if (level > sent) {
      storage.writeObject('usageAlert', {'period': period, 'level': level});
      final msg = level == 100 ? tr('الباقة خلصت حسب عدّاد التطبيق') : trf('استهلكت 80% من الباقة ({0})', [fmtBytesShort(usedBytes)]);
      addEvent('info', msg);
      if (notifyOn('usage')) Notifier.show(tr('استهلاك الباقة'), msg, channel: 'usage');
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
      if (notifyOn('usage')) Notifier.show(L('الحد اليومي', 'Daily limit'), msg, channel: 'usage');
    }
    if (avg > 0 && today > avg * 2.5 && today > 500 * 1024 * 1024 && o['day'] != day) {
      storage.writeObject('anomaly', {...storage.readObject('anomaly'), 'day': day});
      final msg = L('استهلاك النهارده أعلى من العادي بكتير (${AppState.fmtBytesShort(today)} مقابل متوسط ${AppState.fmtBytesShort(avg)})',
          'Today\'s usage is far above normal (${AppState.fmtBytesShort(today)} vs ${AppState.fmtBytesShort(avg)} average)');
      addEvent('info', msg);
      if (notifyOn('anomaly')) Notifier.show(L('استهلاك غير عادي', 'Unusual usage'), msg, channel: 'usage');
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
    if (notifyOn('configChange')) Notifier.show(L('تغيير في إعدادات الراوتر', 'Router settings changed'), msg);
    remote.notify(msg);
  }

  /// Call before the app itself changes router settings, so the monitor
  /// doesn't report our own change.
  void markSelfChange() {
    storage.writeObject('cfgSelf', {'until': DateTime.now().add(const Duration(minutes: 15)).millisecondsSinceEpoch});
  }
}

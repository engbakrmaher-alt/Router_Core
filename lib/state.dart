import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'router/router_adapter.dart';
import 'services/history.dart';
import 'services/notifier.dart';
import 'services/telegram.dart';
import 'services/widget_sync.dart';
import 'storage.dart';

/// One family member / group of devices with its own schedules.
class Profile {
  String id;
  String name;
  int avatar; // index into kAvatars
  List<String> macs;
  List<Schedule> schedules;
  bool paused;

  Profile({
    required this.id,
    required this.name,
    this.avatar = 0,
    List<String>? macs,
    List<Schedule>? schedules,
    this.paused = false,
  })  : macs = macs ?? [],
        schedules = schedules ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'avatar': avatar,
        'macs': macs,
        'schedules': [for (final s in schedules) s.toJson()],
        'paused': paused,
      };

  static Profile fromJson(Map<String, dynamic> j) => Profile(
        id: '${j['id']}',
        name: '${j['name'] ?? ''}',
        avatar: (j['avatar'] as num?)?.toInt() ?? 0,
        macs: [for (final m in (j['macs'] as List? ?? const [])) '$m'],
        schedules: [
          for (final s in (j['schedules'] as List? ?? const []))
            if (s is Map) Schedule.fromJson(Map<String, dynamic>.from(s))
        ],
        paused: j['paused'] == true,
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
        days: [for (final d in (j['days'] as List? ?? const [])) (d as num).toInt()],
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
    _scheduleBlocked = (storage.readObject('schedBlocked')['macs'] as List? ?? const []).map((e) => '$e').toSet();
    history = History(storage);
    remote = TelegramRemote(this);
  }

  late final History history;
  late final TelegramRemote remote;

  // ---- data
  RouterStatus? status;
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
    _fast = Timer.periodic(const Duration(seconds: 3), (_) => _tickSpeed());
    _slow = Timer.periodic(const Duration(seconds: 15), (_) => refresh(silent: true));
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
        onSessionLost('الجلسة انتهت. ادخل تاني.');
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
        await _enforceSchedules();
        await _autoReboot();
      });
      _afterRefresh();
      error = null;
    } on RouterException catch (e) {
      error = e.message;
    } catch (e) {
      error = 'حصل خطأ: $e';
    } finally {
      _refreshing = false;
      loading = false;
      _notify();
    }
  }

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
      addEvent('new', 'جهاز جديد اتصل: ${nameOf(d.mac, d.hostname)} (${d.ip})');
      if (storage.newDeviceAlerts) {
        final msg = 'جهاز جديد اتصل بالشبكة: ${nameOf(d.mac, d.hostname)} (${d.ip})';
        onAlert(msg);
        Notifier.show('جهاز جديد على الشبكة', msg);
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
        addEvent('unblock', 'انتهى الإيقاف المؤقت: ${nameOf(e.key)}');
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
    return 'جهاز غير معروف';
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
      addEvent(block ? 'block' : 'unblock', '${block ? 'تم قطع النت عن' : 'رجع النت لـ'} ${nameOf(mac)}');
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
      if (p.paused || p.schedules.any((s) => s.activeAt(now))) out.addAll(p.macs);
    }
    return out;
  }

  String? activeRuleFor(Profile p) {
    if (p.paused) return 'موقوف يدوي';
    final now = DateTime.now();
    for (final s in p.schedules) {
      if (s.activeAt(now)) return s.name;
    }
    return null;
  }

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
        addEvent('schedule', 'الجدول قطع النت عن ${nameOf(mac)}');
      } catch (_) {}
    }
    for (final mac in _scheduleBlocked.toList()) {
      if (want.contains(mac)) continue;
      try {
        await router.unblock(mac);
        blocked = {...blocked}..remove(mac);
        _scheduleBlocked.remove(mac);
        changed = true;
        addEvent('schedule', 'الجدول رجّع النت لـ ${nameOf(mac)}');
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
    history.record(
      online: online.map((d) => d.mac).toSet(),
      signalLevel: status?.signalLevel ?? signal?.level,
      rsrp: signal?.rsrp,
      usedTodayBytes: usedToday,
    );
    _usageAlerts();
    WidgetSync.push(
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
      final msg = level == 100 ? 'الباقة خلصت حسب عدّاد التطبيق' : 'استهلكت 80% من الباقة (${fmtBytesShort(usedBytes)})';
      addEvent('info', msg);
      Notifier.show('استهلاك الباقة', msg, channel: 'usage');
      remote.notify(msg);
      onAlert(msg);
    }
  }

  static String fmtBytesShort(double b) => '${(b / (1024 * 1024 * 1024)).toStringAsFixed(1)} جيجا';

  // ----------------------------------------------- scheduled reboot

  bool get autoRebootOn => storage.readObject('autoReboot')['on'] == true;
  int get autoRebootMinute => (storage.readObject('autoReboot')['min'] as num?)?.toInt() ?? 4 * 60;

  Future<void> setAutoReboot(bool on, int minute) async {
    final o = storage.readObject('autoReboot')
      ..['on'] = on
      ..['min'] = minute;
    await storage.writeObject('autoReboot', o);
    _notify();
  }

  /// Reboots once a day at the chosen time, if the app is running then.
  Future<void> _autoReboot() async {
    if (!autoRebootOn) return;
    final now = DateTime.now();
    final m = now.hour * 60 + now.minute;
    final target = autoRebootMinute;
    final today = History.dayKey(now);
    final o = storage.readObject('autoReboot');
    if (o['last'] == today) return;
    if (m < target || m > target + 30) return;
    o['last'] = today;
    await storage.writeObject('autoReboot', o);
    addEvent('info', 'ريستارت يومي تلقائي للراوتر');
    try {
      await router.reboot();
    } catch (_) {}
  }
}

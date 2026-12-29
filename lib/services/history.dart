import '../storage.dart';

/// Small rolling history kept on the device:
/// - signal samples every 5 minutes for 2 days
/// - device sessions (connected from / to) for 14 days
/// - devices online per hour of day (for the "busiest hours" chart)
/// - usage at the end of each day for 35 days
class History {
  final AppStorage storage;
  History(this.storage) {
    final o = storage.readObject('history');
    signal = [for (final e in (o['signal'] as List? ?? const [])) if (e is List && e.length >= 3) SignalPoint(e[0] as int, (e[1] as num).toInt(), (e[2] as num?)?.toInt())];
    sessions = [
      for (final e in (o['sessions'] as List? ?? const []))
        if (e is Map) Session('${e['m']}', (e['s'] as num).toInt(), (e['e'] as num).toInt())
    ];
    final h = (o['hours'] as List? ?? const []);
    for (var i = 0; i < 24 && i < h.length; i++) {
      hourSum[i] = (h[i] as num).toDouble();
    }
    final hc = (o['hourCount'] as List? ?? const []);
    for (var i = 0; i < 24 && i < hc.length; i++) {
      hourCount[i] = (hc[i] as num).toInt();
    }
    daily = {for (final e in (o['daily'] as Map? ?? const {}).entries) '${e.key}': (e.value as num).toDouble()};
    hourly = {for (final e in (o['hourly'] as Map? ?? const {}).entries) '${e.key}': (e.value as num).toDouble()};
    outages = [
      for (final e in (o['outages'] as List? ?? const []))
        if (e is List && e.length == 2) Outage((e[0] as num).toInt(), (e[1] as num?)?.toInt())
    ];
    _lastUsed = (o['lastUsed'] as num?)?.toDouble();
  }

  Map<String, double> hourly = {}; // yyyy-mm-dd-hh -> bytes in that hour
  List<Outage> outages = [];
  double? _lastUsed;

  static String hourKey(DateTime t) => '${dayKey(t)}-${t.hour.toString().padLeft(2, '0')}';

  /// Adds the bytes used since the last call to the current hour.
  void addUsage(double totalUsedBytes) {
    final last = _lastUsed;
    _lastUsed = totalUsedBytes;
    if (last == null || totalUsedBytes < last) return;
    final k = hourKey(DateTime.now());
    hourly[k] = (hourly[k] ?? 0) + (totalUsedBytes - last);
    if (hourly.length > 24 * 8) {
      final keys = hourly.keys.toList()..sort();
      for (final x in keys.take(hourly.length - 24 * 8)) {
        hourly.remove(x);
      }
    }
  }

  void outageStart() {
    if (outages.isNotEmpty && outages.last.end == null) return;
    outages.add(Outage(DateTime.now().millisecondsSinceEpoch, null));
    if (outages.length > 300) outages.removeAt(0);
    save();
  }

  void outageEnd() {
    if (outages.isEmpty || outages.last.end != null) return;
    outages.last.end = DateTime.now().millisecondsSinceEpoch;
    save();
  }

  Duration downtime({int days = 7}) {
    final from = DateTime.now().subtract(Duration(days: days)).millisecondsSinceEpoch;
    var ms = 0;
    for (final o in outages) {
      final e = o.end ?? DateTime.now().millisecondsSinceEpoch;
      if (e < from) continue;
      ms += e - (o.start < from ? from : o.start);
    }
    return Duration(milliseconds: ms);
  }

  /// Bytes per day for the last [days] days, oldest first.
  List<double> dailySeries(int days) {
    final now = DateTime.now();
    return [for (var i = days - 1; i >= 0; i--) daily[dayKey(now.subtract(Duration(days: i)))] ?? 0];
  }

  /// Bytes per month (12 values, oldest first) from the daily totals.
  List<double> monthlySeries() {
    final now = DateTime.now();
    final out = List<double>.filled(12, 0);
    for (final e in daily.entries) {
      final p = e.key.split('-');
      if (p.length != 3) continue;
      final y = int.parse(p[0]), m = int.parse(p[1]);
      final diff = (now.year - y) * 12 + (now.month - m);
      if (diff >= 0 && diff < 12) out[11 - diff] += e.value;
    }
    return out;
  }

  List<double> hourlySeries(int hours) {
    final now = DateTime.now();
    return [for (var i = hours - 1; i >= 0; i--) hourly[hourKey(now.subtract(Duration(hours: i)))] ?? 0];
  }

  double averageDaily({int days = 7}) {
    final v = dailySeries(days + 1).sublist(0, days).where((x) => x > 0).toList();
    return v.isEmpty ? 0 : v.reduce((a, b) => a + b) / v.length;
  }

  List<SignalPoint> signal = [];
  List<Session> sessions = [];
  final hourSum = List<double>.filled(24, 0);
  final hourCount = List<int>.filled(24, 0);
  Map<String, double> daily = {}; // yyyy-mm-dd -> bytes used that day
  int _lastSignalAt = 0;
  int _lastHourAt = 0;
  int _lastSave = 0;

  static const _gapMs = 5 * 60 * 1000; // a device missing this long is "disconnected"

  void record({required Set<String> online, int? signalLevel, int? rsrp, double? usedTodayBytes}) {
    final now = DateTime.now();
    final ms = now.millisecondsSinceEpoch;

    // sessions: extend open sessions, open new ones
    for (final mac in online) {
      final open = sessions.lastWhere((s) => s.mac == mac, orElse: () => Session('', 0, 0));
      if (open.mac == mac && ms - open.end < _gapMs) {
        open.end = ms;
      } else {
        sessions.add(Session(mac, ms, ms));
      }
    }
    final cutoff = ms - const Duration(days: 14).inMilliseconds;
    sessions.removeWhere((s) => s.end < cutoff);

    if (signalLevel != null && ms - _lastSignalAt >= _gapMs) {
      _lastSignalAt = ms;
      signal.add(SignalPoint(ms, signalLevel, rsrp));
      final c2 = ms - const Duration(days: 2).inMilliseconds;
      signal.removeWhere((p) => p.at < c2);
    }

    if (ms - _lastHourAt >= 10 * 60 * 1000) {
      _lastHourAt = ms;
      hourSum[now.hour] += online.length;
      hourCount[now.hour] += 1;
    }

    if (usedTodayBytes != null) daily[dayKey(now)] = usedTodayBytes;
    if (daily.length > 400) {
      final keys = daily.keys.toList()..sort();
      for (final k in keys.take(daily.length - 400)) {
        daily.remove(k);
      }
    }

    if (ms - _lastSave > 60 * 1000) {
      _lastSave = ms;
      save();
    }
  }

  Future<void> save() => storage.writeObject('history', {
        'signal': [for (final p in signal) [p.at, p.level, p.rsrp]],
        'sessions': [for (final s in sessions) {'m': s.mac, 's': s.start, 'e': s.end}],
        'hours': hourSum,
        'hourCount': hourCount,
        'daily': daily,
        'hourly': hourly,
        'outages': [for (final o in outages) [o.start, o.end]],
        'lastUsed': _lastUsed,
      });

  Future<void> clear() async {
    signal.clear();
    sessions.clear();
    hourSum.fillRange(0, 24, 0);
    hourCount.fillRange(0, 24, 0);
    daily.clear();
    hourly.clear();
    outages.clear();
    await save();
  }

  static String dayKey(DateTime t) =>
      '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

  List<Session> sessionsOf(String mac) => [for (final s in sessions.reversed) if (s.mac == mac) s];

  /// Total online time per device during the last [days] days.
  Map<String, Duration> onlineTime({int days = 7}) {
    final from = DateTime.now().subtract(Duration(days: days)).millisecondsSinceEpoch;
    final out = <String, Duration>{};
    for (final s in sessions) {
      if (s.end < from) continue;
      final start = s.start < from ? from : s.start;
      out[s.mac] = (out[s.mac] ?? Duration.zero) + Duration(milliseconds: s.end - start);
    }
    return out;
  }

  List<double> get hourAverages => [for (var i = 0; i < 24; i++) hourCount[i] == 0 ? 0 : hourSum[i] / hourCount[i]];
}

class SignalPoint {
  final int at;
  final int level;
  final int? rsrp;
  SignalPoint(this.at, this.level, this.rsrp);
}

class Session {
  final String mac;
  final int start;
  int end;
  Session(this.mac, this.start, this.end);
}

class Outage {
  final int start;
  int? end;
  Outage(this.start, this.end);
  Duration get length => Duration(milliseconds: (end ?? DateTime.now().millisecondsSinceEpoch) - start);
}

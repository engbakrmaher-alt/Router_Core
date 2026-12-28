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
    if (daily.length > 35) {
      final keys = daily.keys.toList()..sort();
      for (final k in keys.take(daily.length - 35)) {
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
      });

  Future<void> clear() async {
    signal.clear();
    sessions.clear();
    hourSum.fillRange(0, 24, 0);
    hourCount.fillRange(0, 24, 0);
    daily.clear();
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

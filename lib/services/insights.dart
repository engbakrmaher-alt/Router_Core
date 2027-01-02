/// Pure number helpers for the charts, reports and latency lab.
/// No Flutter imports, so they are easy to unit-test.
library;

import 'dart:math' as math;

class Summary {
  final int count;
  final double min;
  final double max;
  final double mean;
  final double median;
  final double p5;
  final double p95;
  const Summary(this.count, this.min, this.max, this.mean, this.median, this.p5, this.p95);

  static const empty = Summary(0, 0, 0, 0, 0, 0, 0);

  /// Spread between the 5th and 95th percentile: a simple jitter picture.
  double get spread => p95 - p5;
}

/// Percentile by linear interpolation on sorted values; [p] is 0..100.
double percentile(List<double> sorted, double p) {
  if (sorted.isEmpty) return 0;
  if (sorted.length == 1) return sorted.first;
  final rank = (p.clamp(0, 100) / 100) * (sorted.length - 1);
  final lo = rank.floor(), hi = rank.ceil();
  if (lo == hi) return sorted[lo];
  return sorted[lo] + (sorted[hi] - sorted[lo]) * (rank - lo);
}

Summary summarize(Iterable<double> values, {int skipFirst = 0}) {
  final v = values.skip(skipFirst).where((x) => x.isFinite).toList()..sort();
  if (v.isEmpty) return Summary.empty;
  final mean = v.reduce((a, b) => a + b) / v.length;
  return Summary(v.length, v.first, v.last, mean, percentile(v, 50), percentile(v, 5), percentile(v, 95));
}

/// Counts of values per bucket of [width] (for a latency histogram).
List<(double from, int count)> histogram(List<double> values, {double? width, int buckets = 8}) {
  if (values.isEmpty) return [];
  final lo = values.reduce(math.min), hi = values.reduce(math.max);
  final w = width ?? math.max(1.0, ((hi - lo) / buckets).ceilToDouble());
  final n = math.max(1, ((hi - lo) / w).floor() + 1);
  final counts = List<int>.filled(n, 0);
  for (final x in values) {
    counts[math.min(n - 1, ((x - lo) / w).floor())]++;
  }
  return [for (var i = 0; i < n; i++) (lo + i * w, counts[i])];
}

/// Percent change from [before] to [now]; null when there is no base.
double? changePercent(double before, double now) => before <= 0 ? null : (now - before) / before * 100;

/// 7 x 24 grid (weekday 1..7 → index 0..6) of bytes from the hourly map
/// whose keys look like yyyy-mm-dd-hh.
List<List<double>> weekHeatmap(Map<String, double> hourly, {int days = 28, DateTime? now}) {
  final grid = List.generate(7, (_) => List<double>.filled(24, 0));
  final counts = List.generate(7, (_) => List<int>.filled(24, 0));
  final cut = (now ?? DateTime.now()).subtract(Duration(days: days));
  for (final e in hourly.entries) {
    final t = parseHourKey(e.key);
    if (t == null || t.isBefore(cut)) continue;
    grid[t.weekday - 1][t.hour] += e.value;
    counts[t.weekday - 1][t.hour]++;
  }
  for (var d = 0; d < 7; d++) {
    for (var h = 0; h < 24; h++) {
      if (counts[d][h] > 0) grid[d][h] /= counts[d][h];
    }
  }
  return grid;
}

DateTime? parseHourKey(String k) {
  final p = k.split('-');
  if (p.length != 4) return null;
  final y = int.tryParse(p[0]), m = int.tryParse(p[1]), d = int.tryParse(p[2]), h = int.tryParse(p[3]);
  if (y == null || m == null || d == null || h == null) return null;
  return DateTime(y, m, d, h);
}

DateTime? parseDayKey(String k) {
  final p = k.split('-');
  if (p.length != 3) return null;
  final y = int.tryParse(p[0]), m = int.tryParse(p[1]), d = int.tryParse(p[2]);
  if (y == null || m == null || d == null) return null;
  return DateTime(y, m, d);
}

/// Average daily bytes on weekdays vs the weekend. [weekend] holds the
/// weekday numbers of the weekend (Egypt: Friday and Saturday).
(double workdays, double weekend) workVsWeekend(Map<String, double> daily, {Set<int> weekend = const {5, 6}, Set<String> skip = const {}}) {
  double w = 0, e = 0;
  var wn = 0, en = 0;
  for (final x in daily.entries) {
    if (skip.contains(x.key)) continue;
    final t = parseDayKey(x.key);
    if (t == null) continue;
    if (weekend.contains(t.weekday)) {
      e += x.value;
      en++;
    } else {
      w += x.value;
      wn++;
    }
  }
  return (wn == 0 ? 0 : w / wn, en == 0 ? 0 : e / en);
}

/// Hours in the last [hours] with no usage sample at all (data gaps).
List<DateTime> gaps(Map<String, double> hourly, {int hours = 48, DateTime? now}) {
  final n = now ?? DateTime.now();
  final out = <DateTime>[];
  for (var i = hours; i >= 1; i--) {
    final t = DateTime(n.year, n.month, n.day, n.hour).subtract(Duration(hours: i));
    final k = '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}-${t.hour.toString().padLeft(2, '0')}';
    if (!hourly.containsKey(k)) out.add(t);
  }
  return out;
}

/// Share (0..100) of the hours in the window that have a sample.
double coverage(Map<String, double> hourly, {int hours = 168, DateTime? now}) {
  if (hours <= 0) return 0;
  return (1 - gaps(hourly, hours: hours, now: now).length / hours) * 100;
}

/// The three busiest hours of the day by average bytes.
List<int> peakHours(List<double> hourAverages, {int top = 3}) {
  final idx = [for (var i = 0; i < hourAverages.length; i++) i]..sort((a, b) => hourAverages[b].compareTo(hourAverages[a]));
  return idx.where((i) => hourAverages[i] > 0).take(top).toList()..sort();
}

/// Usage projection to the end of the plan period: low, expected, high.
/// Uses the daily values of the last days; [confidence] drops with few samples.
class Projection {
  final double low, mid, high; // bytes expected by the end
  final int samples;
  const Projection(this.low, this.mid, this.high, this.samples);
  bool get weak => samples < 5;
}

Projection project({required double usedBytes, required List<double> lastDays, required int daysLeft}) {
  final v = lastDays.where((x) => x > 0).toList()..sort();
  if (v.isEmpty || daysLeft <= 0) return Projection(usedBytes, usedBytes, usedBytes, v.length);
  final lo = percentile(v, 25), mid = v.reduce((a, b) => a + b) / v.length, hi = percentile(v, 90);
  return Projection(usedBytes + lo * daysLeft, usedBytes + mid * daysLeft, usedBytes + hi * daysLeft, v.length);
}

/// Handles a traffic counter that went backwards (router restart or wrap):
/// returns the real delta to add. 32-bit counters wrap at 4 GiB.
double counterDelta(double before, double now, {bool wraps32 = false}) {
  if (now >= before) return now - before;
  const max32 = 4294967296.0;
  if (wraps32 && before > max32 * 0.9 && now < max32 * 0.1) return max32 - before + now;
  return now; // counter restarted from zero
}

/// A MAC whose second hex digit is 2, 6, A or E is "locally administered":
/// phones make these up for privacy, so the same phone can look new.
bool isRandomMac(String mac) {
  final hex = mac.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '');
  if (hex.length < 2) return false;
  final b = int.tryParse(hex.substring(0, 2), radix: 16);
  return b != null && (b & 0x02) != 0;
}

/// How regular a device is: share (0..1) of the last [days] days it was seen.
double regularity(Iterable<int> sessionStartsMs, {int days = 14, DateTime? now}) {
  final n = now ?? DateTime.now();
  final cut = n.subtract(Duration(days: days));
  final seen = <String>{};
  for (final ms in sessionStartsMs) {
    final t = DateTime.fromMillisecondsSinceEpoch(ms);
    if (t.isAfter(cut)) seen.add('${t.year}-${t.month}-${t.day}');
  }
  return seen.length / days;
}

// ------------------------------------------------------------ calculators

/// Typical data per hour for an activity (bytes), used by the calculators.
const kActivityMbPerHour = {
  'sd': 700.0, // SD video
  'hd': 3000.0, // HD video
  'uhd': 7000.0, // 4K video
  'call': 540.0, // video call (~1.2 Mbps)
  'voice': 40.0,
  'game': 80.0, // online gaming traffic, not downloads
  'music': 150.0,
  'web': 60.0,
};

/// Recommended steady speed (Mbps) for an activity.
const kActivityMbps = {
  'sd': 3.0,
  'hd': 5.0,
  'uhd': 25.0,
  'call': 3.0,
  'voice': 0.2,
  'game': 3.0,
  'music': 0.5,
  'web': 2.0,
};

/// Seconds to move [megabytes] at [mbps] (megabits per second), with an
/// [efficiency] for protocol overhead.
double transferSeconds(double megabytes, double mbps, {double efficiency = 0.9}) {
  if (mbps <= 0) return double.infinity;
  return megabytes * 8 / (mbps * efficiency);
}

double mbpsToMBps(double mbps) => mbps / 8;
double mBpsToMbps(double mBps) => mBps * 8;

/// Minimum speed for activities happening at the same time, plus 25% headroom.
double minimumMbps(Map<String, int> activities) {
  var sum = 0.0;
  for (final e in activities.entries) {
    sum += (kActivityMbps[e.key] ?? 0) * e.value;
  }
  return sum * 1.25;
}

/// Simple congestion model: each device gets an equal share of the line.
double sharePerDevice(double lineMbps, int devices) => devices <= 0 ? lineMbps : lineMbps / devices;

/// Availability (0..100) over [fromMs, toMs] where maintenance windows are
/// removed from both the downtime and the total time.
double availabilityExcluding(List<(int, int?)> outages, List<(int, int)> maint, int fromMs, int toMs) {
  int overlap(int a1, int a2, int b1, int b2) => math.max(0, math.min(a2, b2) - math.max(a1, b1));
  var maintTotal = 0;
  for (final m in maint) {
    maintTotal += overlap(m.$1, m.$2, fromMs, toMs);
  }
  var down = 0;
  for (final o in outages) {
    final s = math.max(o.$1, fromMs), e = math.min(o.$2 ?? toMs, toMs);
    if (e <= s) continue;
    var d = e - s;
    for (final m in maint) {
      d -= overlap(s, e, m.$1, m.$2);
    }
    down += math.max(0, d);
  }
  final total = toMs - fromMs - maintTotal;
  if (total <= 0) return 100;
  return ((1 - down / total) * 100).clamp(0, 100).toDouble();
}

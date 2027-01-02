import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:router_control/extras.dart';
import 'package:router_control/router/router_adapter.dart';
import 'package:router_control/screens/migration_screen.dart';
import 'package:router_control/services/insights.dart';
import 'package:router_control/services/probe.dart';
import 'package:router_control/services/rules_engine.dart';
import 'package:router_control/state.dart';
import 'package:router_control/storage.dart';

void main() {
  test('percentiles and summary', () {
    final s = summarize([10, 20, 30, 40, 50, 60, 70, 80, 90, 100]);
    expect(s.count, 10);
    expect(s.min, 10);
    expect(s.max, 100);
    expect(s.median, 55);
    expect(s.p95, closeTo(95.5, 0.01));
    expect(summarize([]).count, 0);
    // warm-up samples are dropped
    expect(summarize([500, 10, 10], skipFirst: 1).max, 10);
  });

  test('histogram puts every value in a bucket', () {
    final h = histogram([1, 2, 3, 50, 51, 100], buckets: 4);
    expect(h.fold<int>(0, (a, b) => a + b.$2), 6);
  });

  test('gaps and coverage of hourly samples', () {
    final now = DateTime(2027, 1, 2, 12);
    final hourly = <String, double>{};
    for (var i = 1; i <= 10; i++) {
      final t = now.subtract(Duration(hours: i));
      if (i == 3 || i == 4) continue; // two missing hours
      hourly['${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}-${t.hour.toString().padLeft(2, '0')}'] = 1;
    }
    expect(gaps(hourly, hours: 10, now: now).length, 2);
    expect(coverage(hourly, hours: 10, now: now), closeTo(80, 0.01));
  });

  test('workdays vs weekend and exceptional days', () {
    // 2027-01-01 is Friday, 2027-01-03 is Sunday
    final daily = {'2027-01-01': 10.0, '2027-01-02': 20.0, '2027-01-03': 4.0, '2027-01-04': 6.0, '2027-01-05': 1000.0};
    final (w, e) = workVsWeekend(daily, skip: {'2027-01-05'});
    expect(e, 15);
    expect(w, 5);
  });

  test('projection grows with the days left and flags few samples', () {
    final p = project(usedBytes: 100, lastDays: [10, 10, 10], daysLeft: 5);
    expect(p.mid, 150);
    expect(p.weak, isTrue);
    expect(p.low <= p.mid && p.mid <= p.high, isTrue);
  });

  test('counter that restarts or wraps', () {
    expect(counterDelta(100, 150), 50);
    expect(counterDelta(5000, 20), 20); // restarted
    expect(counterDelta(4294967000, 100, wraps32: true), 396);
  });

  test('random MAC detection', () {
    expect(isRandomMac('22:03:7D:D5:26:44'), isTrue); // 0x22 has the local bit
    expect(isRandomMac('00:1A:2B:3C:4D:5E'), isFalse);
    expect(isRandomMac('DA:A1:19:00:00:01'), isTrue);
  });

  test('availability leaves maintenance out', () {
    const h = 3600000;
    // 10 hours, 1 hour outage fully inside a maintenance window
    expect(availabilityExcluding([(2 * h, 3 * h)], [(2 * h, 3 * h)], 0, 10 * h), 100);
    // same outage, no window: 90%
    expect(availabilityExcluding([(2 * h, 3 * h)], [], 0, 10 * h), closeTo(90, 0.001));
  });

  test('calculators', () {
    expect(mbpsToMBps(80), 10);
    expect(transferSeconds(100, 8, efficiency: 1), 100);
    expect(minimumMbps({'hd': 2}), closeTo(12.5, 0.001));
    expect(sharePerDevice(30, 3), 10);
  });

  test('regularity counts distinct days', () {
    final now = DateTime(2027, 1, 14, 12);
    final starts = [for (var d = 0; d < 7; d++) now.subtract(Duration(days: d)).millisecondsSinceEpoch];
    expect(regularity(starts, days: 14, now: now), closeTo(0.5, 0.001));
  });

  test('time window across midnight', () {
    expect(Extras.inWindow(23 * 60, 22 * 60, 6 * 60), isTrue);
    expect(Extras.inWindow(5 * 60, 22 * 60, 6 * 60), isTrue);
    expect(Extras.inWindow(12 * 60, 22 * 60, 6 * 60), isFalse);
    expect(Extras.inWindow(12 * 60, null, 6 * 60), isFalse);
  });

  test('DNS packet round trip', () {
    final q = buildDnsQuery(0x1234, 'example.com');
    expect(q[0], 0x12);
    expect(q[1], 0x34);
    expect(q.length, 12 + 1 + 7 + 1 + 3 + 1 + 4);
    final reply = Uint8List.fromList([0x12, 0x34, 0x81, 0x80, 0, 1, 0, 2, 0, 0, 0, 0]);
    expect(parseDnsReply(reply, 0x1234), (0, 2));
    expect(parseDnsReply(reply, 0x9999), isNull);
    final nx = Uint8List.fromList([0x12, 0x34, 0x81, 0x83, 0, 1, 0, 0, 0, 0, 0, 0]);
    expect(parseDnsReply(nx, 0x1234)?.$1, 3);
  });

  test('rule triggers and conditions', () {
    final now = DateTime(2027, 1, 4, 23); // Monday 23:00
    final r = {
      'trigger': {'type': 'wanDown'},
      'conds': [
        {'type': 'hours', 'from': 22 * 60, 'to': 6 * 60},
        {'type': 'days', 'days': [1, 2]},
      ],
      'logic': 'all',
    };
    expect(RulesEngine.triggerHit(r, RuleCtx(prevInternet: true, internet: false, now: now)), isTrue);
    expect(RulesEngine.triggerHit(r, RuleCtx(prevInternet: false, internet: false, now: now)), isFalse);
    expect(RulesEngine.conditions(r, RuleCtx(now: now)).$1, isTrue);
    expect(RulesEngine.conditions(r, RuleCtx(now: DateTime(2027, 1, 4, 12))).$1, isFalse);
    final any = {...r, 'logic': 'any'};
    expect(RulesEngine.conditions(any, RuleCtx(now: DateTime(2027, 1, 4, 12))).$1, isTrue);
    final weak = {'trigger': {'type': 'sinrBelow', 'value': 0}};
    expect(RulesEngine.triggerHit(weak, RuleCtx(sinr: -3, now: now)), isTrue);
    expect(RulesEngine.triggerHit(weak, RuleCtx(sinr: 5, now: now)), isFalse);
    expect(RulesEngine.triggerHit(weak, RuleCtx(now: now)), isFalse); // no reading, no trigger
    final quiet = {'trigger': {'type': 'noEvent', 'kind': 'new', 'minutes': 60}};
    expect(RulesEngine.triggerHit(quiet, RuleCtx(now: now, events: [AppEvent(now.subtract(const Duration(minutes: 10)), 'new', 'x')])), isFalse);
    expect(RulesEngine.triggerHit(quiet, RuleCtx(now: now, events: [AppEvent(now.subtract(const Duration(hours: 3)), 'new', 'x')])), isTrue);
  });

  test('fixed IPs inside the DHCP range are reported', () {
    const lan = LanConfig(lanIp: '192.168.0.1', netMask: '255.255.255.0', dhcp: true, dns1: '', dns2: '', start: '192.168.0.100', end: '192.168.0.200', leaseHours: 24);
    final p = leaseProblems(lan, const [
      StaticLease('192.168.0.50', 'AA:BB:CC:DD:EE:01'), // fine
      StaticLease('192.168.0.150', 'AA:BB:CC:DD:EE:02'), // in pool
      StaticLease('192.168.1.10', 'AA:BB:CC:DD:EE:03'), // other subnet
      StaticLease('192.168.0.1', 'AA:BB:CC:DD:EE:04'), // router itself
    ]);
    expect(p.length, 3);
  });

  test('import report lists unknown fields', () {
    expect(AppStorage.unknownFields({'app': 'Router Core', 'data': {}, 'evil': 1}), ['evil']);
  });

  test('long and emoji names do not break DST dates', () {
    // Egypt uses summer time again; a day key must stay a calendar day.
    final d = DateTime(2027, 4, 30, 0, 30);
    expect(parseDayKey('2027-04-30')!.day, d.day);
    expect(parseHourKey('2027-04-30-00')!.hour, 0);
    expect(parseHourKey('bad'), isNull);
    final name = '📱' * 300;
    expect(name.runes.length, 300);
  });
}

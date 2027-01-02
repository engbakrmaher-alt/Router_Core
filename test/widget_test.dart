import 'package:flutter_test/flutter_test.dart';
import 'package:router_control/router/router_adapter.dart';
import 'package:router_control/state.dart';
import 'package:router_control/services/toolkit.dart';
import 'package:router_control/router/zlt_adapter.dart';

void main() {
  test('normalizeMac accepts common formats', () {
    expect(normalizeMac('22-03-7d-d5-26-44'), '22:03:7D:D5:26:44');
    expect(normalizeMac('22037DD52644'), '22:03:7D:D5:26:44');
  });

  test('normalizeMac rejects bad input', () {
    expect(() => normalizeMac('not a mac'), throwsA(isA<RouterException>()));
  });

  test('schedule inside one day', () {
    final s = Schedule(name: 'مذاكرة', days: [1], start: 17 * 60, end: 20 * 60);
    expect(s.activeAt(DateTime(2026, 12, 28, 18)), isTrue); // Monday
    expect(s.activeAt(DateTime(2026, 12, 28, 21)), isFalse);
    expect(s.activeAt(DateTime(2026, 12, 29, 18)), isFalse); // Tuesday
  });

  test('schedule across midnight', () {
    final s = Schedule(name: 'نوم', days: [1], start: 22 * 60, end: 7 * 60);
    expect(s.activeAt(DateTime(2026, 12, 28, 23)), isTrue); // Monday night
    expect(s.activeAt(DateTime(2026, 12, 29, 6)), isTrue); // Tuesday morning, from Monday
    expect(s.activeAt(DateTime(2026, 12, 29, 23)), isFalse); // Tuesday night not chosen
    expect(s.activeAt(DateTime(2026, 12, 28, 6)), isFalse); // Monday morning belongs to Sunday
  });

  test('subnet calculator', () {
    final r = Subnet.parse('192.168.1.77/24')!;
    expect(r.network, '192.168.1.0');
    expect(r.broadcast, '192.168.1.255');
    expect(r.hosts, 254);
    expect(Subnet.parse('10.0.0.1', '255.255.255.252')!.hosts, 2);
    expect(Subnet.parse('300.1.1.1/24'), isNull);
  });

  test('address kinds', () {
    expect(AppState.ipKind('100.70.1.2'), 'cgnat');
    expect(AppState.ipKind('192.168.0.5'), 'private');
    expect(AppState.ipKind('41.33.1.2'), 'public');
  });

  test('schedule date range and holidays', () {
    final s = Schedule(name: 'x', days: [1, 2, 3, 4, 5, 6, 7], start: 8 * 60, end: 10 * 60, from: '2027-01-10', to: '2027-01-20', holidayOff: true);
    expect(s.activeAt(DateTime(2027, 1, 5, 9)), isFalse); // before range
    expect(s.activeAt(DateTime(2027, 1, 12, 9)), isTrue);
    Schedule.holidays = {'2027-01-12'};
    expect(s.activeAt(DateTime(2027, 1, 12, 9)), isFalse); // holiday
    Schedule.holidays = {};
  });

  test('diagnostics log never keeps secrets', () {
    // the log only copies whitelisted fields, so a reply holding a
    // password, token or session id must not show them
    ZltAdapter.diagnostics.clear();
    ZltAdapter.logForTest({'passwd': 'secret123', 'token': 'abc', 'sessionId': 'zzz', 'success': true, 'message': '0'});
    final text = ZltAdapter.diagnostics.join(' ');
    expect(text.contains('secret123'), isFalse);
    expect(text.contains('zzz'), isFalse);
    expect(text.contains('abc'), isFalse);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:router_control/router/router_adapter.dart';
import 'package:router_control/state.dart';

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
}

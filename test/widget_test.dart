import 'package:flutter_test/flutter_test.dart';
import 'package:router_control/router/router_adapter.dart';

void main() {
  test('normalizeMac accepts common formats', () {
    expect(normalizeMac('22-03-7d-d5-26-44'), '22:03:7D:D5:26:44');
    expect(normalizeMac('22037DD52644'), '22:03:7D:D5:26:44');
  });

  test('normalizeMac rejects bad input', () {
    expect(() => normalizeMac('not a mac'), throwsA(isA<RouterException>()));
  });
}

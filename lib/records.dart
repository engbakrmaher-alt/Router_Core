import 'dart:math';

import 'storage.dart';

/// A small list of JSON records kept on the device (inventory, tickets,
/// payments, speed tests...). Each record gets an 'id'.
class Records {
  final AppStorage storage;
  final String key;
  final int max;
  Records(this.storage, this.key, {this.max = 500});

  List<Map<String, dynamic>> get all => storage.readList(key);

  static String newId() => '${DateTime.now().microsecondsSinceEpoch}${Random().nextInt(999)}';

  Future<Map<String, dynamic>> add(Map<String, dynamic> r) async {
    final list = all;
    r['id'] ??= newId();
    r['created'] ??= DateTime.now().millisecondsSinceEpoch;
    list.insert(0, r);
    if (list.length > max) list.removeRange(max, list.length);
    await storage.writeList(key, list);
    return r;
  }

  Future<void> put(Map<String, dynamic> r) async {
    final list = all;
    final i = list.indexWhere((x) => x['id'] == r['id']);
    if (i < 0) {
      list.insert(0, r);
    } else {
      list[i] = r;
    }
    await storage.writeList(key, list);
  }

  Future<void> remove(String id) async => storage.writeList(key, all..removeWhere((x) => x['id'] == id));
  Future<void> clear() => storage.writeList(key, []);
}

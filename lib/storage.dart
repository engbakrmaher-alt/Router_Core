import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Everything the app remembers on the phone.
/// The router password goes to the Android keystore (secure storage);
/// names, known devices and pause timers go to normal preferences.
class AppStorage {
  static const _secure = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  final SharedPreferences _prefs;

  AppStorage._(this._prefs);

  static Future<AppStorage> open() async =>
      AppStorage._(await SharedPreferences.getInstance());

  // ---- router login
  String get host => _prefs.getString('host') ?? '192.168.0.1';
  String get username => _prefs.getString('username') ?? 'admin';
  bool get rememberPassword => _prefs.getBool('remember') ?? true;

  Future<void> saveLogin(String host, String username, bool remember) async {
    await _prefs.setString('host', host);
    await _prefs.setString('username', username);
    await _prefs.setBool('remember', remember);
  }

  Future<String?> readPassword() => _secure.read(key: 'password');
  Future<void> writePassword(String value) => _secure.write(key: 'password', value: value);
  Future<void> deletePassword() => _secure.delete(key: 'password');

  // ---- device names chosen by the user, keyed by MAC
  Map<String, String> get aliases => _readMap('aliases');
  Future<void> setAlias(String mac, String name) async {
    final m = aliases;
    if (name.trim().isEmpty) {
      m.remove(mac);
    } else {
      m[mac] = name.trim();
    }
    await _prefs.setString('aliases', jsonEncode(m));
  }

  // ---- devices the user has already seen (to flag new ones)
  Set<String> get knownMacs => (_prefs.getStringList('known') ?? const []).toSet();
  bool get hasKnownList => _prefs.containsKey('known');
  Future<void> addKnown(Iterable<String> macs) async {
    final s = knownMacs..addAll(macs);
    await _prefs.setStringList('known', s.toList());
  }

  // ---- timed pauses: MAC -> unblock time (ms since epoch)
  Map<String, int> get pauses {
    final raw = _readMap('pauses');
    return raw.map((k, v) => MapEntry(k, int.tryParse(v) ?? 0));
  }

  Future<void> setPause(String mac, DateTime until) async {
    final m = _readMap('pauses')..[mac] = '${until.millisecondsSinceEpoch}';
    await _prefs.setString('pauses', jsonEncode(m));
  }

  Future<void> clearPause(String mac) async {
    final m = _readMap('pauses')..remove(mac);
    await _prefs.setString('pauses', jsonEncode(m));
  }

  // ---- USSD shortcuts (name -> code), seeded with common e& Egypt codes
  static const defaultShortcuts = {
    'باقات النت': '*566#',
    'خدمات الخط والرصيد': '*3333#',
    'تجديد الباقة': '*807#',
  };

  Map<String, String> get ussdShortcuts =>
      _prefs.containsKey('ussd') ? _readMap('ussd') : Map.of(defaultShortcuts);

  Future<void> saveUssdShortcuts(Map<String, String> m) =>
      _prefs.setString('ussd', jsonEncode(m));

  // ---- appearance and alerts
  bool get darkMode => _prefs.getBool('dark') ?? false;
  Future<void> setDarkMode(bool v) => _prefs.setBool('dark', v);
  bool get newDeviceAlerts => _prefs.getBool('alerts') ?? true;
  Future<void> setNewDeviceAlerts(bool v) => _prefs.setBool('alerts', v);

  // ---- generic JSON helpers for lists of maps
  List<Map<String, dynamic>> readList(String key) {
    final raw = _prefs.getString(key);
    if (raw == null) return [];
    try {
      final d = jsonDecode(raw);
      if (d is List) return [for (final e in d) if (e is Map) Map<String, dynamic>.from(e)];
    } catch (_) {}
    return [];
  }

  Future<void> writeList(String key, List<Map<String, dynamic>> v) => _prefs.setString(key, jsonEncode(v));

  Map<String, dynamic> readObject(String key) {
    final raw = _prefs.getString(key);
    if (raw == null) return {};
    try {
      final d = jsonDecode(raw);
      if (d is Map) return Map<String, dynamic>.from(d);
    } catch (_) {}
    return {};
  }

  Future<void> writeObject(String key, Map<String, dynamic> v) => _prefs.setString(key, jsonEncode(v));

  // ---- data plan
  double get quotaGb => _prefs.getDouble('quotaGb') ?? 0;
  int get billingDay => _prefs.getInt('billingDay') ?? 1;
  Future<void> setPlan(double gb, int day) async {
    await _prefs.setDouble('quotaGb', gb);
    await _prefs.setInt('billingDay', day);
  }

  Map<String, String> _readMap(String key) {
    final raw = _prefs.getString(key);
    if (raw == null) return {};
    try {
      final d = jsonDecode(raw);
      if (d is Map) return d.map((k, v) => MapEntry('$k', '$v'));
    } catch (_) {}
    return {};
  }
}

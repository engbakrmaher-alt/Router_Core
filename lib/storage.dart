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

  /// Plain value for the Android home widget (read natively as flutter.<key>).
  Future<void> setRaw(String key, String v) => _prefs.setString(key, v);

  // ---- backup (no passwords: those live only in secure storage)
  /// Removes every saved setting, list and password from this device.
  Future<void> wipeAll() async {
    await _prefs.clear();
    await _secure.deleteAll();
  }

  static const _backupSkip = {'snapshots', 'wanLog', 'apiLog', 'history', 'events', 'usage', 'dayBase', 'schedBlocked', 'usageAlert', 'telegram', 'pauses'};

  Map<String, dynamic> exportAll() => {
        'app': 'Router Core',
        'version': 1,
        'saved': DateTime.now().toIso8601String(),
        'data': {
          for (final k in _prefs.getKeys())
            if (!_backupSkip.contains(k) && !k.startsWith('rc_')) k: _prefs.get(k),
        },
      };

  /// Largest backup file the app accepts (protects memory on phones).
  static const maxImportBytes = 8 * 1024 * 1024;

  /// What the last import skipped, with the reason, for the report.
  List<String> lastImportSkipped = [];

  /// Fields in the file the app doesn't know (shown before importing).
  static List<String> unknownFields(Map<String, dynamic> j) =>
      [for (final k in j.keys) if (!const {'app', 'version', 'saved', 'data'}.contains(k)) k];

  Future<int> importAll(Map<String, dynamic> j) async {
    if (j['app'] != 'Router Core' || j['data'] is! Map) throw 'الملف ده مش نسخة احتياطية من Router Core';
    lastImportSkipped = [];
    var n = 0;
    for (final e in (j['data'] as Map).entries) {
      final k = '${e.key}';
      final v = e.value;
      if (_backupSkip.contains(k)) continue;
      if (k.length > 64 || k.contains('password') || k.startsWith('rc_')) {
        lastImportSkipped.add('$k: not allowed');
        continue;
      }
      if (v is String && (v.startsWith('[') || v.startsWith('{'))) {
        try {
          jsonDecode(v);
        } catch (_) {
          lastImportSkipped.add('$k: broken JSON');
          continue;
        }
      }
      if (v is bool) {
        await _prefs.setBool(k, v);
      } else if (v is int) {
        await _prefs.setInt(k, v);
      } else if (v is double) {
        await _prefs.setDouble(k, v);
      } else if (v is String) {
        await _prefs.setString(k, v);
      } else if (v is List) {
        await _prefs.setStringList(k, [for (final x in v) '$x']);
      } else {
        lastImportSkipped.add('$k: unsupported value');
        continue;
      }
      n++;
    }
    return n;
  }

  // ---- saved routers (passwords per router in secure storage)
  List<Map<String, dynamic>> get routers => readList('routers');
  Future<void> saveRouter(String name, String host, String user) async {
    final list = routers..removeWhere((r) => r['host'] == host);
    list.insert(0, {'name': name, 'host': host, 'user': user});
    await writeList('routers', list);
  }

  Future<void> removeRouter(String host) async {
    await writeList('routers', routers..removeWhere((r) => r['host'] == host));
    await _secure.delete(key: 'password@$host');
  }

  Future<String?> readPasswordFor(String host) async =>
      await _secure.read(key: 'password@$host') ?? (host == this.host ? await readPassword() : null);
  Future<void> writePasswordFor(String host, String v) => _secure.write(key: 'password@$host', value: v);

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

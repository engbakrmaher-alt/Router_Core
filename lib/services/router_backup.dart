import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../l10n.dart';
import '../router/router_adapter.dart';
import '../state.dart';

/// Saves the router settings the app can read into a file, and puts them
/// back. Router-admin passwords are never included.
class RouterBackup {
  static Future<Map<String, dynamic>> collect(AppState s) async {
    final r = s.router;
    final out = <String, dynamic>{'app': 'Router Core', 'kind': 'router', 'model': r.modelName, 'saved': DateTime.now().toIso8601String()};
    Future<void> grab(String k, Future<Object?> Function() f) async {
      try {
        out[k] = await s.guarded(f);
      } catch (_) {}
    }

    await grab('wifi', () async {
      final w = await r.wifiSettings();
      return {'ssid': w.ssid, 'password': w.password, 'hidden': w.hidden, 'enabled': w.enabled, 'authType': w.authType, 'cipher': w.cipher};
    });
    await grab('urls', () async => [for (final u in await r.urlRules()) {'url': u.url, 'remark': u.remark, 'ip': u.ipVersion, 'on': u.enabled}]);
    await grab('leases', () async => [for (final l in await r.leases()) {'ip': l.ip, 'mac': l.mac}]);
    await grab('restart', () async {
      final x = await r.restartSchedule();
      return {'on': x.enabled, 'h': x.hour, 'm': x.minute, 'days': x.days};
    });
    await grab('lan', () async {
      final c = await r.lanConfig();
      return {'dns1': c.dns1, 'dns2': c.dns2, 'start': c.start, 'end': c.end, 'lease': c.leaseHours};
    });
    out['blocked'] = s.blocked.toList();
    return out;
  }

  static Future<bool> save(AppState s) async {
    final j = await collect(s);
    final bytes = Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent('  ').convert(j)));
    final n = DateTime.now();
    final path = await FilePicker.platform.saveFile(
        dialogTitle: L('احفظ إعدادات الراوتر', 'Save router settings'), fileName: 'RouterCore-router-${n.year}-${n.month}-${n.day}.json', bytes: bytes);
    if (path == null) return false;
    if (!Platform.isAndroid && !Platform.isIOS) await File(path).writeAsBytes(bytes);
    return true;
  }

  static Future<Map<String, dynamic>?> pick() async {
    final f = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final b = f?.files.single.bytes;
    if (b == null) return null;
    final j = jsonDecode(utf8.decode(b));
    if (j is! Map || j['kind'] != 'router') throw L('الملف ده مش نسخة إعدادات راوتر من Router Core', 'Not a Router Core router-settings file');
    return Map<String, dynamic>.from(j);
  }

  /// Applies the parts the user ticked. Returns what was restored.
  static Future<List<String>> restore(AppState s, Map<String, dynamic> j, Set<String> parts) async {
    final r = s.router;
    final done = <String>[];
    s.markSelfChange();
    if (parts.contains('urls') && j['urls'] is List) {
      await s.guarded(() => r.saveUrlRules([
            for (final u in j['urls'] as List)
              UrlRule(url: '${u['url']}', remark: '${u['remark'] ?? ''}', ipVersion: '${u['ip'] ?? 'IPV4'}', enabled: u['on'] != false)
          ]));
      done.add(L('المواقع المحجوبة', 'blocked sites'));
    }
    if (parts.contains('leases') && j['leases'] is List) {
      await s.guarded(() => r.saveLeases([for (final l in j['leases'] as List) StaticLease('${l['ip']}', '${l['mac']}')]));
      done.add(L('العناوين الثابتة', 'fixed IPs'));
    }
    if (parts.contains('restart') && j['restart'] is Map) {
      final x = j['restart'] as Map;
      await s.guarded(() => r.saveRestartSchedule(RestartSchedule(
          enabled: x['on'] == true, hour: (x['h'] as num).toInt(), minute: (x['m'] as num).toInt(), days: [for (final d in x['days'] as List) (d as num).toInt()])));
      done.add(L('الريستارت التلقائي', 'scheduled restart'));
    }
    if (parts.contains('blocked') && j['blocked'] is List) {
      for (final m in j['blocked'] as List) {
        if (!s.blocked.contains('$m')) await s.setBlocked('$m', true);
      }
      done.add(L('الأجهزة المحظورة', 'blocked devices'));
    }
    if (parts.contains('wifi') && j['wifi'] is Map) {
      final w = j['wifi'] as Map;
      await s.guarded(() => r.saveWifiSettings(WifiSettings(
          enabled: w['enabled'] != false, ssid: '${w['ssid']}', password: '${w['password']}', hidden: w['hidden'] == true,
          authType: '${w['authType']}', cipher: '${w['cipher']}')));
      done.add(L('الواي فاي', 'Wi-Fi'));
    }
    return done;
  }
}

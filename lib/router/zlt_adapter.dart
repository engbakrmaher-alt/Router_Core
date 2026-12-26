import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'router_adapter.dart';

/// Adapter for the ZLT S50 4G router (e& / Etisalat Egypt, firmware 1.06.x).
/// Protocol: POST JSON to /cgi-bin/http.cgi, each request has a numeric "cmd".
/// Command numbers come from the router's own main.js (RequestCmd).
class ZltAdapter implements RouterAdapter {
  static const _cmdLogin = 100;
  static const _cmdLogout = 101;
  static const _cmdSysStatus = 113;
  static const _cmdNextLoginTime = 232; // gives the login token + lock info
  static const _cmdDhcpClients = 223;
  static const _cmdMacFilter = 23;
  static const _cmdDefaultFilter = 28;
  static const _cmdApplyFilter = 20;
  static const _maxRules = 32;
  static const _appTag = 'RC';

  @override
  final String host;
  String _sessionId = '';
  final http.Client _client;

  ZltAdapter({this.host = '192.168.0.1', http.Client? client})
      : _client = client ?? http.Client();

  /// Last router replies, for the in-app diagnostic screen.
  /// Only these harmless fields are kept: no passwords, tokens or session ids.
  static final List<String> diagnostics = [];
  static const _safeFields = {
    'success', 'message', 'buffer', 'netx_login_time', 'login_times',
    'login_fail', 'login_fail2', 'login_time', 'user_level',
  };

  static void _log(int cmd, String method, Object detail) {
    final t = DateTime.now();
    final stamp = '${t.hour.toString().padLeft(2, '0')}:'
        '${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';
    diagnostics.add('$stamp  cmd=$cmd $method  $detail');
    if (diagnostics.length > 40) diagnostics.removeAt(0);
  }

  @override
  String get modelName => 'ZLT S50';

  @override
  bool get isLoggedIn => _sessionId.isNotEmpty;

  Uri get _cgi => Uri.parse('http://$host/cgi-bin/http.cgi');

  Future<Map<String, dynamic>> _send(Map<String, dynamic> payload) async {
    payload.putIfAbsent('method', () => 'GET');
    payload.putIfAbsent('language', () => 'EN');
    payload.putIfAbsent('sessionId', () => _sessionId);
    final http.Response resp;
    try {
      resp = await _client
          .post(
            _cgi,
            headers: {
              'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
              'X-Requested-With': 'XMLHttpRequest',
              'Referer': 'http://$host/index.html',
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 10));
    } on TimeoutException {
      _log(payload['cmd'] as int? ?? -1, '${payload['method']}', 'timeout');
      throw RouterException(RouterErrorKind.unreachable,
          'الراوتر مش بيرد. اتأكد إنك متوصل بشبكته.');
    } on SocketException catch (e) {
      _log(payload['cmd'] as int? ?? -1, '${payload['method']}', 'socket: ${e.message}');
      throw RouterException(RouterErrorKind.unreachable,
          'مش قادر أوصل للراوتر على $host. اتأكد إنك متوصل بالواي فاي بتاعه.');
    } on http.ClientException {
      throw RouterException(RouterErrorKind.unreachable,
          'مش قادر أوصل للراوتر على $host.');
    }

    final cmd = payload['cmd'] as int? ?? -1;
    final method = '${payload['method']}';
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(resp.bodyBytes));
    } on FormatException {
      _log(cmd, method, 'HTTP ${resp.statusCode}, non-JSON reply');
      throw RouterException(RouterErrorKind.failed, 'الراوتر رد برد غير مفهوم.');
    }
    if (decoded is Map) {
      final safe = {
        for (final e in decoded.entries)
          if (_safeFields.contains(e.key)) e.key: e.value,
      };
      _log(cmd, method, jsonEncode(safe));
    }
    if (decoded is! Map<String, dynamic>) {
      throw RouterException(RouterErrorKind.failed, 'الراوتر رد برد غير مفهوم.');
    }
    if (decoded['message'] == 'NO_AUTH') {
      _sessionId = '';
      throw RouterException(RouterErrorKind.notAuthorized,
          'الجلسة انتهت أو حد تاني دخل على الراوتر.');
    }
    return decoded;
  }

  static String _randomHex(int bytes) {
    final r = Random.secure();
    return List.generate(bytes, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'))
        .join();
  }

  static int _int(Object? v) => int.tryParse('${v ?? ''}') ?? 0;

  // ------------------------------------------------------------------ auth

  @override
  Future<void> login(String username, String password) async {
    final pre = await _send({'cmd': _cmdNextLoginTime, 'sessionId': ''});
    final token = '${pre['token'] ?? ''}';
    if (token.isEmpty) {
      throw RouterException(RouterErrorKind.failed, 'الراوتر مابعتش رمز الدخول.');
    }
    // Seen on the device: "buffer" = failed logins since the last success,
    // "netx_login_time" = seconds since the last failure. After 3 failures the
    // router locks login for ~180 s; trying inside that window extends it.
    final failed = _int(pre['buffer']);
    final sinceFail = _int(pre['netx_login_time']);
    const lockSeconds = 200; // 180 s plus a safety margin
    if (failed >= 3 && sinceFail < lockSeconds) {
      final wait = lockSeconds - sinceFail;
      throw RouterException(
        RouterErrorKind.locked,
        'الراوتر قافل الدخول مؤقتاً بعد $failed محاولات غلط. استنى ${_minutes(wait)} وجرب تاني.',
        waitSeconds: wait,
        attempts: failed,
      );
    }

    final hash = sha256.convert(utf8.encode(token + password)).toString();
    final data = await _send({
      'cmd': _cmdLogin,
      'method': 'POST',
      'sessionId': _randomHex(32),
      'username': username,
      'passwd': hash,
      'isAutoUpgrade': '0',
      'subcmd': 0,
    });

    if (data['login_fail'] == 'fail' || data['login_fail2'] == 'fail') {
      final attempts = _int(data['login_times']);
      final wait = _int(data['login_time']);
      if (data['login_fail2'] == 'fail' || attempts >= 3) {
        throw RouterException(
          RouterErrorKind.locked,
          'الراوتر قفل الدخول بعد $attempts محاولات. استنى ${_minutes(wait)} وجرب تاني.',
          waitSeconds: wait,
          attempts: attempts,
        );
      }
      throw RouterException(
        RouterErrorKind.wrongPasswordOrBusy,
        'الراوتر رفض الدخول (محاولة $attempts من 3). '
        'يا إما الباسورد غلط، يا إما فيه حد داخل على صفحة الراوتر دلوقتي. '
        'اقفل صفحة الراوتر من أي متصفح وجرب تاني.',
        attempts: attempts,
      );
    }
    final sid = '${data['sessionId'] ?? ''}';
    if (data['success'] != true || sid.isEmpty) {
      throw RouterException(RouterErrorKind.failed, 'الدخول فشل.');
    }
    _sessionId = sid;
  }

  static String _minutes(int seconds) {
    if (seconds <= 0) return 'شوية';
    final m = (seconds / 60).ceil();
    return m <= 1 ? 'دقيقة' : '$m دقايق';
  }

  @override
  Future<void> logout() async {
    if (_sessionId.isEmpty) return;
    try {
      await _send({'cmd': _cmdLogout, 'method': 'POST'});
    } catch (_) {
      // ignore: the session is dropped locally anyway
    }
    _sessionId = '';
  }

  // ---------------------------------------------------------------- status

  @override
  Future<RouterStatus> status() async {
    final d = await _send({'cmd': _cmdSysStatus});
    return RouterStatus(
      networkType: '${d['network_type_str'] ?? ''}',
      signalLevel: _int(d['signal_lvl']),
      operatorName: '${d['network_operator'] ?? ''}',
      simReady: '${d['sim_status']}' == '1',
    );
  }

  @override
  Future<List<ConnectedDevice>> devices() async {
    final d = await _send({'cmd': _cmdDhcpClients});
    final list = d['dhcp_list_info'];
    if (list is! List) return const [];
    final result = <ConnectedDevice>[];
    for (final e in list) {
      if (e is! Map) continue;
      final String mac;
      try {
        mac = normalizeMac('${e['mac']}');
      } on RouterException {
        continue; // skip a row with a broken MAC instead of failing the list
      }
      result.add(ConnectedDevice(
        mac: mac,
        ip: '${e['ip'] ?? ''}',
        hostname: '${e['hostname'] ?? ''}',
        interface: '${e['interface'] ?? ''}',
      ));
    }
    return result;
  }

  // ------------------------------------------------------------ MAC filter

  Future<List<Map<String, dynamic>>> _rules() async {
    final d = await _send({'cmd': _cmdMacFilter, 'getfun': true});
    final list = d['datas'];
    if (list is! List) return [];
    return [
      for (final r in list)
        if (r is Map)
          {
            // Send back exactly the fields the web page sends
            'enableLink': r['enableLink'] == true,
            'remark': '${r['remark'] ?? ''}',
            'ippro': '${r['ippro'] ?? 'IPV4'}',
            'mac': '${r['mac'] ?? ''}'.toUpperCase(),
            'enableRule': r['enableRule'] == true,
          },
    ];
  }

  Future<void> _saveRules(List<Map<String, dynamic>> rules) async {
    final saved = await _send({
      'cmd': _cmdMacFilter,
      'method': 'POST',
      'success': true,
      'datas': rules,
    });
    if (saved['success'] != true) {
      throw RouterException(RouterErrorKind.failed, 'حفظ قواعد الحظر فشل.');
    }
    final applied = await _send({'cmd': _cmdApplyFilter, 'method': 'POST'});
    if (applied['success'] != true) {
      throw RouterException(RouterErrorKind.failed, 'تطبيق قواعد الحظر فشل.');
    }
  }

  Future<bool> _isBlacklist() async {
    final d = await _send({'cmd': _cmdDefaultFilter});
    final rows = d['datas'];
    if (rows is! List || rows.isEmpty || rows.first is! Map) return true;
    return (rows.first as Map)['acceptAll'] == true;
  }

  @override
  Future<Set<String>> blockedMacs() async {
    final rules = await _rules();
    return {
      for (final r in rules)
        if (r['enableRule'] == true) r['mac'] as String,
    };
  }

  @override
  Future<void> block(String mac) async {
    final m = normalizeMac(mac);
    if (!await _isBlacklist()) {
      throw RouterException(RouterErrorKind.unsupported,
          'الفلتر في الراوتر شغال بنظام "القائمة البيضاء". '
          'غيّره لـ Blacklist من صفحة الراوتر الأول.');
    }
    final rules = await _rules();
    var added = 0;
    // Block both IPv4 and IPv6, otherwise the device keeps internet on the other.
    for (final ip in const ['IPV4', 'IPV6']) {
      final exists = rules.any((r) => r['mac'] == m && r['ippro'] == ip);
      if (!exists) {
        if (rules.length >= _maxRules) {
          throw RouterException(RouterErrorKind.failed,
              'الراوتر مايسمحش بأكتر من $_maxRules قاعدة حظر.');
        }
        rules.add({
          'enableLink': false,
          'remark': _appTag,
          'ippro': ip,
          'mac': m,
          'enableRule': true,
        });
        added++;
      } else {
        // make sure an existing but disabled rule is switched on
        for (final r in rules) {
          if (r['mac'] == m && r['ippro'] == ip && r['enableRule'] != true) {
            r['enableRule'] = true;
            added++;
          }
        }
      }
    }
    if (added > 0) await _saveRules(rules);
  }

  @override
  Future<void> unblock(String mac) async {
    final m = normalizeMac(mac);
    final rules = await _rules();
    final keep = rules.where((r) => r['mac'] != m).toList();
    if (keep.length != rules.length) await _saveRules(keep);
  }
}

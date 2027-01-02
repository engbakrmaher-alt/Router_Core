import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'router_adapter.dart';
import '../l10n.dart';

/// Adapter for the ZLT S50 4G router (e& / Etisalat Egypt, firmware 1.06.x).
/// Protocol: POST JSON to /cgi-bin/http.cgi, each request has a numeric "cmd".
/// Command numbers come from the router's own main.js (RequestCmd).
class ZltAdapter extends RouterAdapter {
  static const _cmdLogin = 100;
  static const _cmdLogout = 101;
  static const _cmdSysStatus = 113;
  static const _cmdNextLoginTime = 232; // gives the login token + lock info
  static const _cmdDhcpClients = 223;
  static const _cmdMacFilter = 23;
  static const _cmdDefaultFilter = 28;
  static const _cmdApplyFilter = 20;
  static const _cmdWifiConfig = 2;
  static const _cmdWifiMacFilter = 278; // Wi-Fi level allow/deny list
  static const _cmdUssd = 350;
  static const _cmdSms = 12;
  static const _cmdReboot = 6;
  static const _cmdWanInfo = 133;
  static const _cmdUrlFilter = 26;
  static const _cmdTimedRestart = 263;
  static const _cmdSignal = 205;
  static const _cmdDeviceInfo = 207;
  static const _cmdWifiAdv24 = 230;
  static const _cmdWifiAdv5 = 231;
  static const _cmdLanConfig = 3;
  static const _cmdStaticLease = 115;
  static const _cmdStations24 = 224;
  static const _cmdStations5 = 225;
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

  /// Same filtering the real replies go through; used by tests.
  static void logForTest(Map<String, dynamic> reply) =>
      _log(0, 'TEST', jsonEncode({for (final e in reply.entries) if (_safeFields.contains(e.key)) e.key: e.value}));

  /// For other adapters: adds one already-safe line to [diagnostics].
  static void logLine(String line) {
    final t = DateTime.now();
    diagnostics.add('${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}  $line');
    if (diagnostics.length > 40) diagnostics.removeAt(0);
  }

  static void _log(int cmd, String method, Object detail) {
    final t = DateTime.now();
    final stamp = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';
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
          .timeout(Duration(seconds: 10));
    } on TimeoutException {
      _log(payload['cmd'] as int? ?? -1, '${payload['method']}', 'timeout');
      throw RouterException(RouterErrorKind.unreachable,
          tr('الراوتر مش بيرد. اتأكد إنك متوصل بشبكته.'));
    } on SocketException catch (e) {
      _log(payload['cmd'] as int? ?? -1, '${payload['method']}', 'socket: ${e.message}');
      throw RouterException(RouterErrorKind.unreachable,
          trf('مش قادر أوصل للراوتر على {0}. اتأكد إنك متوصل بالواي فاي بتاعه.', [host]));
    } on http.ClientException {
      throw RouterException(RouterErrorKind.unreachable,
          trf('مش قادر أوصل للراوتر على {0}.', [host]));
    }

    final cmd = payload['cmd'] as int? ?? -1;
    final method = '${payload['method']}';
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(resp.bodyBytes));
    } on FormatException {
      _log(cmd, method, 'HTTP ${resp.statusCode}, non-JSON reply');
      throw RouterException(RouterErrorKind.failed, tr('الراوتر رد برد غير مفهوم.'));
    }
    if (decoded is Map) {
      final safe = {
        for (final e in decoded.entries)
          if (_safeFields.contains(e.key)) e.key: e.value,
      };
      _log(cmd, method, jsonEncode(safe));
    }
    if (decoded is! Map<String, dynamic>) {
      throw RouterException(RouterErrorKind.failed, tr('الراوتر رد برد غير مفهوم.'));
    }
    if (decoded['message'] == 'NO_AUTH') {
      _sessionId = '';
      throw RouterException(RouterErrorKind.notAuthorized,
          tr('الجلسة انتهت أو حد تاني دخل على الراوتر.'));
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
      throw RouterException(RouterErrorKind.failed, tr('الراوتر مابعتش رمز الدخول.'));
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
        trf('الراوتر قافل الدخول مؤقتاً بعد {0} محاولات غلط. استنى {1} وجرب تاني.', [failed, _minutes(wait)]),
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
          trf('الراوتر قفل الدخول بعد {0} محاولات. استنى {1} وجرب تاني.', [attempts, _minutes(wait)]),
          waitSeconds: wait,
          attempts: attempts,
        );
      }
      throw RouterException(
        RouterErrorKind.wrongPasswordOrBusy,
        trf('الراوتر رفض الدخول (محاولة {0} من 3). يا إما الباسورد غلط، يا إما فيه حد داخل على صفحة الراوتر دلوقتي. اقفل صفحة الراوتر من أي متصفح وجرب تاني.', [attempts]),
        attempts: attempts,
      );
    }
    final sid = '${data['sessionId'] ?? ''}';
    if (data['success'] != true || sid.isEmpty) {
      throw RouterException(RouterErrorKind.failed, tr('الدخول فشل.'));
    }
    _sessionId = sid;
  }

  static String _minutes(int seconds) {
    if (seconds <= 0) return tr('شوية');
    final m = (seconds / 60).ceil();
    return m <= 1 ? tr('دقيقة') : trf('{0} دقايق', [m]);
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
    if (list is! List) return [];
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
      throw RouterException(RouterErrorKind.failed, tr('حفظ قواعد الحظر فشل.'));
    }
    final applied = await _send({'cmd': _cmdApplyFilter, 'method': 'POST'});
    if (applied['success'] != true) {
      throw RouterException(RouterErrorKind.failed, tr('تطبيق قواعد الحظر فشل.'));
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
    final result = {
      for (final r in rules)
        if (r['enableRule'] == true) r['mac'] as String,
    };
    for (final band in _wifiBands) {
      try {
        final f = await _wifiFilter(band);
        if (f.mode == 'deny') result.addAll(f.macs.map((e) => e['mac'] as String));
      } on RouterException {
        // a band that can't be read (e.g. 5 GHz switched off) is skipped
      }
    }
    return result;
  }

  // ------------------------------------------------ Wi-Fi level MAC list
  // subcmd "1" is 2.4 GHz and "0" is 5 GHz on this firmware.
  static const _wifiBands = ['1', '0'];

  Future<_WifiFilter> _wifiFilter(String band) async {
    final d = await _send({'cmd': _cmdWifiMacFilter, 'subcmd': band});
    final datas = d['datas'];
    if (datas is! Map) return _WifiFilter('close', []);
    final list = datas['maclist'];
    return _WifiFilter(
      '${datas['macfilter'] ?? 'close'}',
      [
        if (list is List)
          for (final e in list)
            if (e is Map) {'mac': '${e['mac'] ?? ''}'.toUpperCase(), 'remarks': '${e['remarks'] ?? ''}'},
      ],
    );
  }

  Future<void> _saveWifiFilter(String band, String mode, List<Map<String, dynamic>> macs) async {
    final d = await _send({
      'cmd': _cmdWifiMacFilter,
      'method': 'POST',
      'subcmd': band,
      'success': true,
      'datas': {'macfilter': mode, 'maclist': macs},
    });
    if (d['success'] != true) {
      throw RouterException(RouterErrorKind.failed, tr('حفظ قائمة الواي فاي فشل.'));
    }
  }

  /// Adds [mac] to the Wi-Fi deny list on every band that allows it.
  /// Skips a band in "allow" (whitelist) mode, where adding would do the opposite.
  Future<void> _wifiDeny(String mac) async {
    for (final band in _wifiBands) {
      final _WifiFilter f;
      try {
        f = await _wifiFilter(band);
      } on RouterException {
        continue;
      }
      if (f.mode == 'allow') continue;
      if (f.mode == 'deny' && f.macs.any((e) => e['mac'] == mac)) continue;
      final macs = <Map<String, dynamic>>[...f.macs, {'mac': mac, 'remarks': _appTag}];
      try {
        await _saveWifiFilter(band, 'deny', macs);
      } on RouterException {
        if (band == '1') rethrow; // 2.4 GHz must work; 5 GHz may be off
      }
    }
  }

  Future<void> _wifiAllow(String mac) async {
    for (final band in _wifiBands) {
      final _WifiFilter f;
      try {
        f = await _wifiFilter(band);
      } on RouterException {
        continue;
      }
      if (f.mode != 'deny' || !f.macs.any((e) => e['mac'] == mac)) continue;
      final macs = f.macs.where((e) => e['mac'] != mac).toList();
      try {
        // An empty deny list is switched off, so nothing is left half-set
        await _saveWifiFilter(band, macs.isEmpty ? 'close' : 'deny', macs);
      } on RouterException {
        if (band == '1') rethrow;
      }
    }
  }

  @override
  Future<void> block(String mac) async {
    final m = normalizeMac(mac);
    if (!await _isBlacklist()) {
      throw RouterException(RouterErrorKind.unsupported,
          tr('الفلتر في الراوتر شغال بنظام "القائمة البيضاء". غيّره لـ Blacklist من صفحة الراوتر الأول.'));
    }
    final rules = await _rules();
    var added = 0;
    // Block both IPv4 and IPv6, otherwise the device keeps internet on the other.
    for (final ip in ['IPV4', 'IPV6']) {
      final exists = rules.any((r) => r['mac'] == m && r['ippro'] == ip);
      if (!exists) {
        if (rules.length >= _maxRules) {
          throw RouterException(RouterErrorKind.failed,
              trf('الراوتر مايسمحش بأكتر من {0} قاعدة حظر.', [_maxRules]));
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
    // Second layer: drop the device from Wi-Fi too. The firewall rule alone did not
    // stop internet on this router in testing.
    await _wifiDeny(m);
  }

  @override
  Future<void> unblock(String mac) async {
    final m = normalizeMac(mac);
    final rules = await _rules();
    final keep = rules.where((r) => r['mac'] != m).toList();
    if (keep.length != rules.length) await _saveRules(keep);
    await _wifiAllow(m);
  }

  // -------------------------------------------------------- URL filter

  @override
  Future<List<UrlRule>> urlRules() async {
    final d = await _send({'cmd': _cmdUrlFilter, 'getfun': true});
    return [
      for (final r in (d['datas'] as List? ?? []))
        if (r is Map)
          UrlRule(
            url: '${r['url'] ?? ''}',
            remark: '${r['remark'] ?? ''}',
            ipVersion: '${r['ippro'] ?? 'IPV4'}',
            enabled: r['enableRule'] != false,
          )
    ];
  }

  /// Sends the whole list (the router keeps at most 32) and applies it.
  @override
  Future<void> saveUrlRules(List<UrlRule> rules) async {
    if (rules.length > 32) {
      throw RouterException(RouterErrorKind.failed, tr('الراوتر بيقبل 32 قاعدة بس. امسح شوية الأول.'));
    }
    final d = await _send({
      'cmd': _cmdUrlFilter,
      'method': 'POST',
      'success': true,
      'datas': [
        for (final r in rules)
          {'enableLink': false, 'remark': r.remark, 'ippro': r.ipVersion, 'url': r.url, 'enableRule': r.enabled}
      ],
    });
    if (d['success'] != true) throw RouterException(RouterErrorKind.failed, tr('الراوتر رفض قايمة المواقع'));
    await _send({'cmd': _cmdApplyFilter, 'method': 'POST'});
  }

  // ---------------------------------------------------- timed restart

  @override
  Future<RestartSchedule> restartSchedule() async {
    final d = await _send({'cmd': _cmdTimedRestart});
    return RestartSchedule(
      enabled: '${d['timrRestartSwitch']}' == '1',
      hour: _int(d['restartHour']),
      minute: _int(d['restartMinute']),
      days: [for (final c in '${d['restartWeek'] ?? ''}'.split('')) if (int.tryParse(c) != null) int.parse(c)],
    );
  }

  @override
  Future<void> saveRestartSchedule(RestartSchedule r) async {
    String two(int v) => v.toString().padLeft(2, '0');
    final body = r.enabled
        ? {
            'cmd': _cmdTimedRestart,
            'method': 'POST',
            'timrRestartSwitch': '1', // sic: the router's own spelling
            'restartHour': two(r.hour),
            'restartMinute': two(r.minute),
            'restartSecond': '00',
            'restartWeek': (r.days.toSet().toList()..sort()).join(),
          }
        : {'cmd': _cmdTimedRestart, 'method': 'POST', 'timrRestartSwitch': '0'};
    final d = await _send(body);
    if (d['success'] != true) throw RouterException(RouterErrorKind.failed, tr('الراوتر رفض ميعاد الريستارت'));
  }

  // ----------------------------------------------------- traffic/signal

  static double _dbl(Object? v) => double.tryParse('${v ?? ''}') ?? 0;
  static int? _intOrNull(Object? v) => int.tryParse('${v ?? ''}'.trim());

  @override
  Set<Feature> get features => {
        Feature.devices, Feature.block, Feature.wifi, Feature.radios, Feature.lan, Feature.leases,
        Feature.urlFilter, Feature.timedRestart, Feature.ussd, Feature.sms, Feature.reboot, Feature.traffic,
        Feature.signal, Feature.system, Feature.stations, Feature.wifi5g, Feature.configBackup,
      };

  // -------------------------------------------------- radios (2.4 / 5)

  @override
  Future<List<WifiRadio>> radios() async {
    final out = <WifiRadio>[];
    for (final (band, cmd) in [('2.4', _cmdWifiAdv24), ('5', _cmdWifiAdv5)]) {
      try {
        final d = await _send({'cmd': cmd, 'methods': 'GET'});
        if (d['wifiOpen'] == null) continue;
        out.add(WifiRadio(
          band: band,
          enabled: '${d['wifiOpen']}' == '1',
          channel: _int(d['channel']),
          bandwidth: '${d['bandWidth'] ?? ''}',
          txPower: _int(d['txPower']),
          connected: _int(d['connectNum']),
          raw: Map<String, dynamic>.from(d),
        ));
      } on RouterException catch (e) {
        if (e.kind == RouterErrorKind.notAuthorized) rethrow;
      }
    }
    return out;
  }

  /// Sends back every field the router gave, with the changed ones replaced,
  /// the same way the router's own page does.
  @override
  Future<void> saveRadio(WifiRadio r, {bool? enabled, int? channel, String? bandwidth, int? txPower}) async {
    const keep = ['wifiOpen', 'wifiwmm', 'txPower', 'channel', 'countryCode', 'wifiWorkMode', 'bandWidth',
      'maxNum', 'eliminateNum', 'connectNum', 'dfsSwitch', 'wifiPMF'];
    final body = <String, dynamic>{
      for (final k in keep)
        if (r.raw[k] != null) k: '${r.raw[k]}',
      'cmd': r.band == '5' ? _cmdWifiAdv5 : _cmdWifiAdv24,
      'method': 'POST',
    };
    if (enabled != null) body['wifiOpen'] = enabled ? '1' : '0';
    if (channel != null) body['channel'] = '$channel';
    if (bandwidth != null) body['bandWidth'] = bandwidth;
    if (txPower != null) body['txPower'] = '$txPower';
    final d = await _send(body);
    if (d['success'] != true && '${d['success']}' != 'True') {
      throw RouterException(RouterErrorKind.failed, tr('الراوتر رفض إعدادات الواي فاي'));
    }
  }

  // ------------------------------------------------------ LAN / DHCP

  @override
  Future<LanConfig> lanConfig() async {
    final d = await _send({'cmd': _cmdLanConfig, 'methods': 'GET'});
    return LanConfig(
      lanIp: '${d['lanIp'] ?? ''}',
      netMask: '${d['netMask'] ?? ''}',
      dhcp: '${d['dhcpServer']}' == '1',
      dns1: '${d['main_dns'] ?? ''}',
      dns2: '${d['vice_dns'] ?? ''}',
      start: '${d['ipBegin'] ?? ''}',
      end: '${d['ipEnd'] ?? ''}',
      leaseHours: int.tryParse('${d['expireTime'] ?? ''}'.replaceAll('h', '')) ?? 24,
    );
  }

  /// The LAN address itself is never changed from the app: a wrong value
  /// would cut every device off the router.
  @override
  Future<void> saveLanConfig(LanConfig c) async {
    final body = <String, dynamic>{
      'cmd': _cmdLanConfig,
      'method': 'POST',
      'lanIp': c.lanIp,
      'netMask': c.netMask,
      'dhcpServer': c.dhcp ? '1' : '0',
    };
    if (c.dhcp) {
      body.addAll({'main_dns': c.dns1, 'vice_dns': c.dns2, 'ipBegin': c.start, 'ipEnd': c.end, 'expireTime': '${c.leaseHours}h'});
    }
    final d = await _send(body);
    if ('${d['flag'] ?? '0'}' != '0') throw RouterException(RouterErrorKind.failed, tr('الراوتر رفض إعدادات الشبكة'));
  }

  @override
  Future<List<StaticLease>> leases() async {
    final d = await _send({'cmd': _cmdStaticLease});
    return [
      for (final e in (d['datas'] as List? ?? const []))
        if (e is Map && e['ip'] != null && e['mac'] != null) StaticLease('${e['ip']}', tryMac('${e['mac']}') ?? '${e['mac']}')
    ];
  }

  @override
  Future<void> saveLeases(List<StaticLease> l) async {
    final d = await _send({
      'cmd': _cmdStaticLease,
      'method': 'POST',
      'success': true,
      'datas': [for (final x in l) {'ip': x.ip, 'mac': x.mac}],
    });
    if (d['success'] != true && '${d['success']}' != 'True') {
      throw RouterException(RouterErrorKind.failed, tr('الراوتر رفض الحجز'));
    }
  }

  /// Station lists per band. The exact fields differ by firmware, so any
  /// list of entries with a MAC is read and the usual names are tried.
  @override
  Future<List<StationInfo>> stations() async {
    final out = <StationInfo>[];
    int? pick(Map e, List<String> keys) {
      for (final k in e.keys) {
        final lk = '$k'.toLowerCase();
        if (keys.any(lk.contains)) {
          final v = int.tryParse(RegExp(r'-?\d+').firstMatch('${e[k]}')?.group(0) ?? '');
          if (v != null) return v;
        }
      }
      return null;
    }

    for (final (band, cmd) in [('2.4', _cmdStations24), ('5', _cmdStations5)]) {
      try {
        final d = await _send({'cmd': cmd});
        for (final v in d.values) {
          final list = v is List ? v : (v is String && v.startsWith('[') ? _tryJsonList(v) : null);
          if (list == null) continue;
          for (final e in list) {
            if (e is! Map) continue;
            final macKey = e.keys.firstWhere((k) => '$k'.toLowerCase().contains('mac'), orElse: () => '');
            final mac = tryMac('${e[macKey] ?? ''}');
            if (mac == null) continue;
            out.add(StationInfo(
              mac: mac,
              band: band,
              rssi: pick(e, ['rssi', 'signal']),
              rateMbps: pick(e, ['rate', 'speed']),
              connectedSeconds: pick(e, ['time', 'online', 'duration']),
            ));
          }
        }
      } on RouterException catch (e) {
        if (e.kind == RouterErrorKind.notAuthorized) rethrow;
      }
    }
    return out;
  }

  static List? _tryJsonList(String v) {
    try {
      final j = jsonDecode(v);
      return j is List ? j : null;
    } catch (_) {
      return null;
    }
  }

  static int? _kb(Object? v) => int.tryParse(RegExp(r'\d+').firstMatch('${v ?? ''}')?.group(0) ?? '');

  /// cmd 207. Only safe fields are read: no IMEI, phone number or serials.
  @override
  Future<SystemInfo> systemInfo() async {
    final d = await _send({'cmd': _cmdDeviceInfo});
    final memParts = '${d['memory'] ?? ''}'.split(',');
    final temps = <double>[
      for (final v in ['${d['device_temperature'] ?? ''}', ...'${d['temp_list'] ?? ''}'.split(RegExp(r'[,;\s]+'))])
        if (double.tryParse(v.replaceAll(RegExp(r'[^0-9.]'), '')) != null) double.parse(v.replaceAll(RegExp(r'[^0-9.]'), '')),
    ];
    final model = '${d['real_device'] ?? d['board_type'] ?? ''}'.trim();
    final maker = '${d['device_maker'] ?? ''}'.trim();
    return SystemInfo(
      maker: maker.isNotEmpty ? maker : 'ZLT',
      model: model.isNotEmpty ? model : modelName,
      firmware: '${d['real_fwversion'] ?? d['fake_version'] ?? ''}',
      uptimeSeconds: double.tryParse('${d['uptime'] ?? ''}')?.round(),
      cpuPercent: double.tryParse('${d['cpu_usage'] ?? ''}'),
      memTotalKb: memParts.isNotEmpty ? _kb(memParts.first) : null,
      memFreeKb: _kb(d['memoryFree']) ?? (memParts.length > 1 ? _kb(memParts[1]) : null),
      temperatureC: temps.isEmpty ? null : temps.reduce((a, b) => a > b ? a : b),
    );
  }

  @override
  Future<WanTraffic> traffic() async {
    final d = await _send({'cmd': _cmdWanInfo});
    return WanTraffic(
      rxBytes: _dbl(d['wan_rx_bytes']),
      txBytes: _dbl(d['wan_tx_bytes']),
      uptimeSeconds: _int(d['uptime']),
      wanIp: '${d['wan_ip'] ?? ''}',
    );
  }

  @override
  Future<SignalInfo> signal() async {
    final d = await _send({'cmd': _cmdSignal});
    return SignalInfo(
      level: _int(d['signal_lvl']),
      rsrp: _intOrNull(d['RSRP']),
      sinr: _intOrNull(d['SINR']),
      rsrq: _intOrNull(d['RSRQ']),
      band: '${d['currentband'] ?? ''}',
      networkType: '${d['network_type_str'] ?? ''}',
      routerTime: '${d['systime'] ?? ''}',
      flowDownMb: _dbl(d['flow_dl']),
      flowUpMb: _dbl(d['flow_ul']),
    );
  }

  // ------------------------------------------------------------- Wi-Fi

  @override
  Future<WifiSettings> wifiSettings() async {
    final d = await _send({'cmd': _cmdWifiConfig, 'subcmd': 0});
    String ssid = '${d['ssid'] ?? ''}';
    try {
      ssid = utf8.decode(base64.decode(ssid)); // the router stores the name in Base64
    } catch (_) {}
    return WifiSettings(
      enabled: '${d['wifiOpen']}' == '1',
      ssid: ssid,
      password: '${d['key'] ?? ''}',
      hidden: '${d['broadcast']}' != '1',
      authType: '${d['authenticationType'] ?? '3'}',
      cipher: '${d['cipherSuite'] ?? '2'}',
    );
  }

  @override
  Future<void> saveWifiSettings(WifiSettings w) async {
    final d = await _send({
      'cmd': _cmdWifiConfig,
      'method': 'POST',
      'subcmd': 0,
      'wifiOpen': w.enabled ? '1' : '0',
      'broadcast': w.hidden ? '0' : '1',
      'ssid': base64.encode(utf8.encode(w.ssid)),
      'cipherSuite': w.cipher,
      'key': w.password,
      'authenticationType': w.authType,
    });
    if ('${d['message']}' != '0' && d['success'] != true) {
      throw RouterException(RouterErrorKind.failed, tr('حفظ إعدادات الواي فاي فشل.'));
    }
  }

  // -------------------------------------------------------------- USSD

  @override
  Future<UssdReply> sendUssd(String code) async {
    final sent = await _send({
      'cmd': _cmdUssd,
      'method': 'POST',
      'subcmd': '0',
      'ussd_code': code,
    });
    if ('${sent['message']}' == '507') {
      throw RouterException(RouterErrorKind.failed, tr('الشبكة مارديتش في الوقت. جرب تاني.'));
    }
    if ('${sent['message']}' != '0') {
      throw RouterException(RouterErrorKind.failed, tr('الكود مااتبعتش. اتأكد إن الشريحة شغالة.'));
    }
    // The network answers a few seconds later; ask a few times like the web page does.
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration(seconds: 3));
      final r = await _send({'cmd': _cmdUssd});
      final msg = '${r['message'] ?? ''}';
      if (msg == '506') {
        throw RouterException(RouterErrorKind.failed, tr('الكود ده مش شغال على الشريحة.'));
      }
      if (msg.isEmpty || msg == 'null' || msg == '507' || msg == '0') continue;
      return UssdReply(_decodeUssd(msg), '${r['need_reply']}' == '1');
    }
    throw RouterException(RouterErrorKind.failed, tr('الشبكة مارديتش في الوقت. جرب تاني.'));
  }

  @override
  Future<void> cancelUssd() async {
    await _send({'cmd': _cmdUssd, 'method': 'POST', 'subcmd': '1'});
  }

  /// The reply is UCS-2 written as 4-digit hex groups, e.g. "0627062A".
  static String _decodeUssd(String hex) {
    final clean = hex.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '');
    if (clean.length < 4 || clean.length % 4 != 0) return hex;
    final units = <int>[];
    for (var i = 0; i + 4 <= clean.length; i += 4) {
      final v = int.parse(clean.substring(i, i + 4), radix: 16);
      if (v == 0 || v == 9) continue; // the web page drops these too
      units.add(v);
    }
    return String.fromCharCodes(units);
  }

  // --------------------------------------------------------------- SMS

  @override
  Future<List<SmsMessage>> smsInbox() async {
    final d = await _send({'cmd': _cmdSms, 'page_num': 1, 'subcmd': 0});
    final raw = '${d['sms_list'] ?? ''}';
    final result = <SmsMessage>[];
    for (final item in raw.split(',')) {
      if (item.trim().isEmpty) continue;
      final String line;
      try {
        line = utf8.decode(base64.decode(item.trim()), allowMalformed: true);
      } catch (_) {
        continue;
      }
      // "<id> <read> <sender> <date> <time> <text...>"; spaces in the sender are '$'
      final parts = line.split(' ');
      if (parts.length < 6) continue;
      result.add(SmsMessage(
        id: parts[0],
        read: parts[1] == '1',
        sender: parts[2].replaceAll(r'$', ' '),
        date: '${parts[3]} ${parts[4]}',
        text: parts.sublist(5).join(' ').trim(),
      ));
    }
    result.sort((a, b) => b.date.compareTo(a.date));
    return result;
  }

  // ------------------------------------------------------------ reboot

  @override
  Future<void> reboot() async {
    try {
      await _send({'cmd': _cmdReboot, 'method': 'POST', 'rebootType': 1});
    } on RouterException catch (e) {
      // The router may drop the connection while restarting; that is expected.
      if (e.kind != RouterErrorKind.unreachable) rethrow;
    }
    _sessionId = '';
  }
}

class _WifiFilter {
  final String mode; // close | allow | deny
  final List<Map<String, dynamic>> macs;
  _WifiFilter(this.mode, this.macs);
}

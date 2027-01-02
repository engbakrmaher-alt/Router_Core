import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../l10n.dart';
import 'crypto_bits.dart';
import 'router_adapter.dart';
import 'zlt_adapter.dart';

/// Adapter for ZTE fiber ONTs with the "LuQUID" web interface, like the
/// ZXHN F679L that WE (Telecom Egypt) gives for GPON lines.
///
/// How the page talks to the router (from a HAR of firmware EG1P8N5_TED):
/// * HTTPS with a self-signed certificate on the LAN address.
/// * Login: GET /?_type=loginData&_tag=login_token gives a token, then
///   POST login_entry with Password = sha256(password + token).
/// * Reads: GET /?_type=menuData&_tag=<name>.lua returns XML
///   (<Instance><ParaName>..</ParaName><ParaValue>..</ParaValue>).
///   Fields listed in <encode> are AES encrypted with the page token.
/// * Writes: POST form data + _sessionTOKEN, with a "Check" header that is
///   the RSA-encrypted SHA-256 of the body. Each page (menuView) gives a
///   fresh token.
class ZteAdapter extends RouterAdapter {
  @override
  final String host;
  final HttpClient _http;
  final Map<String, String> _cookies = {};
  String _token = '';
  bool _logged = false;
  int _lastStatus = 0;
  String _lastType = '';

  /// Safe one-line description of a reply that wasn't what we wanted.
  String _what(String text) {
    final kind = text.contains('login_entry')
        ? 'login page'
        : text.contains('logout_entry')
            ? 'main page'
            : text.trimLeft().startsWith('{')
                ? 'json'
                : text.contains('<ajax_response_xml_root')
                    ? 'xml'
                    : text.isEmpty
                        ? 'empty'
                        : 'other';
    return 'http $_lastStatus $_lastType ${text.length}B $kind cookies=${_cookies.keys.join(',')}';
  }
  String _model = 'ZTE';
  static RsaPublicKey? _pub;

  ZteAdapter({this.host = '192.168.1.1'})
      : _http = HttpClient()
          ..connectionTimeout = const Duration(seconds: 8)
          // The router's certificate is self-signed; trust it only for this
          // exact LAN address, never for anything else.
          ..badCertificateCallback = ((X509Certificate cert, String h, int port) => h == host);

  @override
  String get modelName => _model;

  @override
  bool get isLoggedIn => _logged;

  @override
  Set<Feature> get features => {Feature.devices, Feature.block, Feature.system, Feature.traffic, Feature.signal, Feature.lan, Feature.reboot};

  // The router keeps one "open page" per session and only answers reads that
  // belong to it, so calls must not overlap: each one opens its page first.
  Future<void> _queue = Future.value();

  Future<T> _one<T>(Future<T> Function() job) {
    final next = _queue.then((_) => job());
    _queue = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<String> _read(String view, String tag, {String extra = ''}) async {
    await _view(view, reuse: true);
    try {
      return await _data(tag, extra: extra);
    } on RouterException catch (e) {
      // the router may have moved to another page (e.g. the web page is open too)
      if (e.kind != RouterErrorKind.notAuthorized || _curView.isEmpty) rethrow;
      _curView = '';
      _logged = true;
      await _view(view);
      return _data(tag, extra: extra);
    }
  }

  static void _log(String what, String detail) => ZltAdapter.logLine('ZTE $what  $detail');

  // ------------------------------------------------------------------ http

  Future<String> _req(String method, String pathAndQuery, {String? body, Map<String, String>? headers}) async {
    final uri = Uri.parse('https://$host$pathAndQuery');
    try {
      final rq = await _http.openUrl(method, uri).timeout(const Duration(seconds: 10));
      rq.followRedirects = false;
      rq.headers.set('X-Requested-With', 'XMLHttpRequest');
      rq.headers.set('Referer', 'https://$host/');
      if (method == 'POST') rq.headers.set('Origin', 'https://$host');
      rq.headers.set('Accept', '*/*');
      rq.headers.set('Cache-Control', 'no-cache');
      if (_cookies.isNotEmpty) rq.headers.set('Cookie', _cookies.entries.map((e) => '${e.key}=${e.value}').join('; '));
      headers?.forEach(rq.headers.set);
      if (body != null) {
        rq.headers.set('Content-Type', 'application/x-www-form-urlencoded; charset=UTF-8');
        final bytes = utf8.encode(body);
        rq.contentLength = bytes.length;
        rq.add(bytes);
      }
      final rs = await rq.close().timeout(const Duration(seconds: 15));
      for (final raw in rs.headers['set-cookie'] ?? const <String>[]) {
        final first = raw.split(';').first;
        final i = first.indexOf('=');
        if (i > 0) _cookies[first.substring(0, i).trim()] = first.substring(i + 1).trim();
      }
      final text = await rs.transform(utf8.decoder).join().timeout(const Duration(seconds: 15));
      _lastStatus = rs.statusCode;
      _lastType = rs.headers.contentType?.mimeType ?? '-';
      return text;
    } on TimeoutException {
      _log(method, '$pathAndQuery timeout');
      throw RouterException(RouterErrorKind.unreachable, tr('الراوتر مش بيرد. اتأكد إنك متوصل بشبكته.'));
    } on SocketException catch (e) {
      _log(method, 'socket: ${e.message}');
      throw RouterException(RouterErrorKind.unreachable, trf('مش قادر أوصل للراوتر على {0}. اتأكد إنك متوصل بالواي فاي بتاعه.', [host]));
    } on HandshakeException {
      _log(method, 'TLS handshake failed');
      throw RouterException(RouterErrorKind.unreachable, L('مش قادر أعمل اتصال آمن بالراوتر.', 'Could not open a secure connection to the router.'));
    } on HttpException catch (e) {
      throw RouterException(RouterErrorKind.unreachable, '$e');
    }
  }

  static String _unhex(String s) => s.replaceAllMapped(RegExp(r'\\x([0-9a-fA-F]{2})'), (m) => String.fromCharCode(int.parse(m[1]!, radix: 16)));

  /// Picks the page token out of an HTML page (it is written as \xNN escapes).
  static String? tokenIn(String html) {
    final m = RegExp(r'_sessionTmpToken\s*=\s*"([^"]*)"').allMatches(html).toList();
    if (m.isEmpty) return null;
    return _unhex(m.last.group(1)!);
  }

  static String _entities(String s) => s
      .replaceAllMapped(RegExp(r'&#(\d+);'), (m) => String.fromCharCode(int.parse(m[1]!)))
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&amp;', '&');

  /// Instances of one object in a menuData reply; encoded fields decoded.
  static List<Map<String, String>> instances(String xml, String obj, {String token = ''}) {
    final enc = {
      for (final m in RegExp(r'<encode>([^<]*)</encode>').allMatches(xml))
        for (final f in m.group(1)!.split(',')) f.trim()
    };
    final block = RegExp('<$obj>(.*?)</$obj>', dotAll: true).firstMatch(xml)?.group(1) ?? '';
    return [
      for (final inst in RegExp(r'<Instance>(.*?)</Instance>', dotAll: true).allMatches(block))
        {
          for (final p in RegExp(r'<ParaName>(.*?)</ParaName><ParaValue>(.*?)</ParaValue>', dotAll: true).allMatches(inst.group(1)!))
            p.group(1)!: () {
              final v = _entities(p.group(2)!);
              return enc.contains(p.group(1)) && token.isNotEmpty && v.isNotEmpty ? zteDecode(v, token) : v;
            }(),
        }
    ];
  }

  static String? errorOf(String xml) {
    final m = RegExp(r'<IF_ERRORSTR>([^<]*)</IF_ERRORSTR>').firstMatch(xml);
    final v = m?.group(1);
    return v == null || v == 'SUCC' ? null : v;
  }

  String _ts() => '${DateTime.now().millisecondsSinceEpoch}';

  Future<String> _data(String tag, {String extra = ''}) async {
    final xml = await _req('GET', '/?_type=menuData&_tag=$tag$extra&_=${_ts()}');
    if (!xml.contains('<ajax_response_xml_root')) {
      _logged = false;
      _log('GET', '$tag: ${_what(xml)}');
      throw RouterException(RouterErrorKind.notAuthorized, tr('الجلسة انتهت أو حد تاني دخل على الراوتر.'));
    }
    final err = errorOf(xml);
    _log('GET', '$tag ${err ?? 'SUCC'}');
    if (err != null && err.toLowerCase().contains('session')) {
      _logged = false;
      throw RouterException(RouterErrorKind.notAuthorized, tr('الجلسة انتهت أو حد تاني دخل على الراوتر.'));
    }
    return xml;
  }

  /// Opens a page like the browser does, to get its fresh token.
  String _curView = '';
  DateTime _viewAt = DateTime(2000);

  /// Opens a page. With [reuse], a page that is still the open one (and was
  /// opened in the last 2 minutes) is not fetched again: saves ~20-60 KB.
  Future<void> _view(String tag, {bool reuse = false}) async {
    if (reuse && tag == _curView && _token.isNotEmpty && DateTime.now().difference(_viewAt).inSeconds < 120) return;
    _curView = '';
    final html = await _req('GET', '/?_type=menuView&_tag=$tag&Menu3Location=0&_=${_ts()}');
    final t = tokenIn(html);
    if (t == null) {
      _log('VIEW', '$tag: ${_what(html)}');
      _logged = false;
      throw RouterException(RouterErrorKind.notAuthorized, tr('الجلسة انتهت أو حد تاني دخل على الراوتر.'));
    }
    _token = t;
    _curView = tag;
    _viewAt = DateTime.now();
  }

  /// Keeps the router's public key when the page carries it.
  static void _key(String html) {
    final m = RegExp(r'-----BEGIN PUBLIC KEY-----(.*?)-----END PUBLIC KEY-----', dotAll: true).firstMatch(html);
    if (m == null) return;
    try {
      _pub = RsaPublicKey.fromPem(m.group(1)!.replaceAll(r'\n', '\n'));
    } catch (_) {}
  }

  /// Sends a change. [fields] are in the order the web page sends them.
  Future<String> _post(String tag, List<(String, String)> fields) async {
    final body = '${fields.map((f) => '${f.$1}=${Uri.encodeComponent(f.$2)}').join('&')}&_sessionTOKEN=$_token';
    final pub = _pub;
    if (pub == null) throw RouterException(RouterErrorKind.failed, L('مش لاقي مفتاح الراوتر، اعمل تسجيل دخول تاني.', 'Router key not found; please log in again.'));
    final digest = sha256.convert(utf8.encode(body)).toString();
    final check = pub.encryptBase64(utf8.encode(digest));
    final xml = await _req('POST', '/?_type=menuData&_tag=$tag', body: body, headers: {'Check': check});
    final err = errorOf(xml);
    _log('POST', '$tag ${fields.first.$2} → ${err ?? 'SUCC'}');
    if (!xml.contains('<ajax_response_xml_root')) throw RouterException(RouterErrorKind.notAuthorized, tr('الجلسة انتهت أو حد تاني دخل على الراوتر.'));
    if (err != null) throw RouterException(RouterErrorKind.failed, L('الراوتر رفض التغيير: $err', 'The router refused the change: $err'));
    return xml;
  }

  // ------------------------------------------------------------------ login

  /// True when the page at https://[host] is this kind of ZTE interface.
  static Future<bool> probe(String host) async {
    final a = ZteAdapter(host: host);
    try {
      final xml = await a._req('GET', '/?_type=loginData&_tag=login_token&_=${a._ts()}').timeout(const Duration(seconds: 5));
      return xml.contains('<ajax_response_xml_root');
    } catch (_) {
      return false;
    } finally {
      a._http.close(force: true);
    }
  }

  @override
  Future<void> login(String username, String password) => _one(() => _login(username, password));

  Future<void> _login(String username, String password) async {
    _cookies.clear();
    final page = await _req('GET', '/');
    final pageToken = tokenIn(page) ?? '';
    _key(page);
    final tokXml = await _req('GET', '/?_type=loginData&_tag=login_token&_=${_ts()}');
    final loginToken = RegExp(r'<ajax_response_xml_root>([^<]*)</ajax_response_xml_root>').firstMatch(tokXml)?.group(1) ?? '';
    if (loginToken.isEmpty) throw RouterException(RouterErrorKind.failed, L('الراوتر ما ادّاش رمز الدخول.', 'The router gave no login token.'));
    final hashed = sha256.convert(utf8.encode(password + loginToken)).toString();
    final body = 'action=login&Password=$hashed&Username=${Uri.encodeComponent(username)}&_sessionTOKEN=$pageToken';
    final reply = await _req('POST', '/?_type=loginData&_tag=login_entry', body: body);
    Map<String, dynamic> j = {};
    try {
      j = Map<String, dynamic>.from(jsonDecode(reply) as Map);
    } catch (_) {}
    _log('LOGIN', jsonEncode({for (final k in ['login_need_refresh', 'lockingTime', 'loginErrMsg', 'promptMsg']) if (j.containsKey(k)) k: j[k]}));
    final lock = int.tryParse('${j['lockingTime'] ?? ''}') ?? 0;
    if (lock > 0) {
      throw RouterException(RouterErrorKind.locked, trf('الراوتر قفل الدخول مؤقتاً بعد محاولات غلط. استنى {0} ثانية.', [lock]), waitSeconds: lock);
    }
    // Success check: the main page must be the logged-in one.
    final main = await _req('GET', '/');
    final t = tokenIn(main);
    _log('LOGIN', 'main: ${_what(main)} token=${t != null}');
    if (t == null || !main.contains('logout_entry') || main.contains('login_entry')) {
      final msg = '${j['loginErrMsg'] ?? ''}'.trim();
      throw RouterException(RouterErrorKind.wrongPasswordOrBusy,
          msg.isNotEmpty ? L('الراوتر رفض الدخول: $msg', 'The router refused the login: $msg') : tr('الباسورد غلط أو في حد تاني داخل على الراوتر دلوقتي.'));
    }
    _key(main);
    _token = t;
    _logged = true;
    try {
      final x = await _read('statusMgr', 'devmgr_statusmgr_lua.lua');
      final info = instances(x, 'OBJ_DEVINFO_ID').firstOrNull;
      if (info != null && (info['ModelName'] ?? '').isNotEmpty) _model = 'ZTE ${info['ModelName']}';
    } catch (_) {}
  }

  @override
  Future<void> logout() async {
    if (!_logged) return;
    try {
      await _req('POST', '/?_type=loginData&_tag=logout_entry', body: 'IF_LogOff=1&_sessionTOKEN=$_token');
    } catch (_) {}
    _logged = false;
    _cookies.clear();
  }

  // ------------------------------------------------------------------ reads

  Map<String, String>? _optical;

  @override
  Future<RouterStatus> status() => _one(() async {
    final x = await _read('ponopticalinfo', 'optical_info_lua.lua');
    _optical = instances(x, 'OBJ_PON_OPTICALPARA_ID').firstOrNull;
    final reg = instances(x, 'OBJ_GPONREGSTATUS_ID').firstOrNull?['RegStatus'];
    return RouterStatus(
      networkType: L('فايبر GPON', 'Fiber GPON'),
      signalLevel: _level(double.tryParse(_optical?['RxPower'] ?? '')),
      operatorName: 'WE',
      simReady: reg == '5',
    );
  });

  /// Fiber receive power to 0..5 bars (-8 to -27 dBm is the working range).
  static int _level(double? rx) {
    if (rx == null) return 0;
    if (rx >= -20) return 5;
    if (rx >= -23) return 4;
    if (rx >= -25) return 3;
    if (rx >= -27) return 2;
    return 1;
  }

  @override
  Future<SignalInfo> signal() => _one(() async {
    final o = _optical ?? instances(await _read('ponopticalinfo', 'optical_info_lua.lua'), 'OBJ_PON_OPTICALPARA_ID').firstOrNull;
    final rx = double.tryParse(o?['RxPower'] ?? '');
    return SignalInfo(
      level: _level(rx),
      band: 'Rx ${o?['RxPower'] ?? '-'} dBm · Tx ${o?['TxPower'] ?? '-'} dBm',
      networkType: 'GPON',
      routerTime: '',
    );
  });

  @override
  Future<List<ConnectedDevice>> devices() => _one(() async {
    await _view('mmTopology', reuse: true);
    final text = await _req('GET', '/?_type=menuData&_tag=topo_lua.lua&_=${_ts()}');
    Map<String, dynamic> j;
    try {
      j = Map<String, dynamic>.from(jsonDecode(text) as Map);
    } catch (_) {
      _logged = false;
      _log('GET', 'topo_lua.lua: ${_what(text)}');
      throw RouterException(RouterErrorKind.notAuthorized, tr('الجلسة انتهت أو حد تاني دخل على الراوتر.'));
    }
    _log('GET', 'topo_lua.lua SUCC');
    return parseTopology(j);
  });

  /// Devices from the topology reply (the "ad" list; LAN ones have no SSID).
  static List<ConnectedDevice> parseTopology(Map<String, dynamic> j) {
    final out = <String, ConnectedDevice>{};
    void walk(Object? ad) {
      if (ad is! Map) return;
      for (final v in ad.values) {
        if (v is! Map) continue;
        if ('${v['OnlineStatus'] ?? '1'}' == '0') continue;
        final mac = tryMac('${v['MacAddr'] ?? ''}');
        if (mac == null) continue;
        final ssid = '${v['Essid'] ?? ''}';
        out[mac] = ConnectedDevice(mac: mac, ip: '${v['IpAddr'] ?? ''}', hostname: '${v['HostName'] ?? ''}', interface: ssid.isEmpty ? 'lan' : 'wlan');
      }
    }

    walk(j['ad']);
    final slaves = j['slave'];
    if (slaves is List) {
      for (final sl in slaves) {
        if (sl is Map) walk(sl['ad']);
      }
    }
    return out.values.toList();
  }

  SystemInfo? _sys;
  DateTime _sysAt = DateTime(2000);
  Set<String>? _blocked;
  DateTime _blockedAt = DateTime(2000);

  // Hardware numbers change slowly: ask the router at most every 30 s.
  @override
  Future<SystemInfo> systemInfo() async {
    if (_sys != null && DateTime.now().difference(_sysAt).inSeconds < 30) return _sys!;
    final v = await _systemInfo();
    _sys = v;
    _sysAt = DateTime.now();
    return v;
  }

  Future<SystemInfo> _systemInfo() => _one(() async {
    final x = await _read('statusMgr', 'devmgr_statusmgr_lua.lua');
    final info = instances(x, 'OBJ_DEVINFO_ID').firstOrNull ?? {};
    final cpu = instances(x, 'OBJ_CPUMEMUSAGE_ID').firstOrNull ?? {};
    final up = int.tryParse(instances(x, 'OBJ_POWERONTIME_ID').firstOrNull?['PowerOnTime'] ?? '');
    final cores = [for (var i = 1; i <= 4; i++) double.tryParse(cpu['CpuUsage$i'] ?? '')].whereType<double>().toList();
    final mem = int.tryParse(cpu['MemUsage'] ?? '');
    final temp = double.tryParse(RegExp(r'[\d.]+').firstMatch(instances(x, 'OBJ_CPU_TEMPERATURE_ID').firstOrNull?['CPUTemp'] ?? '')?.group(0) ?? '');
    if ((info['ModelName'] ?? '').isNotEmpty) _model = 'ZTE ${info['ModelName']}';
    return SystemInfo(
      maker: 'ZTE',
      model: info['ModelName'] ?? 'ZTE',
      firmware: info['SoftwareVer'] ?? '',
      uptimeSeconds: up,
      cpuPercent: cores.isEmpty ? null : cores.reduce((a, b) => a + b) / cores.length,
      // the router gives memory use as a percentage only
      memTotalKb: mem == null ? null : 100,
      memFreeKb: mem == null ? null : 100 - mem,
      temperatureC: temp,
    );
  });

  @override
  Future<WanTraffic> traffic() => _one(() async {
    final x = await _read('ethWanStatus', 'wan_internetstatus_lua.lua', extra: '&TypeUplink=2&pageType=1');
    final wans = instances(x, 'ID_WAN_COMFIG');
    final w = wans.where((e) => e['IsDefGW'] == '1').firstOrNull ?? wans.where((e) => e['RxBytes'] != null).firstOrNull ?? {};
    return WanTraffic(
      rxBytes: double.tryParse(w['RxBytes'] ?? '') ?? 0,
      txBytes: double.tryParse(w['TxBytes'] ?? '') ?? 0,
      uptimeSeconds: int.tryParse(w['UpTime'] ?? '') ?? 0,
      wanIp: w['IPAddress'] ?? '',
    );
  });

  @override
  Future<LanConfig> lanConfig() => _one(() async {
    await _view('lanMgrIpv4', reuse: true);
    final x = await _data('Localnet_LanMgrIpv4_DHCPBasicCfg_lua.lua');
    final c = instances(x, 'OBJ_Br0AndDhcpsHosCfg_ID', token: _token).firstOrNull ?? {};
    return LanConfig(
      lanIp: c['IPAddr'] ?? '',
      netMask: c['SubMask'] ?? c['SubnetMask'] ?? '',
      dhcp: c['ServerEnable'] == '1',
      dns1: c['DNSServer1'] ?? '',
      dns2: c['DNSServer2'] ?? '',
      start: c['MinAddress'] ?? '',
      end: c['MaxAddress'] ?? '',
      leaseHours: ((int.tryParse(c['LeaseTime'] ?? '') ?? 0) / 3600).round(),
    );
  });

  // ------------------------------------------------------------------ blocking

  static const _tag = 'RC_';

  Future<List<Map<String, String>>> _macRules() async {
    await _view('filterCriteria');
    return instances(await _data('firewall_macfilterv3_lua.lua'), 'OBJ_MACFILTER_ID');
  }

  @override
  Future<Set<String>> blockedMacs() async {
    if (_blocked != null && DateTime.now().difference(_blockedAt).inSeconds < 60) return {..._blocked!};
    final v = await _blockedMacs();
    _blocked = v;
    _blockedAt = DateTime.now();
    return {...v};
  }

  Future<Set<String>> _blockedMacs() => _one(() async {
    await _view('filterCriteria');
    final g = instances(await _data('firewall_filterglobal_lua.lua'), 'OBJ_FWBASE_ID').firstOrNull ?? {};
    if (g['MacFilterEnable'] != '1' || g['MacFilterTarget'] != 'Discard') return {};
    final rules = instances(await _data('firewall_macfilterv3_lua.lua'), 'OBJ_MACFILTER_ID');
    return {
      for (final r in rules)
        if (tryMac(r['SrcMacAddr'] ?? '') != null && (r['Type'] ?? 'Route').contains('Route')) tryMac(r['SrcMacAddr']!)!
    };
  });

  /// Turns the MAC filter on in black-list mode (or off when no rules are left).
  Future<void> _global({required bool on}) async {
    final g = instances(await _data('firewall_filterglobal_lua.lua'), 'OBJ_FWBASE_ID').firstOrNull ?? {};
    if (g['MacFilterTarget'] == 'Permit' && (g['MacFilterEnable'] == '1')) {
      throw RouterException(RouterErrorKind.failed,
          L('فلتر الـ MAC على الراوتر شغال كقائمة مسموحين (White List). غيّره لـ Black List من صفحة الراوتر الأول.',
              'The router MAC filter is in White List mode. Switch it to Black List on the router page first.'));
    }
    if ((g['MacFilterEnable'] == '1') == on && (!on || g['MacFilterTarget'] == 'Discard')) return;
    await _post('firewall_filterglobal_lua.lua', [
      ('IF_ACTION', 'Apply'),
      ('_InstID', g['_InstID'] ?? 'IGD'),
      ('MacFilterEnable', on ? '1' : '0'),
      ('MacFilterTarget', 'Discard'),
      ('UrlFilterEnable', g['UrlFilterEnable'] ?? '0'),
      ('UrlFilterTarget', g['UrlFilterTarget'] ?? '0'),
      ('Btn_cancel_FirewallConf', ''),
      ('Btn_apply_FirewallConf', ''),
    ]);
  }

  List<(String, String)> _ruleFields(String action, String instId, String mac, String name, String type, String protocol) {
    final parts = mac.toLowerCase().split(':');
    return [
      ('IF_ACTION', action),
      ('_InstID', instId),
      ('SrcMacAddr', mac.toLowerCase()),
      ('Protocol', protocol),
      ('Name', name),
      ('Type', type),
      ('select_protocol', protocol),
      for (var i = 0; i < 6; i++) ('sub_SrcMacAddr$i', i < parts.length ? parts[i] : ''),
      for (var i = 0; i < 6; i++) ('sub_DstMacAddr$i', ''),
      ('Btn_cancel_MACFilter', ''),
      ('Btn_apply_MACFilter', ''),
    ];
  }

  @override
  Future<void> block(String mac) => _one(() async {
    _blocked = null;
    final m = normalizeMac(mac);
    final rules = await _macRules();
    if (!rules.any((r) => tryMac(r['SrcMacAddr'] ?? '') == m)) {
      await _post('firewall_macfilterv3_lua.lua', _ruleFields('Apply', '-1', m, '$_tag${m.replaceAll(':', '')}', 'Route', 'ALL'));
    }
    await _view('filterCriteria');
    await _global(on: true);
  });

  @override
  Future<void> unblock(String mac) => _one(() async {
    _blocked = null;
    final m = normalizeMac(mac);
    final rules = await _macRules();
    for (final r in rules.where((r) => tryMac(r['SrcMacAddr'] ?? '') == m)) {
      await _view('filterCriteria');
      await _post('firewall_macfilterv3_lua.lua',
          _ruleFields('Delete', r['_InstID'] ?? '', m, r['Name'] ?? '', r['Type'] ?? 'Route', r['Protocol'] ?? 'ALL'));
    }
    final left = await _macRules();
    if (left.isEmpty) await _global(on: false);
  });

  @override
  Future<void> reboot() => _one(() async {
    await _view('rebootAndReset');
    await _post('devmgr_restartmgr_lua.lua', [('IF_ACTION', 'Restart'), ('Btn_restart', '')]);
    _logged = false;
  });
}

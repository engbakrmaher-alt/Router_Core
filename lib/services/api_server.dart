import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../state.dart';

/// Local read-only API (for Home Assistant, dashboards, Prometheus) and
/// signed webhooks. Off by default; every call needs a token the user made.
class ApiServer {
  final AppState app;
  ApiServer(this.app);

  HttpServer? _server;
  bool get running => _server != null;
  static const port = 8788;

  // ---- tokens: {id, name, hash, expires, created}
  List<Map<String, dynamic>> get tokens => app.storage.readList('apiTokens');
  List<Map<String, dynamic>> get log => app.storage.readList('apiLog');
  List<Map<String, dynamic>> get hooks => app.storage.readList('webhooks');

  static String _hash(String t) => sha256.convert(utf8.encode(t)).toString();

  /// Returns the token text once; only its hash is stored.
  Future<String> createToken(String name, int days) async {
    final r = Random.secure();
    final t = 'rc_${List.generate(32, (_) => r.nextInt(16).toRadixString(16)).join()}';
    final list = tokens
      ..add({
        'id': '${DateTime.now().microsecondsSinceEpoch}',
        'name': name,
        'hash': _hash(t),
        'expires': DateTime.now().add(Duration(days: days)).millisecondsSinceEpoch,
        'created': DateTime.now().millisecondsSinceEpoch,
      });
    await app.storage.writeList('apiTokens', list);
    _log('token', 'created "$name" ($days d)');
    return t;
  }

  Future<void> revoke(String id) async {
    await app.storage.writeList('apiTokens', tokens..removeWhere((x) => x['id'] == id));
    _log('token', 'revoked $id');
  }

  void _log(String who, String what) {
    final l = log..insert(0, {'at': DateTime.now().millisecondsSinceEpoch, 'who': who, 'what': what});
    if (l.length > 200) l.removeRange(200, l.length);
    app.storage.writeList('apiLog', l);
  }

  Future<void> start() async {
    if (_server != null) return;
    final localOnly = app.storage.readObject('integrations')['localOnly'] == true;
    _server = await HttpServer.bind(localOnly ? InternetAddress.loopbackIPv4 : InternetAddress.anyIPv4, port);
    _server!.listen(_handle);
    _log('server', 'started on $port');
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
    _log('server', 'stopped');
  }

  String? _auth(HttpRequest req) {
    final h = req.headers.value('authorization') ?? '';
    final t = h.startsWith('Bearer ') ? h.substring(7).trim() : (req.uri.queryParameters['token'] ?? '');
    if (t.isEmpty) return null;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final x in tokens) {
      if (x['hash'] == _hash(t) && ((x['expires'] as num?)?.toInt() ?? 0) > now) return '${x['name']}';
    }
    return null;
  }

  Map<String, dynamic> status() => {
        'router': app.router.modelName,
        'internet': app.internetOk,
        'health': app.healthScore,
        'online': app.online.length,
        'blocked': app.blocked.length,
        'new_devices': app.unknownCount,
        'download_bps': app.speed.down.round(),
        'upload_bps': app.speed.up.round(),
        'used_bytes': app.usedBytes.round(),
        'remaining_bytes': app.remainingBytes?.round(),
        'signal_level': app.signal?.level,
        'rsrp': app.signal?.rsrp,
        'sinr': app.signal?.sinr,
        'cpu': app.system?.cpuPercent,
        'memory': app.system?.memUsedPercent,
        'uptime': app.system?.uptimeSeconds,
        'availability_7d': double.parse(app.availability().toStringAsFixed(2)),
        'time': DateTime.now().toIso8601String(),
      };

  /// Plain read-only page; refreshes itself every 30 seconds. No names
  /// of devices, no addresses.
  String dashboardHtml() {
    final st = status();
    String row(String k, Object? v) => '<tr><td>$k</td><td><b>${const HtmlEscape().convert('${v ?? '-'}')}</b></td></tr>';
    return '<!doctype html><html dir="auto"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width">'
        '<meta http-equiv="refresh" content="30"><title>Router Core</title>'
        '<style>body{font-family:system-ui,sans-serif;background:#0f2417;color:#eef5ef;margin:0;padding:24px}'
        'table{border-collapse:collapse;width:100%;max-width:520px}td{padding:10px;border-bottom:1px solid #2c4a35}h1{margin:0 0 16px}</style></head>'
        '<body><h1>Router Core</h1><table>'
        '${row('Internet', st['internet'] == true ? 'UP' : 'DOWN')}'
        '${row('Health', st['health'])}${row('Devices online', st['online'])}${row('Blocked', st['blocked'])}'
        '${row('Download (Mbps)', ((st['download_bps'] as num? ?? 0) / 1e6).toStringAsFixed(1))}'
        '${row('Upload (Mbps)', ((st['upload_bps'] as num? ?? 0) / 1e6).toStringAsFixed(1))}'
        '${row('RSRP', st['rsrp'])}${row('SINR', st['sinr'])}${row('Availability 7d %', st['availability_7d'])}'
        '${row('Updated', st['time'])}</table></body></html>';
  }

  String metrics() {
    final st = status();
    final b = StringBuffer();
    void m(String n, Object? v, String help) {
      if (v == null) return;
      final num? x = v is bool ? (v ? 1 : 0) : (v is num ? v : null);
      if (x == null) return;
      b
        ..writeln('# HELP routercore_$n $help')
        ..writeln('# TYPE routercore_$n gauge')
        ..writeln('routercore_$n $x');
    }

    m('internet_up', st['internet'], 'Internet reachable');
    m('devices_online', st['online'], 'Connected devices');
    m('devices_blocked', st['blocked'], 'Blocked devices');
    m('download_bps', st['download_bps'], 'Current download');
    m('upload_bps', st['upload_bps'], 'Current upload');
    m('used_bytes', st['used_bytes'], 'Usage this cycle');
    m('rsrp_dbm', st['rsrp'], 'Mobile signal RSRP');
    m('sinr_db', st['sinr'], 'Mobile signal SINR');
    m('cpu_percent', st['cpu'], 'Router CPU');
    m('memory_percent', st['memory'], 'Router memory');
    m('availability_percent', st['availability_7d'], 'Availability last 7 days');
    return b.toString();
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      if (req.method != 'GET') {
        res.statusCode = HttpStatus.methodNotAllowed; // read-only
        return;
      }
      final who = _auth(req);
      if (who == null) {
        res.statusCode = HttpStatus.unauthorized;
        res.write('{"error":"token required"}');
        return;
      }
      _log(who, '${req.uri.path} from ${req.connectionInfo?.remoteAddress.address}');
      switch (req.uri.path) {
        case '/api/status':
          res.headers.contentType = ContentType.json;
          res.write(jsonEncode(status()));
        case '/api/devices':
          res.headers.contentType = ContentType.json;
          res.write(jsonEncode([
            for (final d in app.devices) {'name': app.nameOf(d.mac, d.hostname), 'ip': d.ip, 'wired': d.interface == 'lan', 'blocked': app.blocked.contains(d.mac)}
          ]));
        case '/metrics':
          res.headers.contentType = ContentType.text;
          res.write(metrics());
        case '/dashboard':
          // read-only page for a browser on the local network
          res.headers.contentType = ContentType.html;
          res.write(dashboardHtml());
        default:
          res.statusCode = HttpStatus.notFound;
      }
    } catch (_) {
      res.statusCode = HttpStatus.internalServerError;
    } finally {
      await res.close();
    }
  }

  // ---- webhooks: {id, url, secret, kinds:[...]}

  Map<String, dynamic> payload(AppEvent e) => {
        'event': e.kind,
        'text': e.text,
        'time': e.at.toIso8601String(),
        'router': app.router.modelName,
      };

  Future<void> addHook(String url, List<String> kinds) async {
    final r = Random.secure();
    final secret = List.generate(24, (_) => r.nextInt(16).toRadixString(16)).join();
    await app.storage.writeList('webhooks', hooks..add({'id': '${DateTime.now().microsecondsSinceEpoch}', 'url': url, 'secret': secret, 'kinds': kinds}));
    _log('webhook', 'added $url');
  }

  Future<void> removeHook(String id) async => app.storage.writeList('webhooks', hooks..removeWhere((x) => x['id'] == id));

  // ---- outbox: retries, pause, rate limit

  static const kEventCodes = {
    'new': 'RC-100', 'block': 'RC-200', 'unblock': 'RC-201', 'schedule': 'RC-300', 'outage': 'RC-400',
    'conflict': 'RC-410', 'config': 'RC-500', 'security': 'RC-600', 'info': 'RC-900', 'test': 'RC-000',
  };
  static const kCritical = {'outage', 'security', 'config'};

  final List<Map<String, dynamic>> outbox = [];
  Timer? _retry;

  bool get paused => app.storage.readObject('integrations')['paused'] == true;
  Future<void> setPaused(bool v) async {
    await app.storage.writeObject('integrations', {...app.storage.readObject('integrations'), 'paused': v});
    _log('webhook', v ? 'all integrations paused' : 'integrations resumed');
  }

  Future<void> updateHook(Map<String, dynamic> h) async {
    final l = hooks;
    final i = l.indexWhere((x) => x['id'] == h['id']);
    if (i >= 0) l[i] = h;
    await app.storage.writeList('webhooks', l);
  }

  /// Sends a made-up event (no real data) to one webhook.
  Future<String> sendTest(Map<String, dynamic> h) async {
    final body = jsonEncode({'event': 'test', 'code': 'RC-000', 'text': 'Router Core test event', 'time': DateTime.now().toIso8601String(), 'router': 'test'});
    try {
      final r = await _post(h, body);
      return r < 300 ? 'OK ($r)' : 'HTTP $r';
    } catch (e) {
      return explain(e);
    }
  }

  static String explain(Object e) {
    final t = '$e';
    if (t.contains('Failed host lookup')) return 'DNS: the address name was not found';
    if (t.contains('Connection refused')) return 'Connection refused: nothing listens there';
    if (t.contains('TimeoutException')) return 'Timeout: no answer in 8 seconds';
    if (t.contains('CERTIFICATE') || t.contains('Handshake')) return 'TLS certificate problem';
    return t.length > 120 ? t.substring(0, 120) : t;
  }

  Future<int> _post(Map<String, dynamic> h, String body) async {
    final sig = Hmac(sha256, utf8.encode('${h['secret']}')).convert(utf8.encode(body)).toString();
    final r = await http
        .post(Uri.parse('${h['url']}'), headers: {'Content-Type': 'application/json', 'X-RouterCore-Signature': 'sha256=$sig'}, body: body)
        .timeout(const Duration(seconds: 8));
    return r.statusCode;
  }

  Future<void> _deliver(Map<String, dynamic> item) async {
    final h = hooks.where((x) => x['id'] == item['hook']).firstOrNull;
    if (h == null) {
      outbox.remove(item);
      return;
    }
    try {
      final code = await _post(h, '${item['body']}');
      if (code >= 500) throw 'HTTP $code';
      outbox.remove(item);
      h['lastOk'] = DateTime.now().millisecondsSinceEpoch;
      h['lastError'] = null;
      await updateHook(h);
      _log('webhook', '${h['url']} → $code');
    } catch (e) {
      final tries = ((item['tries'] as num?)?.toInt() ?? 0) + 1;
      item['tries'] = tries;
      h['lastError'] = explain(e);
      await updateHook(h);
      const waits = [30, 120, 600];
      if (tries > waits.length) {
        outbox.remove(item);
        _log('webhook', '${h['url']} gave up after $tries tries: ${explain(e)}');
      } else {
        item['next'] = DateTime.now().add(Duration(seconds: waits[tries - 1])).millisecondsSinceEpoch;
        _log('webhook', '${h['url']} failed (${explain(e)}), retry $tries');
      }
    }
    _schedule();
  }

  void _schedule() {
    _retry?.cancel();
    if (outbox.isEmpty) return;
    _retry = Timer(const Duration(seconds: 20), () {
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final it in [...outbox]) {
        if (((it['next'] as num?)?.toInt() ?? 0) <= now) unawaited(_deliver(it));
      }
      _schedule();
    });
  }

  void dropQueued(Map<String, dynamic> item) {
    outbox.remove(item);
    app.poke();
  }

  /// Sends the event to every matching webhook, signed with HMAC-SHA256
  /// (header X-RouterCore-Signature: sha256=<hex>). Failed sends are
  /// retried after 30 s, 2 min and 10 min.
  void onEvent(AppEvent e) {
    if (paused || app.storage.readObject('privacy2')['offline'] == true) return;
    for (final h in hooks) {
      final kinds = [for (final k in (h['kinds'] as List? ?? const [])) '$k'];
      if (kinds.isNotEmpty && !kinds.contains(e.kind)) continue;
      if (h['criticalOnly'] == true && !kCritical.contains(e.kind)) continue;
      final gap = (h['minGap'] as num?)?.toInt() ?? 0;
      final last = (h['lastSent'] as num?)?.toInt() ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (gap > 0 && now - last < gap * 1000) continue;
      h['lastSent'] = now;
      unawaited(updateHook(h));
      final item = {'hook': h['id'], 'url': h['url'], 'kind': e.kind, 'body': jsonEncode({...payload(e), 'code': kEventCodes[e.kind] ?? 'RC-900'}), 'tries': 0, 'at': now};
      outbox.add(item);
      unawaited(_deliver(item));
    }
  }
}

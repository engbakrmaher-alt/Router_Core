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
    _server = await HttpServer.bind(InternetAddress.anyIPv4, port);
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

  /// Sends the event to every matching webhook, signed with HMAC-SHA256
  /// (header X-RouterCore-Signature: sha256=<hex>).
  void onEvent(AppEvent e) {
    for (final h in hooks) {
      final kinds = [for (final k in (h['kinds'] as List? ?? const [])) '$k'];
      if (kinds.isNotEmpty && !kinds.contains(e.kind)) continue;
      final body = jsonEncode(payload(e));
      final sig = Hmac(sha256, utf8.encode('${h['secret']}')).convert(utf8.encode(body)).toString();
      unawaited(http
          .post(Uri.parse('${h['url']}'), headers: {'Content-Type': 'application/json', 'X-RouterCore-Signature': 'sha256=$sig'}, body: body)
          .timeout(const Duration(seconds: 8))
          .then((r) => _log('webhook', '${h['url']} → ${r.statusCode}'))
          .catchError((Object err) => _log('webhook', '${h['url']} failed')));
    }
  }
}

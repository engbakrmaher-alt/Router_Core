import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// Offline network tools: subnet maths, port and TLS checks, LAN speed.
class Subnet {
  final String network, broadcast, first, last, mask, wildcard;
  final int hosts, prefix;
  Subnet(this.network, this.broadcast, this.first, this.last, this.mask, this.wildcard, this.hosts, this.prefix);

  static int _ip(String s) {
    final p = s.trim().split('.').map(int.parse).toList();
    if (p.length != 4 || p.any((x) => x < 0 || x > 255)) throw const FormatException();
    return (p[0] << 24) | (p[1] << 16) | (p[2] << 8) | p[3];
  }

  static String _str(int v) => '${(v >> 24) & 255}.${(v >> 16) & 255}.${(v >> 8) & 255}.${v & 255}';

  /// "192.168.1.10/24" or "192.168.1.10" + "255.255.255.0".
  static Subnet? parse(String input, [String? maskInput]) {
    try {
      var ipPart = input.trim();
      int prefix;
      if (ipPart.contains('/')) {
        final sp = ipPart.split('/');
        ipPart = sp[0];
        prefix = int.parse(sp[1]);
      } else if (maskInput != null && maskInput.trim().isNotEmpty) {
        final m = _ip(maskInput);
        prefix = m.toRadixString(2).replaceAll('0', '').length;
      } else {
        prefix = 24;
      }
      if (prefix < 0 || prefix > 32) return null;
      final ip = _ip(ipPart);
      final mask = prefix == 0 ? 0 : (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF;
      final net = ip & mask;
      final bc = net | (~mask & 0xFFFFFFFF);
      final hosts = prefix >= 31 ? (prefix == 32 ? 1 : 2) : (bc - net - 1);
      return Subnet(_str(net), _str(bc), _str(prefix >= 31 ? net : net + 1), _str(prefix >= 31 ? bc : bc - 1), _str(mask),
          _str(~mask & 0xFFFFFFFF), hosts, prefix);
    } catch (_) {
      return null;
    }
  }
}

class PortResult {
  final bool open;
  final int ms;
  final String? error;
  PortResult(this.open, this.ms, [this.error]);
}

class CertInfo {
  final String subject, issuer;
  final DateTime start, end;
  final bool trusted;
  CertInfo(this.subject, this.issuer, this.start, this.end, this.trusted);
  int get daysLeft => end.difference(DateTime.now()).inDays;
}

class Toolkit {
  static Future<PortResult> checkPort(String host, int port) async {
    final sw = Stopwatch()..start();
    try {
      final s = await Socket.connect(host, port, timeout: const Duration(seconds: 4));
      s.destroy();
      return PortResult(true, sw.elapsedMilliseconds);
    } catch (e) {
      return PortResult(false, sw.elapsedMilliseconds, '$e');
    }
  }

  /// Reads a local service's TLS certificate. Nothing is sent over the
  /// connection; it is closed right after the handshake.
  static Future<CertInfo?> certificate(String host, int port) async {
    var trusted = true;
    try {
      final s = await SecureSocket.connect(host, port, timeout: const Duration(seconds: 5), onBadCertificate: (c) {
        trusted = false;
        return true; // only to read the certificate details
      });
      final c = s.peerCertificate;
      s.destroy();
      if (c == null) return null;
      return CertInfo(c.subject, c.issuer, c.startValidity, c.endValidity, trusted);
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------- LAN speed test

  static HttpServer? _server;
  static int get lanPort => 8765;
  static bool get hosting => _server != null;

  /// Serves random bytes so another device running Router Core can measure
  /// the speed between the two. Stops with [stopLanHost].
  static Future<void> startLanHost() async {
    if (_server != null) return;
    _server = await HttpServer.bind(InternetAddress.anyIPv4, lanPort);
    final chunk = Uint8List(64 * 1024);
    _server!.listen((req) async {
      if (req.uri.path == '/rc-lan-test') {
        final mb = (int.tryParse(req.uri.queryParameters['mb'] ?? '') ?? 50).clamp(1, 500);
        req.response.headers.contentType = ContentType.binary;
        for (var i = 0; i < mb * 16; i++) {
          req.response.add(chunk);
        }
      } else if (req.uri.path == '/rc-lan-up') {
        await req.drain<void>();
        req.response.write('ok');
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });
  }

  static Future<void> stopLanHost() async {
    await _server?.close(force: true);
    _server = null;
  }

  /// Download from the other device; returns Mbps.
  static Future<double> lanTest(String host, {int mb = 50}) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final req = await client.getUrl(Uri.parse('http://$host:$lanPort/rc-lan-test?mb=$mb'));
      final res = await req.close();
      if (res.statusCode != 200) throw 'HTTP ${res.statusCode}';
      var got = 0;
      final sw = Stopwatch()..start();
      await for (final c in res.timeout(const Duration(seconds: 30))) {
        got += c.length;
      }
      return got * 8 / (sw.elapsedMicroseconds / 1e6) / 1e6;
    } finally {
      client.close(force: true);
    }
  }

  static Future<List<String>> localIps() async {
    final out = <String>[];
    for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
      for (final a in i.addresses) {
        if (!a.isLoopback) out.add(a.address);
      }
    }
    return out;
  }
}

/// Default/weak router admin passwords that should be changed.
const kDefaultPasswords = {'admin', 'password', '1234', '12345', '123456', '12345678', 'root', 'user', '0000', 'admin123'};

import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Outcome of one measurement. [ran] is false when the test couldn't be
/// done at all (for example no IPv6 on this network), which is different
/// from a test that ran and failed.
class ProbeResult {
  final bool ok;
  final bool ran;
  final double? ms;
  final String detail;
  const ProbeResult.ok(this.ms, [this.detail = '']) : ok = true, ran = true;
  const ProbeResult.failed(this.detail, [this.ms]) : ok = false, ran = true;
  const ProbeResult.unable(this.detail) : ok = false, ran = false, ms = null;
}

class Probe {
  static double _ms(Stopwatch w) => w.elapsedMicroseconds / 1000;

  /// Time to open a TCP connection.
  static Future<ProbeResult> tcp(String host, int port, {Duration timeout = const Duration(seconds: 4), InternetAddressType? type}) async {
    Object target = host;
    if (type != null) {
      try {
        final a = (await InternetAddress.lookup(host, type: type)).firstOrNull;
        if (a == null) return const ProbeResult.unable('no address');
        target = a;
      } catch (_) {
        return const ProbeResult.unable('no address');
      }
    }
    final w = Stopwatch()..start();
    try {
      final s = await Socket.connect(target, port, timeout: timeout);
      w.stop();
      s.destroy();
      return ProbeResult.ok(_ms(w));
    } on SocketException catch (e) {
      final m = e.osError?.message ?? e.message;
      if (m.toLowerCase().contains('unreachable') && type == InternetAddressType.IPv6) return ProbeResult.unable(m);
      return ProbeResult.failed(m);
    } catch (e) {
      return ProbeResult.failed('$e');
    }
  }

  /// TCP + TLS handshake; detail has the TLS part alone.
  static Future<ProbeResult> tls(String host, {int port = 443, Duration timeout = const Duration(seconds: 6)}) async {
    final t = await tcp(host, port, timeout: timeout);
    if (!t.ok) return t;
    final w = Stopwatch()..start();
    try {
      final s = await SecureSocket.connect(host, port, timeout: timeout);
      w.stop();
      s.destroy();
      final total = _ms(w);
      return ProbeResult.ok(total, (total - (t.ms ?? 0)).clamp(0, total).toStringAsFixed(0));
    } on HandshakeException catch (e) {
      return ProbeResult.failed('TLS: ${e.message}');
    } catch (e) {
      return ProbeResult.failed('$e');
    }
  }

  /// Name lookup with the system resolver. Detail lists the first address.
  static Future<ProbeResult> dnsSystem(String name, {InternetAddressType type = InternetAddressType.any}) async {
    final w = Stopwatch()..start();
    try {
      final a = await InternetAddress.lookup(name, type: type).timeout(const Duration(seconds: 5));
      w.stop();
      if (a.isEmpty) return ProbeResult.failed('no answer', _ms(w));
      return ProbeResult.ok(_ms(w), a.first.address);
    } on TimeoutException {
      return const ProbeResult.failed('timeout');
    } catch (e) {
      return ProbeResult.failed('$e');
    }
  }

  /// Asks one DNS [server] directly (UDP 53) for the A record of [name].
  static Future<ProbeResult> dnsServer(String server, String name, {Duration timeout = const Duration(seconds: 3)}) async {
    final addr = InternetAddress.tryParse(server);
    if (addr == null) return const ProbeResult.unable('bad server');
    final id = Random().nextInt(0xFFFF);
    final packet = buildDnsQuery(id, name);
    RawDatagramSocket? sock;
    try {
      sock = await RawDatagramSocket.bind(addr.type == InternetAddressType.IPv6 ? InternetAddress.anyIPv6 : InternetAddress.anyIPv4, 0);
      final done = Completer<ProbeResult>();
      final w = Stopwatch()..start();
      sock.listen((ev) {
        if (ev != RawSocketEvent.read) return;
        final d = sock!.receive();
        if (d == null) return;
        final r = parseDnsReply(d.data, id);
        if (r == null || done.isCompleted) return;
        w.stop();
        done.complete(r.$1 == 0
            ? ProbeResult.ok(_ms(w), '${r.$2}')
            : ProbeResult.failed(r.$1 == 3 ? 'NXDOMAIN' : 'rcode ${r.$1}', _ms(w)));
      });
      sock.send(packet, addr, 53);
      return await done.future.timeout(timeout, onTimeout: () => const ProbeResult.failed('timeout'));
    } catch (e) {
      return ProbeResult.failed('$e');
    } finally {
      sock?.close();
    }
  }

  /// Several TCP pings; first [warmup] samples are dropped.
  static Future<List<double>> tcpSeries(String host, int port, {int count = 10, int warmup = 1, Duration gap = const Duration(milliseconds: 250)}) async {
    final out = <double>[];
    for (var i = 0; i < count + warmup; i++) {
      final r = await tcp(host, port, timeout: const Duration(seconds: 2));
      if (i >= warmup && r.ok && r.ms != null) out.add(r.ms!);
      await Future<void>.delayed(gap);
    }
    return out;
  }
}

/// Standard DNS query packet (recursion desired, one A question).
Uint8List buildDnsQuery(int id, String name) {
  final b = BytesBuilder();
  b.add([id >> 8 & 0xFF, id & 0xFF, 0x01, 0x00, 0, 1, 0, 0, 0, 0, 0, 0]);
  for (final label in name.split('.').where((x) => x.isNotEmpty)) {
    final bytes = label.codeUnits.map((c) => c & 0xFF).toList();
    b.addByte(bytes.length.clamp(0, 63));
    b.add(bytes.take(63).toList());
  }
  b.add([0, 0, 1, 0, 1]);
  return b.toBytes();
}

/// (rcode, answer count) when the reply matches [id]; null otherwise.
(int, int)? parseDnsReply(Uint8List d, int id) {
  if (d.length < 12) return null;
  if ((d[0] << 8 | d[1]) != id) return null;
  if (d[2] & 0x80 == 0) return null; // not a response
  return (d[3] & 0x0F, d[6] << 8 | d[7]);
}

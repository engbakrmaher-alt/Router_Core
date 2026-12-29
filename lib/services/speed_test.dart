import 'dart:async';

import 'package:http/http.dart' as http;
import '../l10n.dart';

class SpeedResult {
  final double pingMs;
  final double downMbps;
  final double upMbps;
  final double usedMb;
  final double jitterMs;
  final double lossPercent;
  final double avgLatencyMs;
  SpeedResult(this.pingMs, this.downMbps, this.upMbps, this.usedMb,
      {this.jitterMs = 0, this.lossPercent = 0, this.avgLatencyMs = 0});
}

/// Internet speed test against Cloudflare's public speed endpoints.
/// Uses about 30 MB of data, so the screen warns before starting.
class SpeedTest {
  static const _base = 'https://speed.cloudflare.com';

  static Future<SpeedResult> run(void Function(String stage, double progress) onProgress) async {
    final client = http.Client();
    try {
      // Ping, latency, jitter and loss: 20 tiny requests
      onProgress('ping', 0);
      var best = double.infinity;
      final times = <double>[];
      var lost = 0;
      const tries = 20;
      for (var i = 0; i < tries; i++) {
        final sw = Stopwatch()..start();
        try {
          await client.get(Uri.parse('$_base/__down?bytes=0')).timeout(const Duration(seconds: 3));
          sw.stop();
          final ms = sw.elapsedMicroseconds / 1000;
          times.add(ms);
          if (ms < best) best = ms;
        } catch (_) {
          lost++;
        }
        onProgress('ping', (i + 1) / tries);
      }
      if (times.isEmpty) throw TimeoutException('ping');
      final avg = times.reduce((a, b) => a + b) / times.length;
      var jit = 0.0;
      for (var i = 1; i < times.length; i++) {
        jit += (times[i] - times[i - 1]).abs();
      }
      jit = times.length > 1 ? jit / (times.length - 1) : 0;

      // Download: stream 25 MB, measure throughput
      onProgress('down', 0);
      const downBytes = 25000000;
      final req = http.Request('GET', Uri.parse('$_base/__down?bytes=$downBytes'));
      final res = await client.send(req).timeout(Duration(seconds: 10));
      var got = 0;
      final sw = Stopwatch()..start();
      await for (final chunk in res.stream.timeout(Duration(seconds: 20))) {
        got += chunk.length;
        onProgress('down', got / downBytes);
        if (sw.elapsed.inSeconds > 15) break; // slow line: stop early
      }
      sw.stop();
      final down = got * 8 / (sw.elapsedMicroseconds / 1e6) / 1e6;

      // Upload: 5 MB in one POST
      onProgress('up', 0);
      const upBytes = 5000000;
      final body = List<int>.filled(upBytes, 48);
      final sw2 = Stopwatch()..start();
      await client.post(Uri.parse('$_base/__up'), body: body).timeout(Duration(seconds: 40));
      sw2.stop();
      final up = upBytes * 8 / (sw2.elapsedMicroseconds / 1e6) / 1e6;
      onProgress('up', 1);

      return SpeedResult(best, down, up, (got + upBytes) / 1e6, jitterMs: jit, lossPercent: lost / tries * 100, avgLatencyMs: avg);
    } on TimeoutException {
      throw tr('الاختبار أخد وقت طويل. النت ضعيف أو مقطوع.');
    } catch (e) {
      throw tr('الاختبار فشل: مش قادر أوصل لسيرفر القياس.');
    } finally {
      client.close();
    }
  }
}

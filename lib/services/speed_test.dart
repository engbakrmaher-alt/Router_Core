import 'dart:async';

import 'package:http/http.dart' as http;
import '../l10n.dart';

class SpeedResult {
  final double pingMs;
  final double downMbps;
  final double upMbps;
  final double usedMb;
  SpeedResult(this.pingMs, this.downMbps, this.upMbps, this.usedMb);
}

/// Internet speed test against Cloudflare's public speed endpoints.
/// Uses about 30 MB of data, so the screen warns before starting.
class SpeedTest {
  static const _base = 'https://speed.cloudflare.com';

  static Future<SpeedResult> run(void Function(String stage, double progress) onProgress) async {
    final client = http.Client();
    try {
      // Ping: best of 5 tiny requests
      onProgress('ping', 0);
      var best = double.infinity;
      for (var i = 0; i < 5; i++) {
        final sw = Stopwatch()..start();
        await client.get(Uri.parse('$_base/__down?bytes=0')).timeout(Duration(seconds: 8));
        sw.stop();
        if (sw.elapsedMilliseconds < best) best = sw.elapsedMilliseconds.toDouble();
        onProgress('ping', (i + 1) / 5);
      }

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

      return SpeedResult(best, down, up, (got + upBytes) / 1e6);
    } on TimeoutException {
      throw tr('الاختبار أخد وقت طويل. النت ضعيف أو مقطوع.');
    } catch (e) {
      throw tr('الاختبار فشل: مش قادر أوصل لسيرفر القياس.');
    } finally {
      client.close();
    }
  }
}

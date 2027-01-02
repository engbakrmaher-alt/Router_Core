import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../extras.dart';
import '../l10n.dart';
import '../records.dart';
import '../services/insights.dart';
import '../services/probe.dart';
import '../state.dart';
import '../ui.dart';
import 'common.dart';

/// Measures latency to the router and to the internet separately, service
/// timings (TCP, TLS, DNS), IPv4 vs IPv6, DNS servers, and a quick
/// download-only / upload-only check.
class LatencyLabScreen extends StatefulWidget {
  const LatencyLabScreen({super.key});
  @override
  State<LatencyLabScreen> createState() => _LatencyLabScreenState();
}

class _Run {
  final String name;
  final List<double> ms;
  _Run(this.name, this.ms);
}

class _LatencyLabScreenState extends State<LatencyLabScreen> {
  int _count = 10;
  int _warmup = 1;
  int _repeatMin = 0; // 0 = once
  bool _running = false;
  bool _stop = false;
  String _stage = '';
  List<_Run> _runs = [];
  String _host = 'www.google.com';
  List<(String, ProbeResult)> _service = [];
  List<(String, ProbeResult)> _dns = [];
  List<(String, ProbeResult)> _ipv = [];
  String? _quick;
  int _parallel = 2;
  double _traffic = 0;

  Records _rec(AppState s, String k) => Records(s.storage, k, max: 100);

  Future<void> _incomplete(AppState s, String what, String why) => _rec(s, 'incompleteTests').add({'what': what, 'why': why});

  Future<void> _latency() async {
    final s = AppScope.read(context);
    setState(() {
      _running = true;
      _stop = false;
      _runs = [];
      _traffic = s.speed.down + s.speed.up;
    });
    final until = DateTime.now().add(Duration(minutes: _repeatMin));
    final gw = <double>[], net = <double>[];
    try {
      do {
        setState(() => _stage = L('بنقيس الراوتر...', 'Measuring the router...'));
        gw.addAll(await Probe.tcpSeries(s.router.host, 80, count: _count, warmup: _warmup));
        if (_stop) break;
        setState(() => _stage = L('بنقيس النت...', 'Measuring the internet...'));
        net.addAll(await Probe.tcpSeries('1.1.1.1', 443, count: _count, warmup: _warmup));
        if (_stop) break;
        setState(() => _runs = [_Run(L('الراوتر (شبكتك المحلية)', 'Router (your local network)'), gw), _Run(L('النت (1.1.1.1)', 'Internet (1.1.1.1)'), net)]);
        if (_repeatMin > 0 && DateTime.now().isBefore(until)) await Future<void>.delayed(const Duration(seconds: 10));
      } while (!_stop && _repeatMin > 0 && DateTime.now().isBefore(until));
      if (_stop) await _incomplete(s, L('معمل الاستجابة', 'Latency lab'), L('وقفته بنفسك', 'You stopped it'));
      await _rec(s, 'latencyRuns').add({
        'gw': summarize(gw).median,
        'gwP95': summarize(gw).p95,
        'net': summarize(net).median,
        'netP95': summarize(net).p95,
        'n': gw.length + net.length,
        'complete': !_stop,
      });
    } catch (e) {
      await _incomplete(s, L('معمل الاستجابة', 'Latency lab'), '$e');
    } finally {
      if (mounted) {
        setState(() {
          _running = false;
          _stage = '';
          _runs = [_Run(L('الراوتر (شبكتك المحلية)', 'Router (your local network)'), gw), _Run(L('النت (1.1.1.1)', 'Internet (1.1.1.1)'), net)];
        });
      }
    }
  }

  Future<void> _serviceCheck() async {
    final host = _host.trim();
    if (host.isEmpty) return;
    setState(() {
      _running = true;
      _service = [];
    });
    final dns = await Probe.dnsSystem(host);
    final tcp = dns.ok ? await Probe.tcp(host, 443) : const ProbeResult.unable('DNS failed');
    final tls = tcp.ok ? await Probe.tls(host) : const ProbeResult.unable('TCP failed');
    if (!mounted) return;
    setState(() {
      _running = false;
      _service = [
        (L('ترجمة الاسم DNS', 'Name lookup (DNS)'), dns),
        (L('فتح اتصال TCP', 'TCP connect'), tcp),
        (L('التفاوض الآمن TLS', 'TLS handshake'), tls),
      ];
    });
  }

  Future<void> _dnsCompare() async {
    final s = AppScope.read(context);
    final servers = {
      L('الراوتر', 'Router'): s.router.host,
      'Google 8.8.8.8': '8.8.8.8',
      'Cloudflare 1.1.1.1': '1.1.1.1',
      'Quad9 9.9.9.9': '9.9.9.9',
      if (s.lan != null && s.lan!.dns1.isNotEmpty) L('DNS الراوتر الأساسي', 'Router primary DNS'): s.lan!.dns1,
    };
    setState(() {
      _running = true;
      _dns = [];
    });
    final out = <(String, ProbeResult)>[];
    for (final e in servers.entries) {
      // median of three queries per server
      final times = <double>[];
      ProbeResult last = const ProbeResult.unable('-');
      for (var i = 0; i < 3; i++) {
        last = await Probe.dnsServer(e.value, i == 0 ? 'google.com' : 'example.com');
        if (last.ok && last.ms != null) times.add(last.ms!);
      }
      out.add(('${e.key} (${e.value})', times.isEmpty ? last : ProbeResult.ok(summarize(times).median, last.detail)));
      if (mounted) setState(() => _dns = [...out]);
    }
    await _rec(s, 'dnsTests').add({
      'results': [for (final r in out) {'server': r.$1, 'ms': r.$2.ms, 'ok': r.$2.ok, 'detail': r.$2.detail}],
    });
    if (mounted) setState(() => _running = false);
  }

  Future<void> _ipVersions() async {
    setState(() {
      _running = true;
      _ipv = [];
    });
    final v4 = await Probe.tcp('one.one.one.one', 443, type: InternetAddressType.IPv4);
    final v6 = await Probe.tcp('one.one.one.one', 443, type: InternetAddressType.IPv6);
    if (!mounted) return;
    setState(() {
      _running = false;
      _ipv = [('IPv4', v4), ('IPv6', v6)];
    });
  }

  Future<void> _quickTest(bool down) async {
    final s = AppScope.read(context);
    if (Extras.offline(s)) {
      snack(context, L('وضع عدم الاتصال بالخدمات الخارجية شغال من مركز الخصوصية.', 'Offline mode is on in the Privacy center.'), error: true);
      return;
    }
    final mb = down ? 10 : 5;
    final ok = await confirmDialog(context, down ? L('تحميل بس', 'Download only') : L('رفع بس', 'Upload only'),
        L('هيستهلك حوالي $mb ميجا من الباقة. تكمل؟', 'Uses about $mb MB of data. Continue?'));
    if (ok != true) return;
    setState(() {
      _running = true;
      _quick = null;
    });
    final w = Stopwatch()..start();
    try {
      final bytes = mb * 1000 * 1000;
      if (down) {
        final per = bytes ~/ _parallel;
        final got = await Future.wait([
          for (var i = 0; i < _parallel; i++)
            () async {
              final c = http.Client();
              try {
                final r = await c.send(http.Request('GET', Uri.parse('https://speed.cloudflare.com/__down?bytes=$per'))).timeout(const Duration(seconds: 30));
                var n = 0;
                await for (final chunk in r.stream.timeout(const Duration(seconds: 30))) {
                  n += chunk.length;
                }
                return n;
              } finally {
                c.close();
              }
            }()
        ]);
        w.stop();
        final total = got.fold<int>(0, (a, b) => a + b);
        _quick = L('تحميل: ${(total * 8 / w.elapsedMicroseconds).toStringAsFixed(1)} Mbps بـ $_parallel اتصال',
            'Download: ${(total * 8 / w.elapsedMicroseconds).toStringAsFixed(1)} Mbps with $_parallel connections');
      } else {
        await http.post(Uri.parse('https://speed.cloudflare.com/__up'), body: Uint8List(bytes)).timeout(const Duration(seconds: 40));
        w.stop();
        _quick = L('رفع: ${(bytes * 8 / w.elapsedMicroseconds).toStringAsFixed(1)} Mbps', 'Upload: ${(bytes * 8 / w.elapsedMicroseconds).toStringAsFixed(1)} Mbps');
      }
    } catch (e) {
      await _incomplete(s, down ? 'download-only' : 'upload-only', '$e');
      _quick = L('الاختبار ما كملش: $e', 'The test did not finish: $e');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final base = Extras.baseline(s);
    final incomplete = _rec(s, 'incompleteTests').all;
    final dnsHist = _rec(s, 'dnsTests').all;

    Widget line(String k, ProbeResult r) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Icon(r.ok ? Icons.check_circle_rounded : (r.ran ? Icons.cancel_rounded : Icons.remove_circle_outline_rounded),
                size: 18, color: r.ok ? p.primary : (r.ran ? p.danger : p.muted)),
            const SizedBox(width: 8),
            Expanded(child: Text(k, style: TextStyle(color: p.text))),
            Flexible(
              child: Text(
                r.ok
                    ? '${r.ms?.toStringAsFixed(0)} ms${r.detail.isNotEmpty ? ' • ${r.detail}' : ''}'
                    : (r.ran ? L('فشل: ${r.detail}', 'Failed: ${r.detail}') : L('ما اتعملش: ${r.detail}', 'Not run: ${r.detail}')),
                textAlign: TextAlign.end,
                textDirection: TextDirection.ltr,
                style: TextStyle(fontWeight: FontWeight.w700, color: r.ok ? p.text : p.muted, fontSize: 12.5),
              ),
            ),
          ]),
        );

    Widget runCard(_Run r) {
      final sm = summarize(r.ms);
      final hist = histogram(r.ms);
      final top = hist.fold<int>(0, (a, b) => math.max(a, b.$2));
      return AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(r.name, style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
          const SizedBox(height: 6),
          if (sm.count == 0)
            Text(L('مفيش ردود. الهدف مش بيرد.', 'No replies. The target did not answer.'), style: TextStyle(color: p.danger))
          else ...[
            Text(L('الوسيط ${sm.median.toStringAsFixed(0)} ms • أقل ${sm.min.toStringAsFixed(0)} • أعلى ${sm.max.toStringAsFixed(0)} • P95 ${sm.p95.toStringAsFixed(0)} • ${sm.count} عينة',
                    'Median ${sm.median.toStringAsFixed(0)} ms • min ${sm.min.toStringAsFixed(0)} • max ${sm.max.toStringAsFixed(0)} • P95 ${sm.p95.toStringAsFixed(0)} • ${sm.count} samples'),
                style: TextStyle(color: p.muted, fontSize: 12.5)),
            const SizedBox(height: 8),
            SizedBox(
              height: 60,
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                for (final b in hist)
                  Expanded(
                    child: Tooltip(
                      message: '${b.$1.toStringAsFixed(0)}+ ms: ${b.$2}',
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        height: top == 0 ? 2 : math.max(2.0, 56.0 * b.$2 / top),
                        color: p.primary,
                      ),
                    ),
                  ),
              ]),
            ),
            Row(children: [
              Text('${hist.isEmpty ? 0 : hist.first.$1.toStringAsFixed(0)} ms', style: TextStyle(fontSize: 10, color: p.muted)),
              const Spacer(),
              Text('${hist.isEmpty ? 0 : hist.last.$1.toStringAsFixed(0)}+ ms', style: TextStyle(fontSize: 10, color: p.muted)),
            ]),
          ],
        ]),
      );
    }

    String? verdict() {
      if (_runs.length < 2) return null;
      final g = summarize(_runs[0].ms), n = summarize(_runs[1].ms);
      if (g.count == 0) return L('التطبيق مش واصل للراوتر. اتأكد إنك على نفس الشبكة.', 'The app can\'t reach the router. Check you\'re on its network.');
      if (g.median > 30 || g.spread > 50) {
        return L('الاستجابة للراوتر نفسه عالية أو متذبذبة، فالمشكلة غالباً في الواي فاي عندك (بُعد، حيطان، تداخل). جرّب تقرّب أو تغيّر القناة.',
            'Latency to the router itself is high or unstable, so the problem is likely your Wi-Fi (distance, walls, interference). Move closer or change the channel.');
      }
      if (n.count == 0) return L('الراوتر بيرد بس النت لأ: المشكلة عند الشركة أو الشريحة.', 'The router answers but the internet doesn\'t: provider or SIM problem.');
      if (n.median - g.median > 120) {
        return L('شبكتك المحلية كويسة، والتأخير من بعد الراوتر (الشركة أو الإشارة).', 'Your local network is fine; the delay is after the router (provider or signal).');
      }
      return L('الاتنين كويسين.', 'Both look fine.');
    }

    final v = verdict();
    return SubPage(
      title: L('معمل الاستجابة', 'Latency lab'),
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        PageHeading(L('معمل', 'Latency'), L('بيفصل تأخير شبكتك المحلية عن تأخير النت.', 'Separates your local network delay from internet delay.'), highlight: L('الاستجابة', 'lab')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(L('عدد العينات', 'Samples'), style: TextStyle(color: p.text))),
              DropdownButton<int>(
                value: _count,
                items: [for (final n in [5, 10, 20, 50]) DropdownMenuItem(value: n, child: Text('$n'))],
                onChanged: _running ? null : (x) => setState(() => _count = x ?? 10),
              ),
            ]),
            Row(children: [
              Expanded(child: Text(L('استبعد أول عينات (تسخين)', 'Drop first samples (warm-up)'), style: TextStyle(color: p.text))),
              DropdownButton<int>(
                value: _warmup,
                items: [for (final n in [0, 1, 2, 3]) DropdownMenuItem(value: n, child: Text('$n'))],
                onChanged: _running ? null : (x) => setState(() => _warmup = x ?? 1),
              ),
            ]),
            Row(children: [
              Expanded(child: Text(L('كرّر لمدة', 'Repeat for'), style: TextStyle(color: p.text))),
              DropdownButton<int>(
                value: _repeatMin,
                items: [
                  DropdownMenuItem(value: 0, child: Text(L('مرة واحدة', 'Once'))),
                  DropdownMenuItem(value: 1, child: Text(L('دقيقة', '1 minute'))),
                  DropdownMenuItem(value: 5, child: Text(L('5 دقايق', '5 minutes'))),
                ],
                onChanged: _running ? null : (x) => setState(() => _repeatMin = x ?? 0),
              ),
            ]),
            const SizedBox(height: 8),
            PrimaryButton(
              label: _running && _stage.isNotEmpty ? L('وقّف', 'Stop') : L('ابدأ القياس', 'Start'),
              icon: _running && _stage.isNotEmpty ? Icons.stop_rounded : Icons.play_arrow_rounded,
              onPressed: _running && _stage.isEmpty ? null : (_running ? () => setState(() => _stop = true) : () => _latency()),
            ),
            if (_stage.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_stage, style: TextStyle(color: p.muted))),
          ]),
        ),
        for (final r in _runs) runCard(r),
        if (v != null)
          AppCard(
            color: p.accentSoft,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(v, style: TextStyle(color: p.text, height: 1.5)),
              const SizedBox(height: 6),
              Text(L('حركة النت على الراوتر وقت القياس: ${fmtRate(_traffic)}${_traffic > 2e6 ? ' (في تحميل شغال، ممكن يأثر على النتيجة)' : ''}',
                      'Router traffic during the test: ${fmtRate(_traffic)}${_traffic > 2e6 ? ' (a download was running; it may affect results)' : ''}'),
                  style: TextStyle(color: p.muted, fontSize: 12)),
            ]),
          ),
        SectionTitle(L('قياس مرجعي', 'Reference measurement')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              base.isEmpty
                  ? L('مفيش قياس مرجعي. التطبيق بياخد واحد لوحده قبل أول تغيير في إعدادات الراوتر، أو خده دلوقتي.',
                      'No reference yet. The app takes one before the first router change, or take it now.')
                  : L('اتاخد ${fmtAgo(DateTime.fromMillisecondsSinceEpoch((base['at'] as num).toInt()))}: الراوتر ${(base['gatewayMs'] as num?)?.toStringAsFixed(0)} ms • RSRP ${base['rsrp'] ?? '-'} • ${base['devices']} جهاز',
                      'Taken ${fmtAgo(DateTime.fromMillisecondsSinceEpoch((base['at'] as num).toInt()))}: router ${(base['gatewayMs'] as num?)?.toStringAsFixed(0)} ms • RSRP ${base['rsrp'] ?? '-'} • ${base['devices']} devices'),
              style: TextStyle(color: p.text, height: 1.5),
            ),
            if (base.isNotEmpty && _runs.isNotEmpty && _runs.first.ms.isNotEmpty)
              Text(L('دلوقتي: ${summarize(_runs.first.ms).median.toStringAsFixed(0)} ms', 'Now: ${summarize(_runs.first.ms).median.toStringAsFixed(0)} ms'),
                  style: TextStyle(color: p.primary, fontWeight: FontWeight.w800)),
            TextButton.icon(
              onPressed: _running
                  ? null
                  : () async {
                      await Extras.saveBaseline(s);
                      setState(() {});
                    },
              icon: const Icon(Icons.bookmark_add_outlined),
              label: Text(L('خد قياس مرجعي دلوقتي', 'Take a reference now')),
            ),
          ]),
        ),
        SectionTitle(L('توقيت خدمة معيّنة', 'Timing of one service')),
        AppCard(
          child: Column(children: [
            TextFormField(
              initialValue: _host,
              onChanged: (x) => _host = x,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: L('اسم الموقع', 'Host name'), hintText: 'www.google.com'),
            ),
            const SizedBox(height: 8),
            PrimaryButton(label: L('قيس', 'Measure'), outlined: true, onPressed: _running ? null : _serviceCheck),
            for (final r in _service) line(r.$1, r.$2),
            if (_service.isNotEmpty && !_service.first.$2.ok)
              Text(L('الاسم نفسه ما اتترجمش: المشكلة في DNS مش في الاتصال. جرّب تغيّر DNS.', 'The name itself did not resolve: a DNS problem, not a connection one. Try another DNS.'),
                  style: TextStyle(color: p.warning, fontSize: 12.5)),
            if (_service.length > 1 && _service[0].$2.ok && !_service[1].$2.ok)
              Text(L('الاسم اتترجم بس الاتصال فشل: الموقع واقع أو محجوب.', 'The name resolved but the connection failed: the site is down or blocked.'),
                  style: TextStyle(color: p.warning, fontSize: 12.5)),
          ]),
        ),
        SectionTitle(L('مقارنة خوادم DNS', 'Compare DNS servers')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(L('بيسأل كل خادم مباشرة من غير ما يغيّر إعداداتك.', 'Asks each server directly without changing your settings.'), style: TextStyle(color: p.muted, fontSize: 12.5)),
            const SizedBox(height: 8),
            PrimaryButton(label: L('قارن', 'Compare'), outlined: true, onPressed: _running || !Extras.flag(s, 'dnsCompare') ? null : _dnsCompare),
            for (final r in _dns) line(r.$1, r.$2),
            if (dnsHist.isNotEmpty && _dns.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                    L('آخر مقارنة ${fmtAgo(DateTime.fromMillisecondsSinceEpoch((dnsHist.first['created'] as num).toInt()))}:\n', 'Last comparison ${fmtAgo(DateTime.fromMillisecondsSinceEpoch((dnsHist.first['created'] as num).toInt()))}:\n') +
                        [for (final r in (dnsHist.first['results'] as List? ?? const [])) if (r is Map) '• ${r['server']}: ${r['ok'] == true ? '${(r['ms'] as num?)?.toStringAsFixed(0)} ms' : '✗'}'].join('\n'),
                    style: TextStyle(color: p.muted, fontSize: 12.5, height: 1.5)),
              ),
          ]),
        ),
        SectionTitle('IPv4 / IPv6'),
        AppCard(
          child: Column(children: [
            PrimaryButton(label: L('افحص الاتنين', 'Check both'), outlined: true, onPressed: _running ? null : _ipVersions),
            for (final r in _ipv) line(r.$1, r.$2),
            if (_ipv.length == 2 && _ipv[0].$2.ok && _ipv[1].$2.ok)
              Text(L('الفرق: ${((_ipv[1].$2.ms ?? 0) - (_ipv[0].$2.ms ?? 0)).toStringAsFixed(0)} ms', 'Difference: ${((_ipv[1].$2.ms ?? 0) - (_ipv[0].$2.ms ?? 0)).toStringAsFixed(0)} ms'),
                  style: TextStyle(color: p.muted)),
          ]),
        ),
        SectionTitle(L('تحميل بس أو رفع بس', 'Download only or upload only')),
        AppCard(
          child: Column(children: [
            Row(children: [
              Expanded(child: Text(L('اتصالات متوازية للتحميل', 'Parallel download connections'), style: TextStyle(color: p.text))),
              DropdownButton<int>(
                value: _parallel,
                items: [for (final n in [1, 2, 4]) DropdownMenuItem(value: n, child: Text('$n'))],
                onChanged: _running ? null : (x) => setState(() => _parallel = x ?? 2),
              ),
            ]),
            Row(children: [
              Expanded(child: PrimaryButton(label: L('تحميل', 'Download'), outlined: true, onPressed: _running ? null : () => _quickTest(true))),
              const SizedBox(width: 8),
              Expanded(child: PrimaryButton(label: L('رفع', 'Upload'), outlined: true, onPressed: _running ? null : () => _quickTest(false))),
            ]),
            if (_quick != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_quick!, style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
          ]),
        ),
        if (incomplete.isNotEmpty) ...[
          SectionTitle(L('اختبارات ما كملتش', 'Tests that did not finish'),
              trailing: TextButton(
                  onPressed: () async {
                    await _rec(s, 'incompleteTests').clear();
                    setState(() {});
                  },
                  child: Text(L('امسح', 'Clear')))),
          AppCard(
            child: Column(children: [
              for (final x in incomplete.take(10))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(children: [
                    Expanded(child: Text('${x['what']}', style: TextStyle(color: p.text))),
                    Flexible(child: Text('${x['why']}', textAlign: TextAlign.end, style: TextStyle(color: p.muted, fontSize: 12))),
                  ]),
                ),
              Text(L('دي مش بتتحسب فشل في النتايج.', 'These are not counted as failures.'), style: TextStyle(color: p.muted, fontSize: 11.5)),
            ]),
          ),
        ],
      ]),
    );
  }
}

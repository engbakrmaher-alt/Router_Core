import 'package:flutter/material.dart';

import '../services/speed_test.dart';
import '../ui.dart';
import 'common.dart';
import '../l10n.dart';

class SpeedTestScreen extends StatefulWidget {
  const SpeedTestScreen({super.key});

  @override
  State<SpeedTestScreen> createState() => _SpeedTestScreenState();
}

class _SpeedTestScreenState extends State<SpeedTestScreen> {
  bool _running = false;
  String _stage = '';
  double _progress = 0;
  SpeedResult? _result;
  String? _error;

  Future<void> _run() async {
    final ok = await confirmDialog(context, tr('اختبار السرعة'),
        tr('الاختبار بيستهلك حوالي 30 ميجا من الباقة. تكمل؟'), ok: tr('ابدأ'));
    if (ok != true) return;
    setState(() {
      _running = true;
      _error = null;
      _result = null;
    });
    try {
      final r = await SpeedTest.run((stage, prog) {
        if (mounted) {
          setState(() {
            _stage = stage;
            _progress = prog;
          });
        }
      });
      if (mounted) {
        setState(() => _result = r);
        AppScope.read(context).addEvent('info',
            trf('اختبار سرعة: تحميل {0} / رفع {1} ميجابت، بنج {2}ms', [r.downMbps.toStringAsFixed(1), r.upMbps.toStringAsFixed(1), r.pingMs.toStringAsFixed(0)]));
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final r = _result;
    final stageName = switch (_stage) { 'ping' => tr('بنقيس الاستجابة...'), 'down' => tr('بنقيس التحميل...'), 'up' => tr('بنقيس الرفع...'), _ => '' };
    String verdict(double mbps) => mbps >= 25
        ? tr('ممتاز للفيديو 4K والألعاب')
        : mbps >= 10
            ? tr('كويس للفيديو HD والمكالمات')
            : mbps >= 3
                ? tr('مقبول للتصفح والسوشيال')
                : tr('ضعيف');

    return SubPage(
      title: tr('اختبار السرعة'),
      body: ListView(padding: EdgeInsets.only(bottom: 30), children: [
        PageHeading(tr('سرعة'), tr('بنقيس سرعة النت الحقيقية من الراوتر للإنترنت.'), highlight: tr('النت')),
        AppCard(
          padding: EdgeInsets.all(24),
          child: Column(children: [
            SizedBox(
              width: 200,
              height: 200,
              child: Stack(alignment: Alignment.center, children: [
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: _running ? _progress : (r != null ? 1 : 0),
                    strokeWidth: 12,
                    strokeCap: StrokeCap.round,
                    backgroundColor: p.accentSoft,
                    color: p.accent,
                  ),
                ),
                Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.speed_rounded, size: 34, color: p.primary),
                  Text(r != null ? r.downMbps.toStringAsFixed(1) : (_running ? '...' : '--'),
                      style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: p.text)),
                  Text(tr('Mbps تحميل'), style: TextStyle(color: p.muted)),
                ]),
              ]),
            ),
            SizedBox(height: 12),
            if (_running) Text(stageName, style: TextStyle(color: p.muted)),
            if (r != null) Pill(verdict(r.downMbps), p.success, icon: Icons.check_rounded),
          ]),
        ),
        if (r != null)
          Row(children: [
            Expanded(child: _tile(context, Icons.north_rounded, tr('رفع'), '${r.upMbps.toStringAsFixed(1)} Mbps', EdgeInsetsDirectional.fromSTEB(16, 6, 6, 6))),
            Expanded(child: _tile(context, Icons.timer_outlined, tr('الاستجابة'), '${r.pingMs.toStringAsFixed(0)} ms', EdgeInsetsDirectional.fromSTEB(6, 6, 6, 6))),
            Expanded(child: _tile(context, Icons.data_usage_rounded, tr('استهلك'), '${r.usedMb.toStringAsFixed(0)} MB', EdgeInsetsDirectional.fromSTEB(6, 6, 16, 6))),
          ]),
        if (r != null)
          Row(children: [
            Expanded(child: _tile(context, Icons.av_timer_rounded, L('متوسط التأخير', 'Latency'), '${r.avgLatencyMs.toStringAsFixed(0)} ms', const EdgeInsetsDirectional.fromSTEB(16, 6, 6, 6))),
            Expanded(child: _tile(context, Icons.stacked_line_chart_rounded, 'Jitter', '${r.jitterMs.toStringAsFixed(0)} ms', const EdgeInsetsDirectional.fromSTEB(6, 6, 6, 6))),
            Expanded(child: _tile(context, Icons.signal_cellular_connected_no_internet_4_bar_rounded, L('فقد الحزم', 'Packet loss'), '${r.lossPercent.toStringAsFixed(0)}%', const EdgeInsetsDirectional.fromSTEB(6, 6, 16, 6))),
          ]),
        if (_error != null) ErrorBox(_error!),
        Padding(
          padding: EdgeInsets.all(16),
          child: PrimaryButton(
            label: r == null ? tr('ابدأ الاختبار') : tr('اختبر تاني'),
            icon: Icons.play_arrow_rounded,
            busy: _running,
            onPressed: _run,
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 20),
          child: Text(tr('السيرفر: speed.cloudflare.com. النتيجة بتتأثر بأي جهاز تاني بيحمّل في نفس الوقت.'),
              style: TextStyle(color: p.muted, fontSize: 12, height: 1.6)),
        ),
      ]),
    );
  }

  Widget _tile(BuildContext context, IconData icon, String l, String v, EdgeInsetsGeometry m) {
    final p = context.pal;
    return AppCard(
      margin: m,
      padding: EdgeInsets.all(12),
      child: Column(children: [
        Icon(icon, color: p.primary),
        SizedBox(height: 4),
        Text(v, textDirection: TextDirection.ltr, style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
        Text(l, style: TextStyle(color: p.muted, fontSize: 12)),
      ]),
    );
  }
}

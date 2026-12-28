import 'package:flutter/material.dart';

import '../services/speed_test.dart';
import '../ui.dart';
import 'common.dart';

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
    final ok = await confirmDialog(context, 'اختبار السرعة',
        'الاختبار بيستهلك حوالي 30 ميجا من الباقة. تكمل؟', ok: 'ابدأ');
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
            'اختبار سرعة: تحميل ${r.downMbps.toStringAsFixed(1)} / رفع ${r.upMbps.toStringAsFixed(1)} ميجابت، بنج ${r.pingMs.toStringAsFixed(0)}ms');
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
    final stageName = switch (_stage) { 'ping' => 'بنقيس الاستجابة...', 'down' => 'بنقيس التحميل...', 'up' => 'بنقيس الرفع...', _ => '' };
    String verdict(double mbps) => mbps >= 25
        ? 'ممتاز للفيديو 4K والألعاب'
        : mbps >= 10
            ? 'كويس للفيديو HD والمكالمات'
            : mbps >= 3
                ? 'مقبول للتصفح والسوشيال'
                : 'ضعيف';

    return SubPage(
      title: 'اختبار السرعة',
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        PageHeading('سرعة', 'بنقيس سرعة النت الحقيقية من الراوتر للإنترنت.', highlight: 'النت'),
        AppCard(
          padding: const EdgeInsets.all(24),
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
                  Text('Mbps تحميل', style: TextStyle(color: p.muted)),
                ]),
              ]),
            ),
            const SizedBox(height: 12),
            if (_running) Text(stageName, style: TextStyle(color: p.muted)),
            if (r != null) Pill(verdict(r.downMbps), p.success, icon: Icons.check_rounded),
          ]),
        ),
        if (r != null)
          Row(children: [
            Expanded(child: _tile(context, Icons.north_rounded, 'رفع', '${r.upMbps.toStringAsFixed(1)} Mbps', const EdgeInsetsDirectional.fromSTEB(16, 6, 6, 6))),
            Expanded(child: _tile(context, Icons.timer_outlined, 'الاستجابة', '${r.pingMs.toStringAsFixed(0)} ms', const EdgeInsetsDirectional.fromSTEB(6, 6, 6, 6))),
            Expanded(child: _tile(context, Icons.data_usage_rounded, 'استهلك', '${r.usedMb.toStringAsFixed(0)} MB', const EdgeInsetsDirectional.fromSTEB(6, 6, 16, 6))),
          ]),
        if (_error != null) ErrorBox(_error!),
        Padding(
          padding: const EdgeInsets.all(16),
          child: PrimaryButton(
            label: r == null ? 'ابدأ الاختبار' : 'اختبر تاني',
            icon: Icons.play_arrow_rounded,
            busy: _running,
            onPressed: _run,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text('السيرفر: speed.cloudflare.com. النتيجة بتتأثر بأي جهاز تاني بيحمّل في نفس الوقت.',
              style: TextStyle(color: p.muted, fontSize: 12, height: 1.6)),
        ),
      ]),
    );
  }

  Widget _tile(BuildContext context, IconData icon, String l, String v, EdgeInsetsGeometry m) {
    final p = context.pal;
    return AppCard(
      margin: m,
      padding: const EdgeInsets.all(12),
      child: Column(children: [
        Icon(icon, color: p.primary),
        const SizedBox(height: 4),
        Text(v, textDirection: TextDirection.ltr, style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
        Text(l, style: TextStyle(color: p.muted, fontSize: 12)),
      ]),
    );
  }
}

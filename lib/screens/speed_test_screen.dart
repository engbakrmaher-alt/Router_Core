import 'package:flutter/material.dart';

import '../records.dart';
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
    final s = AppScope.read(context);
    final cfg = s.storage.readObject('speedCfg');
    final size = (cfg['mb'] as num?)?.toInt() ?? 25;
    final url = '${cfg['url'] ?? ''}';
    final mine = s.devices.where(s.isMine).firstOrNull;
    final via = mine == null ? L('مش معروف', 'unknown') : (mine.interface == 'lan' ? L('كابل', 'cable') : L('واي فاي', 'Wi-Fi'));
    final ok = await confirmDialog(context, tr('اختبار السرعة'),
        L('الاختبار هيستهلك حوالي ${size + 5} ميجا من الباقة.\nالجهاز ده متصل بـ $via على ${s.router.modelName}.\nتكمل؟',
            'The test uses about ${size + 5} MB of data.\nThis device is on $via to ${s.router.modelName}.\nContinue?'),
        ok: tr('ابدأ'));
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
      }, downloadUrl: url, sizeMb: size);
      if (mounted) {
        setState(() => _result = r);
        await s.speedTests.add({
          'at': DateTime.now().millisecondsSinceEpoch,
          'down': r.downMbps,
          'up': r.upMbps,
          'ping': r.avgLatencyMs,
          'jitter': r.jitterMs,
          'loss': r.lossPercent,
          'loaded': r.loadedLatencyMs,
          'via': mine?.interface ?? '',
        });
        AppScope.read(context).addEvent('info',
            trf('اختبار سرعة: تحميل {0} / رفع {1} ميجابت، بنج {2}ms', [r.downMbps.toStringAsFixed(1), r.upMbps.toStringAsFixed(1), r.pingMs.toStringAsFixed(0)]));
      }
    } catch (e) {
      // kept apart from real results: an unfinished test is not a failure
      await Records(s.storage, 'incompleteTests', max: 100).add({'what': L('اختبار السرعة', 'Speed test'), 'why': '$e', 'stage': _stage});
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
        if (r != null) _QualityCard(r),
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
        _History(),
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


class _QualityCard extends StatelessWidget {
  final SpeedResult r;
  const _QualityCard(this.r);

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    Widget row(IconData i, String t, int v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Icon(i, color: p.primary, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(t, style: TextStyle(color: p.text))),
            for (var k = 0; k < 3; k++) Icon(k < v ? Icons.star_rounded : Icons.star_outline_rounded, size: 18, color: p.warning),
          ]),
        );
    return AppCard(
      child: Column(children: [
        row(Icons.sports_esports_rounded, L('الألعاب أونلاين', 'Online gaming'), r.gaming),
        row(Icons.video_call_rounded, L('مكالمات الفيديو', 'Video calls'), r.calls),
        row(Icons.live_tv_rounded, L('الفيديو والبث', 'Streaming'), r.streaming),
        const Divider(),
        Row(children: [
          Expanded(child: Text(L('Bufferbloat (التأخير وقت التحميل)', 'Bufferbloat (delay under load)'), style: TextStyle(color: p.text))),
          Pill('${r.bufferbloatGrade}  •  ${r.loadedLatencyMs.toStringAsFixed(0)} ms', r.bufferbloatGrade == 'A' || r.bufferbloatGrade == 'B' ? p.success : p.warning),
        ]),
      ]),
    );
  }
}

class _History extends StatefulWidget {
  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> {
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final all = s.speedTests.all;
    final base = s.storage.readObject('speedCfg')['baseline'] as Map?;
    final c = s.contractedMbps;
    final comp = s.speedCompliance;
    final last = all.isEmpty ? null : all.first;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionTitle(L('الإعدادات والمقارنة', 'Settings & comparison')),
      AppCard(
        child: Column(children: [
          Row(children: [
            Expanded(child: Text(L('السرعة المتعاقد عليها', 'Contracted speed'), style: TextStyle(color: p.text))),
            TextButton(
              onPressed: () async {
                final v = await _ask(context, L('السرعة في العقد (Mbps)', 'Contracted speed (Mbps)'), c > 0 ? '$c' : '');
                if (v != null) {
                  await s.setContractedMbps(double.tryParse(v) ?? 0);
                  setState(() {});
                }
              },
              child: Text(c > 0 ? '$c Mbps' : L('حدد', 'Set')),
            ),
          ]),
          if (comp != null)
            Row(children: [
              Expanded(child: Text(L('الالتزام بالسرعة (80% أو أكتر)', 'Speed compliance (≥ 80%)'), style: TextStyle(color: p.text))),
              Pill('${comp.toStringAsFixed(0)}%', comp >= 80 ? p.success : p.danger),
            ]),
          Row(children: [
            Expanded(child: Text(L('حجم الاختبار', 'Test size'), style: TextStyle(color: p.text))),
            for (final mb in const [10, 25, 50])
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 4),
                child: ChoiceChip(
                  label: Text('$mb MB'),
                  selected: ((s.storage.readObject('speedCfg')['mb'] as num?)?.toInt() ?? 25) == mb,
                  onSelected: (_) async {
                    await s.storage.writeObject('speedCfg', {...s.storage.readObject('speedCfg'), 'mb': mb});
                    setState(() {});
                  },
                ),
              ),
          ]),
          Row(children: [
            Expanded(child: Text(L('سيرفر القياس', 'Test server'), style: TextStyle(color: p.text))),
            TextButton(
              onPressed: () async {
                final v = await _ask(context, L('رابط ملف للتحميل (فاضي = Cloudflare)', 'File URL to download (empty = Cloudflare)'), '${s.storage.readObject('speedCfg')['url'] ?? ''}');
                if (v != null) {
                  await s.storage.writeObject('speedCfg', {...s.storage.readObject('speedCfg'), 'url': v.trim()});
                  setState(() {});
                }
              },
              child: Text('${s.storage.readObject('speedCfg')['url'] ?? ''}'.isEmpty ? 'Cloudflare' : L('مخصص', 'Custom')),
            ),
          ]),
          if (last != null)
            Row(children: [
              Expanded(
                child: Text(
                    base == null
                        ? L('خلّي آخر اختبار خط أساسي للمقارنة بعد أي تغيير', 'Use the last test as a baseline for later comparison')
                        : L('الخط الأساسي: ${(base['down'] as num).toStringAsFixed(1)} Mbps • آخر اختبار ${((last['down'] as num) - (base['down'] as num)).toStringAsFixed(1)}+',
                            'Baseline: ${(base['down'] as num).toStringAsFixed(1)} Mbps • last test ${((last['down'] as num) - (base['down'] as num)).toStringAsFixed(1)}+'),
                    style: TextStyle(color: p.muted, fontSize: 12.5)),
              ),
              TextButton(
                onPressed: () async {
                  await s.storage.writeObject('speedCfg', {...s.storage.readObject('speedCfg'), 'baseline': last});
                  setState(() {});
                },
                child: Text(L('خط أساسي', 'Set baseline')),
              ),
            ]),
        ]),
      ),
      if (all.isNotEmpty) SectionTitle(L('سجل الاختبارات', 'Test history')),
      for (final t in all.take(20))
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(children: [
            Icon(t['via'] == 'lan' ? Icons.cable_rounded : Icons.wifi_rounded, color: p.muted, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text('⬇ ${(t['down'] as num).toStringAsFixed(1)}  ⬆ ${(t['up'] as num).toStringAsFixed(1)}  •  ${(t['ping'] as num? ?? 0).toStringAsFixed(0)} ms',
                  textDirection: TextDirection.ltr, style: TextStyle(color: p.text, fontWeight: FontWeight.w700)),
            ),
            Text(fmtAgo(DateTime.fromMillisecondsSinceEpoch((t['at'] as num).toInt())), style: TextStyle(color: p.muted, fontSize: 12)),
          ]),
        ),
    ]);
  }
}

Future<String?> _ask(BuildContext context, String label, String initial) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      content: TextField(controller: c, autofocus: true, decoration: InputDecoration(labelText: label)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: Text(L('إلغاء', 'Cancel'))),
        FilledButton(onPressed: () => Navigator.pop(d, c.text), child: Text(L('حفظ', 'Save'))),
      ],
    ),
  );
}

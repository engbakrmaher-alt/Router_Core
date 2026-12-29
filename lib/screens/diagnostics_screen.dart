import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../router/zlt_adapter.dart';
import '../ui.dart';
import 'common.dart';
import 'speed_test_screen.dart';
import '../l10n.dart';

/// Shows the last router replies (no passwords, tokens or session ids),
/// so a refused login can be explained and copied into a chat.
class DiagnosticsScreen extends StatefulWidget {
  const DiagnosticsScreen({super.key});

  @override
  State<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends State<DiagnosticsScreen> {
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final lines = ZltAdapter.diagnostics.reversed.toList();
    return SubPage(
      title: tr('سجل التشخيص'),
      actions: [
        IconButton(
          tooltip: tr('نسخ'),
          icon: Icon(Icons.copy_rounded),
          onPressed: lines.isEmpty
              ? null
              : () async {
                  await Clipboard.setData(ClipboardData(text: ZltAdapter.diagnostics.join('\n')));
                  if (context.mounted) snack(context, tr('اتنسخ. ابعته في الشات.'));
                },
        ),
        IconButton(
          tooltip: tr('مسح'),
          icon: Icon(Icons.delete_outline_rounded),
          onPressed: () => setState(ZltAdapter.diagnostics.clear),
        ),
      ],
      body: lines.isEmpty
          ? Center(child: Text(tr('السجل فاضي. جرّب تدخل على الراوتر الأول.'), style: TextStyle(color: p.muted)))
          : ListView(padding: EdgeInsets.only(top: 12, bottom: 24), children: [
              Padding(
                padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Text(tr('آخر ردود الراوتر. مفيهاش باسوردات ولا أكواد سرية، فتقدر تنسخها وتبعتها.'),
                    style: TextStyle(color: p.muted, fontSize: 12.5)),
              ),
              for (final l in lines)
                AppCard(
                  padding: EdgeInsets.all(12),
                  margin: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: Text(l,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(fontFamily: 'monospace', fontSize: 12, color: p.text)),
                ),
            ]),
    );
  }
}

class _Check {
  final String title;
  final bool? ok;
  final String detail;
  _Check(this.title, this.ok, this.detail);
}

/// Step-by-step checks with a plain-language verdict and fix.
class TroubleshootScreen extends StatefulWidget {
  const TroubleshootScreen({super.key});

  @override
  State<TroubleshootScreen> createState() => _TroubleshootScreenState();
}

class _TroubleshootScreenState extends State<TroubleshootScreen> {
  List<_Check> _checks = [];
  bool _running = false;

  Future<void> _run() async {
    final s = AppScope.read(context);
    setState(() {
      _running = true;
      _checks = [];
    });
    void add(_Check c) {
      if (mounted) setState(() => _checks = [..._checks, c]);
    }

    // 1. Router reachable
    final sw = Stopwatch()..start();
    try {
      await s.guarded(s.router.status);
      add(_Check(tr('الوصول للراوتر'), true, trf('الراوتر بيرد في {0} ms', [sw.elapsedMilliseconds])));
    } catch (e) {
      add(_Check(tr('الوصول للراوتر'), false, trf('مش واصل: {0}\nاتأكد إنك متصل بنفس الواي فاي.', [e])));
      setState(() => _running = false);
      return;
    }

    // 2. SIM / network
    final st = s.status;
    add(_Check(tr('الشريحة والشبكة'), st?.simReady,
        st == null ? tr('مش معروف') : (st.simReady ? '${st.networkType} • ${st.operatorName}' : tr('مفيش شريحة أو مفيش شبكة. شيل الشريحة وركّبها تاني.'))));

    // 3. Signal quality
    try {
      final sig = await s.guarded(s.router.signal);
      final rsrp = sig.rsrp;
      final sinr = sig.sinr;
      bool? good;
      String tip = '';
      if (rsrp != null) {
        good = rsrp > -105 && (sinr == null || sinr > 0);
        tip = good
            ? tr('الإشارة كويسة')
            : tr('الإشارة ضعيفة. حط الراوتر جنب شباك أو في مكان عالي بعيد عن الحيطان.');
      }
      add(_Check(tr('قوة الإشارة'), good,
          'RSRP ${rsrp ?? '-'} dBm • SINR ${sinr ?? '-'} dB • RSRQ ${sig.rsrq ?? '-'}${sig.band.isNotEmpty ? ' • Band ${sig.band}' : ''}\n$tip'));
    } catch (_) {
      add(_Check(tr('قوة الإشارة'), null, tr('الراوتر مرجعش بيانات الإشارة')));
    }

    // 4. Internet (DNS + HTTPS)
    try {
      final r = await InternetAddress.lookup('google.com').timeout(Duration(seconds: 6));
      add(_Check(tr('الإنترنت (DNS)'), r.isNotEmpty, r.isNotEmpty ? tr('أسماء المواقع شغالة') : tr('مفيش رد')));
    } catch (_) {
      add(_Check(tr('الإنترنت (DNS)'), false, tr('مش قادر يفتح أسماء المواقع. جرّب ريستارت للراوتر، ولو استمر اتصل بخدمة العملاء أو اشحن الباقة.')));
    }

    // 5. Load on the network
    final n = s.online.length;
    add(_Check(tr('الحمل على الشبكة'), n <= 12,
        trf('{0} جهاز شغال دلوقتي{1}', [n, n > 12 ? tr('. كتر الأجهزة بيبطّأ النت، وقّف اللي مش محتاجه.') : ''])));

    // 6. Stability: outages in the last week
    final down = s.history.downtime(days: 7);
    final count = s.history.outages.where((o) => o.start > DateTime.now().subtract(const Duration(days: 7)).millisecondsSinceEpoch).length;
    add(_Check(L('استقرار النت (7 أيام)', 'Stability (7 days)'), count <= 3,
        L('النت فصل $count مرة، إجمالي ${down.inMinutes} دقيقة${count > 3 ? '. لو بيتكرر: ريستارت يومي، وغيّر مكان الراوتر، أو كلّم الشركة.' : ''}',
            'Internet dropped $count times, ${down.inMinutes} min in total${count > 3 ? '. If it keeps happening: daily restart, move the router, or call your provider.' : ''}')));

    // 7. Router load
    final sys = s.system;
    if (sys?.cpuPercent != null) {
      add(_Check(L('حمل الراوتر', 'Router load'), sys!.cpuPercent! < 85,
          L('المعالج ${sys.cpuPercent!.toStringAsFixed(0)}%${sys.memUsedPercent != null ? '، الذاكرة ${sys.memUsedPercent!.toStringAsFixed(0)}%' : ''}',
              'CPU ${sys.cpuPercent!.toStringAsFixed(0)}%${sys.memUsedPercent != null ? ', memory ${sys.memUsedPercent!.toStringAsFixed(0)}%' : ''}')));
    }

    if (mounted) setState(() => _running = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SubPage(
      title: tr('تشخيص الأعطال'),
      body: ListView(padding: EdgeInsets.only(bottom: 30), children: [
        PageHeading(tr('تشخيص'), tr('بنفحص الراوتر والشريحة والإشارة والنت خطوة بخطوة ونقولك تعمل إيه.'), highlight: tr('الأعطال')),
        for (final c in _checks)
          AppCard(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(
                c.ok == null ? Icons.help_outline_rounded : (c.ok! ? Icons.check_circle_rounded : Icons.error_rounded),
                color: c.ok == null ? p.muted : (c.ok! ? p.success : p.danger),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c.title, style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                  SizedBox(height: 2),
                  Text(c.detail, style: TextStyle(color: p.muted, fontSize: 12.5, height: 1.5)),
                ]),
              ),
            ]),
          ),
        if (_running) Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
        Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: PrimaryButton(
            label: _checks.isEmpty ? tr('ابدأ الفحص') : tr('افحص تاني'),
            icon: Icons.healing_rounded,
            busy: _running,
            onPressed: _run,
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(children: [
            Expanded(
              child: PrimaryButton(
                outlined: true,
                label: tr('اختبار السرعة'),
                icon: Icons.speed_rounded,
                onPressed: () {
                  final s = AppScope.read(context);
                  Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => AppScope(state: s, child: SpeedTestScreen())));
                },
              ),
            ),
            SizedBox(width: 10),
            Expanded(
              child: PrimaryButton(
                outlined: true,
                label: tr('سجل الراوتر'),
                icon: Icons.bug_report_outlined,
                onPressed: () =>
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => DiagnosticsScreen())),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

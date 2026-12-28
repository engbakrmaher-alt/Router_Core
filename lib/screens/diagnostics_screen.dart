import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../router/zlt_adapter.dart';
import '../ui.dart';
import 'common.dart';
import 'speed_test_screen.dart';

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
      title: 'سجل التشخيص',
      actions: [
        IconButton(
          tooltip: 'نسخ',
          icon: const Icon(Icons.copy_rounded),
          onPressed: lines.isEmpty
              ? null
              : () async {
                  await Clipboard.setData(ClipboardData(text: ZltAdapter.diagnostics.join('\n')));
                  if (context.mounted) snack(context, 'اتنسخ. ابعته في الشات.');
                },
        ),
        IconButton(
          tooltip: 'مسح',
          icon: const Icon(Icons.delete_outline_rounded),
          onPressed: () => setState(ZltAdapter.diagnostics.clear),
        ),
      ],
      body: lines.isEmpty
          ? Center(child: Text('السجل فاضي. جرّب تدخل على الراوتر الأول.', style: TextStyle(color: p.muted)))
          : ListView(padding: const EdgeInsets.only(top: 12, bottom: 24), children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Text('آخر ردود الراوتر. مفيهاش باسوردات ولا أكواد سرية، فتقدر تنسخها وتبعتها.',
                    style: TextStyle(color: p.muted, fontSize: 12.5)),
              ),
              for (final l in lines)
                AppCard(
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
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
      add(_Check('الوصول للراوتر', true, 'الراوتر بيرد في ${sw.elapsedMilliseconds} ms'));
    } catch (e) {
      add(_Check('الوصول للراوتر', false, 'مش واصل: $e\nاتأكد إنك متصل بنفس الواي فاي.'));
      setState(() => _running = false);
      return;
    }

    // 2. SIM / network
    final st = s.status;
    add(_Check('الشريحة والشبكة', st?.simReady,
        st == null ? 'مش معروف' : (st.simReady ? '${st.networkType} • ${st.operatorName}' : 'مفيش شريحة أو مفيش شبكة. شيل الشريحة وركّبها تاني.')));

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
            ? 'الإشارة كويسة'
            : 'الإشارة ضعيفة. حط الراوتر جنب شباك أو في مكان عالي بعيد عن الحيطان.';
      }
      add(_Check('قوة الإشارة', good,
          'RSRP ${rsrp ?? '-'} dBm • SINR ${sinr ?? '-'} dB • RSRQ ${sig.rsrq ?? '-'}${sig.band.isNotEmpty ? ' • Band ${sig.band}' : ''}\n$tip'));
    } catch (_) {
      add(_Check('قوة الإشارة', null, 'الراوتر مرجعش بيانات الإشارة'));
    }

    // 4. Internet (DNS + HTTPS)
    try {
      final r = await InternetAddress.lookup('google.com').timeout(const Duration(seconds: 6));
      add(_Check('الإنترنت (DNS)', r.isNotEmpty, r.isNotEmpty ? 'أسماء المواقع شغالة' : 'مفيش رد'));
    } catch (_) {
      add(_Check('الإنترنت (DNS)', false, 'مش قادر يفتح أسماء المواقع. جرّب ريستارت للراوتر، ولو استمر اتصل بخدمة العملاء أو اشحن الباقة.'));
    }

    // 5. Load on the network
    final n = s.online.length;
    add(_Check('الحمل على الشبكة', n <= 12,
        '$n جهاز شغال دلوقتي${n > 12 ? '. كتر الأجهزة بيبطّأ النت، وقّف اللي مش محتاجه.' : ''}'));

    if (mounted) setState(() => _running = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SubPage(
      title: 'تشخيص الأعطال',
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        PageHeading('تشخيص', 'بنفحص الراوتر والشريحة والإشارة والنت خطوة بخطوة ونقولك تعمل إيه.', highlight: 'الأعطال'),
        for (final c in _checks)
          AppCard(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(
                c.ok == null ? Icons.help_outline_rounded : (c.ok! ? Icons.check_circle_rounded : Icons.error_rounded),
                color: c.ok == null ? p.muted : (c.ok! ? p.success : p.danger),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c.title, style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                  const SizedBox(height: 2),
                  Text(c.detail, style: TextStyle(color: p.muted, fontSize: 12.5, height: 1.5)),
                ]),
              ),
            ]),
          ),
        if (_running) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: PrimaryButton(
            label: _checks.isEmpty ? 'ابدأ الفحص' : 'افحص تاني',
            icon: Icons.healing_rounded,
            busy: _running,
            onPressed: _run,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(children: [
            Expanded(
              child: PrimaryButton(
                outlined: true,
                label: 'اختبار السرعة',
                icon: Icons.speed_rounded,
                onPressed: () {
                  final s = AppScope.read(context);
                  Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => AppScope(state: s, child: const SpeedTestScreen())));
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: PrimaryButton(
                outlined: true,
                label: 'سجل الراوتر',
                icon: Icons.bug_report_outlined,
                onPressed: () =>
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DiagnosticsScreen())),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

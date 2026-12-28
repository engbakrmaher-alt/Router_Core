import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../router/router_adapter.dart';
import '../state.dart';
import '../ui.dart';
import 'common.dart';
import 'diagnostics_screen.dart';
import 'report_screen.dart';
import 'sites_screen.dart';
import 'settings_screen.dart';
import 'shell.dart';
import 'sms_screen.dart';
import 'speed_test_screen.dart';
import 'usage_screen.dart';
import 'ussd_screen.dart';
import 'wifi_screen.dart';

class DashboardScreen extends StatelessWidget {
  final void Function(int tab) onOpenTab;
  const DashboardScreen({super.key, required this.onOpenTab});

  void _push(BuildContext context, Widget page) {
    final s = AppScope.read(context);
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => AppScope(state: s, child: page)));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return TabPage(
      title: 'Router Core',
      onRefresh: () => s.refresh(),
      actions: [
        const EventsButton(),
        IconButton(
          tooltip: 'الإعدادات',
          icon: const Icon(Icons.settings_outlined),
          onPressed: () => _push(context, const SettingsScreen()),
        ),
      ],
      children: [
        if (s.loading)
          const Padding(padding: EdgeInsets.all(60), child: Center(child: CircularProgressIndicator()))
        else ...[
          const SizedBox(height: 8),
          _HealthCard(state: s),
          if (s.error != null) ErrorBox(s.error!, onRetry: s.refresh),
          _SpeedCard(state: s),
          Row(children: [
            Expanded(
              child: _MiniStat(
                icon: Icons.devices_rounded,
                value: '${s.online.length}',
                label: 'جهاز متصل',
                onTap: () => onOpenTab(1),
                margin: const EdgeInsetsDirectional.fromSTEB(16, 6, 6, 6),
              ),
            ),
            Expanded(
              child: _MiniStat(
                icon: Icons.data_usage_rounded,
                value: fmtBytes(s.usedBytes),
                label: 'استهلاك الباقة',
                onTap: () => _push(context, const UsageScreen()),
                margin: const EdgeInsetsDirectional.fromSTEB(6, 6, 16, 6),
              ),
            ),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: PrimaryButton(
              label: 'إدارة الشبكة',
              icon: Icons.tune_rounded,
              onPressed: () => onOpenTab(1),
            ),
          ),
          const SectionTitle('الأدوات'),
          _ToolsGrid(items: [
            _Tool(Icons.data_usage_rounded, 'استهلاك الباقة', () => _push(context, const UsageScreen())),
            _Tool(Icons.wifi_rounded, 'إعدادات الواي فاي', () => _push(context, WifiScreen(guard: s))),
            _Tool(Icons.speed_rounded, 'اختبار السرعة', () => _push(context, const SpeedTestScreen())),
            _Tool(Icons.healing_rounded, 'تشخيص الأعطال', () => _push(context, const TroubleshootScreen())),
            _Tool(Icons.dialpad_rounded, 'الرصيد والباقات', () => _push(context, UssdScreen(guard: s))),
            _Tool(Icons.sms_outlined, 'رسائل الشريحة', () => _push(context, SmsScreen(guard: s))),
            _Tool(Icons.restart_alt_rounded, 'ريستارت الراوتر', () => _reboot(context, s)),
            _Tool(Icons.public_off_rounded, 'حجب المواقع', () => _push(context, const SitesScreen())),
            _Tool(Icons.insights_rounded, 'التقرير الأسبوعي', () => _push(context, const ReportScreen())),
            _Tool(Icons.settings_outlined, 'الإعدادات', () => _push(context, const SettingsScreen())),
          ]),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Future<void> _reboot(BuildContext context, AppState s) async {
    final ok = await confirmDialog(context, 'ريستارت الراوتر؟',
        'النت هيفصل عن كل الأجهزة حوالي دقيقتين لحد ما الراوتر يشتغل تاني.',
        ok: 'ريستارت', danger: true);
    if (ok != true || !context.mounted) return;
    try {
      await s.guarded(s.router.reboot);
      s.addEvent('info', 'تم عمل ريستارت للراوتر');
      if (context.mounted) snack(context, 'الراوتر بيعمل ريستارت. استنى دقيقتين.');
    } on RouterException catch (e) {
      if (context.mounted) snack(context, e.message, error: true);
    }
  }
}

class _HealthCard extends StatelessWidget {
  final AppState state;
  const _HealthCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = state;
    final score = s.healthScore;
    final ok = score >= 70;
    final mid = score >= 40;
    final color = ok ? p.success : (mid ? p.warning : p.danger);
    final title = s.error != null
        ? 'مش واصل للراوتر'
        : ok
            ? 'شبكتك سليمة'
            : (mid ? 'شبكتك محتاجة نظرة' : 'في مشكلة في الشبكة');
    final st = s.status;
    final sub = [
      if (st != null && st.networkType.isNotEmpty) st.networkType,
      if (st != null && st.operatorName.isNotEmpty) st.operatorName,
      s.router.modelName,
    ].join('  •  ');
    return AppCard(
      padding: const EdgeInsets.fromLTRB(18, 18, 8, 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Pill(ok ? 'سليمة' : (mid ? 'تنبيه' : 'مشكلة'), color, dot: true),
            const SizedBox(height: 10),
            Text(title, style: TextStyle(fontFamily: 'Amiri', fontSize: 27, height: 1.3, color: p.text)),
            const SizedBox(height: 4),
            Text(sub, style: TextStyle(color: p.muted, fontSize: 12.5)),
            const SizedBox(height: 12),
            Row(children: [
              SignalBars(st?.signalLevel ?? s.signal?.level ?? 0),
              const SizedBox(width: 8),
              Text('الإشارة', style: TextStyle(color: p.muted, fontSize: 12)),
              const SizedBox(width: 14),
              if (s.unknownCount > 0) Pill('${s.unknownCount} جهاز جديد', p.warning, icon: Icons.fiber_new_rounded),
            ]),
          ]),
        ),
        SizedBox(
          width: 120,
          child: Stack(alignment: Alignment.center, children: [
            Image.asset('assets/images/hero_router.png', width: 120),
            Positioned(
              top: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: p.border)),
                child: Text('$score%', style: TextStyle(fontWeight: FontWeight.w800, color: color)),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _SpeedCard extends StatelessWidget {
  final AppState state;
  const _SpeedCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = state;
    Widget col(IconData icon, String label, double v, Color c) => Expanded(
          child: Row(children: [
            IconTile(icon, color: c, size: 40),
            const SizedBox(width: 10),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: TextStyle(color: p.muted, fontSize: 12)),
              Text(fmtRate(v),
                  textDirection: TextDirection.ltr,
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: p.text)),
            ]),
          ]),
        );
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('السرعة دلوقتي', style: TextStyle(fontWeight: FontWeight.w800, color: p.text, fontSize: 15)),
          const Spacer(),
          Pill('مباشر', p.accent, dot: true),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          col(Icons.south_rounded, 'تحميل', s.speed.down, p.primary),
          col(Icons.north_rounded, 'رفع', s.speed.up, p.warning),
        ]),
        const SizedBox(height: 12),
        SizedBox(
          height: 54,
          width: double.infinity,
          child: CustomPaint(painter: SparkPainter(s.speedHistory, p.accent, p.warning)),
        ),
      ]),
    );
  }
}

class SparkPainter extends CustomPainter {
  final List<SpeedSample> data;
  final Color down;
  final Color up;
  SparkPainter(this.data, this.down, this.up);

  @override
  void paint(Canvas canvas, Size size) {
    if (data.length < 2) {
      final pnt = Paint()
        ..color = down.withValues(alpha: 0.3)
        ..strokeWidth = 2;
      canvas.drawLine(Offset(0, size.height - 2), Offset(size.width, size.height - 2), pnt);
      return;
    }
    final maxV = data.fold<double>(1, (m, e) => math.max(m, math.max(e.down, e.up)));
    void line(double Function(SpeedSample) f, Color c, bool fill) {
      final path = Path();
      for (var i = 0; i < data.length; i++) {
        final x = size.width * i / (data.length - 1);
        final y = size.height - (f(data[i]) / maxV) * (size.height - 4) - 2;
        i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      if (fill) {
        final area = Path.from(path)
          ..lineTo(size.width, size.height)
          ..lineTo(0, size.height)
          ..close();
        canvas.drawPath(
            area,
            Paint()
              ..shader = LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [c.withValues(alpha: 0.35), c.withValues(alpha: 0)],
              ).createShader(Offset.zero & size));
      }
      canvas.drawPath(
          path,
          Paint()
            ..color = c
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round);
    }

    line((e) => e.down, down, true);
    line((e) => e.up, up, false);
  }

  @override
  bool shouldRepaint(covariant SparkPainter old) => true;
}

class _MiniStat extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  final VoidCallback onTap;
  final EdgeInsetsGeometry margin;
  const _MiniStat({required this.icon, required this.value, required this.label, required this.onTap, required this.margin});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AppCard(
      margin: margin,
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        IconTile(icon, size: 40),
        const SizedBox(height: 10),
        Text(value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: p.text)),
        Text(label, style: TextStyle(color: p.muted, fontSize: 12.5)),
      ]),
    );
  }
}

class _Tool {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  _Tool(this.icon, this.label, this.onTap);
}

class _ToolsGrid extends StatelessWidget {
  final List<_Tool> items;
  const _ToolsGrid({required this.items});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth > 700 ? 8 : 4;
        final w = (c.maxWidth - 8 * (cols - 1)) / cols;
        return Wrap(spacing: 8, runSpacing: 8, children: [
          for (final t in items)
            SizedBox(
              width: w,
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: t.onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(children: [
                    Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        color: p.card,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: p.border),
                      ),
                      child: Icon(t.icon, color: p.primary),
                    ),
                    const SizedBox(height: 6),
                    Text(t.label,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        style: TextStyle(fontSize: 11.5, height: 1.3, color: p.text, fontWeight: FontWeight.w600)),
                  ]),
                ),
              ),
            ),
        ]);
      }),
    );
  }
}

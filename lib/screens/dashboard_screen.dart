import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../router/router_adapter.dart';
import '../state.dart';
import '../l10n.dart';
import '../prefs.dart';
import '../ui.dart';
import 'common.dart';
import 'ribbon.dart';
import 'assistant_screen.dart';
import 'finance_screen.dart';
import 'integrations_screen.dart';
import 'monitor_screen.dart';
import 'tools_hub_screen.dart';
import 'workbench_screen.dart';
import 'diagnostics_screen.dart';
import 'help_screen.dart';
import 'network_screen.dart';
import 'stats_screen.dart';
import 'home_layout_screen.dart';
import 'search_screen.dart';
import 'report_screen.dart';
import 'sites_screen.dart';
import 'settings_screen.dart';
import 'shell.dart';
import 'sms_screen.dart';
import 'speed_test_screen.dart';
import 'usage_screen.dart';
import 'ussd_screen.dart';
import 'wifi_screen.dart';
import 'restart_screen.dart';
import '../extras.dart';

class DashboardScreen extends StatelessWidget {
  final void Function(int tab) onOpenTab;
  const DashboardScreen({super.key, required this.onOpenTab});

  void _push(BuildContext context, Widget page) {
    final s = AppScope.read(context);
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => AppScope(state: s, child: page)));
  }

  List<_Tool> _tools(BuildContext context, AppState s) {
    final pro = Prefs.pro.value;
    return [
      _Tool(Icons.auto_awesome_outlined, L('المساعد الذكي', 'Assistant'), () => _push(context, const AssistantScreen())),
      _Tool(Icons.show_chart_rounded, L('الإحصائيات', 'Statistics'), () => _push(context, const StatsScreen())),
      _Tool(Icons.data_usage_rounded, L('استهلاك الباقة', 'Data usage'), () => _push(context, UsageScreen())),
      _Tool(Icons.wifi_rounded, L('إعدادات الواي فاي', 'Wi-Fi settings'), () => _push(context, WifiScreen(guard: s))),
      _Tool(Icons.speed_outlined, L('اختبار السرعة', 'Speed test'), () => _push(context, SpeedTestScreen())),
      _Tool(Icons.handyman_outlined, L('تشخيص الأعطال', 'Troubleshoot'), () => _push(context, TroubleshootScreen())),
      _Tool(Icons.account_balance_wallet_outlined, L('الرصيد والباقات', 'Balance & bundles'), () => _push(context, UssdScreen(guard: s))),
      _Tool(Icons.block_rounded, L('حجب المواقع', 'Block sites'), () => _push(context, SitesScreen())),
      if (pro) _Tool(Icons.sms_outlined, L('رسائل الشريحة', 'SIM messages'), () => _push(context, SmsScreen(guard: s))),
      _Tool(Icons.calendar_month_outlined, L('التقرير الأسبوعي', 'Weekly report'), () => _push(context, ReportScreen())),
      _Tool(Icons.restart_alt_rounded, L('ريستارت تلقائي', 'Auto restart'), () => _push(context, RestartScreen())),
      if (pro) _Tool(Icons.settings_suggest_outlined, L('الشبكة المتقدمة', 'Advanced network'), () => _push(context, const NetworkScreen())),
      _Tool(Icons.construction_rounded, L('أدوات الشبكة', 'Network tools'), () => _push(context, const ToolsHubScreen())),
      _Tool(Icons.payments_outlined, L('الباقة والتكلفة', 'Plan & costs'), () => _push(context, const FinanceScreen())),
      _Tool(Icons.desktop_windows_outlined, L('شاشة المراقبة', 'Monitor'), () => _push(context, const MonitorScreen())),
      if (pro) _Tool(Icons.list_alt_rounded, L('المعدات والأعطال', 'Equipment & tickets'), () => _push(context, const WorkbenchScreen())),
      if (pro) _Tool(Icons.link_rounded, L('الربط والتكامل', 'Integrations'), () => _push(context, const IntegrationsScreen())),
      _Tool(Icons.help_outline_rounded, L('المساعدة', 'Help'), () => _push(context, const HelpScreen())),
      _Tool(Icons.settings_outlined, L('الإعدادات', 'Settings'), () => _push(context, SettingsScreen())),
    ];
  }

  Widget _tools2(BuildContext context, AppState s, {required bool tools, required bool manage, EdgeInsetsGeometry margin = const EdgeInsets.symmetric(horizontal: 12, vertical: 6)}) {
    final button = PrimaryButton(label: L('إدارة الشبكة', 'Manage network'), onPressed: () => onOpenTab(1));
    if (!tools) return Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 4), child: button);
    return RibbonCard(
      margin: margin,
      icon: Icons.construction_rounded,
      title: L('الأدوات', 'Tools'),
      child: Column(children: [
        RibbonTileGrid(tiles: [
          for (final (i, t) in _tools(context, s).indexed) RibbonTile(icon: t.icon, label: t.label, tint: i, onTap: t.onTap),
        ]),
        if (manage) ...[const SizedBox(height: 12), SizedBox(width: double.infinity, child: button)],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final hidden = Prefs.homeHidden;
    bool on(String id) => !hidden.contains(id);
    return TabPage(
      icon: Icons.home_outlined,
      title: L('الرئيسية', 'Home'),
      onRefresh: () => s.refresh(),
      children: [
        if (s.loading)
          Padding(padding: EdgeInsets.all(60), child: Center(child: CircularProgressIndicator()))
        else ...[
          if (s.error != null) ErrorBox(s.error!, onRetry: s.refresh),
          if ('${Extras.site(s)['note'] ?? ''}'.trim().isNotEmpty)
            AppCard(
              color: context.pal.accentSoft,
              child: Row(children: [
                Icon(Icons.campaign_rounded, color: context.pal.primary),
                const SizedBox(width: 10),
                Expanded(child: Text('${Extras.site(s)['note']}', style: TextStyle(color: context.pal.text, height: 1.45))),
              ]),
            ),
          LayoutBuilder(builder: (context, c) {
            if (c.maxWidth < 860) {
              return Column(children: [
                for (final id in Prefs.homeOrder)
                  if (on(id))
                    switch (id) {
                      'health' => _HealthCard(state: s),
                      'internet' => _InternetCard(state: s),
                      'speed' => _SpeedCard(state: s),
                      'stats' => _StatsGrid(state: s, onOpenTab: onOpenTab),
                      'plan' => _PlanCard(state: s, onTap: () => _push(context, UsageScreen())),
                      'system' => _SystemCard(state: s),
                      'tools' => _tools2(context, s, tools: true, manage: on('manage')),
                      'manage' => on('tools') ? const SizedBox.shrink() : _tools2(context, s, tools: false, manage: true),
                      _ => const SizedBox.shrink(),
                    },
              ]);
            }
            // computer: two columns like the design
            const half = EdgeInsets.symmetric(horizontal: 6, vertical: 6);
            Widget pair(Widget? a, Widget? b) {
              if (a == null && b == null) return const SizedBox.shrink();
              if (a == null || b == null) return a ?? b!;
              return IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: a), Expanded(child: b)]),
              );
            }

            final right = on('health') || on('internet')
                ? Column(children: [
                    if (on('health')) _HealthCard(state: s, margin: half),
                    if (on('internet')) Expanded(child: _InternetCard(state: s, margin: half)),
                  ])
                : null;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(children: [
                pair(right, on('speed') ? _SpeedCard(state: s, margin: half) : null),
                if (on('stats')) _StatsGrid(state: s, onOpenTab: onOpenTab),
                pair(on('plan') ? _PlanCard(state: s, margin: half, onTap: () => _push(context, UsageScreen())) : null, on('system') ? _SystemCard(state: s, margin: half) : null),
                if (on('tools')) _tools2(context, s, tools: true, manage: on('manage'), margin: half)
                else if (on('manage')) _tools2(context, s, tools: false, manage: true),
              ]),
            );
          }),
          Center(
            child: TextButton.icon(
              onPressed: () => _push(context, HomeLayoutScreen()),
              icon: Icon(Icons.dashboard_customize_outlined, size: 18),
              label: Text(L('تخصيص الرئيسية', 'Customize home')),
            ),
          ),
        ],
      ],
    );
  }
}

const _cardMargin = EdgeInsets.symmetric(horizontal: 12, vertical: 6);

class _HealthCard extends StatelessWidget {
  final AppState state;
  final EdgeInsetsGeometry margin;
  const _HealthCard({required this.state, this.margin = _cardMargin});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = state;
    final score = s.healthScore;
    final ok = score >= 70;
    final mid = score >= 40;
    final color = ok ? p.success : (mid ? p.warning : p.danger);
    final title = s.error != null
        ? tr('مش واصل للراوتر')
        : ok
            ? tr('شبكتك سليمة')
            : (mid ? tr('شبكتك محتاجة نظرة') : tr('في مشكلة في الشبكة'));
    final st = s.status;
    final sub = [
      s.router.modelName,
      if (st != null && st.networkType.isNotEmpty) st.networkType,
      if (st != null && st.operatorName.isNotEmpty) st.operatorName,
    ].join(' · ');
    final level = st?.signalLevel ?? s.signal?.level ?? 0;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final stale = s.lastSuccess != null && DateTime.now().difference(s.lastSuccess!).inSeconds > 60;
    return AppCard(
      margin: margin,
      padding: const EdgeInsets.all(16),
      child: Builder(builder: (context) {
        final art = MediaQuery.sizeOf(context).width > 700 ? 180.0 : 130.0;
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 14, 16, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(
              begin: AlignmentDirectional.centerStart,
              end: AlignmentDirectional.centerEnd,
              colors: dark ? [p.accentSoft, p.card] : const [Color(0xFFFFF3E9), Color(0xFFF7E5F5)],
            ),
          ),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                  const SizedBox(width: 6),
                  Text(ok ? tr('سليمة') : (mid ? tr('تنبيه') : tr('مشكلة')), style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 12.5)),
                ]),
                const SizedBox(height: 6),
                Text(title, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 25, height: 1.3, color: p.text)),
                const SizedBox(height: 6),
                Text(sub, style: TextStyle(color: p.muted, fontSize: 11.5)),
                const SizedBox(height: 10),
                Text(L('الإشارة ${level * 20}%', 'Signal ${level * 20}%'), style: TextStyle(color: p.primary, fontWeight: FontWeight.w800, fontSize: 13)),
                if (stale)
                  Text(L('البيانات قديمة: آخر تحديث ${fmtAgo(s.lastSuccess!)}', 'Stale data: last update ${fmtAgo(s.lastSuccess!)}'),
                      style: TextStyle(color: p.warning, fontSize: 11.5)),
                if (s.unknownCount > 0) ...[
                  const SizedBox(height: 6),
                  Pill(trf('{0} جهاز جديد', [s.unknownCount]), p.warning, icon: Icons.fiber_new_rounded),
                ],
              ]),
            ),
            RouterArt(width: art, lights: color == p.success ? const Color(0xFF9EE6B0) : color),
          ]),
        );
      }),
    );
  }
}

class _SpeedCard extends StatelessWidget {
  final AppState state;
  final EdgeInsetsGeometry margin;
  const _SpeedCard({required this.state, this.margin = _cardMargin});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = state;
    final n = s.speedHistory.length;
    final step = Prefs.lowData ? 15 : 3;
    final now = DateTime.now();
    String at(int i) {
      final t = now.subtract(Duration(seconds: (n - 1 - i) * step));
      return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';
    }

    return RibbonCard(
      margin: margin,
      icon: Icons.speed_outlined,
      title: tr('السرعة دلوقتي'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: _Box(label: tr('تحميل'), value: fmtRate(s.speed.down), icon: Icons.arrow_downward_rounded)),
          const SizedBox(width: 10),
          Expanded(child: _Box(label: tr('رفع'), value: fmtRate(s.speed.up), icon: Icons.arrow_upward_rounded)),
        ]),
        const SizedBox(height: 18),
        SizedBox(height: 110, child: CustomPaint(painter: SparkPainter(s.speedHistory, p.accent, const Color(0xFFE08A5A), grid: p.border))),
        const SizedBox(height: 6),
        if (n >= 2)
          Directionality(
            textDirection: TextDirection.ltr,
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              for (final i in [0, n ~/ 3, 2 * n ~/ 3, n - 1]) Text(at(i), style: TextStyle(color: p.muted, fontSize: 10)),
            ]),
          ),
      ]),
    );
  }
}

/// Bordered mini box: label and big value, icon tile on the end side.
class _Box extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final VoidCallback? onTap;
  final int tint;
  const _Box({required this.label, required this.value, required this.icon, this.onTap, this.tint = 0});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final (fg, bg) = ribbonTint(context, tint);
    return AppCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 14),
      onTap: onTap,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(digits(value),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: p.text)),
          ]),
        ),
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
          child: Icon(icon, color: fg, size: 18),
        ),
      ]),
    );
  }
}

class SparkPainter extends CustomPainter {
  final List<SpeedSample> data;
  final Color down;
  final Color up;
  final Color? grid;
  SparkPainter(this.data, this.down, this.up, {this.grid});

  @override
  void paint(Canvas canvas, Size size) {
    if (grid != null) {
      final g = Paint()
        ..color = grid!
        ..strokeWidth = 1;
      for (var i = 0; i < 4; i++) {
        final y = size.height * i / 3;
        canvas.drawLine(Offset(0, y), Offset(size.width, y), g);
      }
    }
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
        canvas.drawPath(area, Paint()..color = c.withValues(alpha: 0.16));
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

class _Tool {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  _Tool(this.icon, this.label, this.onTap);
}

String fmtUptime(int secs) {
  final d = secs ~/ 86400, h = (secs % 86400) ~/ 3600, m = (secs % 3600) ~/ 60;
  if (d > 0) return L('$d يوم $h س', '${d}d ${h}h');
  if (h > 0) return L('$h س $m د', '${h}h ${m}m');
  return L('$m دقيقة', '${m}m');
}

class _InternetCard extends StatelessWidget {
  final AppState state;
  final EdgeInsetsGeometry margin;
  const _InternetCard({required this.state, this.margin = _cardMargin});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final ok = state.internetOk;
    final routerOk = state.error == null;
    final color = ok == null ? p.muted : (ok ? p.success : p.danger);
    final title = !routerOk
        ? L('مش واصل للراوتر', 'Router unreachable')
        : ok == null
            ? L('بنفحص النت...', 'Checking internet...')
            : (ok ? L('النت شغال', 'Internet is up') : L('النت مقطوع', 'Internet is down'));
    final st = state.status;
    return AppCard(
      margin: margin,
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Row(children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(11)),
            child: Icon(ok == false ? Icons.public_off_rounded : Icons.language_rounded, color: p.primary, size: 21),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5, color: p.text)),
              const SizedBox(height: 2),
              Text(
                [
                  if (state.internetCheckedAt != null) L('آخر فحص ${fmtClock(state.internetCheckedAt!)}', 'checked ${fmtClock(state.internetCheckedAt!)}'),
                  if (st != null && st.networkType.isNotEmpty) st.networkType,
                ].join(' · '),
                style: TextStyle(color: p.muted, fontSize: 11.5),
              ),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
            child: Text(ok == true ? L('متصل', 'Online') : (ok == false ? L('مقطوع', 'Offline') : '...'), style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 11.5)),
          ),
        ]),
        const SizedBox(height: 12),
        Divider(height: 1, color: p.border),
      ]),
    );
  }
}

class _StatsGrid extends StatelessWidget {
  final AppState state;
  final void Function(int) onOpenTab;
  const _StatsGrid({required this.state, required this.onOpenTab});

  @override
  Widget build(BuildContext context) {
    final s = state;
    final up = s.system?.uptimeSeconds;
    final items = [
      (Icons.devices_outlined, '${s.online.length}', L('أجهزة متصلة', 'Connected'), () => onOpenTab(1)),
      (Icons.block_rounded, '${s.blocked.length}', L('محظور', 'Blocked'), () => onOpenTab(1)),
      (Icons.schedule_rounded, up == null ? '--' : fmtUptime(up), L('مدة التشغيل', 'Uptime'), null),
      (Icons.devices_other_outlined, '${s.unknownCount}', L('أجهزة جديدة', 'New devices'), () => onOpenTab(4)),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth > 700 ? 4 : 2;
        final w = c.maxWidth / cols;
        return Wrap(children: [
          for (final it in items)
            SizedBox(
              width: w,
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: _Box(label: it.$3, value: it.$2, icon: it.$1, onTap: it.$4),
              ),
            ),
        ]);
      }),
    );
  }
}

class _PlanCard extends StatelessWidget {
  final AppState state;
  final VoidCallback onTap;
  final EdgeInsetsGeometry margin;
  const _PlanCard({required this.state, required this.onTap, this.margin = _cardMargin});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = state;
    final q = s.totalQuotaGb;
    final rem = s.remainingBytes;
    final ratio = q > 0 ? (s.usedBytes / (q * 1024 * 1024 * 1024)).clamp(0.0, 1.0) : 0.0;
    final color = ratio > 0.9 ? p.danger : (ratio > 0.75 ? p.warning : p.accent);
    final end = s.periodEnd;
    return RibbonCard(
      margin: margin,
      icon: Icons.data_usage_rounded,
      title: L('الباقة', 'Data plan'),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(11)),
            child: Icon(Icons.data_usage_rounded, color: p.primary, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(L('المستهلك', 'Used'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text, fontSize: 15)),
              Text(
                  rem == null
                      ? L('يوم التجديد ${end.day}/${end.month}', 'Renews ${end.day}/${end.month}')
                      : L('فاضل ${fmtBytes(rem)} • التجديد ${end.day}/${end.month}', '${fmtBytes(rem)} left • renews ${end.day}/${end.month}'),
                  style: TextStyle(color: p.muted, fontSize: 11.5)),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(10)),
            child: Text(fmtBytes(s.usedBytes), textDirection: TextDirection.ltr, style: TextStyle(color: p.primary, fontWeight: FontWeight.w800, fontSize: 11.5)),
          ),
        ]),
        const SizedBox(height: 12),
        Divider(height: 1, color: p.border),
        const SizedBox(height: 12),
        if (q > 0)
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(value: ratio, minHeight: 9, backgroundColor: p.accentSoft, color: color),
          )
        else
          PrimaryButton(label: L('حدد الباقة', 'Set your plan'), outlined: true, onPressed: onTap),
      ]),
    );
  }
}

class _SystemCard extends StatelessWidget {
  final AppState state;
  final EdgeInsetsGeometry margin;
  const _SystemCard({required this.state, this.margin = _cardMargin});

  @override
  Widget build(BuildContext context) {
    final sys = state.system;
    final t = sys?.temperatureC;
    String pct(double? v) => v == null ? L('غير متاح', 'N/A') : '${v.toStringAsFixed(0)}%';
    return RibbonCard(
      margin: margin,
      icon: Icons.memory_rounded,
      title: L('حالة الراوتر', 'Router health'),
      child: Row(children: [
        Expanded(child: _Box(label: L('المعالج', 'CPU'), value: pct(sys?.cpuPercent), icon: Icons.memory_rounded)),
        const SizedBox(width: 10),
        Expanded(child: _Box(label: L('الذاكرة', 'Memory'), value: pct(sys?.memUsedPercent), icon: Icons.storage_rounded)),
        const SizedBox(width: 10),
        Expanded(child: _Box(label: L('الحرارة', 'Temperature'), value: t == null ? L('غير متاحة', 'N/A') : '${t.toStringAsFixed(0)}°C', icon: Icons.thermostat_rounded)),
      ]),
    );
  }
}

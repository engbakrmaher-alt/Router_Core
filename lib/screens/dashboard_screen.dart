import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../router/router_adapter.dart';
import '../state.dart';
import '../l10n.dart';
import '../prefs.dart';
import '../ui.dart';
import 'common.dart';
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
      _Tool(Icons.auto_awesome_rounded, L('المساعد الذكي', 'Assistant'), () => _push(context, const AssistantScreen())),
      _Tool(Icons.bar_chart_rounded, L('الإحصائيات', 'Statistics'), () => _push(context, const StatsScreen())),
      _Tool(Icons.data_usage_rounded, L('استهلاك الباقة', 'Data usage'), () => _push(context, UsageScreen())),
      _Tool(Icons.wifi_rounded, L('إعدادات الواي فاي', 'Wi-Fi settings'), () => _push(context, WifiScreen(guard: s))),
      _Tool(Icons.speed_rounded, L('اختبار السرعة', 'Speed test'), () => _push(context, SpeedTestScreen())),
      _Tool(Icons.healing_rounded, L('تشخيص الأعطال', 'Troubleshoot'), () => _push(context, TroubleshootScreen())),
      _Tool(Icons.dialpad_rounded, L('الرصيد والباقات', 'Balance & bundles'), () => _push(context, UssdScreen(guard: s))),
      _Tool(Icons.public_off_rounded, L('حجب المواقع', 'Block sites'), () => _push(context, SitesScreen())),
      if (pro) _Tool(Icons.sms_outlined, L('رسائل الشريحة', 'SIM messages'), () => _push(context, SmsScreen(guard: s))),
      _Tool(Icons.insights_rounded, L('التقرير الأسبوعي', 'Weekly report'), () => _push(context, ReportScreen())),
      _Tool(Icons.restart_alt_rounded, L('ريستارت الراوتر', 'Restart router'), () => _reboot(context, s)),
      if (pro) _Tool(Icons.settings_ethernet_rounded, L('الشبكة المتقدمة', 'Advanced network'), () => _push(context, const NetworkScreen())),
      _Tool(Icons.handyman_rounded, L('أدوات الشبكة', 'Network tools'), () => _push(context, const ToolsHubScreen())),
      _Tool(Icons.account_balance_wallet_rounded, L('الباقة والتكلفة', 'Plan & costs'), () => _push(context, const FinanceScreen())),
      _Tool(Icons.fullscreen_rounded, L('شاشة المراقبة', 'Monitor'), () => _push(context, const MonitorScreen())),
      if (pro) _Tool(Icons.inventory_rounded, L('المعدات والأعطال', 'Equipment & tickets'), () => _push(context, const WorkbenchScreen())),
      if (pro) _Tool(Icons.hub_rounded, L('الربط', 'Integrations'), () => _push(context, const IntegrationsScreen())),
      _Tool(Icons.help_outline_rounded, L('المساعدة', 'Help'), () => _push(context, const HelpScreen())),
      _Tool(Icons.settings_outlined, L('الإعدادات', 'Settings'), () => _push(context, SettingsScreen())),
    ];
  }

  Widget _section(BuildContext context, AppState s, String id) {
    switch (id) {
      case 'health':
        return _HealthCard(state: s);
      case 'internet':
        return _InternetCard(state: s);
      case 'speed':
        return _SpeedCard(state: s);
      case 'stats':
        return _StatsGrid(state: s, onOpenTab: onOpenTab);
      case 'plan':
        return _PlanCard(state: s, onTap: () => _push(context, UsageScreen()));
      case 'system':
        return _SystemCard(state: s);
      case 'manage':
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: PrimaryButton(label: L('إدارة الشبكة', 'Manage network'), icon: Icons.tune_rounded, onPressed: () => onOpenTab(1)),
        );
      case 'tools':
        return Column(children: [
          SectionTitle(L('الأدوات', 'Tools')),
          _ToolsGrid(items: _tools(context, s)),
        ]);
    }
    return SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final hidden = Prefs.homeHidden;
    return TabPage(
      title: 'Router Core',
      onRefresh: () => s.refresh(),
      actions: [
        SearchButton(),
        EventsButton(),
        IconButton(
          tooltip: L('الإعدادات', 'Settings'),
          icon: Icon(Icons.settings_outlined),
          onPressed: () => _push(context, SettingsScreen()),
        ),
      ],
      children: [
        if (s.loading)
          Padding(padding: EdgeInsets.all(60), child: Center(child: CircularProgressIndicator()))
        else ...[
          SizedBox(height: 8),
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
          for (final id in Prefs.homeOrder)
            if (!hidden.contains(id) && (id != 'system' || Prefs.pro.value)) _section(context, s, id),
          Center(
            child: TextButton.icon(
              onPressed: () => _push(context, HomeLayoutScreen()),
              icon: Icon(Icons.dashboard_customize_outlined, size: 18),
              label: Text(L('تخصيص الرئيسية', 'Customize home')),
            ),
          ),
          SizedBox(height: 10),
        ],
      ],
    );
  }

  Future<void> _reboot(BuildContext context, AppState s) async {
    final ok = await confirmDialog(context, tr('ريستارت الراوتر؟'),
        tr('النت هيفصل عن كل الأجهزة حوالي دقيقتين لحد ما الراوتر يشتغل تاني.'),
        ok: tr('ريستارت'), danger: true);
    if (ok != true || !context.mounted) return;
    try {
      await s.guarded(s.router.reboot);
      s.addEvent('info', tr('تم عمل ريستارت للراوتر'));
      if (context.mounted) snack(context, tr('الراوتر بيعمل ريستارت. استنى دقيقتين.'));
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
        ? tr('مش واصل للراوتر')
        : ok
            ? tr('شبكتك سليمة')
            : (mid ? tr('شبكتك محتاجة نظرة') : tr('في مشكلة في الشبكة'));
    final st = s.status;
    final sub = [
      if (st != null && st.networkType.isNotEmpty) st.networkType,
      if (st != null && st.operatorName.isNotEmpty) st.operatorName,
      s.router.modelName,
    ].join('  •  ');
    return AppCard(
      padding: EdgeInsets.fromLTRB(18, 18, 8, 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Pill(ok ? tr('سليمة') : (mid ? tr('تنبيه') : tr('مشكلة')), color, dot: true),
            SizedBox(height: 10),
            Text(title, style: TextStyle(fontFamily: 'Amiri', fontSize: 27, height: 1.3, color: p.text)),
            SizedBox(height: 4),
            Text(sub, style: TextStyle(color: p.muted, fontSize: 12.5)),
            if (s.lastSuccess != null)
              Text(
                  DateTime.now().difference(s.lastSuccess!).inSeconds > 60
                      ? L('⚠️ البيانات قديمة: آخر تحديث ${fmtAgo(s.lastSuccess!)}', '⚠️ Stale data: last update ${fmtAgo(s.lastSuccess!)}')
                      : L('آخر تحديث ${fmtClock(s.lastSuccess!)}', 'Updated ${fmtClock(s.lastSuccess!)}'),
                  style: TextStyle(color: DateTime.now().difference(s.lastSuccess!).inSeconds > 60 ? p.warning : p.muted, fontSize: 11.5)),
            SizedBox(height: 12),
            Row(children: [
              SignalBars(st?.signalLevel ?? s.signal?.level ?? 0),
              SizedBox(width: 8),
              Text(tr('الإشارة'), style: TextStyle(color: p.muted, fontSize: 12)),
              SizedBox(width: 14),
              if (s.unknownCount > 0) Pill(trf('{0} جهاز جديد', [s.unknownCount]), p.warning, icon: Icons.fiber_new_rounded),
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
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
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
            SizedBox(width: 10),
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
          Text(tr('السرعة دلوقتي'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text, fontSize: 15)),
          Spacer(),
          Pill(tr('مباشر'), p.accent, dot: true),
        ]),
        SizedBox(height: 12),
        Row(children: [
          col(Icons.south_rounded, tr('تحميل'), s.speed.down, p.primary),
          col(Icons.north_rounded, tr('رفع'), s.speed.up, p.warning),
        ]),
        SizedBox(height: 12),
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
        SizedBox(height: 10),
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
      padding: EdgeInsets.symmetric(horizontal: 12),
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
                  padding: EdgeInsets.symmetric(vertical: 8),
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
                    SizedBox(height: 6),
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


String fmtUptime(int secs) {
  final d = secs ~/ 86400, h = (secs % 86400) ~/ 3600, m = (secs % 3600) ~/ 60;
  if (d > 0) return L('$d يوم $h س', '${d}d ${h}h');
  if (h > 0) return L('$h س $m د', '${h}h ${m}m');
  return L('$m دقيقة', '${m}m');
}

class _InternetCard extends StatelessWidget {
  final AppState state;
  const _InternetCard({required this.state});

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
      child: Row(children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(color: color.withValues(alpha: 0.13), shape: BoxShape.circle),
          child: Icon(ok == false ? Icons.public_off_rounded : Icons.public_rounded, color: color),
        ),
        SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5, color: p.text)),
            Text(
              [
                if (st != null && st.networkType.isNotEmpty) st.networkType,
                if (st != null && st.operatorName.isNotEmpty) st.operatorName,
                if (state.internetCheckedAt != null) L('آخر فحص ${fmtClock(state.internetCheckedAt!)}', 'checked ${fmtClock(state.internetCheckedAt!)}'),
              ].join('  •  '),
              style: TextStyle(color: p.muted, fontSize: 12),
            ),
          ]),
        ),
        Pill(ok == true ? L('متصل', 'Online') : (ok == false ? L('مقطوع', 'Offline') : '...'), color, dot: true),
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
      (Icons.devices_rounded, '${s.online.length}', L('جهاز متصل', 'Connected'), () => onOpenTab(1)),
      (Icons.block_rounded, '${s.blocked.length}', L('محظور', 'Blocked'), () => onOpenTab(1)),
      (Icons.timer_outlined, up == null ? '--' : fmtUptime(up), L('مدة تشغيل الراوتر', 'Router uptime'), null),
      (Icons.fiber_new_rounded, '${s.unknownCount}', L('أجهزة جديدة', 'New devices'), () => onOpenTab(4)),
    ];
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 10),
      child: LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth > 700 ? 4 : 2;
        final w = (c.maxWidth - 12 * (cols - 1) - 12) / cols;
        return Wrap(spacing: 0, runSpacing: 0, children: [
          for (final it in items)
            SizedBox(
              width: w + 12,
              child: _MiniStat(icon: it.$1, value: it.$2, label: it.$3, onTap: it.$4 ?? () {}, margin: EdgeInsets.all(6)),
            ),
        ]);
      }),
    );
  }
}

class _PlanCard extends StatelessWidget {
  final AppState state;
  final VoidCallback onTap;
  const _PlanCard({required this.state, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = state;
    final q = s.totalQuotaGb;
    final rem = s.remainingBytes;
    final ratio = q > 0 ? (s.usedBytes / (q * 1024 * 1024 * 1024)).clamp(0.0, 1.0) : 0.0;
    final color = ratio > 0.9 ? p.danger : (ratio > 0.75 ? p.warning : p.accent);
    final end = s.periodEnd;
    return AppCard(
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(L('الباقة', 'Data plan'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text, fontSize: 15)),
          Spacer(),
          Pill(L('التجديد بعد ${s.daysToRenewal} يوم', 'Renews in ${s.daysToRenewal} days'), p.primary, icon: Icons.event_repeat_rounded),
        ]),
        SizedBox(height: 12),
        Row(children: [
          Expanded(child: _kv(context, L('المستهلك', 'Used'), fmtBytes(s.usedBytes))),
          Expanded(child: _kv(context, L('المتبقي', 'Left'), rem == null ? L('حدد الباقة', 'Set plan') : fmtBytes(rem))),
          Expanded(child: _kv(context, L('يوم التجديد', 'Renewal'), '${end.day}/${end.month}')),
        ]),
        if (q > 0) ...[
          SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(value: ratio, minHeight: 9, backgroundColor: p.accentSoft, color: color),
          ),
        ],
      ]),
    );
  }

  Widget _kv(BuildContext context, String k, String v) {
    final p = context.pal;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(k, style: TextStyle(color: p.muted, fontSize: 12)),
      SizedBox(height: 2),
      Text(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, color: p.text, fontSize: 15)),
    ]);
  }
}

class _SystemCard extends StatelessWidget {
  final AppState state;
  const _SystemCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final sys = state.system;
    Widget meter(IconData icon, String label, double? pct, String? text) {
      final v = pct == null ? null : (pct / 100).clamp(0.0, 1.0);
      final c = v == null ? p.muted : (v > 0.85 ? p.danger : (v > 0.65 ? p.warning : p.accent));
      return Expanded(
        child: Column(children: [
          SizedBox(
            width: 64,
            height: 64,
            child: Stack(alignment: Alignment.center, children: [
              SizedBox.expand(
                child: CircularProgressIndicator(value: v ?? 0, strokeWidth: 6, backgroundColor: p.accentSoft, color: c, strokeCap: StrokeCap.round),
              ),
              Icon(icon, color: c, size: 22),
            ]),
          ),
          SizedBox(height: 6),
          Text(text ?? (pct == null ? L('غير متاح', 'N/A') : '${pct.toStringAsFixed(0)}%'),
              style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
          Text(label, style: TextStyle(color: p.muted, fontSize: 12)),
        ]),
      );
    }

    final t = sys?.temperatureC;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(L('حالة الراوتر', 'Router health'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text, fontSize: 15)),
          Spacer(),
          if (sys != null)
            Text('${sys.maker} ${sys.model} • ${sys.firmware}', style: TextStyle(color: p.muted, fontSize: 11.5)),
        ]),
        SizedBox(height: 14),
        Row(children: [
          meter(Icons.memory_rounded, L('المعالج', 'CPU'), sys?.cpuPercent, null),
          meter(Icons.storage_rounded, L('الذاكرة', 'Memory'), sys?.memUsedPercent, null),
          meter(Icons.thermostat_rounded, L('الحرارة', 'Temperature'), t == null ? null : (t / 90 * 100),
              t == null ? L('غير متاحة', 'N/A') : '${t.toStringAsFixed(0)}°C'),
        ]),
      ]),
    );
  }
}

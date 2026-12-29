import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/history.dart';
import '../ui.dart';
import 'common.dart';
import '../l10n.dart';

/// Weekly report: usage per day, busiest hours, most active devices,
/// signal over the last day and what happened on the network.
class ReportScreen extends StatelessWidget {
  const ReportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final h = s.history;
    final now = DateTime.now();
    final days = [for (var i = 6; i >= 0; i--) now.subtract(Duration(days: i))];
    final daily = [for (final d in days) h.daily[History.dayKey(d)] ?? 0.0];
    final weekTotal = daily.fold<double>(0, (a, b) => a + b);
    final weekAgo = now.subtract(Duration(days: 7));
    final weekEvents = s.events.where((e) => e.at.isAfter(weekAgo)).toList();
    final newCount = weekEvents.where((e) => e.kind == 'new').length;
    final blockCount = weekEvents.where((e) => e.kind == 'block' || e.kind == 'schedule').length;
    final online = h.onlineTime(days: 7).entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final hours = h.hourAverages;
    final peak = hours.indexOf(hours.reduce(math.max));
    final dayNames = {for (final e in kDayNames.entries) e.key: e.value};

    return SubPage(
      title: tr('التقرير الأسبوعي'),
      body: ListView(padding: EdgeInsets.only(bottom: 30), children: [
        PageHeading(tr('تقرير'), tr('آخر 7 أيام على الشبكة، من البيانات اللي التطبيق سجّلها وهو شغال.'), highlight: tr('الأسبوع')),
        Row(children: [
          Expanded(child: _stat(context, Icons.data_usage_rounded, fmtBytes(weekTotal), tr('استهلاك الأسبوع'), EdgeInsetsDirectional.fromSTEB(16, 6, 6, 6))),
          Expanded(child: _stat(context, Icons.fiber_new_rounded, '$newCount', tr('جهاز جديد'), EdgeInsetsDirectional.fromSTEB(6, 6, 6, 6))),
          Expanded(child: _stat(context, Icons.block_rounded, '$blockCount', tr('مرة قطع'), EdgeInsetsDirectional.fromSTEB(6, 6, 16, 6))),
        ]),
        SectionTitle(tr('الاستهلاك اليومي')),
        AppCard(
          child: SizedBox(
            height: 150,
            child: _Bars(
              values: daily,
              labels: [for (final d in days) dayNames[d.weekday]!],
              color: p.accent,
              format: fmtBytes,
            ),
          ),
        ),
        SectionTitle(tr('أكتر الأوقات زحمة')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(hours.every((v) => v == 0) ? tr('لسه مفيش بيانات كفاية') : trf('الذروة حوالي الساعة {0}', [fmtMinutes(peak * 60)]),
                style: TextStyle(color: p.muted, fontSize: 12.5)),
            SizedBox(height: 8),
            SizedBox(
              height: 120,
              child: _Bars(
                values: hours,
                labels: [for (var i = 0; i < 24; i++) i % 6 == 0 ? '$i' : ''],
                color: p.primary,
                format: (v) => trf('{0} جهاز', [v.toStringAsFixed(1)]),
              ),
            ),
          ]),
        ),
        SectionTitle(tr('الإشارة آخر 24 ساعة')),
        AppCard(
          child: SizedBox(
            height: 110,
            child: h.signal.length < 2
                ? Center(child: Text(tr('لسه مفيش بيانات كفاية'), style: TextStyle(color: p.muted)))
                : CustomPaint(
                    size: Size.infinite,
                    painter: _LinePainter(
                      [for (final x in h.signal.where((x) => x.at > now.subtract(Duration(hours: 24)).millisecondsSinceEpoch)) x.level.toDouble()],
                      p.primary,
                      p.border,
                    ),
                  ),
          ),
        ),
        SectionTitle(tr('أكتر الأجهزة اتصالاً')),
        if (online.isEmpty) AppCard(child: Text(tr('لسه مفيش بيانات'), style: TextStyle(color: p.muted))),
        for (final e in online.take(8))
          AppCard(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(children: [
              Icon(deviceIcon(s.devices.where((d) => d.mac == e.key).firstOrNull?.hostname ?? '', ''), color: p.primary),
              SizedBox(width: 12),
              Expanded(child: Text(s.nameOf(e.key), style: TextStyle(fontWeight: FontWeight.w700, color: p.text))),
              Text(_dur(e.value), style: TextStyle(color: p.muted)),
            ]),
          ),
        Padding(
          padding: EdgeInsets.all(20),
          child: Text(tr('التقرير بيتسجل بس والتطبيق شغال. نسخة الويندوز لو فضلت مفتوحة بتدّي أدق تقرير.'),
              style: TextStyle(color: p.muted, fontSize: 12, height: 1.6)),
        ),
      ]),
    );
  }

  static String _dur(Duration d) => d.inHours >= 1 ? trf('{0} س {1} د', [d.inHours, d.inMinutes % 60]) : trf('{0} د', [d.inMinutes]);

  Widget _stat(BuildContext context, IconData icon, String v, String l, EdgeInsetsGeometry m) {
    final p = context.pal;
    return AppCard(
      margin: m,
      padding: EdgeInsets.all(12),
      child: Column(children: [
        Icon(icon, color: p.primary),
        SizedBox(height: 4),
        Text(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: p.text)),
        Text(l, style: TextStyle(color: p.muted, fontSize: 11.5)),
      ]),
    );
  }
}

class _Bars extends StatelessWidget {
  final List<double> values;
  final List<String> labels;
  final Color color;
  final String Function(double) format;
  const _Bars({required this.values, required this.labels, required this.color, required this.format});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final maxV = values.fold<double>(0, math.max);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < values.length; i++)
          Expanded(
            child: Tooltip(
              message: format(values[i]),
              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                Flexible(
                  child: FractionallySizedBox(
                    heightFactor: maxV == 0 ? 0.02 : math.max(values[i] / maxV, 0.02),
                    child: Container(
                      margin: EdgeInsets.symmetric(horizontal: 2),
                      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
                    ),
                  ),
                ),
                SizedBox(height: 4),
                Text(labels[i], style: TextStyle(fontSize: 10, color: p.muted)),
              ]),
            ),
          ),
      ]),
    );
  }
}

class _LinePainter extends CustomPainter {
  final List<double> v; // 0..5
  final Color color;
  final Color grid;
  const _LinePainter(this.v, this.color, this.grid);

  @override
  void paint(Canvas canvas, Size size) {
    final g = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 0; i <= 5; i++) {
      final y = size.height - size.height * i / 5;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), g);
    }
    if (v.length < 2) return;
    final path = Path();
    for (var i = 0; i < v.length; i++) {
      final x = size.width * i / (v.length - 1);
      final y = size.height - size.height * (v[i].clamp(0, 5) / 5);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(covariant _LinePainter old) => true;
}

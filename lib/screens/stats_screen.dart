import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n.dart';
import '../services/export.dart';
import '../ui.dart';
import 'common.dart';

/// Usage statistics: live, by hour, day, week, month and year, with
/// comparison, forecast, limits and export.
class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  int _tab = 2;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final h = s.history;
    final now = DateTime.now();
    final tabs = [L('لحظي', 'Live'), L('بالساعة', 'Hourly'), L('يومي', 'Daily'), L('أسبوعي', 'Weekly'), L('شهري', 'Monthly'), L('سنوي', 'Yearly')];

    List<double> values;
    List<String> labels;
    String Function(double) fmt = fmtBytes;
    switch (_tab) {
      case 0:
        values = [for (final x in s.speedHistory) x.down];
        labels = [for (var i = 0; i < values.length; i++) ''];
        fmt = fmtRate;
      case 1:
        values = h.hourlySeries(24);
        labels = [for (var i = 23; i >= 0; i--) (now.subtract(Duration(hours: i)).hour % 6 == 0) ? '${now.subtract(Duration(hours: i)).hour}' : ''];
      case 2:
        values = h.dailySeries(14);
        labels = [for (var i = 13; i >= 0; i--) '${now.subtract(Duration(days: i)).day}'];
      case 3:
        final d = h.dailySeries(56);
        values = [for (var w = 0; w < 8; w++) d.sublist(w * 7, w * 7 + 7).fold<double>(0, (a, b) => a + b)];
        labels = [for (var w = 7; w >= 0; w--) w == 0 ? L('دلوقتي', 'now') : '-$w'];
      case 4:
        values = h.monthlySeries();
        labels = [for (var i = 11; i >= 0; i--) '${DateTime(now.year, now.month - i).month}'];
      default:
        final years = <int, double>{};
        for (final e in h.daily.entries) {
          final y = int.tryParse(e.key.split('-').first) ?? now.year;
          years[y] = (years[y] ?? 0) + e.value;
        }
        final ks = years.keys.toList()..sort();
        values = [for (final k in ks) years[k]!];
        labels = [for (final k in ks) '$k'];
    }
    final total = values.fold<double>(0, (a, b) => a + b);

    // this week vs last week
    final d14 = h.dailySeries(14);
    final thisWeek = d14.sublist(7).fold<double>(0, (a, b) => a + b);
    final lastWeek = d14.sublist(0, 7).fold<double>(0, (a, b) => a + b);
    final change = lastWeek > 0 ? (thisWeek - lastWeek) / lastWeek * 100 : null;
    final dep = s.depletionDate;
    final sug = s.suggestedDaily;

    return SubPage(
      title: L('الإحصائيات', 'Statistics'),
      actions: [
        PopupMenuButton<String>(
          icon: const Icon(Icons.ios_share_rounded),
          tooltip: L('تصدير', 'Export'),
          onSelected: (v) async {
            try {
              final ok = v == 'pdf' ? await Exporter.pdf(s) : await Exporter.csv(s);
              if (ok && context.mounted) snack(context, L('اتحفظ', 'Saved'));
            } catch (e) {
              if (context.mounted) snack(context, '$e', error: true);
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(value: 'pdf', child: Text(L('تقرير PDF', 'PDF report'))),
            PopupMenuItem(value: 'csv', child: Text(L('جدول CSV (يفتح في Excel)', 'CSV table (opens in Excel)'))),
          ],
        ),
      ],
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            for (var i = 0; i < tabs.length; i++)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: ChoiceChip(label: Text(tabs[i]), selected: _tab == i, showCheckmark: false, onSelected: (_) => setState(() => _tab = i)),
              ),
          ]),
        ),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_tab == 0 ? L('سرعة التحميل دلوقتي', 'Download speed now') : L('الإجمالي', 'Total'),
                style: TextStyle(color: p.muted, fontSize: 12.5)),
            Text(_tab == 0 ? fmtRate(s.speed.down) : fmtBytes(total),
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: p.text)),
            const SizedBox(height: 12),
            SizedBox(height: 170, child: values.isEmpty ? Center(child: Text(L('لسه مفيش بيانات', 'No data yet'), style: TextStyle(color: p.muted))) : BarChart(values: values, labels: labels, format: fmt)),
          ]),
        ),
        SectionTitle(L('مقارنة وتوقع', 'Compare & forecast')),
        AppCard(
          child: Column(children: [
            _kv(context, L('الأسبوع ده', 'This week'), fmtBytes(thisWeek)),
            _kv(context, L('الأسبوع اللي فات', 'Last week'), fmtBytes(lastWeek)),
            if (change != null)
              _kv(context, L('الفرق', 'Change'), '${change >= 0 ? '+' : ''}${change.toStringAsFixed(0)}%',
                  color: change > 20 ? p.danger : (change < -20 ? p.success : null)),
            _kv(context, L('متوسط يومي', 'Daily average'), fmtBytes(s.averageDaily)),
            if (sug != null) _kv(context, L('المناسب يومياً لحد التجديد', 'Daily budget until renewal'), fmtBytes(sug)),
            _kv(context, L('الباقة هتخلص تقريباً', 'Plan runs out around'),
                dep == null ? L('حدد الباقة الأول', 'Set your plan first') : (dep.isAfter(s.periodEnd) ? L('مش هتخلص قبل التجديد 👍', 'Lasts until renewal 👍') : '${dep.day}/${dep.month}'),
                color: dep != null && dep.isBefore(s.periodEnd) ? p.danger : null),
            _kv(context, L('النهارده', 'Today'), fmtBytes(s.usedToday)),
          ]),
        ),
        SectionTitle(L('الحدود', 'Limits')),
        AppCard(
          onTap: () async {
            final c = TextEditingController(text: s.dailyLimitGb > 0 ? '${s.dailyLimitGb}' : '');
            final r = await showDialog<String>(
              context: context,
              builder: (d) => AlertDialog(
                title: Text(L('حد يومي', 'Daily limit')),
                content: TextField(
                  controller: c,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: L('بالجيجا (0 = من غير حد)', 'In GB (0 = none)'), suffixText: 'GB'),
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('إلغاء'))),
                  FilledButton(onPressed: () => Navigator.pop(d, c.text), child: Text(tr('حفظ'))),
                ],
              ),
            );
            if (r != null) await s.setDailyLimit(double.tryParse(r.replaceAll(',', '.')) ?? 0);
          },
          child: Column(children: [
            _kv(context, L('الحد اليومي', 'Daily limit'), s.dailyLimitGb > 0 ? '${s.dailyLimitGb} GB' : L('مش محدد', 'Not set')),
            _kv(context, L('الحد الشهري (الباقة)', 'Monthly limit (plan)'), s.storage.quotaGb > 0 ? '${s.storage.quotaGb} GB' : L('مش محدد', 'Not set')),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(L('دوس هنا عشان تغيّر الحد اليومي. هتجيلك رسالة لما تعدّيه.', 'Tap to change the daily limit. You get an alert when you pass it.'),
                  style: TextStyle(color: p.muted, fontSize: 12)),
            ),
          ]),
        ),
        SectionTitle(L('الأجهزة حسب مدة الاتصال', 'Devices by time online')),
        for (final e in (h.onlineTime(days: 7).entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(10))
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(children: [
              Icon(iconFor(s, e.key), color: p.primary),
              const SizedBox(width: 12),
              Expanded(child: Text(s.nameOf(e.key), style: TextStyle(color: p.text, fontWeight: FontWeight.w700))),
              Text(L('${e.value.inHours} س', '${e.value.inHours} h'), style: TextStyle(color: p.muted)),
            ]),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: Text(
            L('الراوتر ده مش بيدي استهلاك كل جهاز بالميجا، فالترتيب هنا بمدة الاتصال. الأرقام بتتسجل والتطبيق شغال.',
                'This router doesn\'t report per-device data, so devices are ranked by time online. Numbers are recorded while the app runs.'),
            style: TextStyle(color: p.muted, fontSize: 12, height: 1.6),
          ),
        ),
      ]),
    );
  }

  Widget _kv(BuildContext context, String k, String v, {Color? color}) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        Expanded(child: Text(k, style: TextStyle(color: p.muted))),
        Text(v, style: TextStyle(fontWeight: FontWeight.w800, color: color ?? p.text)),
      ]),
    );
  }
}

class BarChart extends StatelessWidget {
  final List<double> values;
  final List<String> labels;
  final String Function(double) format;
  const BarChart({super.key, required this.values, required this.labels, required this.format});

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
                      margin: const EdgeInsets.symmetric(horizontal: 1.5),
                      decoration: BoxDecoration(
                        color: i == values.length - 1 ? p.primary : p.accent,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                SizedBox(height: 14, child: Text(i < labels.length ? labels[i] : '', style: TextStyle(fontSize: 10, color: p.muted))),
              ]),
            ),
          ),
      ]),
    );
  }
}

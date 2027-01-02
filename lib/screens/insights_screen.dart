import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../extras.dart';
import '../l10n.dart';
import '../services/history.dart';
import '../services/insights.dart';
import '../services/updater.dart';
import '../state.dart';
import '../ui.dart';
import 'common.dart';

/// Deeper look at the recorded numbers: data quality, spread, heat map,
/// workdays vs weekend, projections, outages and exports by date range.
class InsightsScreen extends StatefulWidget {
  const InsightsScreen({super.key});
  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  int _days = 7;
  int? _picked; // index of the tapped bar
  bool _cumulative = false;

  Set<String> _exceptional(AppState s) => {for (final e in (s.storage.readObject('exceptional')['days'] as List? ?? const [])) '$e'};
  Map<String, dynamic> _notes(AppState s) => s.storage.readObject('chartNotes');

  Future<void> _barMenu(AppState s, String day) async {
    final p = context.pal;
    final ex = _exceptional(s);
    final notes = _notes(s);
    final ctl = TextEditingController(text: '${notes[day] ?? ''}');
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(c).viewInsets.bottom + 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(day, style: TextStyle(fontWeight: FontWeight.w800, color: p.text, fontSize: 16)),
          const SizedBox(height: 10),
          TextField(controller: ctl, decoration: InputDecoration(labelText: L('ملاحظة على اليوم ده (مثلاً: غيّرت مكان الراوتر)', 'Note for this day (e.g. moved the router)'))),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: ex.contains(day),
            title: Text(L('يوم استثنائي', 'Exceptional day')),
            subtitle: Text(L('مش هيدخل في المتوسط والتوقعات (زي تحميل لعبة كبيرة مرة واحدة)', 'Left out of averages and forecasts (like a one-off big download)')),
            onChanged: (v) async {
              final n = {...ex};
              if (v) {
                n.add(day);
              } else {
                n.remove(day);
              }
              await s.storage.writeObject('exceptional', {'days': n.toList()});
              if (c.mounted) Navigator.pop(c);
            },
          ),
          const SizedBox(height: 8),
          PrimaryButton(
            label: L('احفظ الملاحظة', 'Save note'),
            onPressed: () async {
              final n = _notes(s);
              if (ctl.text.trim().isEmpty) {
                n.remove(day);
              } else {
                n[day] = ctl.text.trim();
              }
              await s.storage.writeObject('chartNotes', n);
              if (c.mounted) Navigator.pop(c);
            },
          ),
        ]),
      ),
    );
    setState(() {});
  }

  Future<void> _export(AppState s) async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime.now().subtract(const Duration(days: 400)),
      lastDate: DateTime.now(),
      initialDateRange: DateTimeRange(start: DateTime.now().subtract(Duration(days: _days - 1)), end: DateTime.now()),
    );
    if (range == null) return;
    final b = StringBuffer('\uFEFF');
    b.writeln('# Router Core ${Updater.versionName}.${Updater.currentBuild}');
    b.writeln('# ${L('المصدر', 'Source')}: ${s.router.modelName} (${L('عداد الراوتر، بيتسجل كل دقيقة', 'router counter, sampled every minute')})');
    b.writeln('# ${L('الفترة', 'Period')}: ${History.dayKey(range.start)} → ${History.dayKey(range.end)}');
    b.writeln('# ${L('الوحدة', 'Unit')}: MB (1 MB = 1,048,576 bytes)');
    b.writeln('${L('اليوم', 'Day')},${L('الاستهلاك MB', 'Usage MB')},${L('يوم استثنائي', 'Exceptional')},${L('ملاحظة', 'Note')}');
    final ex = _exceptional(s);
    final notes = _notes(s);
    for (var d = range.start; !d.isAfter(range.end); d = d.add(const Duration(days: 1))) {
      final k = History.dayKey(d);
      b.writeln('$k,${((s.history.daily[k] ?? 0) / 1048576).toStringAsFixed(1)},${ex.contains(k) ? 1 : 0},${'${notes[k] ?? ''}'.replaceAll(',', ' ')}');
    }
    final bytes = Uint8List.fromList(utf8.encode(b.toString()));
    final path = await FilePicker.platform.saveFile(fileName: 'RouterCore-${History.dayKey(range.start)}_${History.dayKey(range.end)}.csv', bytes: bytes);
    if (path != null && !Platform.isAndroid && !Platform.isIOS) await File(path).writeAsBytes(bytes);
    if (path != null && mounted) snack(context, L('اتحفظ', 'Saved'));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final h = s.history;
    final now = DateTime.now();
    final ex = _exceptional(s);
    final notes = _notes(s);
    final days = [for (var i = _days - 1; i >= 0; i--) History.dayKey(now.subtract(Duration(days: i)))];
    final values = [for (final d in days) h.daily[d] ?? 0.0];
    final counted = [for (var i = 0; i < days.length; i++) if (!ex.contains(days[i]) && values[i] > 0) values[i]];
    final sum = summarize(counted);
    final prevDays = [for (var i = 2 * _days - 1; i >= _days; i--) History.dayKey(now.subtract(Duration(days: i)))];
    final prevTotal = prevDays.fold<double>(0, (a, d) => a + (ex.contains(d) ? 0 : h.daily[d] ?? 0));
    final total = counted.fold<double>(0, (a, b) => a + b);
    final change = changePercent(prevTotal, total);
    final (work, weekend) = workVsWeekend(h.daily, skip: ex);
    final cover = coverage(h.hourly, hours: math.min(168, _days * 24));
    final gapList = gaps(h.hourly, hours: 48);
    final peaks = peakHours(h.hourAverages);
    final heat = weekHeatmap(h.hourly);
    final heatMax = heat.expand((r) => r).fold<double>(0, math.max);
    final pings = [for (final t in s.speedTests.all) ((t['ping'] as num?) ?? 0).toDouble()].where((x) => x > 0).toList();
    final lat = summarize(pings);
    final lastOk = Extras.lastGoodReading ?? s.lastSuccess;
    final unlimited = s.totalQuotaGb <= 0;
    final proj = project(usedBytes: s.planUsedBytes, lastDays: [for (final v in h.dailySeries(14)) v], daysLeft: s.daysToRenewal);
    final outSig = s.storage.readList('outageSignal');
    final counterLog = s.storage.readList('counterLog');
    final kinds = <String, int>{};
    final cut = now.subtract(Duration(days: _days));
    for (final e in s.events) {
      if (e.at.isAfter(cut)) kinds[e.kind] = (kinds[e.kind] ?? 0) + 1;
    }
    // active devices per hour of day, from sessions of the chosen period
    final active = List<Set<String>>.generate(24, (_) => {});
    for (final se in h.sessions) {
      if (se.end < cut.millisecondsSinceEpoch) continue;
      var t = DateTime.fromMillisecondsSinceEpoch(math.max(se.start, cut.millisecondsSinceEpoch));
      final end = DateTime.fromMillisecondsSinceEpoch(se.end);
      var guard = 0;
      while (t.isBefore(end) && guard++ < 24 * 40) {
        active[t.hour].add(se.mac);
        t = t.add(const Duration(hours: 1));
      }
    }
    final series = _cumulative ? _running(values) : values;
    final maxV = series.fold<double>(0, math.max);

    Widget kv(String k, String v, {Color? c}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Expanded(child: Text(k, style: TextStyle(color: p.muted))),
            Text(digits(v), style: TextStyle(fontWeight: FontWeight.w800, color: c ?? p.text)),
          ]),
        );

    return SubPage(
      title: L('تحليل أعمق', 'Insights'),
      actions: [IconButton(tooltip: L('تصدير فترة', 'Export a range'), icon: const Icon(Icons.file_download_outlined), onPressed: () => _export(s))],
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: SegmentedButton<int>(
            segments: [
              ButtonSegment(value: 7, label: Text(L('أسبوع', 'Week'))),
              ButtonSegment(value: 14, label: Text(L('أسبوعين', '2 weeks'))),
              ButtonSegment(value: 30, label: Text(L('شهر', 'Month'))),
            ],
            selected: {_days},
            onSelectionChanged: (v) => setState(() {
              _days = v.first;
              _picked = null;
            }),
          ),
        ),
        SectionTitle(L('جودة البيانات', 'Data quality')),
        AppCard(
          child: Column(children: [
            kv(L('نسبة الساعات اللي فيها قراءات', 'Hours with readings'), '${cover.toStringAsFixed(0)}%',
                c: cover >= 90 ? p.primary : (cover >= 60 ? p.warning : p.danger)),
            kv(L('آخر قراءة سليمة', 'Last good reading'), lastOk == null ? '-' : fmtAgo(lastOk)),
            if (gapList.isNotEmpty) ...[
              const SizedBox(height: 6),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(L('فجوات آخر 48 ساعة (التطبيق كان مقفول أو الراوتر مش واصل):', 'Gaps in the last 48 hours (app closed or router unreachable):'),
                    style: TextStyle(color: p.muted, fontSize: 12.5)),
              ),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final g in _ranges(gapList).take(8)) Pill(g, p.warning),
              ]),
            ],
            const SizedBox(height: 6),
            Text(L('القيم التراكمية (زي إجمالي الباقة) بتزيد بس، واللحظية (زي السرعة دلوقتي) بتطلع وتنزل. الأرقام هنا يومية من العداد التراكمي.',
                    'Cumulative values (like plan total) only go up; instant ones (like current speed) move both ways. These are daily numbers from the cumulative counter.'),
                style: TextStyle(color: p.muted, fontSize: 12, height: 1.4)),
          ]),
        ),
        SectionTitle(L('الاستهلاك اليومي', 'Daily usage')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(_picked == null
                    ? L('اضغط على عمود للتفاصيل، واضغط مطوّل لملاحظة', 'Tap a bar for details, long-press for a note')
                    : '${days[_picked!]}: ${fmtBytes(series[_picked!])}${notes[days[_picked!]] != null ? ' • ${notes[days[_picked!]]}' : ''}',
                    style: TextStyle(color: p.muted, fontSize: 12.5)),
              ),
              FilterChip(label: Text(L('تراكمي', 'Cumulative')), selected: _cumulative, onSelected: (v) => setState(() => _cumulative = v)),
            ]),
            const SizedBox(height: 10),
            SizedBox(
              height: 130,
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                for (var i = 0; i < series.length; i++)
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _picked = i),
                      onLongPress: () => _barMenu(s, days[i]),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1.5),
                        child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                          if (notes[days[i]] != null) Icon(Icons.push_pin_rounded, size: 10, color: p.accent),
                          Container(
                            height: maxV <= 0 ? 2 : math.max(2.0, 110 * series[i] / maxV),
                            decoration: BoxDecoration(
                              color: ex.contains(days[i]) ? p.muted.withValues(alpha: 0.4) : (i == _picked ? p.accent : p.primary),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ]),
                      ),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 10),
            kv(L('أقل يوم', 'Lowest day'), fmtBytes(sum.min)),
            kv(L('الوسيط', 'Median'), fmtBytes(sum.median)),
            kv(L('المتوسط', 'Average'), fmtBytes(sum.mean)),
            kv(L('أعلى يوم', 'Highest day'), fmtBytes(sum.max)),
            kv(L('التغيير عن الفترة اللي قبلها', 'Change vs previous period'),
                change == null ? '-' : '${change >= 0 ? '+' : ''}${change.toStringAsFixed(0)}%', c: change == null ? null : (change > 20 ? p.warning : p.primary)),
            kv(L('متوسط يوم شغل', 'Average workday'), fmtBytes(work)),
            kv(L('متوسط يوم إجازة (جمعة وسبت)', 'Average weekend day (Fri, Sat)'), fmtBytes(weekend)),
            kv(L('ساعات الذروة', 'Peak hours'), peaks.isEmpty ? '-' : peaks.map((x) => '$x:00').join('، ')),
            if (ex.isNotEmpty) Text(L('${ex.length} يوم استثنائي مش داخلين في الحساب', '${ex.length} exceptional days are left out'), style: TextStyle(color: p.muted, fontSize: 12)),
          ]),
        ),
        SectionTitle(L('خريطة حرارية للأسبوع', 'Weekly heat map')),
        AppCard(
          child: Column(children: [
            for (var d = 0; d < 7; d++)
              Row(children: [
                SizedBox(width: 44, child: Text(kDayNames[d + 1] ?? '', style: TextStyle(fontSize: 11, color: p.muted))),
                for (var hh = 0; hh < 24; hh++)
                  Expanded(
                    child: Tooltip(
                      message: '${kDayNames[d + 1]} $hh:00 • ${fmtBytes(heat[d][hh])}',
                      child: Container(
                        height: 14,
                        margin: const EdgeInsets.all(0.8),
                        decoration: BoxDecoration(
                          color: p.primary.withValues(alpha: heatMax <= 0 ? 0.05 : 0.08 + 0.9 * heat[d][hh] / heatMax),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
              ]),
            const SizedBox(height: 6),
            Row(children: [
              const SizedBox(width: 44),
              for (final x in ['0', '6', '12', '18', '23']) Expanded(child: Text(x, style: TextStyle(fontSize: 10, color: p.muted))),
            ]),
          ]),
        ),
        SectionTitle(L('عدد الأجهزة النشطة بالساعة', 'Active devices by hour')),
        AppCard(
          child: SizedBox(
            height: 90,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (var hh = 0; hh < 24; hh++)
                Expanded(
                  child: Tooltip(
                    message: '$hh:00 • ${active[hh].length} ${L('جهاز', 'devices')} • ${fmtBytes(h.hourAverages[hh])}',
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      height: math.max(2.0, 80 * active[hh].length / math.max(1, active.map((x) => x.length).fold<int>(0, math.max))),
                      color: p.accent,
                    ),
                  ),
                ),
            ]),
          ),
        ),
        SectionTitle(L('زمن الاستجابة من اختبارات السرعة', 'Latency from speed tests')),
        AppCard(
          child: lat.count == 0
              ? Text(L('مفيش اختبارات سرعة لسه.', 'No speed tests yet.'), style: TextStyle(color: p.muted))
              : Column(children: [
                  kv(L('عدد الاختبارات', 'Tests'), '${lat.count}'),
                  kv(L('أقل', 'Min'), '${lat.min.toStringAsFixed(0)} ms'),
                  kv(L('الوسيط', 'Median'), '${lat.median.toStringAsFixed(0)} ms'),
                  kv('P5 / P95', '${lat.p5.toStringAsFixed(0)} / ${lat.p95.toStringAsFixed(0)} ms'),
                  kv(L('الفرق بينهم (تذبذب)', 'Spread (jitter picture)'), '${lat.spread.toStringAsFixed(0)} ms', c: lat.spread > 60 ? p.warning : p.primary),
                ]),
        ),
        SectionTitle(L('توقع آخر الدورة', 'End-of-cycle forecast')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (unlimited)
              Text(L('الباقة مفتوحة (أو مش محدد حجمها)، فمش هنعرض نسبة استهلاك. دي التوقعات بالجيجا بس:', 'Unlimited plan (or no size set), so no percentage. Forecast in GB only:'),
                  style: TextStyle(color: p.muted, fontSize: 12.5)),
            kv(L('لو استهلاكك قليل', 'If usage is low'), fmtBytes(proj.low)),
            kv(L('المتوقع', 'Expected'), fmtBytes(proj.mid), c: p.primary),
            kv(L('لو استهلاكك عالي', 'If usage is high'), fmtBytes(proj.high)),
            if (!unlimited) kv(L('حجم الباقة', 'Plan size'), '${s.totalQuotaGb.toStringAsFixed(0)} GB'),
            if (proj.weak)
              Text(L('⚠️ التوقع ضعيف: عندنا ${proj.samples} أيام بس من القراءات.', '⚠️ Weak forecast: only ${proj.samples} days of readings.'),
                  style: TextStyle(color: p.warning, fontSize: 12.5)),
          ]),
        ),
        SectionTitle(L('الأحداث في الفترة', 'Events in the period')),
        AppCard(
          child: kinds.isEmpty
              ? Text(L('مفيش أحداث.', 'No events.'), style: TextStyle(color: p.muted))
              : Column(children: [for (final e in kinds.entries) kv(_kindName(e.key), '${e.value}')]),
        ),
        if (outSig.isNotEmpty) ...[
          SectionTitle(L('الإشارة لحظة انقطاع النت', 'Signal when the internet dropped')),
          AppCard(
            child: Column(children: [
              for (final o in outSig.take(8))
                kv(fmtAgo(DateTime.fromMillisecondsSinceEpoch((o['at'] as num).toInt())), 'RSRP ${o['rsrp'] ?? '-'} • SINR ${o['sinr'] ?? '-'} • ${o['type'] ?? ''}'),
              Text(L('لو الإشارة كانت ضعيفة وقت الانقطاع، غالباً المشكلة في التغطية مش في الراوتر.', 'If the signal was weak when it dropped, coverage is the likely cause, not the router.'),
                  style: TextStyle(color: p.muted, fontSize: 12)),
            ]),
          ),
        ],
        if (counterLog.isNotEmpty) ...[
          SectionTitle(L('تصحيحات العداد', 'Counter corrections')),
          AppCard(
            child: Column(children: [
              for (final c in counterLog.take(6))
                kv(fmtAgo(DateTime.fromMillisecondsSinceEpoch((c['at'] as num).toInt())),
                    '${(c['before'] as num).toStringAsFixed(0)} → ${(c['after'] as num).toStringAsFixed(0)} MB'),
            ]),
          ),
        ],
      ]),
    );
  }

  static List<double> _running(List<double> v) {
    var t = 0.0;
    return [for (final x in v) t += x];
  }

  static String _kindName(String k) => switch (k) {
        'new' => L('أجهزة جديدة', 'New devices'),
        'block' => L('قطع', 'Blocks'),
        'unblock' => L('رجوع', 'Unblocks'),
        'schedule' => L('مواعيد', 'Schedules'),
        'outage' => L('انقطاع', 'Outages'),
        'conflict' => L('تعارض', 'Conflicts'),
        'config' => L('تغيير إعدادات', 'Setting changes'),
        'security' => L('أمان', 'Security'),
        _ => L('معلومات', 'Info'),
      };

  /// Joins consecutive gap hours into "14:00-17:00" ranges.
  static List<String> _ranges(List<DateTime> g) {
    final out = <String>[];
    if (g.isEmpty) return out;
    String f(DateTime t) => '${t.day}/${t.month} ${t.hour}:00';
    var start = g.first, prev = g.first;
    void close() => out.add(prev == start ? f(start) : '${f(start)}–${prev.hour + 1}:00');
    for (final t in g.skip(1)) {
      if (t.difference(prev).inHours > 1) {
        close();
        start = t;
      }
      prev = t;
    }
    close();
    return out.reversed.toList();
  }
}

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../extras.dart';
import '../l10n.dart';
import '../records.dart';
import '../services/history.dart';
import '../services/insights.dart';
import '../services/updater.dart';
import '../state.dart';
import '../ui.dart';
import 'capabilities_screen.dart';
import 'common.dart';

const kSections = ['summary', 'goals', 'availability', 'usage', 'speed', 'signal', 'devices', 'incidents', 'missing', 'notes'];

String sectionName(String k) => switch (k) {
      'summary' => L('الملخص', 'Summary'),
      'goals' => L('مقارنة بالأهداف', 'Against goals'),
      'availability' => L('التوفر والانقطاعات', 'Availability and outages'),
      'usage' => L('الاستهلاك', 'Usage'),
      'speed' => L('السرعة والاستجابة', 'Speed and latency'),
      'signal' => L('الإشارة', 'Signal'),
      'devices' => L('الأجهزة', 'Devices'),
      'incidents' => L('الحوادث والإجراءات', 'Incidents and actions'),
      'missing' => L('بيانات ناقصة', 'Missing data'),
      'notes' => L('ملاحظات', 'Notes'),
      _ => k,
    };

Map<String, List<String>> get kTemplates => {
      'home': ['summary', 'usage', 'devices', 'speed', 'notes'],
      'office': ['summary', 'goals', 'availability', 'speed', 'incidents', 'devices', 'notes'],
      'support': ['summary', 'availability', 'signal', 'speed', 'incidents', 'missing', 'notes'],
    };

String templateName(String t) => switch (t) {
      'office' => L('مكتب', 'Office'),
      'support' => L('للدعم الفني', 'For tech support'),
      _ => L('بيت', 'Home'),
    };

/// Report values computed once for both the PDF and the text summary.
class ReportData {
  final AppState s;
  final int days;
  ReportData(this.s, this.days);

  DateTime get from => DateTime.now().subtract(Duration(days: days));
  List<(int, int)> get maint => [
        for (final m in s.storage.readList('maint')) ((m['from'] as num).toInt(), (m['to'] as num).toInt()),
      ];
  double get availability => availabilityExcluding([for (final o in s.history.outages) (o.start, o.end)], maint, from.millisecondsSinceEpoch, DateTime.now().millisecondsSinceEpoch);
  List<Outage> get outages => [for (final o in s.history.outages) if (o.start >= from.millisecondsSinceEpoch) o];
  double get usage => s.history.dailySeries(days).fold<double>(0, (a, b) => a + b);
  List<Map<String, dynamic>> get tests => [for (final t in s.speedTests.all) if (((t['created'] as num?) ?? 0) >= from.millisecondsSinceEpoch) t];
  Summary get down => summarize([for (final t in tests) ((t['down'] as num?) ?? 0).toDouble()]);
  Summary get ping => summarize([for (final t in tests) ((t['ping'] as num?) ?? 0).toDouble()].where((x) => x > 0));
  Map<String, int> get kinds {
    final k = <String, int>{};
    for (final e in s.events) {
      if (e.at.isAfter(from)) k[e.kind] = (k[e.kind] ?? 0) + 1;
    }
    return k;
  }

  double get cover => coverage(s.history.hourly, hours: math.min(168, days * 24));
  Map<String, dynamic> get goals => s.storage.readObject('goals');
  Map<String, dynamic> get incidentNotes => s.storage.readObject('incidentNotes');

  /// (label, actual, target, ok)
  List<(String, String, String, bool)> goalRows() {
    final g = goals;
    final out = <(String, String, String, bool)>[];
    final av = (g['avail'] as num?)?.toDouble();
    if (av != null) out.add((L('التوفر', 'Availability'), '${availability.toStringAsFixed(2)}%', '≥ $av%', availability >= av));
    final dn = (g['down'] as num?)?.toDouble();
    if (dn != null && down.count > 0) out.add((L('سرعة التحميل (الوسيط)', 'Download (median)'), '${down.median.toStringAsFixed(1)} Mbps', '≥ $dn', down.median >= dn));
    final pg = (g['ping'] as num?)?.toDouble();
    if (pg != null && ping.count > 0) out.add((L('الاستجابة (الوسيط)', 'Latency (median)'), '${ping.median.toStringAsFixed(0)} ms', '≤ $pg', ping.median <= pg));
    final sn = (g['sinr'] as num?)?.toDouble();
    final cur = s.signal?.sinr;
    if (sn != null && cur != null) out.add(('SINR', '$cur dB', '≥ $sn', cur >= sn));
    return out;
  }

  List<String> missing() => [
        if (cover < 90) L('القراءات بتغطي ${cover.toStringAsFixed(0)}% بس من الفترة (التطبيق كان مقفول أو الراوتر مش واصل).', 'Readings cover only ${cover.toStringAsFixed(0)}% of the period (app closed or router unreachable).'),
        if (tests.isEmpty) L('مفيش اختبارات سرعة في الفترة.', 'No speed tests in the period.'),
        for (final f in featureTable(s.router)) if (!f.$2 && (f.$1.contains('جهاز') || f.$1.contains('device'))) L('${f.$1}: الراوتر مش بيديها.', '${f.$1}: not given by the router.'),
      ];
}

/// Build reports from templates, with goals, maintenance windows, notes,
/// a reference number and a local archive.
class ReportsCenterScreen extends StatefulWidget {
  const ReportsCenterScreen({super.key});
  @override
  State<ReportsCenterScreen> createState() => _ReportsCenterScreenState();
}

class _ReportsCenterScreenState extends State<ReportsCenterScreen> {
  String _template = 'office';
  List<String> _sections = [...kTemplates['office']!];
  int _days = 7;
  final _title = TextEditingController();
  final _org = TextEditingController();
  final _notes = TextEditingController();
  bool _anon = false;
  bool _names = false;
  bool _temp = false;
  Uint8List? _logo;
  String _q = '';
  bool _busy = false;

  Records _archive(AppState s) => Records(s.storage, 'reports', max: 300);

  @override
  void initState() {
    super.initState();
    final s = AppScope.read(context);
    final b = s.storage.readObject('reportBrand');
    _org.text = '${b['org'] ?? ''}';
    if (b['logo'] is String) {
      try {
        _logo = base64Decode(b['logo'] as String);
      } catch (_) {}
    }
    _purge(s);
  }

  /// Deletes temporary reports after their days are up.
  void _purge(AppState s) {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final r in _archive(s).all) {
      final exp = (r['expires'] as num?)?.toInt();
      if (exp != null && exp < now) _archive(s).remove('${r['id']}');
    }
  }

  String _ref() {
    final n = DateTime.now();
    final r = math.Random().nextInt(0xFFFF).toRadixString(16).toUpperCase().padLeft(4, '0');
    return 'RC-${n.year}${n.month.toString().padLeft(2, '0')}${n.day.toString().padLeft(2, '0')}-$r';
  }

  String _siteLabel(AppState s) {
    if (_anon) return 'SITE-${s.router.host.hashCode.toUnsigned(16).toRadixString(16).toUpperCase()}';
    final meta = Extras.site(s);
    return '${meta['short'] ?? ''}'.isNotEmpty ? '${meta['short']}' : s.router.modelName;
  }

  String textSummary(AppState s, ReportData d, String ref) {
    final b = StringBuffer();
    b.writeln('${_title.text.trim().isEmpty ? L('تقرير الشبكة', 'Network report') : _title.text.trim()} • $ref');
    b.writeln('${_siteLabel(s)} • ${L('آخر $_days يوم', 'last $_days days')}');
    b.writeln('${L('التوفر', 'Availability')}: ${d.availability.toStringAsFixed(2)}% • ${L('انقطاعات', 'outages')}: ${d.outages.length}');
    b.writeln('${L('الاستهلاك', 'Usage')}: ${fmtBytes(d.usage)}');
    if (d.down.count > 0) b.writeln('${L('السرعة', 'Speed')}: ${d.down.median.toStringAsFixed(1)} Mbps • ping ${d.ping.median.toStringAsFixed(0)} ms');
    for (final g in d.goalRows()) {
      b.writeln('${g.$4 ? '✓' : '✗'} ${g.$1}: ${g.$2} (${g.$3})');
    }
    if (_notes.text.trim().isNotEmpty) b.writeln(_notes.text.trim());
    return b.toString();
  }

  Future<void> _build(AppState s) async {
    setState(() => _busy = true);
    try {
      final d = ReportData(s, _days);
      final ref = _ref();
      final font = pw.Font.ttf(await rootBundle.load('assets/fonts/Tajawal-Regular.ttf'));
      final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/Tajawal-Bold.ttf'));
      final dir = isEnglish ? pw.TextDirection.ltr : pw.TextDirection.rtl;
      final doc = pw.Document(theme: pw.ThemeData.withFont(base: font, bold: bold));
      final green = PdfColor.fromInt(0xFF1E4A2C);
      final title = _title.text.trim().isEmpty ? L('تقرير الشبكة', 'Network report') : _title.text.trim();
      pw.Widget row(String k, String v, {PdfColor? c}) => pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 3),
            child: pw.Row(children: [pw.Expanded(child: pw.Text(k)), pw.Text(v, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: c))]),
          );
      pw.Widget head(String t) => pw.Padding(
            padding: const pw.EdgeInsets.only(top: 14, bottom: 4),
            child: pw.Text(t, style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: green)),
          );
      final online = s.history.onlineTime(days: _days).entries.toList()..sort((a, b) => b.value.compareTo(a.value));

      List<pw.Widget> section(String k) => switch (k) {
            'summary' => [
                head(sectionName(k)),
                row(L('الفترة', 'Period'), '${History.dayKey(d.from)} → ${History.dayKey(DateTime.now())}'),
                row(L('التوفر (بعد استبعاد الصيانة)', 'Availability (maintenance excluded)'), '${d.availability.toStringAsFixed(2)}%'),
                row(L('الاستهلاك', 'Usage'), fmtBytes(d.usage)),
                row(L('الأجهزة المتصلة دلوقتي', 'Devices online now'), '${s.online.length}'),
              ],
            'goals' => [
                head(sectionName(k)),
                if (d.goalRows().isEmpty) pw.Text(L('مفيش أهداف متحددة.', 'No goals set.')),
                for (final g in d.goalRows()) row('${g.$1} (${L('الهدف', 'target')} ${g.$3})', g.$2, c: g.$4 ? green : PdfColors.red),
              ],
            'availability' => [
                head(sectionName(k)),
                row(L('عدد الانقطاعات', 'Outages'), '${d.outages.length}'),
                row(L('متوسط وقت الرجوع', 'Mean time to recover'), s.mttr == null ? '-' : fmtDuration(s.mttr!)),
                row(L('فترات صيانة مستبعدة', 'Maintenance windows excluded'), '${d.maint.length}'),
                for (final o in d.outages.reversed.take(10))
                  row(DateTime.fromMillisecondsSinceEpoch(o.start).toString().substring(0, 16), '${o.length.inMinutes} ${L('دقيقة', 'min')}'),
              ],
            'usage' => [
                head(sectionName(k)),
                for (final e in s.history.dailySeries(_days).asMap().entries)
                  if (e.value > 0) row(History.dayKey(d.from.add(Duration(days: e.key + 1))), fmtBytes(e.value)),
              ],
            'speed' => [
                head(sectionName(k)),
                row(L('عدد الاختبارات', 'Tests'), '${d.tests.length}'),
                if (d.down.count > 0) row(L('التحميل: أقل / وسيط / أعلى', 'Download: min / median / max'), '${d.down.min.toStringAsFixed(1)} / ${d.down.median.toStringAsFixed(1)} / ${d.down.max.toStringAsFixed(1)} Mbps'),
                if (d.ping.count > 0) row('Ping P5 / P50 / P95', '${d.ping.p5.toStringAsFixed(0)} / ${d.ping.median.toStringAsFixed(0)} / ${d.ping.p95.toStringAsFixed(0)} ms'),
              ],
            'signal' => [
                head(sectionName(k)),
                row('RSRP', '${s.signal?.rsrp ?? '-'} dBm'),
                row('SINR', '${s.signal?.sinr ?? '-'} dB'),
                row(L('نوع الشبكة', 'Network'), s.signal?.networkType ?? '-'),
              ],
            'devices' => [
                head(sectionName(k)),
                for (final e in online.take(10).toList().asMap().entries)
                  row(_names ? s.nameOf(e.value.key) : '${L('جهاز', 'Device')} ${e.key + 1}', fmtDuration(e.value.value)),
              ],
            'incidents' => [
                head(sectionName(k)),
                for (final e in d.kinds.entries) row(e.key, '${e.value}'),
                for (final o in d.outages)
                  if (d.incidentNotes['${o.start}'] != null)
                    pw.Padding(
                      padding: const pw.EdgeInsets.only(top: 4),
                      child: pw.Text('${DateTime.fromMillisecondsSinceEpoch(o.start).toString().substring(0, 16)}: ${d.incidentNotes['${o.start}']}'),
                    ),
              ],
            'missing' => [head(sectionName(k)), for (final m in d.missing()) pw.Bullet(text: m)],
            'notes' => _notes.text.trim().isEmpty ? <pw.Widget>[] : [head(sectionName(k)), pw.Text(_notes.text.trim())],
            _ => <pw.Widget>[],
          };

      doc.addPage(pw.MultiPage(
        textDirection: dir,
        pageFormat: PdfPageFormat.a4,
        footer: (c) => pw.Row(children: [
          pw.Text('$ref • Router Core ${Updater.versionName}.${Updater.currentBuild} • ${DateTime.now().toString().substring(0, 16)}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600)),
          pw.Spacer(),
          pw.Text('${c.pageNumber}/${c.pagesCount}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600)),
        ]),
        build: (c) => [
          pw.Container(
            padding: const pw.EdgeInsets.all(14),
            color: green,
            child: pw.Row(children: [
              if (_logo != null) pw.Padding(padding: const pw.EdgeInsets.only(right: 10, left: 10), child: pw.Image(pw.MemoryImage(_logo!), height: 40)),
              pw.Expanded(
                child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                  pw.Text(title, style: pw.TextStyle(color: PdfColors.white, fontSize: 20, fontWeight: pw.FontWeight.bold)),
                  pw.Text('${_org.text.trim().isEmpty ? '' : '${_org.text.trim()} • '}${_siteLabel(s)} • ${templateName(_template)}', style: const pw.TextStyle(color: PdfColors.white)),
                ]),
              ),
            ]),
          ),
          for (final k in _sections) ...section(k),
        ],
      ));
      final bytes = Uint8List.fromList(await doc.save());
      final path = await FilePicker.platform.saveFile(fileName: '$ref.pdf', bytes: bytes);
      if (path != null && !Platform.isAndroid && !Platform.isIOS) await File(path).writeAsBytes(bytes);
      if (path != null) {
        await _archive(s).add({
          'ref': ref,
          'title': title,
          'template': _template,
          'site': _siteLabel(s),
          'days': _days,
          'sections': _sections,
          'summary': textSummary(s, d, ref),
          'temp': _temp,
          if (_temp) 'expires': DateTime.now().add(Duration(days: (s.storage.readObject('reportCfg')['tempDays'] as num?)?.toInt() ?? 14)).millisecondsSinceEpoch,
        });
        await s.storage.writeObject('reportBrand', {'org': _org.text.trim(), if (_logo != null) 'logo': base64Encode(_logo!)});
        if (mounted) snack(context, L('التقرير اتحفظ: $ref', 'Report saved: $ref'));
      }
    } catch (e) {
      if (mounted) snack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _goals(AppState s) async {
    final g = s.storage.readObject('goals');
    final c = {for (final k in ['avail', 'down', 'ping', 'sinr']) k: TextEditingController(text: g[k] == null ? '' : '${g[k]}')};
    final labels = {
      'avail': L('أقل توفر مقبول %', 'Minimum availability %'),
      'down': L('أقل سرعة تحميل Mbps', 'Minimum download Mbps'),
      'ping': L('أعلى استجابة ms', 'Maximum latency ms'),
      'sinr': L('أقل SINR dB', 'Minimum SINR dB'),
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L('أهداف الأداء', 'Performance goals')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final k in c.keys)
              TextField(controller: c[k], keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true), decoration: InputDecoration(labelText: labels[k])),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(L('إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(L('احفظ', 'Save'))),
        ],
      ),
    );
    if (ok != true) return;
    await s.storage.writeObject('goals', {for (final e in c.entries) if (num.tryParse(e.value.text.trim()) != null) e.key: num.parse(e.value.text.trim())});
    setState(() {});
  }

  Future<void> _addMaint(AppState s) async {
    final d = await showDatePicker(context: context, firstDate: DateTime.now().subtract(const Duration(days: 60)), lastDate: DateTime.now().add(const Duration(days: 60)), initialDate: DateTime.now());
    if (d == null || !mounted) return;
    final t1 = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 2, minute: 0), helpText: L('البداية', 'Start'));
    if (t1 == null || !mounted) return;
    final t2 = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 4, minute: 0), helpText: L('النهاية', 'End'));
    if (t2 == null) return;
    final from = DateTime(d.year, d.month, d.day, t1.hour, t1.minute);
    var to = DateTime(d.year, d.month, d.day, t2.hour, t2.minute);
    if (!to.isAfter(from)) to = to.add(const Duration(days: 1));
    final l = s.storage.readList('maint')..insert(0, {'from': from.millisecondsSinceEpoch, 'to': to.millisecondsSinceEpoch});
    if (l.length > 50) l.removeRange(50, l.length);
    await s.storage.writeList('maint', l);
    setState(() {});
  }

  Future<void> _incidentNote(AppState s, Outage o) async {
    final notes = s.storage.readObject('incidentNotes');
    final ctl = TextEditingController(text: '${notes['${o.start}'] ?? ''}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(L('اللي اتعمل في الانقطاع ده', 'What was done for this outage')),
        content: TextField(controller: ctl, maxLines: 3, decoration: InputDecoration(hintText: L('مثلاً: كلمت الشركة، رقم الشكوى 1234، رجع بعد ساعة', 'e.g. called the provider, complaint 1234, back after an hour'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L('إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(L('احفظ', 'Save'))),
        ],
      ),
    );
    if (ok != true) return;
    if (ctl.text.trim().isEmpty) {
      notes.remove('${o.start}');
    } else {
      notes['${o.start}'] = ctl.text.trim();
    }
    await s.storage.writeObject('incidentNotes', notes);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final d = ReportData(s, _days);
    final goals = d.goalRows();
    final maint = s.storage.readList('maint');
    final templates = s.storage.readList('reportTemplates');
    final archive = [
      for (final r in _archive(s).all)
        if (_q.isEmpty || '${r['title']} ${r['ref']} ${r['site']} ${r['template']} ${r['summary']}'.toLowerCase().contains(_q.toLowerCase())) r
    ];

    return SubPage(
      title: L('مركز التقارير', 'Reports center'),
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        SectionTitle(L('قالب التقرير', 'Template')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SegmentedButton<String>(
              segments: [for (final t in kTemplates.keys) ButtonSegment(value: t, label: Text(templateName(t)))],
              selected: {_template},
              onSelectionChanged: (v) => setState(() {
                _template = v.first;
                _sections = [...kTemplates[_template]!];
              }),
            ),
            if (templates.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 6, children: [
                for (final t in templates)
                  InputChip(
                    label: Text('${t['name']}'),
                    onPressed: () => setState(() {
                      _template = '${t['template']}';
                      _sections = [for (final x in (t['sections'] as List? ?? const [])) '$x'];
                      _days = (t['days'] as num?)?.toInt() ?? 7;
                      _title.text = '${t['title'] ?? ''}';
                    }),
                    onDeleted: () async {
                      await s.storage.writeList('reportTemplates', templates..removeWhere((x) => x['name'] == t['name']));
                      setState(() {});
                    },
                  ),
              ]),
            ],
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: Text(L('الفترة', 'Period'), style: TextStyle(color: p.text))),
              DropdownButton<int>(
                value: _days,
                items: [for (final n in [1, 7, 14, 30]) DropdownMenuItem(value: n, child: Text(L('$n يوم', '$n days')))],
                onChanged: (v) => setState(() => _days = v ?? 7),
              ),
            ]),
            TextField(controller: _title, decoration: InputDecoration(labelText: L('عنوان التقرير', 'Report title'))),
            TextField(controller: _org, decoration: InputDecoration(labelText: L('اسم الجهة (اختياري)', 'Organization (optional)'))),
            Row(children: [
              Expanded(child: Text(_logo == null ? L('من غير شعار', 'No logo') : L('فيه شعار', 'Logo added'), style: TextStyle(color: p.muted))),
              TextButton.icon(
                onPressed: () async {
                  final r = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
                  final b = r?.files.single.bytes;
                  if (b != null && b.length < 600 * 1024) setState(() => _logo = b);
                },
                icon: const Icon(Icons.image_outlined),
                label: Text(L('اختار شعار', 'Pick logo')),
              ),
              if (_logo != null) IconButton(onPressed: () => setState(() => _logo = null), icon: const Icon(Icons.close_rounded)),
            ]),
            TextField(controller: _notes, maxLines: 3, decoration: InputDecoration(labelText: L('ملاحظات تفسيرية', 'Explanatory notes'))),
            SwitchListTile(contentPadding: EdgeInsets.zero, value: _names, title: Text(L('اعرض أسامي الأجهزة', 'Show device names')), onChanged: (v) => setState(() => _names = v)),
            SwitchListTile(contentPadding: EdgeInsets.zero, value: _anon, title: Text(L('اخفي اسم الموقع (كود بدل الاسم)', 'Hide the site name (code instead)')), onChanged: (v) => setState(() => _anon = v)),
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _temp,
                title: Text(L('تقرير مؤقت', 'Temporary report')),
                subtitle: Text(L('يتمسح من الأرشيف بعد ${(s.storage.readObject('reportCfg')['tempDays'] as num?)?.toInt() ?? 14} يوم', 'Removed from the archive after ${(s.storage.readObject('reportCfg')['tempDays'] as num?)?.toInt() ?? 14} days')),
                onChanged: (v) => setState(() => _temp = v)),
          ]),
        ),
        SectionTitle(L('ترتيب الأقسام', 'Section order')),
        AppCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: [
            for (final k in kSections)
              CheckboxListTile(
                dense: true,
                value: _sections.contains(k),
                title: Text(sectionName(k)),
                secondary: _sections.contains(k)
                    ? Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                          onPressed: _sections.indexOf(k) == 0
                              ? null
                              : () => setState(() {
                                    final i = _sections.indexOf(k);
                                    _sections.removeAt(i);
                                    _sections.insert(i - 1, k);
                                  }),
                        ),
                        Text('${_sections.indexOf(k) + 1}', style: TextStyle(color: p.muted)),
                      ])
                    : null,
                onChanged: (v) => setState(() {
                  if (v == true) {
                    _sections.add(k);
                  } else {
                    _sections.remove(k);
                  }
                }),
              ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(children: [
            Expanded(child: PrimaryButton(label: L('اعمل التقرير PDF', 'Make the PDF'), icon: Icons.picture_as_pdf_rounded, busy: _busy, onPressed: _busy ? null : () => _build(s))),
            const SizedBox(width: 8),
            IconButton.outlined(
              tooltip: L('انسخ ملخص نصي', 'Copy a text summary'),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: textSummary(s, d, _ref())));
                snack(context, L('الملخص اتنسخ، الصقه في واتساب أو تليجرام', 'Summary copied; paste it in WhatsApp or Telegram'));
              },
              icon: const Icon(Icons.short_text_rounded),
            ),
            IconButton.outlined(
              tooltip: L('احفظ كقالب', 'Save as template'),
              onPressed: () async {
                final ctl = TextEditingController(text: _title.text);
                final name = await showDialog<String>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: Text(L('اسم القالب', 'Template name')),
                    content: TextField(controller: ctl, autofocus: true),
                    actions: [FilledButton(onPressed: () => Navigator.pop(c, ctl.text.trim()), child: Text(L('احفظ', 'Save')))],
                  ),
                );
                if (name == null || name.isEmpty) return;
                final l = s.storage.readList('reportTemplates')..removeWhere((x) => x['name'] == name);
                l.add({'name': name, 'template': _template, 'sections': _sections, 'days': _days, 'title': _title.text.trim()});
                await s.storage.writeList('reportTemplates', l);
                setState(() {});
              },
              icon: const Icon(Icons.bookmark_add_outlined),
            ),
          ]),
        ),
        SectionTitle(L('أهداف الأداء', 'Performance goals'), trailing: TextButton(onPressed: () => _goals(s), child: Text(L('تعديل', 'Edit')))),
        AppCard(
          child: goals.isEmpty
              ? Text(L('حدد أهداف (زي توفر 99% أو سرعة 20 Mbps) عشان التقرير يقارن بيها.', 'Set goals (like 99% availability or 20 Mbps) for the report to compare against.'), style: TextStyle(color: p.muted))
              : Column(children: [
                  for (final g in goals)
                    Row(children: [
                      Icon(g.$4 ? Icons.check_circle_rounded : Icons.error_rounded, color: g.$4 ? p.primary : p.danger, size: 18),
                      const SizedBox(width: 8),
                      Expanded(child: Text('${g.$1} (${g.$3})', style: TextStyle(color: p.text))),
                      Text(g.$2, style: TextStyle(fontWeight: FontWeight.w800, color: g.$4 ? p.primary : p.danger)),
                    ]),
                ]),
        ),
        SectionTitle(L('فترات الصيانة', 'Maintenance windows'), trailing: TextButton(onPressed: () => _addMaint(s), child: Text(L('إضافة', 'Add')))),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(L('الانقطاع جوه فترة صيانة مش بيتحسب في التوفر، وبيتعلّم في التقرير.', 'Downtime inside a maintenance window is left out of availability and marked in the report.'), style: TextStyle(color: p.muted, fontSize: 12.5)),
            for (final m in maint.take(8))
              Row(children: [
                Expanded(
                    child: Text(
                        '${fmtClock(DateTime.fromMillisecondsSinceEpoch((m['from'] as num).toInt()))} ${DateTime.fromMillisecondsSinceEpoch((m['from'] as num).toInt()).day}/${DateTime.fromMillisecondsSinceEpoch((m['from'] as num).toInt()).month} → ${fmtClock(DateTime.fromMillisecondsSinceEpoch((m['to'] as num).toInt()))}',
                        style: TextStyle(color: p.text))),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () async {
                    await s.storage.writeList('maint', maint..remove(m));
                    setState(() {});
                  },
                ),
              ]),
            Text(L('التوفر في الفترة بعد الاستبعاد: ${d.availability.toStringAsFixed(2)}%', 'Availability in the period after exclusions: ${d.availability.toStringAsFixed(2)}%'),
                style: TextStyle(fontWeight: FontWeight.w800, color: p.primary)),
          ]),
        ),
        SectionTitle(L('الانقطاعات والإجراءات', 'Outages and actions')),
        AppCard(
          child: d.outages.isEmpty
              ? Text(L('مفيش انقطاعات في الفترة.', 'No outages in the period.'), style: TextStyle(color: p.muted))
              : Column(children: [
                  for (final o in d.outages.reversed.take(12))
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${fmtAgo(DateTime.fromMillisecondsSinceEpoch(o.start))} • ${o.length.inMinutes} ${L('دقيقة', 'min')}'),
                      subtitle: Text('${d.incidentNotes['${o.start}'] ?? L('اضغط واكتب اللي اتعمل', 'Tap to note what was done')}'),
                      onTap: () => _incidentNote(s, o),
                    ),
                ]),
        ),
        SectionTitle(L('بيانات ناقصة', 'Missing data')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (d.missing().isEmpty) Text(L('البيانات كاملة للفترة دي.', 'Data is complete for this period.'), style: TextStyle(color: p.muted)),
            for (final m in d.missing()) Text('• $m', style: TextStyle(color: p.text, height: 1.5)),
          ]),
        ),
        SectionTitle(L('أرشيف التقارير', 'Report archive')),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: L('دوّر بالعنوان أو الموقع أو الرقم أو التاريخ', 'Search by title, site, number or date')),
            onChanged: (v) => setState(() => _q = v),
          ),
        ),
        for (final r in archive.take(30))
          AppCard(
            onTap: () {
              Clipboard.setData(ClipboardData(text: '${r['summary']}'));
              snack(context, L('الملخص اتنسخ', 'Summary copied'));
            },
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${r['title']}', style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                  Text('${r['ref']} • ${r['site']} • ${templateName('${r['template']}')} • ${fmtAgo(DateTime.fromMillisecondsSinceEpoch((r['created'] as num).toInt()))}${r['temp'] == true ? ' • ${L('مؤقت', 'temporary')}' : ''}',
                      style: TextStyle(color: p.muted, fontSize: 12)),
                ]),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  await _archive(s).remove('${r['id']}');
                  setState(() {});
                },
              ),
            ]),
          ),
      ]),
    );
  }
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../l10n.dart';
import '../services/history.dart';
import '../state.dart';
import '../ui.dart' show fmtBytes;

/// Saves usage statistics as CSV (opens in Excel) or as a PDF report.
class Exporter {
  static Future<bool> _save(String name, Uint8List bytes, String title) async {
    final path = await FilePicker.platform.saveFile(dialogTitle: title, fileName: name, bytes: bytes);
    if (path == null) return false;
    if (!Platform.isAndroid && !Platform.isIOS) await File(path).writeAsBytes(bytes);
    return true;
  }

  static String _stamp() {
    final n = DateTime.now();
    return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
  }

  /// Daily usage + device online time. UTF-8 with BOM so Excel shows Arabic.
  static Future<bool> csv(AppState s, {bool names = true}) async {
    final b = StringBuffer('\uFEFF');
    b.writeln('${L('اليوم', 'Day')},${L('الاستهلاك (ميجا)', 'Usage (MB)')}');
    final keys = s.history.daily.keys.toList()..sort();
    for (final k in keys) {
      b.writeln('$k,${(s.history.daily[k]! / 1048576).toStringAsFixed(1)}');
    }
    b.writeln();
    b.writeln('${L('الجهاز', 'Device')},MAC,${L('دقايق الاتصال (7 أيام)', 'Online minutes (7 days)')}');
    final online = s.history.onlineTime(days: 7).entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    var n = 0;
    for (final e in online) {
      n++;
      final name = names ? s.nameOf(e.key).replaceAll(',', ' ') : 'Device $n';
      b.writeln('$name,${names ? e.key : '-'},${e.value.inMinutes}');
    }
    b.writeln();
    b.writeln('${L('انقطاع النت من', 'Outage from')},${L('لحد', 'to')},${L('دقايق', 'minutes')}');
    for (final o in s.history.outages) {
      b.writeln('${DateTime.fromMillisecondsSinceEpoch(o.start)},${o.end == null ? '' : DateTime.fromMillisecondsSinceEpoch(o.end!)},${o.length.inMinutes}');
    }
    return _save('RouterCore-usage-${_stamp()}.csv', Uint8List.fromList(utf8.encode(b.toString())), L('احفظ الإحصائيات', 'Save statistics'));
  }

  static Future<bool> pdf(AppState s, {bool names = true}) async {
    final font = pw.Font.ttf(await rootBundle.load('assets/fonts/Tajawal-Regular.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/Tajawal-Bold.ttf'));
    final dir = isEnglish ? pw.TextDirection.ltr : pw.TextDirection.rtl;
    final doc = pw.Document(theme: pw.ThemeData.withFont(base: font, bold: bold));
    final week = s.history.dailySeries(7);
    final now = DateTime.now();
    final online = s.history.onlineTime(days: 7).entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final green = PdfColor.fromInt(0xFF1E4A2C);

    pw.Widget row(String k, String v) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 3),
          child: pw.Row(children: [pw.Expanded(child: pw.Text(k)), pw.Text(v, style: pw.TextStyle(fontWeight: pw.FontWeight.bold))]),
        );

    doc.addPage(pw.MultiPage(
      textDirection: dir,
      pageFormat: PdfPageFormat.a4,
      build: (c) => [
        pw.Container(
          padding: const pw.EdgeInsets.all(14),
          color: green,
          child: pw.Text(L('تقرير Router Core', 'Router Core report'),
              style: pw.TextStyle(color: PdfColors.white, fontSize: 22, fontWeight: pw.FontWeight.bold)),
        ),
        pw.SizedBox(height: 6),
        pw.Text('${_stamp()}  •  ${s.router.modelName}', style: const pw.TextStyle(color: PdfColors.grey700)),
        pw.SizedBox(height: 16),
        pw.Text(L('الملخص', 'Summary'), style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
        row(L('استهلاك الدورة', 'Usage this cycle'), fmtBytes(s.usedBytes)),
        if (s.remainingBytes != null) row(L('المتبقي', 'Remaining'), fmtBytes(s.remainingBytes!)),
        row(L('متوسط يومي', 'Daily average'), fmtBytes(s.averageDaily)),
        if (s.depletionDate != null)
          row(L('الباقة هتخلص تقريباً', 'Plan runs out around'), '${s.depletionDate!.day}/${s.depletionDate!.month}'),
        row(L('أجهزة متصلة', 'Connected devices'), '${s.online.length}'),
        row(L('مدة انقطاع النت (7 أيام)', 'Internet downtime (7 days)'), L('${s.history.downtime().inMinutes} دقيقة', '${s.history.downtime().inMinutes} min')),
        pw.SizedBox(height: 16),
        pw.Text(L('آخر 7 أيام', 'Last 7 days'), style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
        for (var i = 0; i < 7; i++) row(History.dayKey(now.subtract(Duration(days: 6 - i))), fmtBytes(week[i])),
        pw.SizedBox(height: 16),
        pw.Text(L('أكتر الأجهزة اتصالاً', 'Most connected devices'), style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
        for (final (i, e) in online.take(15).indexed) row(names ? s.nameOf(e.key) : 'Device ${i + 1}', L('${e.value.inHours} س ${e.value.inMinutes % 60} د', '${e.value.inHours}h ${e.value.inMinutes % 60}m')),
      ],
    ));
    return _save('RouterCore-report-${_stamp()}.pdf', await doc.save(), L('احفظ التقرير', 'Save report'));
  }
}

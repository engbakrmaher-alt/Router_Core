import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../l10n.dart';
import '../ui.dart';
import 'common.dart';
import 'dashboard_screen.dart' show SparkPainter;

/// Big-number wall display for meetings or a second screen.
class MonitorScreen extends StatefulWidget {
  const MonitorScreen({super.key});
  @override
  State<MonitorScreen> createState() => _MonitorScreenState();
}

class _MonitorScreenState extends State<MonitorScreen> {
  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    Widget big(String label, String value, IconData i, Color c) => Expanded(
          child: Container(
            margin: const EdgeInsets.all(8),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(24), border: Border.all(color: p.border)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(i, color: c, size: 36),
              const SizedBox(height: 8),
              FittedBox(child: Text(value, style: TextStyle(fontSize: 46, fontWeight: FontWeight.w800, color: p.text))),
              Text(label, style: TextStyle(color: p.muted, fontSize: 16)),
            ]),
          ),
        );
    final ok = s.internetOk == true && s.error == null;
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 8, 0),
            child: Row(children: [
              const RouterCoreLogo(size: 34),
              const SizedBox(width: 10),
              Text(s.router.modelName, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: p.text)),
              const Spacer(),
              Pill(ok ? L('النت شغال', 'Online') : L('مشكلة', 'Problem'), ok ? p.success : p.danger, dot: true),
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
            ]),
          ),
          Expanded(
            child: Row(children: [
              big(L('تحميل', 'Download'), fmtRate(s.speed.down), Icons.south_rounded, p.primary),
              big(L('رفع', 'Upload'), fmtRate(s.speed.up), Icons.north_rounded, p.warning),
            ]),
          ),
          Expanded(
            child: Row(children: [
              big(L('أجهزة متصلة', 'Devices online'), '${s.online.length}', Icons.devices_rounded, p.primary),
              big(L('الباقة المتبقية', 'Plan left'), s.remainingBytes == null ? fmtBytes(s.usedBytes) : fmtBytes(s.remainingBytes!), Icons.data_usage_rounded, p.accent),
              big(L('حالة الشبكة', 'Health'), '${s.healthScore}%', Icons.favorite_rounded, s.healthScore >= 70 ? p.success : p.danger),
            ]),
          ),
          SizedBox(height: 100, width: double.infinity, child: Padding(padding: const EdgeInsets.all(16), child: CustomPaint(painter: SparkPainter(s.speedHistory, p.accent, p.warning)))),
        ]),
      ),
    );
  }
}

/// Network status card that can be saved as an image, with names and
/// addresses left out.
class ShareCardScreen extends StatefulWidget {
  const ShareCardScreen({super.key});
  @override
  State<ShareCardScreen> createState() => _ShareCardScreenState();
}

class _ShareCardScreenState extends State<ShareCardScreen> {
  final _key = GlobalKey();

  Future<void> _save() async {
    final b = _key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (b == null) return;
    final img = await b.toImage(pixelRatio: 3);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) return;
    final bytes = data.buffer.asUint8List();
    final path = await FilePicker.platform.saveFile(fileName: 'RouterCore-status.png', bytes: bytes);
    if (path != null && !Platform.isAndroid && !Platform.isIOS) await File(path).writeAsBytes(bytes);
    if (path != null && mounted) snack(context, L('اتحفظت الصورة', 'Image saved'));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    Widget row(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [Expanded(child: Text(k, style: TextStyle(color: p.muted))), Text(v, style: TextStyle(fontWeight: FontWeight.w800, color: p.text))]),
        );
    return SubPage(
      title: L('مشاركة حالة الشبكة', 'Share network status'),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        RepaintBoundary(
          key: _key,
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(22), border: Border.all(color: p.border)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const RouterCoreLogo(size: 30),
                const SizedBox(width: 8),
                Text('Router Core', style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                const Spacer(),
                Text(fmtClock(DateTime.now()), style: TextStyle(color: p.muted)),
              ]),
              const SizedBox(height: 12),
              row(L('النت', 'Internet'), s.internetOk == true ? L('شغال ✅', 'Up ✅') : L('مقطوع ❌', 'Down ❌')),
              row(L('حالة الشبكة', 'Health'), '${s.healthScore}%'),
              row(L('السرعة', 'Speed'), '⬇ ${fmtRate(s.speed.down)}  ⬆ ${fmtRate(s.speed.up)}'),
              row(L('الأجهزة', 'Devices'), '${s.online.length}'),
              row(L('الإشارة', 'Signal'), '${s.status?.networkType ?? ''} ${s.signal?.rsrp ?? '-'} dBm'),
              row(L('توفر النت (7 أيام)', 'Availability (7d)'), '${s.availability().toStringAsFixed(1)}%'),
              const SizedBox(height: 6),
              Text(L('من غير أسامي أجهزة أو عناوين', 'No device names or addresses'), style: TextStyle(color: p.muted, fontSize: 11)),
            ]),
          ),
        ),
        const SizedBox(height: 16),
        PrimaryButton(label: L('احفظ كصورة', 'Save as image'), icon: Icons.image_rounded, onPressed: _save),
      ]),
    );
  }
}

/// Two devices side by side.
class CompareScreen extends StatefulWidget {
  const CompareScreen({super.key});
  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  String? _a, _b;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final macs = {...s.devices.map((d) => d.mac), ...s.history.onlineTime(days: 7).keys}.toList();
    final week = s.history.onlineTime(days: 7);
    Widget col(String? mac) {
      if (mac == null) return const SizedBox();
      final d = s.devices.where((x) => x.mac == mac).firstOrNull;
      final st = s.stations[mac];
      final rows = [
        (L('الحالة', 'Status'), s.blocked.contains(mac) ? L('محظور', 'Blocked') : (d == null ? L('مش متصل', 'Offline') : L('متصل', 'Online'))),
        (L('النوع', 'Type'), kindLabel(iconFor(s, mac))),
        (L('الاتصال', 'Link'), d == null ? '-' : (d.interface == 'lan' ? L('كابل', 'Cable') : L('واي فاي', 'Wi-Fi'))),
        (L('الإشارة', 'Signal'), st?.rssi == null ? '-' : '${st!.rssi} dBm'),
        (L('سرعة الربط', 'Link rate'), st?.rateMbps == null ? '-' : '${st!.rateMbps} Mbps'),
        (L('وقت الأسبوع', 'Time this week'), week[mac] == null ? '-' : L('${week[mac]!.inHours} س', '${week[mac]!.inHours} h')),
      ];
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Icon(iconFor(s, mac), color: p.primary, size: 36),
        Text(s.nameOf(mac), textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
        const Divider(),
        for (final (k, v) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(children: [Text(k, style: TextStyle(color: p.muted, fontSize: 11.5)), Text(v, style: TextStyle(color: p.text, fontWeight: FontWeight.w700))]),
          ),
      ]);
    }

    DropdownButton<String> pick(String? v, ValueChanged<String?> on) => DropdownButton<String>(
          isExpanded: true,
          value: v,
          hint: Text(L('اختار جهاز', 'Choose a device')),
          items: [for (final m in macs) DropdownMenuItem(value: m, child: Text(s.nameOf(m), overflow: TextOverflow.ellipsis))],
          onChanged: on,
        );
    return SubPage(
      title: L('مقارنة جهازين', 'Compare devices'),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          Expanded(child: pick(_a, (v) => setState(() => _a = v))),
          const SizedBox(width: 12),
          Expanded(child: pick(_b, (v) => setState(() => _b = v))),
        ]),
        const SizedBox(height: 12),
        AppCard(
          margin: EdgeInsets.zero,
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: col(_a)),
              VerticalDivider(color: p.border),
              Expanded(child: col(_b)),
            ]),
          ),
        ),
      ]),
    );
  }
}

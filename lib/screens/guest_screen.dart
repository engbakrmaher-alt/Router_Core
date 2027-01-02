import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:qr_flutter/qr_flutter.dart';

import '../extras.dart';
import '../l10n.dart';
import '../router/router_adapter.dart';
import '../state.dart';
import '../ui.dart';
import 'common.dart';
import 'reauth.dart';

String _esc(String v) => v.replaceAllMapped(RegExp(r'([\\;,:"])'), (m) => '\\${m[1]}');

String wifiQr(WifiSettings w) => 'WIFI:T:${w.isOpen ? 'nopass' : 'WPA'};S:${_esc(w.ssid)};${w.isOpen ? '' : 'P:${_esc(w.password)};'}${w.hidden ? 'H:true;' : ''};';

/// Guest view: only how to join the Wi-Fi, no admin screens. Leaving it
/// needs the app PIN. Also prints a Wi-Fi card.
class GuestSetupScreen extends StatefulWidget {
  const GuestSetupScreen({super.key});
  @override
  State<GuestSetupScreen> createState() => _GuestSetupScreenState();
}

class _GuestSetupScreenState extends State<GuestSetupScreen> {
  WifiSettings? _w;
  String? _err;
  late final TextEditingController _phone;
  late final TextEditingController _terms;
  late final TextEditingController _note;

  @override
  void initState() {
    super.initState();
    final s = AppScope.read(context);
    final g = s.storage.readObject('guestCfg');
    _phone = TextEditingController(text: '${g['phone'] ?? ''}');
    _terms = TextEditingController(text: '${g['terms'] ?? L('الشبكة للاستخدام العادي. ممنوع التحميل الكبير. النت ممكن يتقطع في أي وقت.', 'For normal use. No large downloads. Access may end at any time.')}');
    _note = TextEditingController(text: '${g['note'] ?? ''}');
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final s = AppScope.read(context);
    try {
      _w = await s.router.wifiSettings();
    } catch (e) {
      _err = '$e';
    }
    if (mounted) setState(() {});
  }

  Future<void> _save(AppState s) => s.storage.writeObject('guestCfg', {'phone': _phone.text.trim(), 'terms': _terms.text.trim(), 'note': _note.text.trim()});

  Future<void> _pdf(AppState s) async {
    final w = _w;
    if (w == null) return;
    if (!await reauth(context, why: L('الكارت فيه باسورد الواي فاي', 'The card contains the Wi-Fi password'))) return;
    await _save(s);
    final png = await QrPainter(data: wifiQr(w), version: QrVersions.auto, gapless: true).toImageData(600);
    final font = pw.Font.ttf(await rootBundle.load('assets/fonts/Tajawal-Regular.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/Tajawal-Bold.ttf'));
    final doc = pw.Document(theme: pw.ThemeData.withFont(base: font, bold: bold));
    final dir = isEnglish ? pw.TextDirection.ltr : pw.TextDirection.rtl;
    final green = PdfColor.fromInt(0xFF1E4A2C);
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a5,
      textDirection: dir,
      build: (c) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.all(14),
          color: green,
          child: pw.Text(L('أهلاً بيك! اتصل بالواي فاي', 'Welcome! Join the Wi-Fi'), textAlign: pw.TextAlign.center, style: pw.TextStyle(color: PdfColors.white, fontSize: 20, fontWeight: pw.FontWeight.bold)),
        ),
        pw.SizedBox(height: 16),
        if (png != null) pw.Image(pw.MemoryImage(png.buffer.asUint8List()), width: 200, height: 200),
        pw.SizedBox(height: 12),
        pw.Text(L('اسم الشبكة', 'Network'), style: const pw.TextStyle(color: PdfColors.grey700)),
        pw.Text(w.ssid, style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold), textDirection: pw.TextDirection.ltr),
        if (!w.isOpen) ...[
          pw.SizedBox(height: 8),
          pw.Text(L('الباسورد', 'Password'), style: const pw.TextStyle(color: PdfColors.grey700)),
          pw.Text(w.password, style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold), textDirection: pw.TextDirection.ltr),
        ],
        pw.SizedBox(height: 14),
        pw.Text(L('وجّه كاميرا الموبايل على الكود، أو اكتب الاسم والباسورد في إعدادات الواي فاي.', 'Point your phone camera at the code, or type the name and password in Wi-Fi settings.'), textAlign: pw.TextAlign.center),
        if (_note.text.trim().isNotEmpty) ...[pw.SizedBox(height: 8), pw.Text(_note.text.trim(), textAlign: pw.TextAlign.center)],
        if (_terms.text.trim().isNotEmpty) ...[pw.SizedBox(height: 10), pw.Text(_terms.text.trim(), textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700))],
        if (_phone.text.trim().isNotEmpty) ...[pw.SizedBox(height: 10), pw.Text('${L('للمساعدة', 'Help')}: ${_phone.text.trim()}', style: pw.TextStyle(fontWeight: pw.FontWeight.bold))],
      ]),
    ));
    final bytes = Uint8List.fromList(await doc.save());
    final path = await FilePicker.platform.saveFile(fileName: 'WiFi-card.pdf', bytes: bytes);
    if (path != null && !Platform.isAndroid && !Platform.isIOS) await File(path).writeAsBytes(bytes);
    if (path != null && mounted) snack(context, L('الكارت اتحفظ، اطبعه', 'Card saved; print it'));
  }

  Future<void> _start(AppState s) async {
    if (_w == null) return;
    await _save(s);
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => GuestView(wifi: _w!, phone: _phone.text.trim(), terms: _terms.text.trim(), note: _note.text.trim(), site: Extras.site(s)['short']?.toString() ?? '')));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    return SubPage(
      title: L('وضع الضيوف', 'Guest mode'),
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        PageHeading(L('وضع', 'Guest'), L('شاشة بتعرض طريقة الاتصال بس، من غير أي إعدادات. ينفع لموظف الاستقبال.', 'A screen with joining instructions only, no settings. Good for a reception desk.'),
            highlight: L('الضيوف', 'mode')),
        if (_err != null) ErrorBox(_err!),
        AppCard(
          child: Column(children: [
            TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: L('رقم للمساعدة (اختياري)', 'Help number (optional)'))),
            const SizedBox(height: 8),
            TextField(controller: _note, decoration: InputDecoration(labelText: L('ملاحظة للزوار (اختياري)', 'Note for visitors (optional)'))),
            const SizedBox(height: 8),
            TextField(controller: _terms, maxLines: 3, decoration: InputDecoration(labelText: L('شروط الاستخدام', 'Terms of use'))),
          ]),
        ),
        AppCard(
          child: Column(children: [
            PrimaryButton(label: L('افتح شاشة الضيوف', 'Open the guest screen'), icon: Icons.co_present_rounded, onPressed: _w == null ? null : () => _start(s)),
            const SizedBox(height: 8),
            PrimaryButton(label: L('كارت واي فاي للطباعة (PDF)', 'Printable Wi-Fi card (PDF)'), outlined: true, icon: Icons.print_rounded, onPressed: _w == null ? null : () => _pdf(s)),
            const SizedBox(height: 8),
            Text(
                L('الموديل ده عنده شبكة واحدة، فالضيوف بيدخلوا على شبكتك الأساسية. لو عايز تفصلهم، غيّر الباسورد بعد ما يمشوا أو اقطع النت عن أجهزتهم.',
                    'This model has one network, so guests join your main one. To separate them, change the password after they leave or block their devices.'),
                style: TextStyle(color: p.muted, fontSize: 12, height: 1.5)),
          ]),
        ),
      ]),
    );
  }
}

class GuestView extends StatelessWidget {
  final WifiSettings wifi;
  final String phone, terms, note, site;
  const GuestView({super.key, required this.wifi, required this.phone, required this.terms, required this.note, required this.site});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await reauth(context, why: L('للخروج من وضع الضيوف', 'To leave guest mode')) && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: p.header,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(children: [
                  Text(site.isEmpty ? L('أهلاً بيك', 'Welcome') : L('أهلاً بيك في $site', 'Welcome to $site'),
                      style: TextStyle(color: p.onHeader, fontSize: 26, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                    child: QrImageView(data: wifiQr(wifi), size: 240, backgroundColor: Colors.white),
                  ),
                  const SizedBox(height: 18),
                  Text(L('اسم الشبكة', 'Network'), style: TextStyle(color: p.onHeader.withValues(alpha: 0.7))),
                  SelectableText(wifi.ssid, style: TextStyle(color: p.onHeader, fontSize: 22, fontWeight: FontWeight.w800)),
                  if (!wifi.isOpen) ...[
                    const SizedBox(height: 10),
                    Text(L('الباسورد', 'Password'), style: TextStyle(color: p.onHeader.withValues(alpha: 0.7))),
                    SelectableText(wifi.password, style: TextStyle(color: p.onHeader, fontSize: 22, fontWeight: FontWeight.w800)),
                  ],
                  const SizedBox(height: 16),
                  Text(L('وجّه كاميرا موبايلك على الكود عشان تتصل على طول.', 'Point your phone camera at the code to join at once.'),
                      textAlign: TextAlign.center, style: TextStyle(color: p.onHeader, height: 1.5)),
                  if (note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(note, textAlign: TextAlign.center, style: TextStyle(color: p.accent, fontWeight: FontWeight.w700))),
                  if (terms.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 14), child: Text(terms, textAlign: TextAlign.center, style: TextStyle(color: p.onHeader.withValues(alpha: 0.7), fontSize: 12.5, height: 1.5))),
                  if (phone.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 14), child: Text('${L('للمساعدة', 'Help')}: $phone', style: TextStyle(color: p.onHeader, fontWeight: FontWeight.w800))),
                  const SizedBox(height: 24),
                  Text(L('للخروج: زرار الرجوع ورمز التطبيق', 'To exit: back button and app PIN'), style: TextStyle(color: p.onHeader.withValues(alpha: 0.4), fontSize: 11)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

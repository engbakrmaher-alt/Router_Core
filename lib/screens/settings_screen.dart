import 'package:flutter/material.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n.dart';
import '../prefs.dart';
import '../services/updater.dart';
import '../ui.dart';
import 'common.dart';
import 'diagnostics_screen.dart';
import 'home_layout_screen.dart';
import 'lock_screen.dart';
import 'remote_screen.dart';
import 'report_screen.dart';
import 'restart_screen.dart';
import 'sites_screen.dart';
import 'login_screen.dart';

class SettingsScreen extends StatefulWidget {
  final bool openUpdate;
  const SettingsScreen({super.key, this.openUpdate = false});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _checking = false;
  bool _lockOn = false;
  AppUpdate? _update;
  String? _msg;

  @override
  void initState() {
    super.initState();
    if (widget.openUpdate) WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    AppLock.enabled.then((v) {
      if (mounted) setState(() => _lockOn = v);
    });
  }

  Future<String?> _askPin(String title) async {
    final c = TextEditingController();
    final r = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          maxLength: 6,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(labelText: tr('4 لـ 6 أرقام')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(d, c.text), child: Text(tr('تمام'))),
        ],
      ),
    );
    if (r == null || !RegExp(r'^\d{4,6}$').hasMatch(r)) return null;
    return r;
  }

  Future<void> _toggleLock(bool on) async {
    if (on) {
      final a = await _askPin(tr('اختار رقم سري'));
      if (a == null) return;
      final b = await _askPin(tr('اكتبه تاني'));
      if (b != a) {
        if (mounted) snack(context, tr('الرقمين مش زي بعض'), error: true);
        return;
      }
      await AppLock.setPin(a);
    } else {
      final a = await _askPin(tr('اكتب الرقم السري الحالي'));
      if (a == null || !await AppLock.check(a)) {
        if (mounted) snack(context, tr('الرقم غلط'), error: true);
        return;
      }
      await AppLock.disable();
    }
    setState(() => _lockOn = on);
  }

  Future<void> _backup() async {
    final s = AppScope.read(context);
    final bytes = Uint8List.fromList(utf8.encode(JsonEncoder.withIndent('  ').convert(s.storage.exportAll())));
    final now = DateTime.now();
    final name = 'RouterCore-backup-${now.year}-${now.month}-${now.day}.json';
    try {
      final path = await FilePicker.platform.saveFile(dialogTitle: tr('احفظ النسخة الاحتياطية'), fileName: name, bytes: bytes);
      if (path == null) return;
      if (!Platform.isAndroid && !Platform.isIOS) await File(path).writeAsBytes(bytes);
      if (mounted) snack(context, tr('النسخة اتحفظت'));
    } catch (e) {
      if (mounted) snack(context, trf('الحفظ فشل: {0}', [e]), error: true);
    }
  }

  Future<void> _restore() async {
    final s = AppScope.read(context);
    try {
      final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
      final data = r?.files.single.bytes;
      if (data == null) return;
      final n = await s.storage.importAll(jsonDecode(utf8.decode(data)) as Map<String, dynamic>);
      if (mounted) {
        await confirmDialog(context, tr('اترجعت'), trf('رجّعنا {0} إعداد. اقفل التطبيق وافتحه تاني عشان كل حاجة تظهر.', [n]), ok: tr('تمام'));
      }
    } catch (e) {
      if (mounted) snack(context, '$e', error: true);
    }
  }

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _msg = null;
    });
    try {
      final u = await Updater.check();
      setState(() {
        _update = u;
        _msg = u == null ? tr('عندك آخر نسخة') : null;
      });
    } catch (e) {
      setState(() => _msg = '$e');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _download() async {
    final u = _update;
    if (u == null) return;
    final ok = await launchUrl(Uri.parse(u.downloadUrl), mode: LaunchMode.externalApplication);
    if (!ok && mounted) snack(context, tr('مش قادر أفتح اللينك'), error: true);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final u = _update;

    return SubPage(
      title: tr('الإعدادات'),
      body: ListView(padding: EdgeInsets.only(top: 12, bottom: 30), children: [
        SectionTitle(tr('التحديث')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              IconTile(Icons.system_update_rounded, color: p.primary),
              SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Router Core ${Updater.versionName}.${Updater.currentBuild}',
                      style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                  Text(u != null ? trf('متاح: {0}', [u.tag]) : (_msg ?? tr('دوس "دوّر على تحديث"')),
                      style: TextStyle(color: u != null ? p.success : p.muted, fontSize: 12.5)),
                ]),
              ),
            ]),
            if (u != null && u.notes.trim().isNotEmpty) ...[
              SizedBox(height: 10),
              Text(u.notes.trim(), maxLines: 8, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.muted, fontSize: 12.5, height: 1.5)),
            ],
            SizedBox(height: 12),
            u == null
                ? PrimaryButton(label: tr('دوّر على تحديث'), icon: Icons.refresh_rounded, busy: _checking, onPressed: _check)
                : PrimaryButton(label: tr('نزّل التحديث'), icon: Icons.download_rounded, onPressed: _download),
            if (u != null) ...[
              SizedBox(height: 8),
              Text(
                Theme.of(context).platform == TargetPlatform.windows
                    ? tr('هينزل ملف zip: اقفل التطبيق، فك الضغط فوق الفولدر القديم، وافتحه تاني.')
                    : tr('هينزل ملف APK: افتحه من الإشعارات واختار "تحديث". بياناتك هتفضل زي ما هي.'),
                style: TextStyle(color: p.muted, fontSize: 12, height: 1.5),
              ),
            ],
          ]),
        ),
        SectionTitle(tr('الحماية والبيانات')),
        AppCard(
          child: Row(children: [
            IconTile(Icons.lock_rounded, color: p.primary),
            SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('قفل التطبيق'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                Text(tr('رقم سري، وبصمة لو جهازك بيدعمها'), style: TextStyle(color: p.muted, fontSize: 12.5)),
              ]),
            ),
            Switch(value: _lockOn, onChanged: _toggleLock),
          ]),
        ),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              IconTile(Icons.backup_rounded, color: p.primary),
              SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('نسخة احتياطية'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                  Text(tr('الأسامي والملفات والمواعيد والإعدادات. من غير باسوردات.'), style: TextStyle(color: p.muted, fontSize: 12.5)),
                ]),
              ),
            ]),
            SizedBox(height: 10),
            Row(children: [
              Expanded(child: PrimaryButton(outlined: true, label: tr('احفظ نسخة'), icon: Icons.save_alt_rounded, onPressed: _backup)),
              SizedBox(width: 8),
              Expanded(child: PrimaryButton(outlined: true, label: tr('رجّع نسخة'), icon: Icons.restore_rounded, onPressed: _restore)),
            ]),
          ]),
        ),
        SectionTitle(tr('أدوات إضافية')),
        AppCard(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AppScope(state: s, child: RestartScreen()))),
          child: Row(children: [
            IconTile(Icons.restart_alt_rounded, color: p.primary),
            SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('ريستارت تلقائي للراوتر'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                Text(tr('من الراوتر نفسه، شغال حتى والتطبيق مقفول'), style: TextStyle(color: p.muted, fontSize: 12.5)),
              ]),
            ),
            ForwardChevron(color: p.muted),
          ]),
        ),
        AppCard(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AppScope(state: s, child: SitesScreen()))),
          child: Row(children: [
            IconTile(Icons.public_off_rounded, color: p.primary),
            SizedBox(width: 12),
            Expanded(child: Text(tr('حجب المواقع'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
            ForwardChevron(color: p.muted),
          ]),
        ),
        AppCard(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AppScope(state: s, child: ReportScreen()))),
          child: Row(children: [
            IconTile(Icons.insights_rounded, color: p.primary),
            SizedBox(width: 12),
            Expanded(child: Text(tr('التقرير الأسبوعي'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
            ForwardChevron(color: p.muted),
          ]),
        ),
        AppCard(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AppScope(state: s, child: RemoteScreen()))),
          child: Row(children: [
            IconTile(Icons.send_rounded, color: p.primary),
            SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('التحكم من بره البيت'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                Text(s.remote.running ? tr('شغال عن طريق تليجرام') : tr('عن طريق بوت تليجرام بتاعك'), style: TextStyle(color: p.muted, fontSize: 12.5)),
              ]),
            ),
            ForwardChevron(color: p.muted),
          ]),
        ),
        SectionTitle(L('الشكل واللغة', 'Look & language')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(L('الوضع', 'Mode'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
            SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<ThemeMode>(
                segments: [
                  ButtonSegment(value: ThemeMode.light, icon: Icon(Icons.light_mode_rounded), label: Text(L('فاتح', 'Light'))),
                  ButtonSegment(value: ThemeMode.dark, icon: Icon(Icons.dark_mode_rounded), label: Text(L('ليلي', 'Dark'))),
                  ButtonSegment(value: ThemeMode.system, icon: Icon(Icons.brightness_auto_rounded), label: Text(L('تلقائي', 'Auto'))),
                ],
                selected: {Prefs.themeMode.value},
                onSelectionChanged: (v) {
                  Prefs.themeMode.value = v.first;
                  Prefs.save();
                  setState(() {});
                },
              ),
            ),
            SizedBox(height: 16),
            Text(L('الألوان', 'Colours'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
            SizedBox(height: 10),
            Wrap(spacing: 12, runSpacing: 12, children: [
              for (final e in kThemes.entries)
                InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () {
                    Prefs.themeId.value = e.key;
                    Prefs.save();
                    setState(() {});
                  },
                  child: Column(children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(colors: [e.value.light.header, e.value.light.accent]),
                        border: Border.all(color: Prefs.themeId.value == e.key ? p.text : Colors.transparent, width: 3),
                      ),
                      child: Prefs.themeId.value == e.key ? Icon(Icons.check_rounded, color: Colors.white) : null,
                    ),
                    SizedBox(height: 4),
                    Text(isEnglish ? e.value.en : e.value.ar, style: TextStyle(fontSize: 11.5, color: p.muted)),
                  ]),
                ),
            ]),
            SizedBox(height: 16),
            Text(L('اللغة', 'Language'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
            SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'ar', label: Text(tr('العربية'))),
                  ButtonSegment(value: 'en', label: Text('English')),
                ],
                selected: {appLang.value},
                onSelectionChanged: (v) {
                  appLang.value = v.first;
                  Prefs.save();
                  rebuildAll(context);
                },
              ),
            ),
          ]),
        ),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(L('طريقة العرض', 'Display mode'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
            SizedBox(height: 4),
            Text(
              Prefs.pro.value
                  ? L('الاحترافي: كل التفاصيل الفنية (MAC، الإشارة، المعالج، الرسايل، السجل).', 'Pro: all technical details (MAC, signal, CPU, SMS, log).')
                  : L('المبسط: الحاجات المهمة بس من غير تفاصيل فنية.', 'Simple: only what matters, no technical details.'),
              style: TextStyle(color: p.muted, fontSize: 12.5, height: 1.5),
            ),
            SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<bool>(
                segments: [
                  ButtonSegment(value: false, icon: Icon(Icons.auto_awesome_rounded), label: Text(L('مبسط', 'Simple'))),
                  ButtonSegment(value: true, icon: Icon(Icons.engineering_rounded), label: Text(L('احترافي', 'Pro'))),
                ],
                selected: {Prefs.pro.value},
                onSelectionChanged: (v) {
                  Prefs.pro.value = v.first;
                  Prefs.save();
                  rebuildAll(context);
                  setState(() {});
                },
              ),
            ),
          ]),
        ),
        AppCard(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AppScope(state: s, child: HomeLayoutScreen()))),
          child: Row(children: [
            IconTile(Icons.dashboard_customize_outlined, color: p.primary),
            SizedBox(width: 12),
            Expanded(child: Text(L('تخصيص الرئيسية', 'Customize home'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
            ForwardChevron(color: p.muted),
          ]),
        ),
        SectionTitle(tr('الراوتر')),
        AppCard(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => DiagnosticsScreen())),
          child: Row(children: [
            IconTile(Icons.bug_report_outlined, color: p.primary),
            SizedBox(width: 12),
            Expanded(child: Text(tr('سجل التشخيص'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
            ForwardChevron(color: p.muted),
          ]),
        ),
        AppCard(
          onTap: () async {
            final ok = await confirmDialog(context, tr('خروج؟'), tr('هتخرج من الراوتر. الباسورد المحفوظ هيفضل محفوظ.'));
            if (ok != true) return;
            s.stop();
            await s.router.logout();
            if (!context.mounted) return;
            Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => LoginScreen(storage: s.storage, autoLogin: false)), (_) => false);
          },
          child: Row(children: [
            IconTile(Icons.logout_rounded, color: p.danger),
            SizedBox(width: 12),
            Expanded(child: Text(tr('خروج'), style: TextStyle(fontWeight: FontWeight.w800, color: p.danger))),
          ]),
        ),
        Padding(
          padding: EdgeInsets.all(20),
          child: Text('Router Core • ${s.router.modelName} • ${s.storage.host}',
              textAlign: TextAlign.center, style: TextStyle(color: p.muted, fontSize: 12)),
        ),
      ]),
    );
  }
}

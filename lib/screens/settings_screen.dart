import 'package:flutter/material.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../main.dart' show themeMode;
import '../services/updater.dart';
import '../ui.dart';
import 'common.dart';
import 'diagnostics_screen.dart';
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
          decoration: const InputDecoration(labelText: '4 لـ 6 أرقام'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('تمام')),
        ],
      ),
    );
    if (r == null || !RegExp(r'^\d{4,6}$').hasMatch(r)) return null;
    return r;
  }

  Future<void> _toggleLock(bool on) async {
    if (on) {
      final a = await _askPin('اختار رقم سري');
      if (a == null) return;
      final b = await _askPin('اكتبه تاني');
      if (b != a) {
        if (mounted) snack(context, 'الرقمين مش زي بعض', error: true);
        return;
      }
      await AppLock.setPin(a);
    } else {
      final a = await _askPin('اكتب الرقم السري الحالي');
      if (a == null || !await AppLock.check(a)) {
        if (mounted) snack(context, 'الرقم غلط', error: true);
        return;
      }
      await AppLock.disable();
    }
    setState(() => _lockOn = on);
  }

  Future<void> _backup() async {
    final s = AppScope.read(context);
    final bytes = Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent('  ').convert(s.storage.exportAll())));
    final now = DateTime.now();
    final name = 'RouterCore-backup-${now.year}-${now.month}-${now.day}.json';
    try {
      final path = await FilePicker.platform.saveFile(dialogTitle: 'احفظ النسخة الاحتياطية', fileName: name, bytes: bytes);
      if (path == null) return;
      if (!Platform.isAndroid && !Platform.isIOS) await File(path).writeAsBytes(bytes);
      if (mounted) snack(context, 'النسخة اتحفظت');
    } catch (e) {
      if (mounted) snack(context, 'الحفظ فشل: $e', error: true);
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
        await confirmDialog(context, 'اترجعت', 'رجّعنا $n إعداد. اقفل التطبيق وافتحه تاني عشان كل حاجة تظهر.', ok: 'تمام');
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
        _msg = u == null ? 'عندك آخر نسخة' : null;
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
    if (!ok && mounted) snack(context, 'مش قادر أفتح اللينك', error: true);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final dark = themeMode.value == ThemeMode.dark;
    final u = _update;

    return SubPage(
      title: 'الإعدادات',
      body: ListView(padding: const EdgeInsets.only(top: 12, bottom: 30), children: [
        const SectionTitle('التحديث'),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              IconTile(Icons.system_update_rounded, color: p.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Router Core ${Updater.versionName}.${Updater.currentBuild}',
                      style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                  Text(u != null ? 'متاح: ${u.tag}' : (_msg ?? 'دوس "دوّر على تحديث"'),
                      style: TextStyle(color: u != null ? p.success : p.muted, fontSize: 12.5)),
                ]),
              ),
            ]),
            if (u != null && u.notes.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(u.notes.trim(), maxLines: 8, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.muted, fontSize: 12.5, height: 1.5)),
            ],
            const SizedBox(height: 12),
            u == null
                ? PrimaryButton(label: 'دوّر على تحديث', icon: Icons.refresh_rounded, busy: _checking, onPressed: _check)
                : PrimaryButton(label: 'نزّل التحديث', icon: Icons.download_rounded, onPressed: _download),
            if (u != null) ...[
              const SizedBox(height: 8),
              Text(
                Theme.of(context).platform == TargetPlatform.windows
                    ? 'هينزل ملف zip: اقفل التطبيق، فك الضغط فوق الفولدر القديم، وافتحه تاني.'
                    : 'هينزل ملف APK: افتحه من الإشعارات واختار "تحديث". بياناتك هتفضل زي ما هي.',
                style: TextStyle(color: p.muted, fontSize: 12, height: 1.5),
              ),
            ],
          ]),
        ),
        const SectionTitle('الحماية والبيانات'),
        AppCard(
          child: Row(children: [
            IconTile(Icons.lock_rounded, color: p.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('قفل التطبيق', style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                Text('رقم سري، وبصمة لو جهازك بيدعمها', style: TextStyle(color: p.muted, fontSize: 12.5)),
              ]),
            ),
            Switch(value: _lockOn, onChanged: _toggleLock),
          ]),
        ),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              IconTile(Icons.backup_rounded, color: p.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('نسخة احتياطية', style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                  Text('الأسامي والملفات والمواعيد والإعدادات. من غير باسوردات.', style: TextStyle(color: p.muted, fontSize: 12.5)),
                ]),
              ),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: PrimaryButton(outlined: true, label: 'احفظ نسخة', icon: Icons.save_alt_rounded, onPressed: _backup)),
              const SizedBox(width: 8),
              Expanded(child: PrimaryButton(outlined: true, label: 'رجّع نسخة', icon: Icons.restore_rounded, onPressed: _restore)),
            ]),
          ]),
        ),
        const SectionTitle('أدوات إضافية'),
        AppCard(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AppScope(state: s, child: const RestartScreen()))),
          child: Row(children: [
            IconTile(Icons.restart_alt_rounded, color: p.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('ريستارت تلقائي للراوتر', style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                Text('من الراوتر نفسه، شغال حتى والتطبيق مقفول', style: TextStyle(color: p.muted, fontSize: 12.5)),
              ]),
            ),
            Icon(Icons.chevron_left_rounded, color: p.muted),
          ]),
        ),
        AppCard(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AppScope(state: s, child: const SitesScreen()))),
          child: Row(children: [
            IconTile(Icons.public_off_rounded, color: p.primary),
            const SizedBox(width: 12),
            Expanded(child: Text('حجب المواقع', style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
            Icon(Icons.chevron_left_rounded, color: p.muted),
          ]),
        ),
        AppCard(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AppScope(state: s, child: const ReportScreen()))),
          child: Row(children: [
            IconTile(Icons.insights_rounded, color: p.primary),
            const SizedBox(width: 12),
            Expanded(child: Text('التقرير الأسبوعي', style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
            Icon(Icons.chevron_left_rounded, color: p.muted),
          ]),
        ),
        AppCard(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AppScope(state: s, child: const RemoteScreen()))),
          child: Row(children: [
            IconTile(Icons.send_rounded, color: p.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('التحكم من بره البيت', style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                Text(s.remote.running ? 'شغال عن طريق تليجرام' : 'عن طريق بوت تليجرام بتاعك', style: TextStyle(color: p.muted, fontSize: 12.5)),
              ]),
            ),
            Icon(Icons.chevron_left_rounded, color: p.muted),
          ]),
        ),
        const SectionTitle('الشكل'),
        AppCard(
          child: Row(children: [
            IconTile(dark ? Icons.dark_mode_rounded : Icons.light_mode_rounded, color: p.primary),
            const SizedBox(width: 12),
            Expanded(child: Text('الوضع الليلي', style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
            Switch(
              value: dark,
              onChanged: (v) async {
                themeMode.value = v ? ThemeMode.dark : ThemeMode.light;
                await s.storage.setDarkMode(v);
                setState(() {});
              },
            ),
          ]),
        ),
        AppCard(
          child: Row(children: [
            IconTile(Icons.translate_rounded, color: p.primary),
            const SizedBox(width: 12),
            Expanded(child: Text('اللغة', style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
            Text('العربية', style: TextStyle(color: p.muted)),
          ]),
        ),
        const SectionTitle('الراوتر'),
        AppCard(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DiagnosticsScreen())),
          child: Row(children: [
            IconTile(Icons.bug_report_outlined, color: p.primary),
            const SizedBox(width: 12),
            Expanded(child: Text('سجل التشخيص', style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
            Icon(Icons.chevron_left_rounded, color: p.muted),
          ]),
        ),
        AppCard(
          onTap: () async {
            final ok = await confirmDialog(context, 'خروج؟', 'هتخرج من الراوتر. الباسورد المحفوظ هيفضل محفوظ.');
            if (ok != true) return;
            s.stop();
            await s.router.logout();
            if (!context.mounted) return;
            Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => LoginScreen(storage: s.storage, autoLogin: false)), (_) => false);
          },
          child: Row(children: [
            IconTile(Icons.logout_rounded, color: p.danger),
            const SizedBox(width: 12),
            Expanded(child: Text('خروج', style: TextStyle(fontWeight: FontWeight.w800, color: p.danger))),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.all(20),
          child: Text('Router Core • ${s.router.modelName} • ${s.storage.host}',
              textAlign: TextAlign.center, style: TextStyle(color: p.muted, fontSize: 12)),
        ),
      ]),
    );
  }
}

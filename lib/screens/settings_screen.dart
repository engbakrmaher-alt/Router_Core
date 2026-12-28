import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../main.dart' show themeMode;
import '../services/updater.dart';
import '../ui.dart';
import 'common.dart';
import 'diagnostics_screen.dart';
import 'login_screen.dart';

class SettingsScreen extends StatefulWidget {
  final bool openUpdate;
  const SettingsScreen({super.key, this.openUpdate = false});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _checking = false;
  AppUpdate? _update;
  String? _msg;

  @override
  void initState() {
    super.initState();
    if (widget.openUpdate) WidgetsBinding.instance.addPostFrameCallback((_) => _check());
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

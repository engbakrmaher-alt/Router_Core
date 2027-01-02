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
import '../services/router_backup.dart';
import '../state.dart';
import '../storage.dart';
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

  Widget _switchRow(BuildContext context, IconData icon, String title, String sub, bool v, ValueChanged<bool> on) {
    final p = context.pal;
    return Row(children: [
      IconTile(icon, color: p.primary),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
          Text(sub, style: TextStyle(color: p.muted, fontSize: 12.5)),
        ]),
      ),
      Switch(value: v, onChanged: on),
    ]);
  }

  Future<void> _restoreRouter(BuildContext context) async {
    final s = AppScope.read(context);
    Map<String, dynamic>? j;
    try {
      j = await RouterBackup.pick();
    } catch (e) {
      if (context.mounted) snack(context, '$e', error: true);
      return;
    }
    if (j == null || !context.mounted) return;
    final names = {
      'urls': L('المواقع المحجوبة', 'Blocked sites'),
      'leases': L('العناوين الثابتة', 'Fixed IPs'),
      'restart': L('الريستارت التلقائي', 'Scheduled restart'),
      'blocked': L('الأجهزة المحظورة', 'Blocked devices'),
      'wifi': L('الواي فاي (اسم وباسورد)', 'Wi-Fi (name & password)'),
    };
    final avail = {for (final k in names.keys) if (j[k] != null) k};
    final picked = {...avail}..remove('wifi');
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text(L('ترجّع إيه؟', 'Restore what?')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(L('من ${j!['model']} • ${'${j['saved']}'.split('T').first}', 'From ${j['model']} • ${'${j['saved']}'.split('T').first}')),
            for (final k in avail)
              CheckboxListTile(
                value: picked.contains(k),
                title: Text(names[k]!),
                onChanged: (v) => set(() => v == true ? picked.add(k) : picked.remove(k)),
              ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(L('إلغاء', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(L('رجّع', 'Restore'))),
          ],
        ),
      ),
    );
    if (ok != true || picked.isEmpty || !context.mounted) return;
    try {
      final done = await RouterBackup.restore(s, j, picked);
      if (context.mounted) snack(context, L('اترجع: ${done.join('، ')}', 'Restored: ${done.join(', ')}'));
    } catch (e) {
      if (context.mounted) snack(context, '$e', error: true);
    }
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
      if (data.length > AppStorage.maxImportBytes) {
        throw L('الملف كبير قوي (${(data.length / 1048576).toStringAsFixed(1)} ميجا). الحد 8 ميجا.', 'The file is too large (${(data.length / 1048576).toStringAsFixed(1)} MB). The limit is 8 MB.');
      }
      final decoded = jsonDecode(utf8.decode(data));
      if (decoded is! Map) throw L('الملف ده مش JSON سليم', 'This is not a valid JSON file');
      final j = Map<String, dynamic>.from(decoded);
      final unknown = AppStorage.unknownFields(j);
      if (unknown.isNotEmpty && mounted) {
        final go = await confirmDialog(context, L('حقول مش معروفة', 'Unknown fields'),
            L('الملف فيه حقول التطبيق مش عارفها وهيتجاهلها: ${unknown.join(', ')}. تكمل؟', 'The file has fields the app doesn\'t know and will ignore: ${unknown.join(', ')}. Continue?'));
        if (go != true) return;
      }
      final n = await s.storage.importAll(j);
      final skipped = s.storage.lastImportSkipped;
      if (mounted) {
        await confirmDialog(
            context,
            tr('اترجعت'),
            trf('رجّعنا {0} إعداد. اقفل التطبيق وافتحه تاني عشان كل حاجة تظهر.', [n]) +
                (skipped.isEmpty ? '' : L('\n\nاتجاهلنا ${skipped.length}:\n${skipped.take(10).join('\n')}', '\n\nSkipped ${skipped.length}:\n${skipped.take(10).join('\n')}')),
            ok: tr('تمام'));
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
          child: Column(children: [
            _switchRow(context, Icons.visibility_off_rounded, L('إخفاء البيانات الحساسة', 'Hide sensitive data'),
                L('يخفي أجزاء من الـ MAC والـ IP في الشاشات', 'Masks parts of MAC and IP addresses on screen'), Prefs.privacy.value, (v) {
              Prefs.privacy.value = v;
              Prefs.save();
              rebuildAll(context);
              setState(() {});
            }),
            Divider(color: p.border),
            _switchRow(context, Icons.gpp_bad_rounded, L('احظر أي جهاز غريب تلقائياً', 'Auto-block unknown devices'),
                L('أي جهاز جديد يدخل يتقطع عنه النت لحد ما توافق عليه. خلي بالك لو الراوتر مشترك.', 'Any new device is cut off until you approve it. Careful on a shared router.'),
                s.autoBlockUnknown, (v) async {
              if (v &&
                  await confirmDialog(context, L('تأكيد', 'Confirm'),
                          L('أي ضيف أو جهاز جديد مش هيشتغل عليه النت لحد ما تفتحه بنفسك. متأكد؟', 'Guests and new devices will have no internet until you allow them. Sure?'),
                          danger: true) !=
                      true) {
                return;
              }
              await s.setAutoBlockUnknown(v);
              setState(() {});
            }),
          ]),
        ),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(L('أنواع التنبيهات', 'Alert types'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
            for (final (t, label) in [
              ('newDevice', L('جهاز جديد اتصل', 'New device joined')),
              ('usage', L('الباقة والحد اليومي', 'Plan & daily limit')),
              ('anomaly', L('استهلاك غير عادي', 'Unusual usage')),
              ('outage', L('النت فصل', 'Internet down')),
              ('configChange', L('حد غيّر إعدادات الراوتر', 'Router settings changed')),
            ])
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(label, style: TextStyle(color: p.text)),
                value: s.notifyOn(t),
                onChanged: (v) => s.setNotify(t, v),
              ),
          ]),
        ),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              IconTile(Icons.settings_backup_restore_rounded, color: p.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(L('نسخة من إعدادات الراوتر', 'Router settings backup'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                  Text(L('الواي فاي، المواقع المحجوبة، العناوين الثابتة، الريستارت والمحظورين. الملف فيه باسورد الواي فاي، احفظه في مكان آمن.',
                          'Wi-Fi, blocked sites, fixed IPs, restart and blocked devices. The file contains the Wi-Fi password; keep it safe.'),
                      style: TextStyle(color: p.muted, fontSize: 12.5)),
                ]),
              ),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: PrimaryButton(
                  outlined: true,
                  label: L('احفظ', 'Save'),
                  icon: Icons.save_alt_rounded,
                  onPressed: () async {
                    try {
                      if (await RouterBackup.save(s) && context.mounted) snack(context, L('اتحفظت', 'Saved'));
                    } catch (e) {
                      if (context.mounted) snack(context, '$e', error: true);
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: PrimaryButton(outlined: true, label: L('رجّع', 'Restore'), icon: Icons.restore_rounded, onPressed: () => _restoreRouter(context))),
            ]),
          ]),
        ),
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
        SectionTitle(L('أمان وخصوصية متقدم', 'Advanced privacy & safety')),
        AppCard(
          child: Column(children: [
            _switchRow(context, Icons.visibility_rounded, L('وضع القراءة فقط', 'Read-only mode'),
                L('التطبيق يعرض بس ومش هيغيّر أي حاجة في الراوتر', 'The app only shows data and never changes the router'), Prefs.readOnly.value, (v) {
              Prefs.readOnly.value = v;
              Prefs.save();
              setState(() {});
            }),
            Divider(color: p.border),
            Row(children: [
              IconTile(Icons.timer_outlined, color: p.primary),
              const SizedBox(width: 12),
              Expanded(child: Text(L('قفل تلقائي بعد عدم استخدام', 'Auto-lock after idle'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
              DropdownButton<int>(
                value: [1, 2, 5, 15, 0].contains(Prefs.idleLockMinutes) ? Prefs.idleLockMinutes : 2,
                items: [for (final m in const [1, 2, 5, 15, 0]) DropdownMenuItem(value: m, child: Text(m == 0 ? L('أبداً', 'Never') : L('$m د', '$m min')))],
                onChanged: (v) {
                  Prefs.idleLockMinutes = v ?? 2;
                  Prefs.save();
                  setState(() {});
                },
              ),
            ]),
            Row(children: [
              IconTile(Icons.auto_delete_outlined, color: p.primary),
              const SizedBox(width: 12),
              Expanded(child: Text(L('مدة الاحتفاظ بالسجلات', 'Keep logs for'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
              DropdownButton<int>(
                value: [7, 30, 90, 365].contains(Prefs.retentionDays) ? Prefs.retentionDays : 30,
                items: [for (final d in const [7, 30, 90, 365]) DropdownMenuItem(value: d, child: Text(L('$d يوم', '$d days')))],
                onChanged: (v) {
                  Prefs.retentionDays = v ?? 30;
                  Prefs.save();
                  setState(() {});
                },
              ),
            ]),
            Divider(color: p.border),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () async {
                  final ok = await confirmDialog(context, L('امسح كل البيانات؟', 'Delete all data?'),
                      L('هيتمسح كل حاجة محفوظة على الجهاز ده: الباسوردات والأسامي والملفات والسجلات والإعدادات. مش هينفع ترجّعها إلا من نسخة احتياطية.',
                          'Everything saved on this device is deleted: passwords, names, profiles, logs and settings. Only a backup can bring it back.'),
                      ok: L('امسح', 'Delete'), danger: true);
                  if (ok != true || !context.mounted) return;
                  s.stop();
                  await s.storage.wipeAll();
                  if (!context.mounted) return;
                  Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => LoginScreen(storage: s.storage, autoLogin: false)), (_) => false);
                },
                icon: Icon(Icons.delete_forever_rounded, color: p.danger),
                label: Text(L('امسح كل بيانات التطبيق من الجهاز ده', 'Delete all app data from this device'), style: TextStyle(color: p.danger)),
              ),
            ),
          ]),
        ),
        SectionTitle(L('العرض والبيانات', 'Display & data')),
        AppCard(
          child: Column(children: [
            _switchRow(context, Icons.data_saver_on_rounded, L('وضع توفير البيانات', 'Data saver'),
                L('تحديث أبطأ على خطوط محدودة أو بطارية ضعيفة', 'Slower refresh on limited connections or low battery'), Prefs.lowData, (v) {
              Prefs.lowData = v;
              Prefs.save();
              s.applyDataMode();
              setState(() {});
            }),
            _switchRow(context, Icons.animation_rounded, L('تقليل الحركة', 'Reduce motion'), L('من غير أنيميشن', 'No animations'), Prefs.reduceMotion.value, (v) {
              Prefs.reduceMotion.value = v;
              Prefs.save();
              setState(() {});
            }),
            _switchRow(context, Icons.straighten_rounded, L('وحدات ثنائية (GiB)', 'Binary units (GiB)'), L('1 جيجا = 1024 ميجا بدل 1000', '1 GB = 1024 MB instead of 1000'), Prefs.binaryUnits, (v) {
              Prefs.binaryUnits = v;
              Prefs.save();
              rebuildAll(context);
              setState(() {});
            }),
            if (!isEnglish)
              _switchRow(context, Icons.pin_rounded, 'أرقام عربية (١٢٣)', 'بدل 123 في الأرقام والأحجام', !Prefs.westernDigits, (v) {
                Prefs.westernDigits = !v;
                Prefs.save();
                rebuildAll(context);
                setState(() {});
              }),
            Row(children: [
              IconTile(Icons.date_range_rounded, color: p.primary),
              const SizedBox(width: 12),
              Expanded(child: Text(L('أول يوم في الأسبوع', 'First day of week'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
              DropdownButton<int>(
                value: Prefs.weekStart,
                items: [
                  DropdownMenuItem(value: 6, child: Text(L('السبت', 'Saturday'))),
                  DropdownMenuItem(value: 7, child: Text(L('الحد', 'Sunday'))),
                  DropdownMenuItem(value: 1, child: Text(L('الاتنين', 'Monday'))),
                ],
                onChanged: (v) {
                  Prefs.weekStart = v ?? 6;
                  Prefs.save();
                  setState(() {});
                },
              ),
            ]),
          ]),
        ),
        SectionTitle(L('هدوء التنبيهات', 'Quiet alerts')),
        AppCard(
          child: Column(children: [
            Row(children: [
              IconTile(Icons.bedtime_rounded, color: p.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(L('ساعات الهدوء', 'Quiet hours'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                  Text(s.quietHours == null ? L('مقفولة. التنبيهات المهمة جداً بتيجي دايماً.', 'Off. Critical alerts always come.') : '${fmtMinutes(s.quietHours!.$1)} ← ${fmtMinutes(s.quietHours!.$2)}',
                      style: TextStyle(color: p.muted, fontSize: 12.5)),
                ]),
              ),
              TextButton(
                onPressed: () async {
                  final a = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 23, minute: 0), helpText: L('من', 'From'));
                  if (a == null || !context.mounted) return;
                  final b = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 7, minute: 0), helpText: L('لحد', 'To'));
                  if (b == null) return;
                  await s.setQuietHours((a.hour * 60 + a.minute, b.hour * 60 + b.minute));
                },
                child: Text(L('حدد', 'Set')),
              ),
              if (s.quietHours != null) IconButton(onPressed: () => s.setQuietHours(null), icon: const Icon(Icons.close_rounded)),
            ]),
            Wrap(spacing: 8, children: [
              for (final h in const [1, 3, 8])
                ActionChip(
                  avatar: const Icon(Icons.notifications_paused_rounded, size: 17),
                  label: Text(L('أجّل التنبيهات $h س', 'Snooze ${h}h')),
                  onPressed: () async {
                    await s.snoozeAlerts(Duration(hours: h));
                    if (context.mounted) snack(context, L('التنبيهات متأجلة $h ساعة', 'Alerts snoozed for $h h'));
                  },
                ),
            ]),
          ]),
        ),
        SectionTitle(L('نسخ تلقائية قبل التغييرات', 'Automatic snapshots')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(L('التطبيق بياخد نسخة من إعدادات الراوتر قبل أي تغيير مهم. تقدر ترجع لأي واحدة.', 'The app snapshots router settings before every important change. You can go back to any of them.'),
                style: TextStyle(color: p.muted, fontSize: 12.5)),
            if (s.snapshots.isEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(L('لسه مفيش نسخ', 'No snapshots yet'), style: TextStyle(color: p.muted))),
            for (final (i, sn) in s.snapshots.indexed)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(s.snapshotValid(sn) ? Icons.verified_rounded : Icons.error_outline_rounded, color: s.snapshotValid(sn) ? p.success : p.danger),
                title: Text('${sn['reason']}  •  ${fmtAgo(DateTime.fromMillisecondsSinceEpoch((sn['at'] as num).toInt()))}', style: TextStyle(color: p.text, fontSize: 14)),
                subtitle: i + 1 < s.snapshots.length
                    ? Text(L('اختلاف عن اللي قبلها: ', 'Differs from previous: ') +
                        (AppState.diff(Map<String, dynamic>.from(sn['data'] as Map), Map<String, dynamic>.from(s.snapshots[i + 1]['data'] as Map)).join('، ').ifEmpty(L('مفيش', 'none'))),
                        style: TextStyle(color: p.muted, fontSize: 12))
                    : null,
                trailing: TextButton(
                  onPressed: !s.snapshotValid(sn)
                      ? null
                      : () async {
                          final ok = await confirmDialog(context, L('ترجع النسخة دي؟', 'Restore this snapshot?'),
                              L('هترجّع المواقع المحجوبة والعناوين الثابتة والريستارت والمحظورين زي ما كانوا. الواي فاي مش هيتغير.', 'Blocked sites, fixed IPs, restart and blocked devices go back as they were. Wi-Fi is left as is.'));
                          if (ok != true) return;
                          try {
                            await RouterBackup.restore(s, Map<String, dynamic>.from(sn['data'] as Map), {'urls', 'leases', 'restart', 'blocked'});
                            if (context.mounted) snack(context, L('اترجعت', 'Restored'));
                          } catch (e) {
                            if (context.mounted) snack(context, '$e', error: true);
                          }
                        },
                  child: Text(L('رجّع', 'Restore')),
                ),
              ),
          ]),
        ),
        SectionTitle(L('الإصدارات', 'Versions')),
        AppCard(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const VersionsScreen())),
          child: Row(children: [
            IconTile(Icons.history_edu_rounded, color: p.primary),
            const SizedBox(width: 12),
            Expanded(child: Text(L('سجل التغييرات والرجوع لنسخة قديمة', 'Changelog & older versions'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
            ForwardChevron(color: p.muted),
          ]),
        ),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(L('رأيك بيفرق', 'Your opinion matters'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 6, children: [
              ActionChip(
                avatar: const Icon(Icons.how_to_vote_rounded, size: 17),
                label: Text(L('صوّت على ميزات جاية', 'Vote on upcoming features')),
                onPressed: () => launchUrl(Uri.parse('https://github.com/${Updater.repo}/issues?q=is%3Aissue+label%3Aidea+sort%3Areactions-%2B1-desc'), mode: LaunchMode.externalApplication),
              ),
              ActionChip(
                avatar: const Icon(Icons.quiz_rounded, size: 17),
                label: Text(L('استبيان قصير (3 أسئلة)', 'Short survey (3 questions)')),
                onPressed: () => launchUrl(
                    Uri.parse('https://github.com/${Updater.repo}/issues/new').replace(queryParameters: {
                      'title': 'Survey',
                      'body': '1) ${L('أكتر ميزة بتستخدمها؟', 'Feature you use most?')}\n\n2) ${L('أكتر حاجة مضايقاك؟', 'What annoys you most?')}\n\n3) ${L('عايز إيه بعد كده؟', 'What do you want next?')}\n',
                    }),
                    mode: LaunchMode.externalApplication),
              ),
            ]),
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


extension _IfEmpty on String {
  String ifEmpty(String v) => isEmpty ? v : this;
}

class VersionsScreen extends StatefulWidget {
  const VersionsScreen({super.key});
  @override
  State<VersionsScreen> createState() => _VersionsScreenState();
}

class _VersionsScreenState extends State<VersionsScreen> {
  List<ReleaseInfo>? _list;
  String? _err;

  @override
  void initState() {
    super.initState();
    Updater.releases().then((v) => mounted ? setState(() => _list = v) : null).catchError((Object e) {
      if (mounted) setState(() => _err = '$e');
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SubPage(
      title: L('الإصدارات', 'Versions'),
      body: ListView(padding: const EdgeInsets.only(top: 12, bottom: 30), children: [
        if (_err != null) ErrorBox(_err!),
        if (_list == null && _err == null) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
        for (final r in _list ?? <ReleaseInfo>[])
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text(r.tag, style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                const SizedBox(width: 8),
                if ('${Updater.versionName}.${Updater.currentBuild}' == r.tag.replaceFirst('v', '')) Pill(L('نسختك', 'Yours'), p.success),
                if (r.pre) Pill('Beta', p.warning),
                const Spacer(),
                Text(r.date == null ? '' : r.date!.toString().split(' ').first, style: TextStyle(color: p.muted, fontSize: 12)),
              ]),
              const SizedBox(height: 6),
              Text(r.notes.trim(), maxLines: 10, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.muted, fontSize: 12.5, height: 1.5)),
              if (r.download != null)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                    onPressed: () => launchUrl(Uri.parse(r.download!), mode: LaunchMode.externalApplication),
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: Text(L('نزّل النسخة دي', 'Download this version')),
                  ),
                ),
            ]),
          ),
      ]),
    );
  }
}

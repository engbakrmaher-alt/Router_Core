import 'package:flutter/material.dart';

import '../l10n.dart';
import '../prefs.dart';
import '../services/discovery.dart';
import '../storage.dart';
import '../ui.dart';
import 'login_screen.dart';

/// First run: language, what the app is for, look, and find the router.
class SetupWizard extends StatefulWidget {
  final AppStorage storage;
  const SetupWizard({super.key, required this.storage});
  @override
  State<SetupWizard> createState() => _SetupWizardState();
}

class _SetupWizardState extends State<SetupWizard> {
  int _step = 0;
  bool _scanning = false;
  List<FoundRouter>? _found;

  void _next() => setState(() => _step++);

  Future<void> _finish() async {
    Prefs.onboarded = true;
    await Prefs.save();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => LoginScreen(storage: widget.storage)));
  }

  Future<void> _scan() async {
    setState(() => _scanning = true);
    final r = await Discovery.scan();
    if (!mounted) return;
    setState(() {
      _found = r;
      _scanning = false;
    });
    final z = r.where((x) => x.supported).firstOrNull;
    if (z != null) await widget.storage.saveLogin(z.host, widget.storage.username, widget.storage.rememberPassword);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    Widget choice(IconData i, String t, String sub, bool sel, VoidCallback on) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Material(
            color: sel ? p.accentSoft : p.card,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: sel ? p.primary : p.border, width: sel ? 2 : 1)),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: on,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  IconTile(i, color: p.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(t, style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                      if (sub.isNotEmpty) Text(sub, style: TextStyle(color: p.muted, fontSize: 12.5)),
                    ]),
                  ),
                  if (sel) Icon(Icons.check_circle_rounded, color: p.primary),
                ]),
              ),
            ),
          ),
        );

    final steps = <Widget>[
      // 0 language
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('اختار اللغة  •  Choose language', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 14),
        choice(Icons.translate_rounded, 'العربية', '', appLang.value == 'ar', () => setState(() => appLang.value = 'ar')),
        choice(Icons.translate_rounded, 'English', '', appLang.value == 'en', () => setState(() => appLang.value = 'en')),
      ]),
      // 1 goal
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(L('هتستخدم التطبيق في إيه أكتر؟', 'What will you use it for most?'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 14),
        for (final (id, icon, t, sub) in [
          ('home', Icons.home_rounded, L('البيت', 'Home'), L('مين متصل والباقة والسرعة', 'Who\'s on, data plan, speed')),
          ('family', Icons.family_restroom_rounded, L('العيلة والأطفال', 'Family & kids'), L('مواعيد ووقت يومي وحجب مواقع', 'Schedules, daily time, site blocking')),
          ('office', Icons.business_rounded, L('مكتب أو شغل', 'Office'), L('أمان وأجهزة وتذاكر أعطال', 'Security, equipment, tickets')),
          ('tech', Icons.engineering_rounded, L('فني شبكات', 'Network technician'), L('كل التفاصيل الفنية والأدوات', 'All technical details and tools')),
        ])
          choice(icon, t, sub, Prefs.goal == id, () => setState(() {
                Prefs.goal = id;
                Prefs.pro.value = id == 'tech' || id == 'office';
              })),
      ]),
      // 2 look
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(L('الشكل', 'Look'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 14),
        for (final (m, t, i) in [
          (ThemeMode.light, L('فاتح', 'Light'), Icons.light_mode_rounded),
          (ThemeMode.dark, L('ليلي', 'Dark'), Icons.dark_mode_rounded),
          (ThemeMode.system, L('زي الجهاز', 'Follow device'), Icons.brightness_auto_rounded),
        ])
          choice(i, t, '', Prefs.themeMode.value == m, () => setState(() => Prefs.themeMode.value = m)),
        const SizedBox(height: 10),
        Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: [
          for (final e in kThemes.entries)
            GestureDetector(
              onTap: () => setState(() => Prefs.themeId.value = e.key),
              child: CircleAvatar(
                radius: 22,
                backgroundColor: Prefs.themeId.value == e.key ? p.text : Colors.transparent,
                child: CircleAvatar(radius: 19, backgroundColor: e.value.light.header, child: CircleAvatar(radius: 8, backgroundColor: e.value.light.accent)),
              ),
            ),
        ]),
      ]),
      // 3 find router
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(L('ندوّر على الراوتر', 'Find your router'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text(L('اتأكد إنك متصل بالواي فاي بتاعه.', 'Make sure you\'re on its Wi-Fi.'), textAlign: TextAlign.center, style: TextStyle(color: p.muted)),
        const SizedBox(height: 14),
        if (_scanning) const Center(child: CircularProgressIndicator()),
        if (_found != null && _found!.isEmpty) Text(L('ملقيناش راوتر. تقدر تكتب عنوانه في الخطوة الجاية.', 'No router found. You can type its address next.'), textAlign: TextAlign.center, style: TextStyle(color: p.warning)),
        for (final r in _found ?? <FoundRouter>[])
          choice(Icons.router_rounded, '${r.maker} ${r.model}', '${r.host}  •  ${r.supported ? L('مدعوم', 'supported') : L('لسه مش مدعوم للتحكم', 'not supported for control yet')}', r.supported, () {}),
        if (!_scanning) TextButton.icon(onPressed: _scan, icon: const Icon(Icons.radar_rounded), label: Text(L('دوّر', 'Scan'))),
      ]),
    ];

    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(children: [
              const RouterCoreLogo(size: 40),
              const SizedBox(width: 10),
              Text('Router Core', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: p.text)),
              const Spacer(),
              TextButton(onPressed: _finish, child: Text(L('تخطي', 'Skip'))),
            ]),
          ),
          LinearProgressIndicator(value: (_step + 1) / steps.length, color: p.accent, backgroundColor: p.accentSoft),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: steps[_step]),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(children: [
              if (_step > 0) TextButton(onPressed: () => setState(() => _step--), child: Text(L('رجوع', 'Back'))),
              const Spacer(),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(140, 50)),
                onPressed: () async {
                  await Prefs.save();
                  if (_step == steps.length - 1) {
                    await _finish();
                  } else {
                    _next();
                    if (_step == 3 && _found == null) _scan();
                  }
                },
                child: Text(_step == steps.length - 1 ? L('ادخل على الراوتر', 'Sign in to router') : L('التالي', 'Next')),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

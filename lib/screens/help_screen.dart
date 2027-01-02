import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n.dart';
import '../prefs.dart';
import '../router/router_adapter.dart';
import '../router/zlt_adapter.dart';
import '../services/updater.dart';
import '../ui.dart';
import 'common.dart';
import 'glossary.dart';

const _repo = 'https://github.com/engbakrmaher-alt/Router_Core';

/// Help center: guide, FAQ, what this router supports, bug reports.
class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final faq = [
      (L('ليه التطبيق مش بيدخل على الراوتر؟', 'Why can\'t the app sign in?'),
          L('الراوتر بيسمح بجلسة واحدة. اعمل Logout من صفحة الراوتر في أي متصفح، واستنى 3 دقايق لو الدخول اتقفل.', 'The router allows one session. Log out of the router page in every browser, and wait 3 minutes if sign-in is locked.')),
      (L('قطعت النت عن جهاز بس لسه شغال؟', 'I blocked a device but it still works?'),
          L('بعض الأجهزة بتغيّر عنوانها (عنوان خاص). اقفل "العنوان الخاص" للشبكة دي من إعدادات الواي فاي في الجهاز، أو احظره تاني.', 'Some devices change their address (private MAC). Turn off "private address" for this network on that device, or block it again.')),
      (L('المواعيد مش بتشتغل وأنا بره؟', 'Schedules don\'t run when I\'m out?'),
          L('المواعيد بيطبقها التطبيق، فلازم يكون شغال على نفس الشبكة. سيب نسخة الويندوز مفتوحة في البيت.', 'The app enforces schedules, so it must be running on the same network. Leave the Windows version open at home.')),
      (L('الاستهلاك مش مظبوط؟', 'Usage looks wrong?'),
          L('العداد بيبدأ من أول مرة فتحت التطبيق في الدورة. حدد يوم التجديد صح، واعرف الرصيد الحقيقي من "الرصيد والباقات".', 'Counting starts the first time you open the app in a cycle. Set the right renewal day and check the real balance in "Balance & bundles".')),
      (L('بياناتي في أمان؟', 'Is my data safe?'),
          L('الباسوردات متشفرة على الجهاز، والتطبيق بيكلم الراوتر جوه الشبكة بس. مفيش سيرفر بيستلم بياناتك.', 'Passwords are encrypted on the device and the app talks to the router only inside your network. No server receives your data.')),
      (L('إزاي أحدّث التطبيق؟', 'How do I update?'),
          L('الإعدادات ← دوّر على تحديث. التطبيق كمان بيقولك لوحده لما يلاقي نسخة جديدة.', 'Settings → Check for updates. The app also tells you when a new version is out.')),
    ];

    return SubPage(
      title: L('المساعدة والدعم', 'Help & support'),
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        PageHeading(L('مركز', 'Help'), L('دليل الاستخدام، الأسئلة الشائعة، والإبلاغ عن مشكلة.', 'Guide, FAQ and bug reports.'), highlight: L('المساعدة', 'center')),
        AppCard(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const GuideScreen())),
          child: Row(children: [
            IconTile(Icons.school_rounded, color: p.primary),
            const SizedBox(width: 12),
            Expanded(child: Text(L('دليل الاستخدام خطوة بخطوة', 'Step-by-step guide'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
            ForwardChevron(color: p.muted),
          ]),
        ),
        AppCard(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AppScope(state: s, child: const FeaturesScreen()))),
          child: Row(children: [
            IconTile(Icons.checklist_rounded, color: p.primary),
            const SizedBox(width: 12),
            Expanded(child: Text(L('الراوتر بتاعي بيدعم إيه؟', 'What does my router support?'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
            ForwardChevron(color: p.muted),
          ]),
        ),
        AppCard(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const GlossaryScreen())),
          child: Row(children: [
            IconTile(Icons.menu_book_rounded, color: p.primary),
            const SizedBox(width: 12),
            Expanded(child: Text(L('معاني الكلمات الفنية', 'Glossary of technical terms'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
            ForwardChevron(color: p.muted),
          ]),
        ),
        SectionTitle(L('أسئلة شائعة', 'FAQ')),
        for (final (q, a) in faq)
          AppCard(
            padding: EdgeInsets.zero,
            child: ExpansionTile(
              shape: const Border(),
              title: Text(q, style: TextStyle(fontWeight: FontWeight.w700, color: p.text, fontSize: 14.5)),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              children: [Text(a, style: TextStyle(color: p.muted, height: 1.6))],
            ),
          ),
        SectionTitle(L('تواصل', 'Contact')),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: PrimaryButton(
            label: L('بلّغ عن مشكلة', 'Report a problem'),
            icon: Icons.bug_report_outlined,
            onPressed: () => _report(context, s.router, bug: true),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: PrimaryButton(
            outlined: true,
            label: L('اقترح ميزة أو ابعت رأيك', 'Suggest a feature / feedback'),
            icon: Icons.lightbulb_outline_rounded,
            onPressed: () => _report(context, s.router, bug: false),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(20),
          child: Text(L('البلاغ بيتفتح على GitHub ومعاه سجل التشخيص من غير باسوردات. راجعه قبل ما تبعته.', 'The report opens on GitHub with the diagnostics log (no passwords). Review it before sending.'),
              textAlign: TextAlign.center, style: TextStyle(color: p.muted, fontSize: 12)),
        ),
      ]),
    );
  }

  static Future<void> _report(BuildContext context, RouterAdapter r, {required bool bug}) async {
    final log = ZltAdapter.diagnostics.reversed.take(15).join('\n');
    final body = bug
        ? 'Router Core ${Updater.versionName}.${Updater.currentBuild}\nRouter: ${r.modelName}\nLanguage: ${appLang.value}\n\nWhat happened:\n\n\nLog:\n```\n$log\n```'
        : 'Router Core ${Updater.versionName}.${Updater.currentBuild}\n\nIdea:\n';
    final uri = Uri.parse('$_repo/issues/new').replace(queryParameters: {
      'title': bug ? 'Bug: ' : 'Idea: ',
      'body': body.length > 6000 ? body.substring(0, 6000) : body,
    });
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok) {
      await Clipboard.setData(ClipboardData(text: body));
      if (context.mounted) snack(context, L('اتنسخ البلاغ، ابعته في الشات.', 'Report copied; paste it in the chat.'));
    }
  }
}

/// First-run and on-demand walkthrough.
class GuideScreen extends StatefulWidget {
  final bool firstRun;
  const GuideScreen({super.key, this.firstRun = false});

  @override
  State<GuideScreen> createState() => _GuideScreenState();
}

class _GuideScreenState extends State<GuideScreen> {
  final _pc = PageController();
  int _i = 0;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final pages = [
      (Icons.router_rounded, L('أهلاً بيك في Router Core', 'Welcome to Router Core'),
          L('التطبيق بيكلم الراوتر بتاعك مباشرة: تشوف مين متصل، تقطع النت، وتنظم البيت.', 'The app talks to your router directly: see who\'s on, cut the internet, organise your home.')),
      (Icons.devices_rounded, L('الأجهزة', 'Devices'),
          L('من تبويب الأجهزة سمّي كل جهاز، علّم المفضل، واقطع النت أو وقّفه مؤقتاً.', 'In Devices name each one, star favourites, block or pause.')),
      (Icons.family_restroom_rounded, L('العيلة', 'Family'),
          L('اعمل ملف لكل فرد، حط أجهزته، وحدد مواعيد النوم والمذاكرة ووقت يومي.', 'Make a profile per person with devices, bedtime, study hours and a daily time limit.')),
      (Icons.data_usage_rounded, L('الباقة', 'Data plan'),
          L('حدد حجم الباقة ويوم التجديد والتطبيق يحسبلك المتبقي وإمتى هتخلص وينبّهك.', 'Set your plan size and renewal day; the app tracks what\'s left, forecasts and alerts you.')),
      (Icons.auto_awesome_rounded, L('المساعد الذكي', 'Smart assistant'),
          L('اسأل بالعربي أو الإنجليزي: "النت بطيء ليه؟" أو "اقطع النت عن التلفزيون".', 'Ask in Arabic or English: "Why is it slow?" or "Block the TV".')),
      (Icons.tune_rounded, L('خليه على مزاجك', 'Make it yours'),
          L('من الإعدادات: الثيم، الوضع الليلي، اللغة، المبسط أو الاحترافي، وترتيب الرئيسية.', 'In Settings: theme, dark mode, language, simple or pro, and home layout.')),
    ];
    return Scaffold(
      backgroundColor: p.header,
      body: SafeArea(
        child: Column(children: [
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(onPressed: _done, child: Text(L('تخطي', 'Skip'), style: TextStyle(color: p.onHeader))),
          ),
          Expanded(
            child: PageView(
              controller: _pc,
              onPageChanged: (i) => setState(() => _i = i),
              children: [
                for (final (icon, t, b) in pages)
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Container(
                        width: 120,
                        height: 120,
                        decoration: BoxDecoration(color: p.accent.withValues(alpha: 0.18), shape: BoxShape.circle),
                        child: Icon(icon, size: 60, color: p.accent),
                      ),
                      const SizedBox(height: 28),
                      Text(t, textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 28, color: p.onHeader)),
                      const SizedBox(height: 12),
                      Text(b, textAlign: TextAlign.center, style: TextStyle(color: p.onHeader.withValues(alpha: 0.8), height: 1.6, fontSize: 15)),
                    ]),
                  ),
              ],
            ),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < pages.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: i == _i ? 22 : 8,
                height: 8,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(color: i == _i ? p.accent : p.onHeader.withValues(alpha: 0.3), borderRadius: BorderRadius.circular(8)),
              ),
          ]),
          Padding(
            padding: const EdgeInsets.all(24),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: p.accent, foregroundColor: Colors.black, minimumSize: const Size.fromHeight(52)),
                onPressed: () => _i == pages.length - 1 ? _done() : _pc.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut),
                child: Text(_i == pages.length - 1 ? L('يلا نبدأ', 'Let\'s go') : L('التالي', 'Next'), style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  void _done() {
    Prefs.onboarded = true;
    Prefs.save();
    Navigator.of(context).pop();
  }
}

/// Every feature with whether this router model supports it.
class FeaturesScreen extends StatelessWidget {
  const FeaturesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final names = <Feature, String>{
      Feature.devices: L('عرض الأجهزة المتصلة', 'Connected devices'),
      Feature.block: L('حظر وإيقاف الأجهزة', 'Block & pause devices'),
      Feature.wifi: L('اسم وباسورد الواي فاي', 'Wi-Fi name & password'),
      Feature.wifi5g: L('شبكة 5GHz', '5 GHz network'),
      Feature.radios: L('القناة وعرض القناة وقوة الإرسال', 'Channel, width & power'),
      Feature.lan: L('DHCP و DNS', 'DHCP & DNS'),
      Feature.leases: L('عناوين IP ثابتة', 'Fixed IPs'),
      Feature.urlFilter: L('حجب المواقع', 'Website blocking'),
      Feature.timedRestart: L('ريستارت تلقائي من الراوتر', 'Router scheduled restart'),
      Feature.ussd: L('أكواد الرصيد USSD', 'USSD balance codes'),
      Feature.sms: L('رسائل الشريحة', 'SIM messages'),
      Feature.reboot: L('ريستارت', 'Restart'),
      Feature.traffic: L('السرعة اللحظية', 'Live speed'),
      Feature.signal: L('الإشارة والاستهلاك', 'Signal & usage counter'),
      Feature.system: L('المعالج والذاكرة ومدة التشغيل', 'CPU, memory & uptime'),
      Feature.stations: L('إشارة كل جهاز (لو الراوتر بيبعتها)', 'Per-device Wi-Fi signal (if reported)'),
      Feature.configBackup: L('نسخة احتياطية لإعدادات الراوتر', 'Router settings backup'),
      Feature.perDeviceSpeed: L('سرعة كل جهاز لوحده', 'Per-device speed'),
      Feature.perDeviceUsage: L('استهلاك كل جهاز بالميجا', 'Per-device data usage'),
      Feature.speedLimit: L('تحديد سرعة كل جهاز', 'Per-device speed limit'),
      Feature.qos: L('QoS وأولوية الأجهزة', 'QoS & priority'),
      Feature.guestWifi: L('شبكة الضيوف', 'Guest network'),
      Feature.wifi6g: L('شبكة 6GHz', '6 GHz network'),
      Feature.mesh: L('شبكات Mesh والمقويات', 'Mesh & extenders'),
      Feature.vpn: L('VPN', 'VPN'),
      Feature.dsl: L('بيانات خط DSL (SNR، Attenuation)', 'DSL line (SNR, attenuation)'),
      Feature.portForwarding: L('Port Forwarding', 'Port forwarding'),
      Feature.parentalRouter: L('رقابة أبوية من الراوتر نفسه', 'Router-side parental controls'),
    };
    final on = [for (final f in Feature.values) if (s.router.supports(f)) f];
    final off = [for (final f in Feature.values) if (!s.router.supports(f)) f];
    Widget row(Feature f, bool yes) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            Icon(yes ? Icons.check_circle_rounded : Icons.remove_circle_outline_rounded, color: yes ? p.success : p.muted, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(names[f] ?? f.name, style: TextStyle(color: yes ? p.text : p.muted))),
          ]),
        );
    return SubPage(
      title: L('مميزات الراوتر', 'Router features'),
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        PageHeading(s.router.modelName, L('اللي الراوتر ده بيسمح بيه من التطبيق، واللي مش متاح في نسخة السوفتوير بتاعته.', 'What this router allows from the app, and what its firmware doesn\'t offer.')),
        SectionTitle(L('مدعوم (${on.length})', 'Supported (${on.length})')),
        AppCard(child: Column(children: [for (final f in on) row(f, true)])),
        SectionTitle(L('مش متاح على الموديل ده (${off.length})', 'Not available on this model (${off.length})')),
        AppCard(child: Column(children: [for (final f in off) row(f, false)])),
        Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            L('عندك راوتر تاني (Huawei أو ZTE أو TP-Link...)؟ ادخل بيه وابعت ملف HAR من صفحته عشان نضيف دعمه.', 'Have another router (Huawei, ZTE, TP-Link...)? Connect to it and send a HAR file of its page so support can be added.'),
            style: TextStyle(color: p.muted, fontSize: 12, height: 1.6),
          ),
        ),
      ]),
    );
  }
}

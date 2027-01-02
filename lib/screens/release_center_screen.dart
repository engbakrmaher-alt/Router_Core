import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n.dart';
import '../services/updater.dart';
import '../state.dart';
import '../ui.dart';
import 'common.dart';

/// Release policy, requirements, install guides, known issues, security
/// notes and how to report a vulnerability. Also postpones update reminders.
class ReleaseCenterScreen extends StatelessWidget {
  const ReleaseCenterScreen({super.key});

  static const _repo = 'https://github.com/${Updater.repo}';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final cfg = s.storage.readObject('updateCfg');
    final snooze = (cfg['snoozeUntil'] as num?)?.toInt() ?? 0;
    final snoozed = DateTime.now().millisecondsSinceEpoch < snooze;

    Widget block(String title, String body) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SectionTitle(title),
          AppCard(child: Text(body, style: TextStyle(color: p.text, height: 1.6))),
        ]);

    return SubPage(
      title: L('الإصدارات والدعم', 'Releases & support'),
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        PageHeading(L('مركز', 'Release'), L('نسختك الحالية ${Updater.versionName}.${Updater.currentBuild}', 'Your version ${Updater.versionName}.${Updater.currentBuild}'), highlight: L('الإصدارات', 'center')),
        SectionTitle(L('تذكير التحديثات', 'Update reminders')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                snoozed
                    ? L('التذكير متأجل لحد ${DateTime.fromMillisecondsSinceEpoch(snooze).day}/${DateTime.fromMillisecondsSinceEpoch(snooze).month}', 'Reminders postponed until ${DateTime.fromMillisecondsSinceEpoch(snooze).day}/${DateTime.fromMillisecondsSinceEpoch(snooze).month}')
                    : L('التطبيق بيقولك لما يكون في نسخة جديدة.', 'The app tells you when a new version is out.'),
                style: TextStyle(color: p.text)),
            Wrap(spacing: 6, children: [
              for (final d in [3, 7, 30])
                ActionChip(
                  label: Text(L('أجّل $d يوم', 'Postpone $d days')),
                  onPressed: () async {
                    await s.storage.writeObject('updateCfg', {...cfg, 'snoozeUntil': DateTime.now().add(Duration(days: d)).millisecondsSinceEpoch});
                    s.poke();
                  },
                ),
              if (snoozed)
                ActionChip(
                  label: Text(L('رجّع التذكير', 'Resume reminders')),
                  onPressed: () async {
                    await s.storage.writeObject('updateCfg', {...cfg, 'snoozeUntil': 0});
                    s.poke();
                  },
                ),
            ]),
            Text(L('إصلاحات الأمان بتظهر حتى لو أجّلت، من صفحة الإعدادات.', 'Security fixes still show in Settings even when postponed.'), style: TextStyle(color: p.muted, fontSize: 12)),
          ]),
        ),
        block(
            L('سياسة الإصدارات', 'Release policy'),
            L('• كل نسخة بتتبني تلقائي على GitHub وبتاخد رقم بناء جديد.\n• النسخة بتتدعم لحد ما تنزل اللي بعدها، وتقدر ترجع لأي نسخة قديمة من "سجل الإصدارات".\n• التحديث دايماً ملف كامل من صفحة الإصدارات الرسمية، فلو التحميل وقف ابدأه تاني وخلاص.\n• إعداداتك وبياناتك بتفضل زي ما هي بعد التحديث، والباسوردات مش بتتنقل.',
                '• Every version is built automatically on GitHub and gets a new build number.\n• A version is supported until the next one ships; you can go back to any older one from "Version history".\n• An update is always a full file from the official releases page, so if a download stops, just start it again.\n• Your settings and data stay after updating; passwords are never moved.')),
        block(
            L('أقل متطلبات', 'Minimum requirements'),
            L('• أندرويد 7 أو أحدث (64 بت مفضل)، وحوالي 80 ميجا مساحة فاضية.\n• ويندوز 10 أو 11 (64 بت).\n• iPhone: نسخة تجريبية من غير توقيع، محتاجة أدوات تثبيت خاصة.\n• لازم تكون على نفس شبكة الراوتر.\n\nنسخ مش مدعومة: أندرويد 6 وأقدم، ويندوز 7 و8، ويندوز 32 بت.',
                '• Android 7 or newer (64-bit preferred), about 80 MB free.\n• Windows 10 or 11 (64-bit).\n• iPhone: unsigned test build that needs special install tools.\n• You must be on the router\'s network.\n\nNot supported: Android 6 and older, Windows 7 and 8, 32-bit Windows.')),
        block(
            L('طريقة التثبيت', 'How to install'),
            L('أندرويد: نزّل RouterCore.apk، افتحه، ووافق على "تثبيت من مصادر غير معروفة" للمتصفح أو مدير الملفات. الإذن ده للتثبيت بس.\n\nويندوز: نزّل RouterCore-windows.zip، فكّه في فولدر، وشغّل router_control.exe. لو ويندوز حذّرك (SmartScreen) اختار "مزيد من المعلومات" ثم "تشغيل"، لأن الملف مش موقّع بشهادة مدفوعة.\n\nلو ويندوز بيقول ملفات ناقصة: امسح الفولدر وفكّ الـ zip تاني كله، ومتنقلش الـ exe لوحده.',
                'Android: download RouterCore.apk, open it, and allow "install unknown apps" for your browser or file manager. That permission is for installing only.\n\nWindows: download RouterCore-windows.zip, extract it to a folder, and run router_control.exe. If Windows warns (SmartScreen) choose "More info" then "Run anyway", because the file isn\'t signed with a paid certificate.\n\nIf Windows says files are missing: delete the folder and extract the whole zip again; don\'t move the exe alone.')),
        block(
            L('لما التثبيت يفشل', 'When installing fails'),
            L('• "التطبيق مش متثبت": غالباً في نسخة قديمة بتوقيع مختلف. صدّر نسخة احتياطية من الإعدادات، امسح القديمة، وثبّت الجديدة.\n• "مساحة مش كفاية": فضّي حوالي 100 ميجا وجرّب تاني.\n• "الملف بايظ": التحميل ما كملش، نزّله تاني.\n\nإزالة التطبيق: الإعدادات ← صدّر نسخة احتياطية الأول لو عايز تحتفظ ببياناتك، وبعدين امسحه عادي. على ويندوز امسح الفولدر، وملفاتك اللي صدّرتها بتفضل مكانها.',
                '• "App not installed": usually an older version with a different signature. Export a settings backup, remove the old one, install the new one.\n• "Not enough space": free about 100 MB and retry.\n• "File is corrupt": the download didn\'t finish; download again.\n\nRemoving the app: Settings → export a backup first if you want to keep your data, then uninstall. On Windows delete the folder; files you exported stay where they are.')),
        block(
            L('مشاكل معروفة', 'Known issues'),
            L('• الراوتر بيسمح بجلسة إدارة واحدة: لو فاتح صفحته في المتصفح، اعمل خروج منها الأول.\n• بعد 3 محاولات باسورد غلط الراوتر بيقفل حوالي 3 دقايق.\n• على أندرويد، النظام ممكن يوقف التطبيق في الخلفية لتوفير البطارية، فالتنبيهات تتأخر. استثني التطبيق من توفير البطارية.\n• قطع النت عن جهاز لسه محتاج تجربة على أكتر من موبايل.',
                '• The router allows one admin session: if its page is open in a browser, log out there first.\n• After 3 wrong passwords the router locks for about 3 minutes.\n• On Android the system may pause the app in the background to save battery, delaying alerts. Exclude the app from battery saving.\n• Device blocking still needs testing on more phones.')),
        block(
            L('ملاحظات الأمان في الإصدارات', 'Security notes in releases'),
            L('0.8: التطبيق بيتأكد من هوية الراوتر قبل ما يبعت الباسورد، ومفاتيح الربط بتتخزن مشفّرة (hash) بتاريخ انتهاء.\n0.9: إعادة تأكيد قبل عرض باسورد الواي فاي، إخفاء نص التنبيهات على شاشة القفل، وحدود حجم لملفات الاستيراد.',
                '0.8: the app checks the router\'s identity before sending the password; integration keys are stored hashed with an expiry.\n0.9: re-confirmation before showing the Wi-Fi password, alert text hidden on the lock screen, and size limits for imported files.')),
        SectionTitle(L('الإبلاغ عن ثغرة', 'Reporting a vulnerability')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                L('لو لقيت ثغرة أمنية، متكتبهاش في مشكلة عامة. استخدم "الإبلاغ الخاص عن ثغرة" في GitHub (Security → Report a vulnerability) عشان تفضل سرية لحد ما تتصلح. الأعطال العادية اكتبها في Issues عادي.',
                    'If you find a security hole, don\'t post it as a public issue. Use GitHub\'s private "Report a vulnerability" (Security tab) so it stays private until fixed. Normal bugs go to Issues as usual.'),
                style: TextStyle(color: p.text, height: 1.6)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              OutlinedButton.icon(
                onPressed: () => launchUrl(Uri.parse('$_repo/security/advisories/new'), mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.shield_outlined),
                label: Text(L('بلاغ ثغرة (خاص)', 'Vulnerability (private)')),
              ),
              OutlinedButton.icon(
                onPressed: () => launchUrl(Uri.parse('$_repo/issues/new'), mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.bug_report_outlined),
                label: Text(L('عطل عادي', 'Normal bug')),
              ),
              OutlinedButton.icon(
                onPressed: () => launchUrl(Uri.parse('$_repo/security/advisories'), mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.history_rounded),
                label: Text(L('أرشيف إشعارات الأمان', 'Security notices archive')),
              ),
            ]),
          ]),
        ),
        block(
            L('كل المزايا مجانية', 'Everything is free'),
            L('مفيش اشتراك ولا ميزات مدفوعة. كل حاجة بتشتغل محلياً على جهازك من غير حساب ولا سحابة.', 'No subscription, no paid features. Everything runs locally on your device with no account or cloud.')),
      ]),
    );
  }
}

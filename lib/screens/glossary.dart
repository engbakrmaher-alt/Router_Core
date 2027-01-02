import 'package:flutter/material.dart';

import '../l10n.dart';
import '../ui.dart';

/// Plain-language meaning of technical words shown next to fields.
Map<String, String> glossary() => {
      'RSRP': L('قوة إشارة الشبكة اللي واصلة للراوتر. -80 ممتازة، -100 متوسطة، -110 ضعيفة.', 'Mobile signal strength at the router. -80 great, -100 fair, -110 weak.'),
      'SINR': L('نقاء الإشارة من التشويش. أكتر من 13 ممتاز، أقل من 0 سيء.', 'Signal quality vs interference. Above 13 great, below 0 bad.'),
      'RSRQ': L('جودة الإشارة. قريبة من -5 ممتازة، -15 ضعيفة.', 'Signal quality. Near -5 great, -15 weak.'),
      'DNS': L('"دليل التليفونات" اللي بيحوّل اسم الموقع لعنوان. لو باظ المواقع مش بتفتح.', 'The "phone book" turning site names into addresses. If it fails, sites won\'t open.'),
      'DHCP': L('الخدمة اللي بتدي كل جهاز عنوان IP لوحده.', 'The service that gives each device its own IP address.'),
      'IP': L('عنوان الجهاز على الشبكة، زي رقم الشقة.', 'A device\'s address on the network, like a flat number.'),
      'MAC': L('الرقم الثابت لكارت الشبكة في الجهاز. بعض الموبايلات بتغيّره للخصوصية.', 'The fixed ID of a device\'s network card. Some phones change it for privacy.'),
      'Ping': L('الوقت اللي بتاخده رسالة صغيرة تروح وترجع. أقل = أحسن للألعاب والمكالمات.', 'Round-trip time of a tiny message. Lower is better for games and calls.'),
      'Jitter': L('قد إيه الـ Ping بيتغير. عالي = مكالمات بتقطّع.', 'How much ping varies. High means choppy calls.'),
      'Packet loss': L('نسبة الرسايل اللي بتضيع. أي رقم فوق 1% بيضايق.', 'Share of messages lost. Anything above 1% hurts.'),
      'Bufferbloat': L('التأخير اللي بيزيد لما حد بيحمّل. بيخلي الألعاب والمكالمات تقيلة وقت التحميل.', 'Extra delay while someone downloads. Makes games and calls laggy during downloads.'),
      'CGNAT': L('الشركة بتشارك عنوانك على النت مع عملاء تانيين، فمش هتقدر تفتح منافذ.', 'The provider shares your public address with other customers, so you can\'t open ports.'),
      'Bandwidth': L('عرض قناة الواي فاي. أعرض = أسرع بس أكتر تأثر بالتشويش.', 'Wi-Fi channel width. Wider is faster but more sensitive to interference.'),
      'SSID': L('اسم شبكة الواي فاي.', 'The Wi-Fi network name.'),
      'WPA2 / WPA3': L('نوع تشفير الواي فاي. WPA3 أحدث وأأمن، WPA2 كويس، من غيرهم خطر.', 'Wi-Fi encryption. WPA3 is newest and safest, WPA2 is fine, none is dangerous.'),
      'WAN': L('الجزء اللي بيوصل الراوتر بالنت (الشريحة أو الخط).', 'The side connecting the router to the internet (SIM or line).'),
      'LAN': L('الشبكة جوه البيت بين الأجهزة.', 'The network inside your home.'),
      'Subnet': L('مجموعة العناوين اللي في نفس الشبكة.', 'A group of addresses on the same network.'),
      'Webhook': L('رابط بيستقبل رسالة تلقائي لما حاجة تحصل.', 'A link that receives a message automatically when something happens.'),
    };

class InfoTip extends StatelessWidget {
  final String term;
  const InfoTip(this.term, {super.key});

  @override
  Widget build(BuildContext context) {
    final t = glossary()[term];
    if (t == null) return const SizedBox.shrink();
    return Tooltip(
      message: t,
      triggerMode: TooltipTriggerMode.tap,
      showDuration: const Duration(seconds: 6),
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Icon(Icons.info_outline_rounded, size: 16, color: context.pal.muted)),
    );
  }
}

class GlossaryScreen extends StatelessWidget {
  const GlossaryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SubPage(
      title: L('معاني الكلمات الفنية', 'Glossary'),
      body: ListView(padding: const EdgeInsets.only(top: 12, bottom: 30), children: [
        for (final e in glossary().entries)
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(e.key, style: TextStyle(fontWeight: FontWeight.w800, color: p.primary)),
              const SizedBox(height: 4),
              Text(e.value, style: TextStyle(color: p.text, height: 1.5)),
            ]),
          ),
      ]),
    );
  }
}

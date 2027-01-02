import 'dart:io';

import 'package:flutter/material.dart';

import '../extras.dart';
import '../l10n.dart';
import '../router/router_adapter.dart';
import '../services/updater.dart';
import '../state.dart';
import '../ui.dart';
import 'common.dart';

/// What this router can and can't do from the app, read vs change, the
/// phone's own connection, Wi-Fi security details and the tested versions.
class CapabilitiesScreen extends StatefulWidget {
  const CapabilitiesScreen({super.key});
  @override
  State<CapabilitiesScreen> createState() => _CapabilitiesScreenState();
}

/// (name, can read, can change, note when missing)
List<(String, bool, bool, String)> featureTable(RouterAdapter r) {
  bool has(Feature f) => r.supports(f);
  const none = '';
  final missing = L('الراوتر ده مش بيدي الواجهة دي', 'This router exposes no interface for it');
  return [
    (L('الأجهزة المتصلة', 'Connected devices'), has(Feature.devices), false, none),
    (L('قطع النت عن جهاز', 'Block a device'), has(Feature.block), has(Feature.block), missing),
    (L('اسم وباسورد الواي فاي', 'Wi-Fi name and password'), has(Feature.wifi), has(Feature.wifi), missing),
    (L('قنوات وقوة إرسال الواي فاي', 'Wi-Fi channels and power'), has(Feature.radios), has(Feature.radios), missing),
    ('DHCP / DNS', has(Feature.lan), has(Feature.lan), missing),
    (L('العناوين الثابتة', 'Fixed IPs'), has(Feature.leases), has(Feature.leases), missing),
    (L('حجب المواقع', 'Site blocking'), has(Feature.urlFilter), has(Feature.urlFilter), missing),
    (L('الريستارت المجدول', 'Scheduled restart'), has(Feature.timedRestart), has(Feature.timedRestart), missing),
    (L('الرصيد وأكواد USSD', 'Balance and USSD'), has(Feature.ussd), has(Feature.ussd), missing),
    (L('رسائل الشريحة', 'SIM messages'), has(Feature.sms), false, missing),
    (L('إشارة الشريحة', 'SIM signal'), has(Feature.signal), false, missing),
    (L('المعالج والذاكرة', 'CPU and memory'), has(Feature.system), false, missing),
    (L('إشارة كل جهاز واي فاي', 'Wi-Fi signal per device'), has(Feature.stations), false, missing),
    (L('سرعة كل جهاز', 'Speed per device'), has(Feature.perDeviceSpeed), false, L('الراوتر مش بيعد لكل جهاز لوحده', 'The router doesn\'t count per device')),
    (L('استهلاك كل جهاز', 'Usage per device'), has(Feature.perDeviceUsage), false, L('الراوتر مش بيعد لكل جهاز لوحده', 'The router doesn\'t count per device')),
    (L('تحديد السرعة', 'Speed limits'), has(Feature.speedLimit), has(Feature.speedLimit), L('مش موجود في السوفتوير ده', 'Not in this firmware')),
    ('QoS', has(Feature.qos), has(Feature.qos), L('مش موجود في السوفتوير ده', 'Not in this firmware')),
    (L('شبكة ضيوف', 'Guest network'), has(Feature.guestWifi), has(Feature.guestWifi), L('شبكة واحدة بس على الموديل ده', 'One network only on this model')),
    ('Port Forwarding', has(Feature.portForwarding), has(Feature.portForwarding), L('محتاج ملف HAR من الصفحة دي', 'Needs a HAR file from that page')),
    ('VPN', has(Feature.vpn), has(Feature.vpn), missing),
    ('Mesh', has(Feature.mesh), has(Feature.mesh), missing),
    ('DSL', has(Feature.dsl), false, L('الراوتر ده شريحة 4G مش خط أرضي', 'This is a 4G SIM router, not a landline')),
    (L('نسخة إعدادات الراوتر', 'Router settings backup'), has(Feature.configBackup), has(Feature.configBackup), missing),
  ];
}

class _CapabilitiesScreenState extends State<CapabilitiesScreen> {
  List<NetworkInterface> _ifaces = [];
  WifiSettings? _wifi;
  List<WifiRadio> _radios = [];
  String? _wifiErr;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final s = AppScope.read(context);
    try {
      _ifaces = await NetworkInterface.list(includeLoopback: false);
    } catch (_) {}
    try {
      _wifi = await s.router.wifiSettings();
    } catch (e) {
      _wifiErr = '$e';
    }
    try {
      _radios = await s.router.radios();
    } catch (_) {}
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final table = featureTable(s.router);
    final host = s.router.host;
    final isIp = InternetAddress.tryParse(host) != null;
    final fw = s.system?.firmware ?? '';
    const tested = {'ZLT S50': ['1.06.3']};
    final testedHere = tested.entries.any((e) => s.router.modelName.contains(e.key) && e.value.any(fw.contains));

    Widget kv(String k, String v, {Color? c}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(k, style: TextStyle(color: p.muted))),
            Flexible(child: Text(v, textAlign: TextAlign.end, style: TextStyle(fontWeight: FontWeight.w700, color: c ?? p.text))),
          ]),
        );

    return SubPage(
      title: L('قدرات الراوتر', 'Router capabilities'),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
          SectionTitle(L('الراوتر', 'Router')),
          AppCard(
            child: Column(children: [
              kv(L('الموديل', 'Model'), s.router.modelName),
              kv(L('السوفتوير', 'Firmware'), fw.isEmpty ? '-' : fw),
              kv(L('وضع التشغيل', 'Operating mode'), s.router.modelName.startsWith('ZTE') ? L('راوتر فايبر GPON (Router)', 'Fiber GPON router (Router mode)') : s.router.supports(Feature.signal) ? L('راوتر بشريحة 4G (Router)', '4G SIM router (Router mode)') : 'Router'),
              kv(L('التحكم', 'Control'), L('محلي بالكامل من جوه الشبكة، من غير سحابة', 'Fully local from inside the network, no cloud')),
              kv(L('مستوى الدعم', 'Support level'), testedHere ? L('مجرّب على النسخة دي', 'Tested on this version') : L('تجريبي: النسخة دي ما اتجربتش', 'Experimental: this version is untested'),
                  c: testedHere ? p.primary : p.warning),
              const SizedBox(height: 6),
              Text(
                  L('أوضاع زي Bridge أو Access Point مش متاحة من واجهة الموديل ده. لو اتغيّر الوضع، الراوتر ممكن يبطّل يوزّع عناوين والتطبيق مش هيوصله غير على العنوان الجديد.',
                      'Modes like Bridge or Access Point are not available on this model\'s interface. If the mode changed, the router might stop giving addresses and the app would only reach it at the new address.'),
                  style: TextStyle(color: p.muted, fontSize: 12, height: 1.5)),
            ]),
          ),
          SectionTitle(L('اتصال الموبايل ده', 'This device\'s connection')),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              kv(L('عنوان الراوتر اللي التطبيق بيستخدمه', 'Router address the app uses'), host),
              kv(L('نوع العنوان', 'Address type'), isIp ? L('رقمي', 'Numeric IP') : L('اسم (hostname)', 'Host name')),
              kv(L('العنوان الافتراضي للموديل', 'Model\'s default address'), s.router.modelName.startsWith('ZTE') ? '192.168.1.1' : '192.168.0.1',
                  c: host == (s.router.modelName.startsWith('ZTE') ? '192.168.1.1' : '192.168.0.1') ? p.primary : p.warning),
              kv(L('الوصول للراوتر', 'Reaching the router'), s.error == null ? L('شغال', 'Working') : L('مش واصل', 'Not reachable'), c: s.error == null ? p.primary : p.danger),
              const SizedBox(height: 6),
              Text(L('كروت الشبكة في الجهاز ده:', 'Network adapters on this device:'), style: TextStyle(color: p.muted, fontSize: 12.5)),
              for (final i in _ifaces)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('${i.name}: ${i.addresses.map((a) => a.address).join(', ')}',
                      textDirection: TextDirection.ltr, style: TextStyle(color: p.text, fontSize: 12.5)),
                ),
              if (_ifaces.length > 1)
                Text(L('في أكتر من كارت (واي فاي + بيانات أو VPN). لو التطبيق مش لاقي الراوتر، اقفل الـ VPN أو البيانات.', 'More than one adapter (Wi-Fi + data or VPN). If the app can\'t find the router, turn off VPN or mobile data.'),
                    style: TextStyle(color: p.warning, fontSize: 12)),
              Text(L('العنوان ده جاي من DHCP غالباً. لو عايز عنوان ثابت لجهازك اعمله من "العناوين الثابتة".', 'This address most likely comes from DHCP. For a fixed one use "Fixed IPs".'),
                  style: TextStyle(color: p.muted, fontSize: 11.5)),
            ]),
          ),
          SectionTitle(L('إيه اللي التطبيق يقدر يعمله هنا', 'What the app can do here')),
          AppCard(
            child: Column(children: [
              Row(children: [
                Expanded(child: Text(L('الميزة', 'Feature'), style: TextStyle(fontWeight: FontWeight.w800, color: p.muted, fontSize: 12))),
                SizedBox(width: 56, child: Text(L('قراءة', 'Read'), textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, color: p.muted, fontSize: 12))),
                SizedBox(width: 56, child: Text(L('تعديل', 'Change'), textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, color: p.muted, fontSize: 12))),
              ]),
              for (final f in table)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(f.$1, style: TextStyle(color: p.text)),
                        if (!f.$2 && f.$4.isNotEmpty) Text(f.$4, style: TextStyle(color: p.muted, fontSize: 11)),
                      ]),
                    ),
                    SizedBox(width: 56, child: Icon(f.$2 ? Icons.check_rounded : Icons.close_rounded, size: 18, color: f.$2 ? p.primary : p.muted)),
                    SizedBox(width: 56, child: Icon(f.$3 ? Icons.check_rounded : Icons.close_rounded, size: 18, color: f.$3 ? p.primary : p.muted)),
                  ]),
                ),
            ]),
          ),
          SectionTitle(L('أمان الواي فاي', 'Wi-Fi security')),
          AppCard(
            child: _wifi == null
                ? Text(_wifiErr ?? L('بنقرا...', 'Reading...'), style: TextStyle(color: p.muted))
                : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    kv(L('التشفير', 'Encryption'), _wifi!.securityName, c: _wifi!.isOpen ? p.danger : null),
                    for (final r in _radios) ...[
                      kv('${r.band} GHz: Protected Management Frames', switch ('${r.raw['wifiPMF'] ?? ''}') {
                        '0' => L('مقفول', 'Off'),
                        '1' => L('اختياري', 'Optional'),
                        '2' => L('إجباري', 'Required'),
                        _ => L('مش معروف', 'Unknown'),
                      }),
                      kv('${r.band} GHz: ${L('الدولة', 'Country')}', '${r.raw['countryCode'] ?? '-'}'),
                      kv('${r.band} GHz: ${L('قوة الإرسال', 'Transmit power')}', '${r.txPower}%'),
                      kv('${r.band} GHz: ${L('القناة', 'Channel')}', r.channel == 0 ? L('تلقائي', 'Auto') : '${r.channel}'),
                    ],
                    const SizedBox(height: 6),
                    if (_wifi!.authType == '4')
                      Text(L('⚠️ WPA3 بس: أجهزة قديمة (موبايلات قبل 2019، طابعات، أجهزة ذكية) ممكن ما تعرفش تتصل. WPA2/WPA3 أضمن.',
                              '⚠️ WPA3 only: older devices (phones before 2019, printers, smart devices) may fail to join. WPA2/WPA3 is safer.'),
                          style: TextStyle(color: p.warning, fontSize: 12.5)),
                    Text(
                        L('القنوات المتاحة وأقصى قوة إرسال بيحددها كود الدولة، والتطبيق مش بيتخطاهم. في مصر قنوات 2.4 من 1 لـ 13.',
                            'Available channels and maximum power follow the country code; the app never goes past them. In Egypt 2.4 GHz uses channels 1 to 13.'),
                        style: TextStyle(color: p.muted, fontSize: 12, height: 1.5)),
                  ]),
          ),
          SectionTitle(L('الشريحة والخط', 'SIM and line')),
          AppCard(
            child: Column(children: [
              kv(L('حالة الشريحة', 'SIM status'), s.status == null ? '-' : (s.status!.simReady ? L('جاهزة', 'Ready') : L('مش جاهزة', 'Not ready'))),
              kv(L('المزود', 'Provider'), s.status?.operatorName ?? '-'),
              kv(L('نوع الشبكة', 'Network type'), s.signal?.networkType ?? s.status?.networkType ?? '-'),
              kv('Band', s.signal?.band ?? '-'),
              kv(L('الرقم', 'Number'), L('مش بيتعرض للخصوصية', 'Hidden for privacy')),
              kv('APN / ${L('التجوال', 'Roaming')} / MTU', L('الراوتر مش بيديهم للتطبيق', 'Not given by the router')),
            ]),
          ),
          SectionTitle(L('حاجات مش هتلاقيها على الموديل ده', 'Not available on this model')),
          AppCard(
            child: Text(
                L('IPv6 والإعلانات بتاعته • IGMP Snooping و IPTV • خطوط التليفون VoIP • منفذ USB والتخزين والطباعة • أولوية الصوت والفيديو QoS • خط احتياطي Dual WAN • بيانات القناة لكل جهاز وMCS وWi-Fi 7/MLO • أسباب فصل الواي فاي • بوابة الضيوف والقسائم.\n\nالسبب: السوفتوير ده مش بيعرض الحاجات دي في واجهته. لو راوتر تاني بيدعمها، التطبيق هيعرضها لما نضيف موديله.',
                    'IPv6 and its announcements • IGMP snooping and IPTV • VoIP phone lines • USB, storage and printing • voice/video QoS priority • Dual WAN backup • per-device channel, MCS and Wi-Fi 7/MLO • Wi-Fi disconnect reasons • guest portal and vouchers.\n\nReason: this firmware does not expose them. If another router supports them, the app will show them once its model is added.'),
                style: TextStyle(color: p.text, height: 1.55)),
          ),
          SectionTitle(L('الميزات التجريبية', 'Experimental features')),
          AppCard(
            child: Column(children: [
              for (final f in Extras.kFlags.entries)
                kv(L(f.value.$1, f.value.$2), Extras.flag(s, f.key) ? L('شغالة (تجريبي)', 'On (experimental)') : L('مقفولة', 'Off')),
              Text(L('تقدر تقفل أي ميزة تجريبية من "التحكم المتقدم".', 'Turn any experimental feature off in "Advanced control".'), style: TextStyle(color: p.muted, fontSize: 11.5)),
            ]),
          ),
          SectionTitle(L('النسخ المجرّبة', 'Tested versions')),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              kv('ZLT S50 (e&)', '1.06.3'),
              kv('Router Core', '${Updater.versionName}.${Updater.currentBuild}'),
              Text(L('أي موديل أو نسخة تانية بتشتغل كتجريبي لحد ما نجربها.', 'Any other model or version runs as experimental until tested.'), style: TextStyle(color: p.muted, fontSize: 12)),
            ]),
          ),
        ]),
      ),
    );
  }
}

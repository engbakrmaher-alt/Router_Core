import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n.dart';
import '../router/zlt_adapter.dart';
import '../services/toolkit.dart';
import '../services/updater.dart';
import '../state.dart';
import '../ui.dart';
import 'common.dart';
import 'calculators_screen.dart';
import 'capabilities_screen.dart';
import 'latency_lab_screen.dart';
import 'signal_spots_screen.dart';

/// Network toolbox: calculators, checks and the diagnostics bundle.
class ToolsHubScreen extends StatelessWidget {
  const ToolsHubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    void open(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AppScope(state: s, child: w)));
    Widget tile(IconData i, String t, String sub, Widget page) => AppCard(
          onTap: () => open(page),
          child: Row(children: [
            IconTile(i, color: p.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t, style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                Text(sub, style: TextStyle(color: p.muted, fontSize: 12.5)),
              ]),
            ),
            ForwardChevron(color: p.muted),
          ]),
        );
    return SubPage(
      title: L('أدوات الشبكة', 'Network tools'),
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        PageHeading(L('أدوات', 'Network'), L('حاسبات وفحوصات بتشتغل من جهازك.', 'Calculators and checks that run on your device.'), highlight: L('الشبكة', 'tools')),
        tile(Icons.public_rounded, L('عنوانك على النت', 'Your internet address'), L('IP الخارجي، CGNAT، وسجل تغييره', 'WAN IP, CGNAT and change log'), const WanInfoScreen()),
        tile(Icons.health_and_safety_rounded, L('صحة الشبكة المحلية', 'Local network health'), L('تعارض العناوين، DHCP، ووقت الراوتر', 'IP conflicts, DHCP pool and router clock'), const LanHealthScreen()),
        tile(Icons.swap_horiz_rounded, L('سرعة بين جهازين في البيت', 'Speed between two home devices'), L('من غير ما تستهلك باقة', 'Uses no data plan'), const LanSpeedScreen()),
        tile(Icons.settings_input_antenna_rounded, L('فحص منفذ أو خدمة', 'Check a port or service'), L('هل الخدمة شغالة؟ وشهادة TLS بتاعتها', 'Is it up? Plus its TLS certificate'), const ServiceCheckScreen()),
        tile(Icons.calculate_rounded, L('حاسبة الشبكات الفرعية', 'Subnet calculator'), 'Subnet / CIDR', const SubnetScreen()),
        tile(Icons.compare_arrows_rounded, L('محوّل الوحدات', 'Unit converter'), 'Mbps ⇄ MB/s • GB ⇄ GiB', const ConverterScreen()),
        tile(Icons.network_ping_rounded, L('معمل الاستجابة', 'Latency lab'), L('الراوتر ضد النت، DNS وTLS وIPv6', 'Router vs internet, DNS, TLS and IPv6'), const LatencyLabScreen()),
        tile(Icons.calculate_outlined, L('حاسبات النت', 'Internet calculators'), L('استهلاك، وقت تحميل، سرعة مطلوبة', 'Data, download time, speed needed'), const CalculatorsScreen()),
        tile(Icons.add_location_alt_rounded, L('أحسن مكان للراوتر', 'Best spot for the router'), L('قيس الإشارة في أكتر من مكان وقارن', 'Measure signal in several spots and compare'), const SignalSpotsScreen()),
        tile(Icons.fact_check_outlined, L('قدرات الراوتر', 'Router capabilities'), L('إيه اللي يتقري وإيه اللي يتعدل', 'What can be read and what can be changed'), const CapabilitiesScreen()),
        tile(Icons.fact_check_rounded, L('قايمة تحقق قبل التغيير', 'Pre-change checklist'), L('قبل ما تغيّر إعدادات الشبكة', 'Before changing network settings'), const ChecklistScreen()),
        AppCard(
          onTap: () => exportBundle(context, s),
          child: Row(children: [
            IconTile(Icons.inventory_2_rounded, color: p.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(L('حزمة تشخيص', 'Diagnostics bundle'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                Text(L('ملف فيه حالة الشبكة والسجل من غير أسرار، تبعته للدعم', 'A file with network status and log, no secrets, for support'),
                    style: TextStyle(color: p.muted, fontSize: 12.5)),
              ]),
            ),
            Icon(Icons.download_rounded, color: p.muted),
          ]),
        ),
      ]),
    );
  }
}

/// Network status without passwords, MAC addresses cut to the maker part.
Future<void> exportBundle(BuildContext context, AppState s) async {
  String cut(String mac) => mac.length >= 8 ? '${mac.substring(0, 8)}:xx:xx:xx' : 'xx';
  final b = {
    'app': 'Router Core ${Updater.versionName}.${Updater.currentBuild}',
    'time': DateTime.now().toIso8601String(),
    'router': s.router.modelName,
    'firmware': s.system?.firmware,
    'network': s.status?.networkType,
    'signal': {'level': s.signal?.level, 'rsrp': s.signal?.rsrp, 'sinr': s.signal?.sinr, 'rsrq': s.signal?.rsrq, 'band': s.signal?.band},
    'cpu': s.system?.cpuPercent,
    'memory': s.system?.memUsedPercent,
    'internet': s.internetOk,
    'devices': s.online.length,
    'blocked': s.blocked.length,
    'conflicts': s.ipConflicts.length,
    'availability7d': s.availability().toStringAsFixed(2),
    'outages': [for (final o in s.history.outages.reversed.take(30)) {'start': DateTime.fromMillisecondsSinceEpoch(o.start).toIso8601String(), 'minutes': o.length.inMinutes}],
    'stations': [for (final st in s.stations.values) {'mac': cut(st.mac), 'band': st.band, 'rssi': st.rssi}],
    'log': ZltAdapter.diagnostics,
  };
  final ok = await confirmDialog(context, L('حزمة التشخيص', 'Diagnostics bundle'),
      L('الملف مفيهوش باسوردات ولا أسامي أجهزة، وعناوين MAC مقطوعة. فيه موديل الراوتر والإشارة وسجل الانقطاعات. تحفظه؟',
          'No passwords or device names; MAC addresses are cut. It includes router model, signal and outage log. Save it?'),
      ok: L('احفظ', 'Save'));
  if (ok != true) return;
  final bytes = Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent('  ').convert(b)));
  final path = await FilePicker.platform.saveFile(fileName: 'RouterCore-diagnostics.json', bytes: bytes);
  if (path != null && !Platform.isAndroid && !Platform.isIOS) await File(path).writeAsBytes(bytes);
  if (path != null && context.mounted) snack(context, L('اتحفظت', 'Saved'));
}

Widget _kv(BuildContext context, String k, String v, {Color? c, bool copy = false}) {
  final p = context.pal;
  return InkWell(
    onLongPress: copy
        ? () {
            Clipboard.setData(ClipboardData(text: v));
            snack(context, L('اتنسخ', 'Copied'));
          }
        : null,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        Expanded(child: Text(k, style: TextStyle(color: p.muted))),
        Flexible(child: Text(v, textAlign: TextAlign.end, textDirection: TextDirection.ltr, style: TextStyle(fontWeight: FontWeight.w800, color: c ?? p.text))),
      ]),
    ),
  );
}

class WanInfoScreen extends StatefulWidget {
  const WanInfoScreen({super.key});
  @override
  State<WanInfoScreen> createState() => _WanInfoScreenState();
}

class _WanInfoScreenState extends State<WanInfoScreen> {
  bool _show = false;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final ip = s.currentWanIp;
    final kind = AppState.ipKind(ip);
    final kindText = switch (kind) {
      'cgnat' => L('CGNAT: الشركة مشاركة عنوانك مع ناس تانية. مش هتقدر تفتح منافذ من بره.', 'CGNAT: your provider shares the address. You can\'t open ports from outside.'),
      'private' => L('عنوان خاص: في راوتر تاني قبل ده أو الشركة عاملة NAT (Double NAT).', 'Private address: another router is in front, or the provider uses NAT (double NAT).'),
      'public' => L('عنوان عام: الجهاز ده ظاهر على النت مباشرة.', 'Public address: reachable from the internet.'),
      _ => L('مش معروف لسه', 'Not known yet'),
    };
    return SubPage(
      title: L('عنوانك على النت', 'Internet address'),
      body: ListView(padding: const EdgeInsets.only(bottom: 30, top: 12), children: [
        AppCard(
          child: Column(children: [
            _kv(context, L('العنوان الخارجي (WAN)', 'WAN address'), ip.isEmpty ? '--' : (_show ? ip : '•••.•••.${ip.split('.').last}'), copy: _show),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                onPressed: () => setState(() => _show = !_show),
                icon: Icon(_show ? Icons.visibility_off_rounded : Icons.visibility_rounded, size: 18),
                label: Text(_show ? L('إخفاء', 'Hide') : L('إظهار', 'Show')),
              ),
            ),
            _kv(context, L('نوع العنوان', 'Address type'), kind.toUpperCase(), c: kind == 'public' ? p.success : p.warning),
            Align(alignment: AlignmentDirectional.centerStart, child: Text(kindText, style: TextStyle(color: p.muted, fontSize: 12.5, height: 1.5))),
            const SizedBox(height: 8),
            _kv(context, L('عنوان الراوتر في البيت', 'Router LAN address'), s.router.host),
            _kv(context, L('عنوان جهازك', 'This device'), s.myIps.isEmpty ? '--' : s.myIps.join(', ')),
            _kv(context, L('مدة اتصال النت (WAN)', 'WAN connection time'), s.wanUptime == null ? '--' : Duration(seconds: s.wanUptime!).toString().split('.').first),
            _kv(context, L('مدة تشغيل الراوتر', 'Router uptime'), s.system?.uptimeSeconds == null ? '--' : Duration(seconds: s.system!.uptimeSeconds!).toString().split('.').first),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(L('العام = اللي النت شايفه • الخاص = جوه بيتك أو جوه شبكة الشركة • المحلي = عنوان كل جهاز في البيت.',
              'Public = what the internet sees • Private = inside your home or the provider network • Local = each device at home.'),
              style: TextStyle(color: p.muted, fontSize: 12, height: 1.6)),
        ),
        SectionTitle(L('سجل تغيير العنوان', 'Address changes')),
        if (s.wanLog.isEmpty) AppCard(child: Text(L('لسه مفيش تغييرات متسجلة', 'No changes recorded yet'), style: TextStyle(color: p.muted))),
        for (final e in s.wanLog.take(30))
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(children: [
              Icon(Icons.history_rounded, color: p.muted, size: 18),
              const SizedBox(width: 10),
              Expanded(child: Text(_show ? '${e['ip']}' : '•••.•••.${'${e['ip']}'.split('.').last}', textDirection: TextDirection.ltr, style: TextStyle(color: p.text))),
              Text(fmtAgo(DateTime.fromMillisecondsSinceEpoch((e['at'] as num).toInt())), style: TextStyle(color: p.muted, fontSize: 12)),
            ]),
          ),
      ]),
    );
  }
}

class LanHealthScreen extends StatelessWidget {
  const LanHealthScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final pool = s.poolSize;
    final skew = s.clockSkew;
    return SubPage(
      title: L('صحة الشبكة المحلية', 'Local network health'),
      body: ListView(padding: const EdgeInsets.only(bottom: 30, top: 12), children: [
        AppCard(
          child: Column(children: [
            _kv(context, L('تعارض عناوين IP', 'IP conflicts'), s.ipConflicts.isEmpty ? L('مفيش ✅', 'None ✅') : '${s.ipConflicts.length} ⚠️',
                c: s.ipConflicts.isEmpty ? p.success : p.danger),
            for (final (ip, macs) in s.ipConflicts)
              Text('$ip: ${macs.map(s.nameOf).join('، ')}', style: TextStyle(color: p.danger, fontSize: 12.5)),
            _kv(context, L('عناوين DHCP المستخدمة', 'DHCP addresses in use'), pool == null ? '${s.devices.length}' : '${s.devices.length} / $pool',
                c: pool != null && s.devices.length >= pool * 0.9 ? p.danger : null),
            _kv(context, L('فرق ساعة الراوتر عن جهازك', 'Router clock vs this device'),
                skew == null ? '--' : (skew.inMinutes.abs() < 2 ? L('مظبوطة ✅', 'In sync ✅') : L('${skew.inMinutes} دقيقة', '${skew.inMinutes} min')),
                c: skew != null && skew.inMinutes.abs() >= 2 ? p.warning : null),
            if (skew != null && skew.inMinutes.abs() >= 2)
              Text(L('لو الساعة غلط، مواعيد الراوتر والسجلات هتبقى غلط. ظبّطها من System Settings في الراوتر (NTP).', 'A wrong clock breaks router schedules and logs. Fix it in the router\'s System Settings (NTP).'),
                  style: TextStyle(color: p.muted, fontSize: 12)),
            _kv(context, L('نسبة توفر النت (7 أيام)', 'Internet availability (7 days)'), '${s.availability().toStringAsFixed(2)}%'),
            _kv(context, L('متوسط وقت الرجوع بعد الانقطاع', 'Mean time to recover'), s.mttr == null ? '--' : L('${s.mttr!.inMinutes} دقيقة', '${s.mttr!.inMinutes} min')),
            _kv(context, L('السبب دلوقتي', 'Current cause'), s.outageCause),
          ]),
        ),
        SectionTitle(L('الانقطاعات حسب الساعة', 'Outages by hour')),
        AppCard(
          child: SizedBox(
            height: 90,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final (i, v) in s.outageHours.indexed)
                Expanded(
                  child: Tooltip(
                    message: '$i:00 → $v',
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      height: 4.0 + v * 12,
                      decoration: BoxDecoration(color: v == 0 ? p.accentSoft : p.danger, borderRadius: BorderRadius.circular(3)),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class LanSpeedScreen extends StatefulWidget {
  const LanSpeedScreen({super.key});
  @override
  State<LanSpeedScreen> createState() => _LanSpeedScreenState();
}

class _LanSpeedScreenState extends State<LanSpeedScreen> {
  final _peer = TextEditingController();
  List<String> _ips = [];
  String? _result;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Toolkit.localIps().then((v) => mounted ? setState(() => _ips = v) : null);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SubPage(
      title: L('سرعة بين جهازين', 'Device-to-device speed'),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(L('شغّل Router Core على جهازين على نفس الشبكة. الأول يدوس "استقبل"، والتاني يكتب عنوانه ويدوس "قيس". الاختبار جوه البيت ومش بيستهلك باقة.',
            'Run Router Core on two devices on the same network. One taps "Host", the other enters its address and taps "Measure". It stays inside your home and uses no data plan.'),
            style: TextStyle(color: p.muted, height: 1.6)),
        const SizedBox(height: 14),
        AppCard(
          margin: EdgeInsets.zero,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(L('الجهاز ده', 'This device'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
            Text(_ips.join('  •  '), textDirection: TextDirection.ltr, style: TextStyle(color: p.muted)),
            const SizedBox(height: 10),
            PrimaryButton(
              outlined: Toolkit.hosting,
              label: Toolkit.hosting ? L('وقّف الاستقبال', 'Stop hosting') : L('استقبل (خلّي الجهاز ده الطرف التاني)', 'Host (be the other side)'),
              icon: Icons.wifi_tethering_rounded,
              onPressed: () async {
                try {
                  Toolkit.hosting ? await Toolkit.stopLanHost() : await Toolkit.startLanHost();
                } catch (e) {
                  if (context.mounted) snack(context, '$e', error: true);
                }
                setState(() {});
              },
            ),
          ]),
        ),
        const SizedBox(height: 14),
        TextField(controller: _peer, keyboardType: TextInputType.number, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: L('عنوان الجهاز التاني', 'Other device address'))),
        const SizedBox(height: 10),
        PrimaryButton(
          label: L('قيس', 'Measure'),
          icon: Icons.speed_rounded,
          busy: _busy,
          onPressed: () async {
            setState(() {
              _busy = true;
              _result = null;
            });
            try {
              final v = await Toolkit.lanTest(_peer.text.trim());
              setState(() => _result = '${v.toStringAsFixed(1)} Mbps');
            } catch (e) {
              setState(() => _result = L('فشل: اتأكد إن الجهاز التاني داس "استقبل"', 'Failed: make sure the other device tapped "Host"'));
            } finally {
              setState(() => _busy = false);
            }
          },
        ),
        if (_result != null) Padding(padding: const EdgeInsets.all(20), child: Center(child: Text(_result!, style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: p.text)))),
      ]),
    );
  }
}

class ServiceCheckScreen extends StatefulWidget {
  const ServiceCheckScreen({super.key});
  @override
  State<ServiceCheckScreen> createState() => _ServiceCheckScreenState();
}

class _ServiceCheckScreenState extends State<ServiceCheckScreen> {
  final _host = TextEditingController(text: '192.168.0.1');
  final _port = TextEditingController(text: '80');
  String? _out;
  bool _busy = false;

  Future<void> _run({bool tls = false, bool save = false}) async {
    final s = AppScope.read(context);
    final port = int.tryParse(_port.text.trim()) ?? 0;
    if (port <= 0 || port > 65535) return;
    setState(() {
      _busy = true;
      _out = null;
    });
    final r = await Toolkit.checkPort(_host.text.trim(), port);
    var text = r.open ? L('✅ الخدمة شغالة (${r.ms} ms)', '✅ Service is up (${r.ms} ms)') : L('❌ مفيش رد على المنفذ ده', '❌ No answer on this port');
    if (tls && r.open) {
      final c = await Toolkit.certificate(_host.text.trim(), port);
      if (c == null) {
        text += L('\nمفيش شهادة TLS على المنفذ ده', '\nNo TLS certificate on this port');
      } else {
        text += '\n${L('الجهة', 'Subject')}: ${c.subject}\n${L('المُصدر', 'Issuer')}: ${c.issuer}\n${L('تنتهي', 'Expires')}: ${c.end.toString().split(' ').first} (${L('${c.daysLeft} يوم', '${c.daysLeft} days')})\n${c.trusted ? L('موثوقة ✅', 'Trusted ✅') : L('غير موثوقة (شهادة ذاتية أو منتهية) ⚠️', 'Not trusted (self-signed or expired) ⚠️')}';
        if (save) {
          await s.services.add({'host': _host.text.trim(), 'port': port, 'expires': c.end.millisecondsSinceEpoch});
          text += L('\nاتحفظت، هنفكرك قبل ما تخلص بـ 14 يوم.', '\nSaved; you\'ll be reminded 14 days before expiry.');
        }
      }
    }
    setState(() {
      _out = text;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    return SubPage(
      title: L('فحص منفذ أو خدمة', 'Port / service check'),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          Expanded(flex: 3, child: TextField(controller: _host, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: L('العنوان', 'Address')))),
          const SizedBox(width: 8),
          Expanded(child: TextField(controller: _port, keyboardType: TextInputType.number, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: L('المنفذ', 'Port')))),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: PrimaryButton(label: L('افحص', 'Check'), busy: _busy, onPressed: () => _run())),
          const SizedBox(width: 8),
          Expanded(child: PrimaryButton(outlined: true, label: L('افحص الشهادة', 'Check TLS'), onPressed: _busy ? null : () => _run(tls: true))),
        ]),
        TextButton(onPressed: _busy ? null : () => _run(tls: true, save: true), child: Text(L('افحص الشهادة واحفظها للتذكير', 'Check TLS and save a reminder'))),
        if (_out != null) AppCard(margin: const EdgeInsets.only(top: 8), child: SelectableText(_out!, style: TextStyle(color: p.text, height: 1.6))),
        if (s.services.all.isNotEmpty) ...[
          SectionTitle(L('شهادات محفوظة', 'Saved certificates')),
          for (final x in s.services.all)
            AppCard(
              margin: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Expanded(child: Text('${x['host']}:${x['port']}', textDirection: TextDirection.ltr, style: TextStyle(color: p.text))),
                Text(L('${DateTime.fromMillisecondsSinceEpoch((x['expires'] as num).toInt()).difference(DateTime.now()).inDays} يوم', '${DateTime.fromMillisecondsSinceEpoch((x['expires'] as num).toInt()).difference(DateTime.now()).inDays} days'),
                    style: TextStyle(color: p.muted)),
                IconButton(icon: Icon(Icons.delete_outline_rounded, color: p.danger), onPressed: () async {
                  await s.services.remove('${x['id']}');
                  setState(() {});
                }),
              ]),
            ),
        ],
      ]),
    );
  }
}

class SubnetScreen extends StatefulWidget {
  const SubnetScreen({super.key});
  @override
  State<SubnetScreen> createState() => _SubnetScreenState();
}

class _SubnetScreenState extends State<SubnetScreen> {
  final _ip = TextEditingController(text: '192.168.0.1/24');
  final _mask = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final r = Subnet.parse(_ip.text, _mask.text);
    return SubPage(
      title: L('حاسبة الشبكات', 'Subnet calculator'),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: _ip, textDirection: TextDirection.ltr, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: L('العنوان أو CIDR (زي 192.168.1.5/24)', 'IP or CIDR (e.g. 192.168.1.5/24)'))),
        const SizedBox(height: 10),
        TextField(controller: _mask, textDirection: TextDirection.ltr, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: L('القناع (اختياري)', 'Mask (optional)'))),
        const SizedBox(height: 12),
        if (r == null)
          Text(L('اكتب عنوان صحيح', 'Enter a valid address'), style: TextStyle(color: p.danger))
        else
          AppCard(
            margin: EdgeInsets.zero,
            child: Column(children: [
              _kv(context, L('الشبكة', 'Network'), '${r.network}/${r.prefix}', copy: true),
              _kv(context, L('القناع', 'Mask'), r.mask, copy: true),
              _kv(context, 'Wildcard', r.wildcard, copy: true),
              _kv(context, L('أول عنوان', 'First host'), r.first, copy: true),
              _kv(context, L('آخر عنوان', 'Last host'), r.last, copy: true),
              _kv(context, 'Broadcast', r.broadcast, copy: true),
              _kv(context, L('عدد الأجهزة', 'Usable hosts'), '${r.hosts}'),
            ]),
          ),
      ]),
    );
  }
}

class ConverterScreen extends StatefulWidget {
  const ConverterScreen({super.key});
  @override
  State<ConverterScreen> createState() => _ConverterScreenState();
}

class _ConverterScreenState extends State<ConverterScreen> {
  final _mbps = TextEditingController(text: '20');
  final _gb = TextEditingController(text: '10');

  @override
  Widget build(BuildContext context) {
    final m = double.tryParse(_mbps.text) ?? 0;
    final g = double.tryParse(_gb.text) ?? 0;
    final secsForGb = m > 0 ? g * 8000 / m : 0;
    return SubPage(
      title: L('محوّل الوحدات', 'Unit converter'),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: _mbps, keyboardType: TextInputType.number, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Mbps')),
        AppCard(
          margin: const EdgeInsets.symmetric(vertical: 10),
          child: Column(children: [
            _kv(context, 'MB/s', (m / 8).toStringAsFixed(2)),
            _kv(context, 'Kbps', (m * 1000).toStringAsFixed(0)),
            _kv(context, L('في الساعة', 'Per hour'), '${(m / 8 * 3600 / 1000).toStringAsFixed(2)} GB'),
          ]),
        ),
        TextField(controller: _gb, keyboardType: TextInputType.number, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'GB')),
        AppCard(
          margin: const EdgeInsets.symmetric(vertical: 10),
          child: Column(children: [
            _kv(context, 'GiB', (g * 1e9 / 1073741824).toStringAsFixed(3)),
            _kv(context, 'MB', (g * 1000).toStringAsFixed(0)),
            _kv(context, L('وقت تحميلها بالسرعة اللي فوق', 'Download time at the speed above'),
                m > 0 ? Duration(seconds: secsForGb.round()).toString().split('.').first : '--'),
          ]),
        ),
      ]),
    );
  }
}

class ChecklistScreen extends StatefulWidget {
  const ChecklistScreen({super.key});
  @override
  State<ChecklistScreen> createState() => _ChecklistScreenState();
}

class _ChecklistScreenState extends State<ChecklistScreen> {
  final Set<int> _done = {};

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final items = [
      L('اختار وقت محدش بيستخدم فيه النت', 'Pick a time nobody is using the internet'),
      L('خد نسخة من إعدادات الراوتر (الإعدادات ← نسخة من إعدادات الراوتر)', 'Back up the router settings (Settings → Router settings backup)'),
      L('اتأكد إن عندك كابل أو جهاز تاني متصل لو الواي فاي فصل', 'Keep a cable or another device connected in case Wi-Fi drops'),
      L('اكتب الاسم والباسورد الجديد في مكان آمن قبل ما تغيّرهم', 'Write down the new name and password somewhere safe first'),
      L('غيّر حاجة واحدة بس في المرة', 'Change one thing at a time'),
      L('بعد التغيير: اعمل اختبار سرعة وقارنه بالخط الأساسي', 'After the change: run a speed test and compare with your baseline'),
      L('لو حاجة باظت: رجّع النسخة التلقائية من "النسخ التلقائية"', 'If something breaks: restore the automatic snapshot'),
    ];
    return SubPage(
      title: L('قايمة تحقق', 'Checklist'),
      body: ListView(padding: const EdgeInsets.only(top: 12, bottom: 30), children: [
        for (final (i, t) in items.indexed)
          AppCard(
            padding: EdgeInsets.zero,
            child: CheckboxListTile(
              value: _done.contains(i),
              onChanged: (v) => setState(() => v == true ? _done.add(i) : _done.remove(i)),
              title: Text(t, style: TextStyle(color: p.text, decoration: _done.contains(i) ? TextDecoration.lineThrough : null)),
            ),
          ),
        Padding(padding: const EdgeInsets.all(20), child: Text(L('${_done.length} من ${items.length}', '${_done.length} of ${items.length}'), textAlign: TextAlign.center, style: TextStyle(color: p.muted))),
      ]),
    );
  }
}

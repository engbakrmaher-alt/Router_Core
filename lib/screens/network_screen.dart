import 'package:flutter/material.dart';

import '../l10n.dart';
import '../router/router_adapter.dart';
import '../ui.dart';
import 'common.dart';

/// Advanced network settings: both Wi-Fi bands (on/off, channel, width,
/// power), DHCP range, DNS and fixed IPs.
class NetworkScreen extends StatefulWidget {
  const NetworkScreen({super.key});

  @override
  State<NetworkScreen> createState() => _NetworkScreenState();
}

class _NetworkScreenState extends State<NetworkScreen> {
  List<WifiRadio>? _radios;
  LanConfig? _lan;
  List<StaticLease>? _leases;
  String? _error;
  bool _busy = false;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _load();
    }
  }

  Future<void> _load() async {
    final s = AppScope.read(context);
    try {
      final r = await s.guarded(s.router.radios);
      final l = await s.guarded(s.router.lanConfig);
      List<StaticLease> le = [];
      try {
        le = await s.guarded(s.router.leases);
      } catch (_) {}
      if (mounted) {
        setState(() {
          _radios = r;
          _lan = l;
          _leases = le;
          _error = null;
        });
      }
    } on RouterException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _run(Future<void> Function() f, String ok) async {
    final s = AppScope.read(context);
    setState(() => _busy = true);
    try {
      s.markSelfChange();
      await s.guarded(f);
      s.addEvent('info', ok);
      if (mounted) snack(context, ok);
      await Future<void>.delayed(const Duration(seconds: 3));
      await _load();
    } on RouterException catch (e) {
      if (mounted) snack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _warn() async =>
      await confirmDialog(context, L('تأكيد', 'Confirm'),
          L('الواي فاي هيفصل ثواني عن كل الأجهزة وبعدين يرجع. تكمل؟', 'Wi-Fi will drop for a few seconds on every device. Continue?'),
          ok: L('كمّل', 'Continue')) ==
      true;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    return SubPage(
      title: L('إعدادات الشبكة المتقدمة', 'Advanced network'),
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        PageHeading(L('الشبكة', 'Network'), L('الترددين، القناة، عرض القناة، DHCP، DNS والعناوين الثابتة.', 'Both bands, channel, width, DHCP, DNS and fixed IPs.'),
            highlight: L('المتقدمة', 'settings')),
        if (_error != null) ErrorBox(_error!, onRetry: _load),
        if (_radios == null && _error == null) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
        if (_busy) const LinearProgressIndicator(),
        for (final r in _radios ?? const <WifiRadio>[]) _radioCard(context, r),
        if (_radios != null && !(_radios!.any((r) => r.band == '5')))
          AppCard(child: Text(L('الراوتر ده مفيهوش 5GHz.', 'This router has no 5 GHz band.'), style: TextStyle(color: p.muted))),
        AppCard(
          child: Row(children: [
            IconTile(Icons.analytics_outlined, color: p.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                L('أفضل قناة: سيب القناة على "تلقائي" والراوتر يختار الأقل زحمة. لو النت بيقطع جرّب 1 أو 6 أو 11 في 2.4GHz.',
                    'Best channel: keep it on "Auto" so the router picks the least crowded one. If Wi-Fi drops, try 1, 6 or 11 on 2.4 GHz.'),
                style: TextStyle(color: p.text, fontSize: 12.5, height: 1.5),
              ),
            ),
          ]),
        ),
        if (_lan != null) ...[
          SectionTitle(L('DHCP و DNS', 'DHCP & DNS')),
          _lanCard(context, _lan!),
        ],
        if (_leases != null) ...[
          SectionTitle(L('عناوين ثابتة للأجهزة', 'Fixed IPs (reservations)'),
              trailing: TextButton.icon(onPressed: _busy ? null : () => _addLease(context), icon: const Icon(Icons.add_rounded), label: Text(L('إضافة', 'Add')))),
          if (_leases!.isEmpty) AppCard(child: Text(L('مفيش عناوين ثابتة', 'No reservations'), style: TextStyle(color: p.muted))),
          for (final l in _leases!)
            AppCard(
              padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
              child: Row(children: [
                Icon(iconFor(s, l.mac), color: p.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.nameOf(l.mac), style: TextStyle(fontWeight: FontWeight.w700, color: p.text)),
                    Text('${shownIp(l.ip)}  •  ${shownMac(l.mac)}', textDirection: TextDirection.ltr, style: TextStyle(color: p.muted, fontSize: 12)),
                  ]),
                ),
                IconButton(
                  icon: Icon(Icons.delete_outline_rounded, color: p.danger),
                  onPressed: _busy
                      ? null
                      : () => _run(() => s.router.saveLeases([for (final x in _leases!) if (x != l) x]), L('اتمسح العنوان الثابت', 'Reservation removed')),
                ),
              ]),
            ),
        ],
      ]),
    );
  }

  Widget _radioCard(BuildContext context, WifiRadio r) {
    final s = AppScope.read(context);
    final p = context.pal;
    final chans = r.band == '5' ? [0, 36, 40, 44, 48, 149, 153, 157, 161, 165] : [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13];
    final widths = r.band == '5' ? ['0', '1', '2', '3'] : ['0', '1', '2'];
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          IconTile(Icons.wifi_rounded, color: r.enabled ? p.primary : p.muted),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Wi-Fi ${r.band} GHz', style: TextStyle(fontWeight: FontWeight.w800, color: p.text, fontSize: 16)),
              Text(L('${r.connected} جهاز متصل', '${r.connected} connected'), style: TextStyle(color: p.muted, fontSize: 12.5)),
            ]),
          ),
          Switch(
            value: r.enabled,
            onChanged: _busy
                ? null
                : (v) async {
                    if (!v &&
                        await confirmDialog(context, L('قفل ${r.band} GHz؟', 'Turn off ${r.band} GHz?'),
                                L('كل الأجهزة المتصلة على التردد ده هتفصل، ولو موبايلك عليه التطبيق هيفصل كمان.',
                                    'Every device on this band will disconnect, including this phone if it uses it.'),
                                danger: true) !=
                            true) {
                      return;
                    }
                    await _run(() => s.router.saveRadio(r, enabled: v),
                        v ? L('${r.band} GHz اشتغل', '${r.band} GHz on') : L('${r.band} GHz اتقفل', '${r.band} GHz off'));
                  },
          ),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<int>(
              initialValue: chans.contains(r.channel) ? r.channel : 0,
              decoration: InputDecoration(labelText: L('القناة', 'Channel')),
              items: [for (final c in chans) DropdownMenuItem(value: c, child: Text(c == 0 ? L('تلقائي', 'Auto') : '$c'))],
              onChanged: _busy
                  ? null
                  : (c) async {
                      if (c == null || c == r.channel || !await _warn()) return;
                      await _run(() => s.router.saveRadio(r, channel: c), L('القناة اتغيرت', 'Channel changed'));
                    },
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: widths.contains(r.bandwidth) ? r.bandwidth : null,
              decoration: InputDecoration(labelText: L('عرض القناة', 'Bandwidth')),
              items: [for (final w in widths) DropdownMenuItem(value: w, child: Text(WifiRadio.bandwidthName(r.band, w)))],
              onChanged: _busy
                  ? null
                  : (w) async {
                      if (w == null || w == r.bandwidth || !await _warn()) return;
                      await _run(() => s.router.saveRadio(r, bandwidth: w), L('عرض القناة اتغير', 'Bandwidth changed'));
                    },
            ),
          ),
        ]),
        const SizedBox(height: 10),
        Text(L('قوة الإرسال: ${r.txPower}%', 'Transmit power: ${r.txPower}%'), style: TextStyle(color: p.muted, fontSize: 12.5)),
        if (r.raw['dfsSwitch'] != null)
          Text(L('DFS (قنوات الرادار في 5GHz): ${'${r.raw['dfsSwitch']}' == '1' ? 'شغال' : 'مقفول'}. لما يشتغل الراوتر ممكن يغيّر القناة لوحده لو لقى رادار.', 'DFS (radar channels on 5 GHz): ${'${r.raw['dfsSwitch']}' == '1' ? 'on' : 'off'}. When on, the router may switch channel by itself if it detects radar.'),
              style: TextStyle(color: p.muted, fontSize: 12)),
        Wrap(spacing: 8, children: [
          for (final v in const [50, 75, 100])
            ChoiceChip(
              label: Text('$v%'),
              selected: r.txPower == v,
              onSelected: _busy || r.txPower == v
                  ? null
                  : (_) async {
                      if (!await _warn()) return;
                      await _run(() => s.router.saveRadio(r, txPower: v), L('قوة الإرسال اتغيرت', 'Transmit power changed'));
                    },
            ),
        ]),
      ]),
    );
  }

  Widget _lanCard(BuildContext context, LanConfig c) {
    final s = AppScope.read(context);
    final p = context.pal;
    final dns1 = TextEditingController(text: c.dns1);
    final dns2 = TextEditingController(text: c.dns2);
    final start = TextEditingController(text: c.start);
    final end = TextEditingController(text: c.end);
    final ipRe = RegExp(r'^(\d{1,3}\.){3}\d{1,3}$');
    Widget field(TextEditingController t, String label) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(controller: t, textDirection: TextDirection.ltr, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: label)),
        );
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(L('عنوان الراوتر: ${c.lanIp}  •  ${c.netMask}', 'Router address: ${c.lanIp}  •  ${c.netMask}'),
            style: TextStyle(color: p.muted, fontSize: 12.5)),
        const SizedBox(height: 10),
        field(dns1, L('DNS الأساسي', 'Primary DNS')),
        field(dns2, L('DNS الاحتياطي', 'Secondary DNS')),
        Wrap(spacing: 8, children: [
          for (final (n, a, b) in const [('Cloudflare', '1.1.1.1', '1.0.0.1'), ('Google', '8.8.8.8', '8.8.4.4'), ('AdGuard', '94.140.14.14', '94.140.15.15')])
            ActionChip(label: Text(n), onPressed: () {
              dns1.text = a;
              dns2.text = b;
            }),
          ActionChip(label: Text(L('الراوتر', 'Router')), onPressed: () {
            dns1.text = c.lanIp;
            dns2.text = '';
          }),
        ]),
        Text(L('DNS المشفّر (DoH/DoT): الراوتر ده مش بيدعمه، بس تقدر تشغّله على الموبايل نفسه من إعدادات "DNS خاص" في أندرويد.', 'Encrypted DNS (DoH/DoT): this router doesn\'t support it, but you can enable "Private DNS" on Android itself.'),
            style: TextStyle(color: p.muted, fontSize: 12)),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: field(start, L('أول عنوان', 'Range start'))),
          const SizedBox(width: 10),
          Expanded(child: field(end, L('آخر عنوان', 'Range end'))),
        ]),
        PrimaryButton(
          label: L('حفظ DHCP و DNS', 'Save DHCP & DNS'),
          icon: Icons.save_rounded,
          busy: _busy,
          onPressed: () async {
            for (final t in [dns1, start, end]) {
              if (!ipRe.hasMatch(t.text.trim())) {
                snack(context, L('عنوان غلط: ${t.text}', 'Invalid address: ${t.text}'), error: true);
                return;
              }
            }
            if (dns2.text.trim().isNotEmpty && !ipRe.hasMatch(dns2.text.trim())) {
              snack(context, L('عنوان غلط: ${dns2.text}', 'Invalid address: ${dns2.text}'), error: true);
              return;
            }
            final ok = await confirmDialog(context, L('حفظ؟', 'Save?'),
                L('الراوتر هيطبق الإعدادات وممكن الأجهزة تفصل ثواني.', 'The router applies the settings; devices may drop for a few seconds.'));
            if (ok != true) return;
            await _run(
                () => s.router.saveLanConfig(LanConfig(
                      lanIp: c.lanIp,
                      netMask: c.netMask,
                      dhcp: c.dhcp,
                      dns1: dns1.text.trim(),
                      dns2: dns2.text.trim(),
                      start: start.text.trim(),
                      end: end.text.trim(),
                      leaseHours: c.leaseHours,
                    )),
                L('اتحفظت إعدادات الشبكة', 'Network settings saved'));
          },
        ),
      ]),
    );
  }

  Future<void> _addLease(BuildContext context) async {
    final s = AppScope.read(context);
    final devs = [for (final d in s.devices) if (!(_leases ?? []).any((l) => l.mac == d.mac)) d];
    if (devs.isEmpty) {
      snack(context, L('كل الأجهزة المتصلة ليها عنوان ثابت', 'Every connected device already has one'));
      return;
    }
    final d = await showModalBottomSheet<ConnectedDevice>(
      context: context,
      builder: (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.symmetric(vertical: 16), children: [
        Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 8), child: Text(L('ثبّت الـ IP الحالي لجهاز', 'Fix the current IP of a device'))),
        for (final d in devs)
          ListTile(
            leading: Icon(iconFor(s, d.mac, d.hostname, d.interface)),
            title: Text(s.nameOf(d.mac, d.hostname)),
            subtitle: Text(shownIp(d.ip), textDirection: TextDirection.ltr),
            onTap: () => Navigator.pop(c, d),
          ),
      ]),
    );
    if (d == null) return;
    await _run(() => s.router.saveLeases([...?_leases, StaticLease(d.ip, d.mac)]), L('العنوان اتثبّت', 'IP reserved'));
  }
}

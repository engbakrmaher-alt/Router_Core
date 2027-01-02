import 'package:flutter/material.dart';

import '../router/router_adapter.dart';
import '../ui.dart';
import 'common.dart';
import 'devices_screen.dart';
import 'shell.dart';
import 'wifi_screen.dart';
import '../l10n.dart';
import 'ribbon.dart';

class SecurityScreen extends StatefulWidget {
  const SecurityScreen({super.key});

  @override
  State<SecurityScreen> createState() => _SecurityScreenState();
}

class _SecurityScreenState extends State<SecurityScreen> {
  WifiSettings? _wifi;
  String? _wifiError;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _loadWifi();
    }
  }

  Future<void> _loadWifi() async {
    final s = AppScope.read(context);
    try {
      final w = await s.guarded(s.router.wifiSettings);
      if (mounted) setState(() => _wifi = w);
    } on RouterException catch (e) {
      if (mounted) setState(() => _wifiError = e.message);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final w = _wifi;
    final weakWifi = w != null && (w.isOpen || w.authType == '1');
    final shortPass = w != null && !w.isOpen && w.password.length < 10;
    final strangers = [for (final d in s.devices) if (s.isNew(d.mac) && !s.blocked.contains(d.mac)) d];
    final issues = (weakWifi ? 1 : 0) + (shortPass ? 1 : 0) + (strangers.isNotEmpty ? 1 : 0);
    final secure = issues == 0;
    final trusted = [for (final d in s.devices) if (!s.isNew(d.mac)) d];

    return TabPage(
      icon: Icons.verified_user_outlined,
      title: tr('مركز الأمان'),
      onRefresh: () async {
        await s.refresh();
        await _loadWifi();
      },
      children: [
        if (s.identityWarning != null)
          AppCard(
            color: p.danger.withValues(alpha: 0.08),
            borderColor: p.danger.withValues(alpha: 0.4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [Icon(Icons.gpp_bad_rounded, color: p.danger), const SizedBox(width: 8), Expanded(child: Text(s.identityWarning!, style: TextStyle(color: p.text)))]),
              Align(alignment: AlignmentDirectional.centerEnd, child: TextButton(onPressed: s.trustCurrentRouter, child: Text(L('ده الراوتر بتاعي، صدّقه', 'This is my router, trust it')))),
            ]),
          ),
        RibbonColumns(children: [
          AppCard(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: (secure ? const Color(0xFFE0F1E7) : const Color(0xFFFBE5D9)).withValues(alpha: Theme.of(context).brightness == Brightness.dark ? 0.15 : 1),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(12)),
                    child: Icon(secure ? Icons.verified_user_outlined : Icons.gpp_maybe_outlined, color: secure ? p.success : p.warning, size: 26),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(secure ? tr('شبكتك في أمان') : tr('في حاجات محتاجة تتظبط'),
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 22, height: 1.3, color: secure ? p.success : p.warning)),
                      Text(secure ? tr('بنراجع التشفير، الباسورد، والأجهزة الغريبة') : trf('{0} ملاحظة', [issues]), style: TextStyle(color: p.muted, fontSize: 12)),
                    ]),
                  ),
                ]),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0xFFFBE5D9).withValues(alpha: Theme.of(context).brightness == Brightness.dark ? 0.15 : 1), borderRadius: BorderRadius.circular(10)),
                child: Text(L('HTTP · اتصال الراوتر داخل الشبكة غير مشفر. استخدم شبكة موثوقة، مش واي فاي عام.', 'HTTP · the router connection inside the network is not encrypted. Use a trusted network, never public Wi-Fi.'),
                    style: const TextStyle(color: Color(0xFFC8643F), fontSize: 12, height: 1.45)),
              ),
              if (s.storage.readObject('adminWeak')['weak'] == true) ...[
                const SizedBox(height: 8),
                Text(L('باسورد دخول الراوتر سهل أو الافتراضي. غيّره من صفحة الراوتر: Management ← System Settings ← Modify Password، واستخدم 10 حروف وأرقام على الأقل.',
                    'The router admin password is weak or the default. Change it on the router page: Management → System Settings → Modify Password, with at least 10 letters and digits.'),
                    style: TextStyle(color: p.warning, fontSize: 12.5, height: 1.5)),
              ],
            ]),
          ),
          RibbonCard(
            icon: Icons.verified_user_outlined,
            title: L('إعدادات أمان موصى بيها', 'Recommended security'),
            child: Column(children: [
              for (final (ok, t) in [
                (w != null && !weakWifi, L('تشفير WPA2 أو أعلى', 'WPA2 encryption or higher')),
                (w != null && !shortPass && !(w.isOpen), L('باسورد واي فاي 10 حروف أو أكتر', 'Wi-Fi password of 10+ characters')),
                (s.storage.readObject('adminWeak')['weak'] != true, L('باسورد الراوتر مش الافتراضي', 'Router password is not the default')),
                (s.storage.readObject('notif')['newDevice'] != false, L('تنبيه الأجهزة الجديدة شغال', 'New-device alerts on')),
                (strangers.isEmpty, L('كل الأجهزة معروفة', 'All devices recognised')),
                (s.snapshots.isNotEmpty, L('في نسخة من إعدادات الراوتر', 'A router settings snapshot exists')),
              ])
                RibbonRow(icon: Icons.check_rounded, title: t, trailing: RibbonPill(ok ? L('مكتمل', 'Done') : L('راجع', 'Review'), tint: ok ? 2 : 0)),
              const SizedBox(height: 6),
              Text(L('الاقتراحات دي مش بتتطبق لوحدها. كل تغيير بتعمله بنفسك من الصفحة بتاعته.', 'These are never applied silently. You make each change yourself from its page.'),
                  style: TextStyle(color: p.muted, fontSize: 11.5)),
            ]),
          ),
          RibbonCard(
            icon: Icons.verified_user_outlined,
            title: tr('الفحص'),
            child: Column(children: [
              RibbonRow(
                icon: Icons.lock_outline_rounded,
                title: tr('تشفير الواي فاي'),
                subtitle: weakWifi ? tr('خلّيه WPA2 أو أعلى من إعدادات الواي فاي') : null,
                trailing: RibbonPill(w?.securityName ?? (_wifiError != null ? tr('مش متاح') : '...'), tint: w != null && weakWifi ? 1 : 0),
                onTap: () => _openWifi(context),
              ),
              RibbonRow(
                icon: Icons.lock_outline_rounded,
                title: tr('قوة باسورد الواي فاي'),
                subtitle: shortPass ? tr('استخدم 10 حروف وأرقام على الأقل') : null,
                trailing: RibbonPill(w == null ? '...' : (w.isOpen ? tr('مفيش باسورد') : (shortPass ? tr('قصير') : tr('كويس'))), tint: w != null && (shortPass || w.isOpen) ? 1 : 0),
                onTap: () => _openWifi(context),
              ),
              RibbonRow(
                icon: Icons.wifi_rounded,
                title: tr('إخفاء اسم الشبكة'),
                trailing: RibbonPill(w == null ? '...' : (w.hidden ? tr('مخفية') : tr('ظاهرة'))),
                onTap: () => _openWifi(context),
              ),
              RibbonRow(
                icon: Icons.devices_outlined,
                tint: 1,
                title: tr('أجهزة غريبة'),
                subtitle: strangers.isEmpty ? null : tr('راجعهم تحت وسمّي اللي تعرفه أو احظره'),
                trailing: RibbonPill(strangers.isEmpty ? tr('مفيش') : trf('{0} جهاز', [strangers.length]), tint: strangers.isEmpty ? 0 : 1),
              ),
              RibbonRow(
                icon: Icons.notifications_none_rounded,
                title: tr('تنبيه الأجهزة الجديدة'),
                trailing: Switch(
                  value: s.storage.newDeviceAlerts,
                  onChanged: (v) async {
                    await s.storage.setNewDeviceAlerts(v);
                    setState(() {});
                  },
                ),
              ),
            ]),
          ),
          if (strangers.isNotEmpty)
            RibbonCard(
              icon: Icons.gpp_maybe_outlined,
              title: tr('أجهزة محتاجة مراجعة'),
              child: Column(children: [for (final d in strangers) DeviceTile(flat: true, mac: d.mac, device: d)]),
            ),
          RibbonCard(
            icon: Icons.devices_outlined,
            title: trf('الأجهزة الموثوقة ({0})', [trusted.length]),
            child: Column(children: [
              for (final d in trusted)
                RibbonRow(
                  icon: deviceIcon(d.hostname, d.interface),
                  title: s.nameOf(d.mac, d.hostname),
                  trailing: RibbonPill(L('موثوق', 'Trusted'), tint: 2),
                  onTap: () => openDeviceSheet(context, d.mac),
                ),
            ]),
          ),
        ]),
      ],
    );
  }

  void _openWifi(BuildContext context) {
    final s = AppScope.read(context);
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => AppScope(state: s, child: WifiScreen(guard: s))))
        .then((_) => _loadWifi());
  }

  Widget _check(BuildContext context,
      {required IconData icon, required String title, required String value, bool? ok, String? hint, VoidCallback? onTap}) {
    final p = context.pal;
    final c = ok == null ? p.muted : (ok ? p.success : p.warning);
    return AppCard(
      padding: EdgeInsets.fromLTRB(14, 12, 14, 12),
      onTap: onTap,
      child: Row(children: [
        IconTile(icon, color: p.primary, size: 42),
        SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
            if (hint != null) Text(hint, style: TextStyle(color: p.muted, fontSize: 12)),
          ]),
        ),
        Pill(value, c, icon: ok == null ? null : (ok ? Icons.check_rounded : Icons.priority_high_rounded)),
      ]),
    );
  }
}

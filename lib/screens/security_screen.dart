import 'package:flutter/material.dart';

import '../router/router_adapter.dart';
import '../ui.dart';
import 'common.dart';
import 'devices_screen.dart';
import 'shell.dart';
import 'wifi_screen.dart';
import '../l10n.dart';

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
      actions: [EventsButton()],
      onRefresh: () async {
        await s.refresh();
        await _loadWifi();
      },
      children: [
        AppCard(
          margin: EdgeInsets.fromLTRB(16, 18, 16, 6),
          padding: EdgeInsets.all(20),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Pill(secure ? tr('آمنة') : trf('{0} ملاحظة', [issues]), secure ? p.success : p.warning, dot: true),
                SizedBox(height: 10),
                Text(secure ? tr('شبكتك في أمان') : tr('في حاجات محتاجة تتظبط'),
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 26, height: 1.3, color: p.text)),
                SizedBox(height: 4),
                Text(tr('بنراجع التشفير، الباسورد، والأجهزة الغريبة'), style: TextStyle(color: p.muted, fontSize: 12.5)),
              ]),
            ),
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                color: (secure ? p.success : p.warning).withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(secure ? Icons.verified_user_rounded : Icons.gpp_maybe_rounded,
                  size: 46, color: secure ? p.success : p.warning),
            ),
          ]),
        ),
        if (s.identityWarning != null)
          AppCard(
            color: p.danger.withValues(alpha: 0.08),
            borderColor: p.danger.withValues(alpha: 0.4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [Icon(Icons.gpp_bad_rounded, color: p.danger), const SizedBox(width: 8), Expanded(child: Text(s.identityWarning!, style: TextStyle(color: p.text)))]),
              Align(alignment: AlignmentDirectional.centerEnd, child: TextButton(onPressed: s.trustCurrentRouter, child: Text(L('ده الراوتر بتاعي، صدّقه', 'This is my router, trust it')))),
            ]),
          ),
        if (s.storage.readObject('adminWeak')['weak'] == true)
          AppCard(
            color: p.warning.withValues(alpha: 0.08),
            borderColor: p.warning.withValues(alpha: 0.4),
            child: Row(children: [
              Icon(Icons.password_rounded, color: p.warning),
              const SizedBox(width: 10),
              Expanded(
                child: Text(L('باسورد دخول الراوتر سهل أو الافتراضي. غيّره من صفحة الراوتر: Management ← System Settings ← Modify Password، واستخدم 10 حروف وأرقام على الأقل.',
                    'The router admin password is weak or the default. Change it on the router page: Management → System Settings → Modify Password, with at least 10 letters and digits.'),
                    style: TextStyle(color: p.text, fontSize: 13, height: 1.5)),
              ),
            ]),
          ),
        AppCard(
          child: Row(children: [
            Icon(Icons.http_rounded, color: p.warning),
            const SizedBox(width: 10),
            Expanded(
              child: Text(L('الراوتر ده بيتكلم HTTP من غير تشفير جوه الشبكة. ادخل عليه بس من شبكة بيتك، مش من واي فاي عام.',
                  'This router talks plain HTTP inside the network. Manage it only from your own network, never from public Wi-Fi.'),
                  style: TextStyle(color: p.muted, fontSize: 12.5, height: 1.5)),
            ),
          ]),
        ),
        SectionTitle(L('إعدادات أمان موصى بيها', 'Recommended security')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final (ok, t) in [
              (w != null && !weakWifi, L('تشفير WPA2 أو أعلى', 'WPA2 encryption or higher')),
              (w != null && !shortPass && !(w.isOpen), L('باسورد واي فاي 10 حروف أو أكتر', 'Wi-Fi password of 10+ characters')),
              (s.storage.readObject('adminWeak')['weak'] != true, L('باسورد الراوتر مش الافتراضي', 'Router password is not the default')),
              (s.storage.readObject('notif')['newDevice'] != false, L('تنبيه الأجهزة الجديدة شغال', 'New-device alerts on')),
              (strangers.isEmpty, L('كل الأجهزة معروفة', 'All devices recognised')),
              (s.snapshots.isNotEmpty, L('في نسخة من إعدادات الراوتر', 'A router settings snapshot exists')),
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Icon(ok ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 20, color: ok ? p.success : p.muted),
                  const SizedBox(width: 10),
                  Expanded(child: Text(t, style: TextStyle(color: p.text))),
                ]),
              ),
            const SizedBox(height: 6),
            Text(L('الاقتراحات دي مش بتتطبق لوحدها. كل تغيير بتعمله بنفسك من الصفحة بتاعته.', 'These are never applied silently. You make each change yourself from its page.'),
                style: TextStyle(color: p.muted, fontSize: 12)),
          ]),
        ),
        SectionTitle(tr('الفحص')),
        _check(
          context,
          icon: Icons.lock_rounded,
          title: tr('تشفير الواي فاي'),
          value: w?.securityName ?? (_wifiError != null ? tr('مش متاح') : '...'),
          ok: w == null ? null : !weakWifi,
          hint: weakWifi ? tr('خلّيه WPA2 أو أعلى من إعدادات الواي فاي') : null,
          onTap: () => _openWifi(context),
        ),
        _check(
          context,
          icon: Icons.password_rounded,
          title: tr('قوة باسورد الواي فاي'),
          value: w == null ? '...' : (w.isOpen ? tr('مفيش باسورد') : (shortPass ? tr('قصير') : tr('كويس'))),
          ok: w == null ? null : !(shortPass || w.isOpen),
          hint: shortPass ? tr('استخدم 10 حروف وأرقام على الأقل') : null,
          onTap: () => _openWifi(context),
        ),
        _check(
          context,
          icon: Icons.visibility_off_rounded,
          title: tr('إخفاء اسم الشبكة'),
          value: w == null ? '...' : (w.hidden ? tr('مخفية') : tr('ظاهرة')),
          ok: w == null ? null : true,
          onTap: () => _openWifi(context),
        ),
        _check(
          context,
          icon: Icons.devices_other_rounded,
          title: tr('أجهزة غريبة'),
          value: strangers.isEmpty ? tr('مفيش') : trf('{0} جهاز', [strangers.length]),
          ok: strangers.isEmpty,
          hint: strangers.isEmpty ? null : tr('راجعهم تحت وسمّي اللي تعرفه أو احظره'),
        ),
        AppCard(
          child: Row(children: [
            IconTile(Icons.notifications_active_rounded, color: p.primary),
            SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('تنبيه الأجهزة الجديدة'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                Text(tr('رسالة أول ما جهاز جديد يدخل الشبكة'), style: TextStyle(color: p.muted, fontSize: 12.5)),
              ]),
            ),
            Switch(
              value: s.storage.newDeviceAlerts,
              onChanged: (v) async {
                await s.storage.setNewDeviceAlerts(v);
                setState(() {});
              },
            ),
          ]),
        ),
        if (strangers.isNotEmpty) ...[
          SectionTitle(tr('أجهزة محتاجة مراجعة')),
          for (final d in strangers) DeviceTile(mac: d.mac, device: d),
        ],
        SectionTitle(trf('الأجهزة الموثوقة ({0})', [trusted.length])),
        for (final d in trusted)
          AppCard(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            onTap: () => openDeviceSheet(context, d.mac),
            child: Row(children: [
              Icon(deviceIcon(d.hostname, d.interface), color: p.primary),
              SizedBox(width: 12),
              Expanded(child: Text(s.nameOf(d.mac, d.hostname), style: TextStyle(color: p.text, fontWeight: FontWeight.w700))),
              Icon(Icons.verified_rounded, color: p.success, size: 20),
            ]),
          ),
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

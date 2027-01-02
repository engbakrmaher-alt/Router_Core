import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'reauth.dart';

import '../router/router_adapter.dart';
import '../state.dart';
import '../ui.dart';
import '../l10n.dart';

class WifiScreen extends StatefulWidget {
  final AppState guard;
  const WifiScreen({super.key, required this.guard});

  @override
  State<WifiScreen> createState() => _WifiScreenState();
}

class _WifiScreenState extends State<WifiScreen> {
  WifiSettings? _current;
  final _ssid = TextEditingController();
  final _pass = TextEditingController();
  bool _hidden = false;
  bool _showPass = false;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final w = await widget.guard.guarded(widget.guard.router.wifiSettings);
      _current = w;
      _ssid.text = w.ssid;
      _pass.text = w.password;
      _hidden = w.hidden;
    } on RouterException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _loading = false);
  }

  String? _validate() {
    final ssid = _ssid.text.trim();
    if (ssid.isEmpty || ssid.length > 32) return tr('اسم الشبكة لازم يكون من 1 لـ 32 حرف.');
    final open = _current?.isOpen ?? false;
    final p = _pass.text;
    if (!open && (p.length < 8 || p.length > 63)) return tr('الباسورد لازم يكون من 8 لـ 63 حرف.');
    return null;
  }

  Future<void> _save() async {
    final problem = _validate();
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('حفظ إعدادات الواي فاي')),
        content: Text(
          tr('كل الأجهزة هتفصل من الواي فاي ثواني. لو غيّرت الاسم أو الباسورد، لازم تتصل تاني بالبيانات الجديدة، والتطبيق نفسه هيفصل لحد ما موبايلك يتصل.'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('احفظ'))),
        ],
      ),
    );
    if (ok != true) return;
    final c = _current!;
    setState(() {
      _saving = true;
      _error = null;
    });
    final updated = WifiSettings(
      enabled: c.enabled,
      ssid: _ssid.text.trim(),
      password: _pass.text,
      hidden: _hidden,
      authType: c.authType,
      cipher: c.cipher,
    );
    try {
      await widget.guard.guarded(() => widget.guard.router.saveWifiSettings(updated));
      _current = updated;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('اتحفظ. الواي فاي بيعيد التشغيل دلوقتي.'))),
        );
      }
    } on RouterException catch (e) {
      // The Wi-Fi restart can cut this phone off before the reply arrives
      _error = e.kind == RouterErrorKind.unreachable
          ? tr('الواي فاي بيعيد التشغيل. اتصل بالشبكة تاني وافتح التطبيق.')
          : e.message;
    }
    if (mounted) setState(() => _saving = false);
  }

  String _qrData() {
    String esc(String v) => v.replaceAllMapped(RegExp(r'([\\;,:"])'), (m) => '\\${m[1]}');
    final open = _current?.isOpen ?? false;
    final type = open ? 'nopass' : 'WPA';
    final pass = open ? '' : 'P:${esc(_pass.text)};';
    return 'WIFI:T:$type;S:${esc(_ssid.text.trim())};$pass${_hidden ? 'H:true;' : ''};';
  }

  void _showQr() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.pal.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(30))),
      builder: (c) => Padding(
        padding: EdgeInsets.fromLTRB(24, 24, 24, 32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr('امسح الكود عشان تتصل'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          SizedBox(height: 16),
          Container(
            padding: EdgeInsets.all(14),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
            child: QrImageView(data: _qrData(), size: 220, backgroundColor: Colors.white),
          ),
          SizedBox(height: 12),
          Text(_ssid.text.trim(), style: TextStyle(color: context.pal.muted)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('الواي فاي'), style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          if (_current != null)
            IconButton(
              tooltip: tr('QR للمشاركة'),
              icon: Icon(Icons.qr_code_rounded, color: context.pal.primary),
              onPressed: _showQr,
            ),
        ],
      ),
      body: LuxBackground(
        child: _loading
            ? Center(child: CircularProgressIndicator(color: context.pal.primary))
            : ListView(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  Text(tr('غيّر اسم الشبكة والباسورد، أو اخفي الشبكة. (2.4 جيجا)'),
                      style: TextStyle(color: context.pal.muted)),
                  SizedBox(height: 16),
                  TextField(
                    controller: _ssid,
                    enabled: _current != null,
                    decoration: InputDecoration(labelText: tr('اسم الشبكة'), prefixIcon: Icon(Icons.wifi_rounded)),
                  ),
                  SizedBox(height: 12),
                  if (!(_current?.isOpen ?? false))
                    TextField(
                      controller: _pass,
                      enabled: _current != null,
                      obscureText: !_showPass,
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        labelText: tr('باسورد الواي فاي'),
                        prefixIcon: Icon(Icons.lock_rounded),
                        suffixIcon: IconButton(
                          icon: Icon(_showPass ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                          onPressed: () async {
                            if (!_showPass && !await reauth(context, why: L('عشان تشوف باسورد الواي فاي', 'To see the Wi-Fi password'))) return;
                            setState(() => _showPass = !_showPass);
                          },
                        ),
                      ),
                    ),
                  SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _hidden,
                    onChanged: _current == null ? null : (v) => setState(() => _hidden = v),
                    title: Text(tr('إخفاء الشبكة'), style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(tr('محدش هيشوفها غير لو كتب اسمها بإيده'),
                        style: TextStyle(color: context.pal.muted, fontSize: 12.5)),
                  ),
                  if (_error != null) ...[
                    SizedBox(height: 8),
                    AppCard(
                      margin: EdgeInsets.zero,
                      borderColor: context.pal.danger.withValues(alpha: 0.45),
                      child: Row(children: [
                        Icon(Icons.error_outline_rounded, color: context.pal.danger),
                        SizedBox(width: 10),
                        Expanded(child: Text(_error!)),
                        if (_current == null) TextButton(onPressed: _load, child: Text(tr('حاول تاني'))),
                      ]),
                    ),
                  ],
                  SizedBox(height: 22),
                  PrimaryButton(
                    label: tr('حفظ التغييرات'),
                    icon: Icons.save_rounded,
                    busy: _saving,
                    onPressed: _current == null ? null : _save,
                  ),
                ],
              ),
      ),
    );
  }
}

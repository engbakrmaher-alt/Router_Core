import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../router/router_adapter.dart';
import '../session.dart';
import '../ui.dart';

class WifiScreen extends StatefulWidget {
  final SessionGuard guard;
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
      final w = await widget.guard.run(widget.guard.router.wifiSettings);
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
    if (ssid.isEmpty || ssid.length > 32) return 'اسم الشبكة لازم يكون من 1 لـ 32 حرف.';
    final open = _current?.isOpen ?? false;
    final p = _pass.text;
    if (!open && (p.length < 8 || p.length > 63)) return 'الباسورد لازم يكون من 8 لـ 63 حرف.';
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
        title: const Text('حفظ إعدادات الواي فاي'),
        content: const Text(
          'كل الأجهزة هتفصل من الواي فاي ثواني. لو غيّرت الاسم أو الباسورد، '
          'لازم تتصل تاني بالبيانات الجديدة، والتطبيق نفسه هيفصل لحد ما موبايلك يتصل.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('احفظ')),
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
      await widget.guard.run(() => widget.guard.router.saveWifiSettings(updated));
      _current = updated;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('اتحفظ. الواي فاي بيعيد التشغيل دلوقتي.')),
        );
      }
    } on RouterException catch (e) {
      // The Wi-Fi restart can cut this phone off before the reply arrives
      _error = e.kind == RouterErrorKind.unreachable
          ? 'الواي فاي بيعيد التشغيل. اتصل بالشبكة تاني وافتح التطبيق.'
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
      backgroundColor: AppColors.cardHi,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(30))),
      builder: (c) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('امسح الكود عشان تتصل', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
            child: QrImageView(data: _qrData(), size: 220, backgroundColor: Colors.white),
          ),
          const SizedBox(height: 12),
          Text(_ssid.text.trim(), style: const TextStyle(color: AppColors.muted)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('الواي فاي', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          if (_current != null)
            IconButton(
              tooltip: 'QR للمشاركة',
              icon: const Icon(Icons.qr_code_rounded, color: AppColors.gold),
              onPressed: _showQr,
            ),
        ],
      ),
      body: LuxBackground(
        child: _loading
            ? const Center(child: CircularProgressIndicator(color: AppColors.gold))
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  const Text('غيّر اسم الشبكة والباسورد، أو اخفي الشبكة. (2.4 جيجا)',
                      style: TextStyle(color: AppColors.muted)),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _ssid,
                    enabled: _current != null,
                    decoration: const InputDecoration(labelText: 'اسم الشبكة', prefixIcon: Icon(Icons.wifi_rounded)),
                  ),
                  const SizedBox(height: 12),
                  if (!(_current?.isOpen ?? false))
                    TextField(
                      controller: _pass,
                      enabled: _current != null,
                      obscureText: !_showPass,
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        labelText: 'باسورد الواي فاي',
                        prefixIcon: const Icon(Icons.lock_rounded),
                        suffixIcon: IconButton(
                          icon: Icon(_showPass ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                          onPressed: () => setState(() => _showPass = !_showPass),
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _hidden,
                    onChanged: _current == null ? null : (v) => setState(() => _hidden = v),
                    title: const Text('إخفاء الشبكة', style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('محدش هيشوفها غير لو كتب اسمها بإيده',
                        style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    GlassCard(
                      margin: EdgeInsets.zero,
                      borderColor: AppColors.danger.withValues(alpha: 0.45),
                      child: Row(children: [
                        const Icon(Icons.error_outline_rounded, color: AppColors.danger),
                        const SizedBox(width: 10),
                        Expanded(child: Text(_error!)),
                        if (_current == null) TextButton(onPressed: _load, child: const Text('حاول تاني')),
                      ]),
                    ),
                  ],
                  const SizedBox(height: 22),
                  GoldButton(
                    label: 'حفظ التغييرات',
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

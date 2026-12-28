import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

import '../ui.dart';

/// App lock: a 4-6 digit PIN, with fingerprint / face / Windows Hello if
/// the device has it. The PIN is stored only as a salted hash.
class AppLock {
  static const _secure = FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));
  static final _auth = LocalAuthentication();

  static Future<bool> get enabled async => (await _secure.read(key: 'pinHash')) != null;

  static String _hash(String pin, String salt) => sha256.convert(utf8.encode('$salt:$pin')).toString();

  static Future<void> setPin(String pin) async {
    final salt = DateTime.now().microsecondsSinceEpoch.toString();
    await _secure.write(key: 'pinSalt', value: salt);
    await _secure.write(key: 'pinHash', value: _hash(pin, salt));
    await _secure.write(key: 'pinLen', value: '${pin.length}');
  }

  static Future<int> get pinLength async => int.tryParse(await _secure.read(key: 'pinLen') ?? '') ?? 4;

  static Future<void> disable() async {
    await _secure.delete(key: 'pinHash');
    await _secure.delete(key: 'pinSalt');
    await _secure.delete(key: 'pinLen');
  }

  static Future<bool> check(String pin) async {
    final salt = await _secure.read(key: 'pinSalt') ?? '';
    return await _secure.read(key: 'pinHash') == _hash(pin, salt);
  }

  static Future<bool> get canBiometric async {
    try {
      return await _auth.isDeviceSupported() && await _auth.canCheckBiometrics;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> biometric() async {
    try {
      return await _auth.authenticate(localizedReason: 'افتح Router Core');
    } catch (_) {
      return false;
    }
  }
}

/// Shows the lock screen before [child] when a PIN is set, and again when
/// the app comes back after more than 2 minutes in the background.
class LockGate extends StatefulWidget {
  final Widget child;
  const LockGate({super.key, required this.child});

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with WidgetsBindingObserver {
  bool? _locked;
  DateTime? _pausedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppLock.enabled.then((v) => setState(() => _locked = v));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) async {
    if (s == AppLifecycleState.paused) _pausedAt = DateTime.now();
    if (s == AppLifecycleState.resumed && _pausedAt != null) {
      final away = DateTime.now().difference(_pausedAt!);
      _pausedAt = null;
      if (away.inMinutes >= 2 && await AppLock.enabled && mounted) setState(() => _locked = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_locked == null) return Scaffold(backgroundColor: context.pal.header);
    return Stack(children: [
      // keep the app (and its timers) alive under the lock
      Offstage(offstage: _locked!, child: TickerMode(enabled: !_locked!, child: widget.child)),
      if (_locked!) LockScreen(onUnlocked: () => setState(() => _locked = false)),
    ]);
  }
}

class LockScreen extends StatefulWidget {
  final VoidCallback onUnlocked;
  const LockScreen({super.key, required this.onUnlocked});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  String _pin = '';
  int _len = 4;
  String? _error;
  bool _bio = false;
  int _fails = 0;
  DateTime? _waitUntil;

  @override
  void initState() {
    super.initState();
    AppLock.pinLength.then((v) => setState(() => _len = v));
    AppLock.canBiometric.then((v) {
      if (!mounted) return;
      setState(() => _bio = v);
      if (v) _tryBio();
    });
  }

  Future<void> _tryBio() async {
    if (await AppLock.biometric()) widget.onUnlocked();
  }

  Future<void> _digit(String d) async {
    if (_waitUntil != null && DateTime.now().isBefore(_waitUntil!)) {
      setState(() => _error = 'استنى ${_waitUntil!.difference(DateTime.now()).inSeconds} ثانية');
      return;
    }
    if (_pin.length >= _len) return;
    setState(() {
      _pin += d;
      _error = null;
    });
    if (_pin.length < _len) return;
    if (await AppLock.check(_pin)) {
      widget.onUnlocked();
    } else {
      _fails++;
      setState(() {
        _pin = '';
        _error = 'الرقم السري غلط';
        if (_fails >= 5) _waitUntil = DateTime.now().add(const Duration(seconds: 30));
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    Widget key(String label, {VoidCallback? onTap, IconData? icon}) => SizedBox(
          width: 76,
          height: 76,
          child: Material(
            color: Colors.white.withValues(alpha: 0.08),
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap ?? () => _digit(label),
              child: Center(
                child: icon != null
                    ? Icon(icon, color: Colors.white, size: 28)
                    : Text(label, style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        );
    return Scaffold(
      backgroundColor: p.header,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: Column(children: [
              const RouterCoreLogo(size: 72),
              const SizedBox(height: 14),
              const Text('ادخل الرقم السري', style: TextStyle(fontFamily: 'Amiri', fontSize: 26, color: Colors.white)),
              const SizedBox(height: 16),
              Row(mainAxisSize: MainAxisSize.min, children: [
                for (var i = 0; i < _len; i++)
                  Container(
                    width: 14,
                    height: 14,
                    margin: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < _pin.length ? p.accent : Colors.white.withValues(alpha: 0.2),
                    ),
                  ),
              ]),
              SizedBox(
                height: 30,
                child: Center(child: Text(_error ?? '', style: TextStyle(color: p.danger, fontWeight: FontWeight.w700))),
              ),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Column(children: [
                  for (final row in const [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9']])
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        for (final d in row) Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: key(d)),
                      ]),
                    ),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: _bio ? key('', icon: Icons.fingerprint_rounded, onTap: _tryBio) : const SizedBox(width: 76),
                    ),
                    Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: key('0')),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: key('', icon: Icons.backspace_outlined, onTap: () {
                        if (_pin.isNotEmpty) setState(() => _pin = _pin.substring(0, _pin.length - 1));
                      }),
                    ),
                  ]),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

import '../prefs.dart';
import '../ui.dart';
import '../l10n.dart';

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
      return await _auth.authenticate(localizedReason: tr('افتح Router Core'));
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
  DateTime _lastTouch = DateTime.now();
  Timer? _idle;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppLock.enabled.then((v) => setState(() => _locked = v));
    // Locks after the chosen minutes without any touch, also in the foreground.
    _idle = Timer.periodic(const Duration(seconds: 30), (_) async {
      if (_locked == true || Prefs.idleLockMinutes <= 0) return;
      if (DateTime.now().difference(_lastTouch).inMinutes >= Prefs.idleLockMinutes && await AppLock.enabled && mounted) {
        setState(() => _locked = true);
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _idle?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) async {
    if (s == AppLifecycleState.paused) _pausedAt = DateTime.now();
    if (s == AppLifecycleState.resumed && _pausedAt != null) {
      final away = DateTime.now().difference(_pausedAt!);
      _pausedAt = null;
      if (away.inMinutes >= Prefs.idleLockMinutes && await AppLock.enabled && mounted) setState(() => _locked = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_locked == null) return Scaffold(backgroundColor: context.pal.header);
    return Listener(
      onPointerDown: (_) => _lastTouch = DateTime.now(),
      child: Stack(children: [
      // keep the app (and its timers) alive under the lock
      Offstage(offstage: _locked!, child: TickerMode(enabled: !_locked!, child: widget.child)),
      if (_locked!) LockScreen(onUnlocked: () => setState(() {
            _locked = false;
            _lastTouch = DateTime.now();
          })),
    ]));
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
      setState(() => _error = trf('استنى {0} ثانية', [_waitUntil!.difference(DateTime.now()).inSeconds]));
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
        _error = tr('الرقم السري غلط');
        if (_fails >= 5) _waitUntil = DateTime.now().add(Duration(seconds: 30));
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
            shape: CircleBorder(),
            child: InkWell(
              customBorder: CircleBorder(),
              onTap: onTap ?? () => _digit(label),
              child: Center(
                child: icon != null
                    ? Icon(icon, color: Colors.white, size: 28)
                    : Text(label, style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w700)),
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
              RouterCoreLogo(size: 72),
              SizedBox(height: 14),
              Text(tr('ادخل الرقم السري'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 26, color: Colors.white)),
              SizedBox(height: 16),
              Row(mainAxisSize: MainAxisSize.min, children: [
                for (var i = 0; i < _len; i++)
                  Container(
                    width: 14,
                    height: 14,
                    margin: EdgeInsets.symmetric(horizontal: 6),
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
                  for (final row in [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9']])
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        for (final d in row) Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: key(d)),
                      ]),
                    ),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: _bio ? key('', icon: Icons.fingerprint_rounded, onTap: _tryBio) : SizedBox(width: 76),
                    ),
                    Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: key('0')),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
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

import 'dart:async';

import '../l10n.dart';
import '../prefs.dart';
import 'router_adapter.dart';

/// Wraps the real adapter:
/// - read-only mode refuses every change,
/// - changes run one at a time (no two conflicting edits at once),
/// - risky changes call [beforeRisky] first (the app saves a snapshot).
class SafeRouter extends RouterAdapter {
  final RouterAdapter inner;
  Future<void> Function()? beforeRisky;

  /// Returns a reason when changes are not allowed right now (change window).
  String? Function()? gate;
  void Function(String what, String why)? onRefused;
  void Function(String what)? onDone;
  SafeRouter(this.inner);

  Future<void> _queue = Future.value();

  Future<T> _write<T>(Future<T> Function() f, {bool risky = false, String what = '', bool? gated}) {
    if (Prefs.readOnly.value) {
      final why = L('وضع القراءة فقط شغال. اقفله من الإعدادات عشان تغيّر حاجة في الراوتر.', 'Read-only mode is on. Turn it off in Settings to change the router.');
      onRefused?.call(what, why);
      return Future.error(RouterException(RouterErrorKind.failed, why));
    }
    // Block/unblock (schedules, parental rules) are never held by the window.
    final blocked = (gated ?? risky) ? gate?.call() : null;
    if (blocked != null) {
      onRefused?.call(what, blocked);
      return Future.error(RouterException(RouterErrorKind.failed, blocked));
    }
    final c = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        if (risky && beforeRisky != null) {
          try {
            await beforeRisky!();
          } catch (_) {}
        }
        final r = await f();
        onDone?.call(what);
        c.complete(r);
      } catch (e, st) {
        if (e is RouterException) onRefused?.call(what, e.message);
        c.completeError(e, st);
      }
    });
    return c.future;
  }

  @override
  String get modelName => inner.modelName;
  @override
  String get host => inner.host;
  @override
  bool get isLoggedIn => inner.isLoggedIn;
  @override
  Set<Feature> get features => inner.features;

  @override
  Future<void> login(String username, String password) => inner.login(username, password);
  @override
  Future<void> logout() => inner.logout();
  @override
  Future<RouterStatus> status() => inner.status();
  @override
  Future<List<ConnectedDevice>> devices() => inner.devices();
  @override
  Future<Set<String>> blockedMacs() => inner.blockedMacs();
  @override
  Future<void> block(String mac) => _write(() => inner.block(mac), what: 'block $mac');
  @override
  Future<void> unblock(String mac) => _write(() => inner.unblock(mac), what: 'unblock $mac');

  @override
  Future<List<WifiRadio>> radios() => inner.radios();
  @override
  Future<void> saveRadio(WifiRadio r, {bool? enabled, int? channel, String? bandwidth, int? txPower}) =>
      _write(() => inner.saveRadio(r, enabled: enabled, channel: channel, bandwidth: bandwidth, txPower: txPower), risky: true, what: 'Wi-Fi radio ${r.band} GHz');
  @override
  Future<LanConfig> lanConfig() => inner.lanConfig();
  @override
  Future<void> saveLanConfig(LanConfig c) => _write(() => inner.saveLanConfig(c), risky: true, what: 'LAN/DHCP');
  @override
  Future<List<StaticLease>> leases() => inner.leases();
  @override
  Future<void> saveLeases(List<StaticLease> l) => _write(() => inner.saveLeases(l), risky: true, what: 'fixed IPs');
  @override
  Future<List<StationInfo>> stations() => inner.stations();
  @override
  Future<SystemInfo> systemInfo() => inner.systemInfo();
  @override
  Future<WanTraffic> traffic() => inner.traffic();
  @override
  Future<SignalInfo> signal() => inner.signal();
  @override
  Future<List<UrlRule>> urlRules() => inner.urlRules();
  @override
  Future<void> saveUrlRules(List<UrlRule> rules) => _write(() => inner.saveUrlRules(rules), risky: true, what: 'URL filter');
  @override
  Future<RestartSchedule> restartSchedule() => inner.restartSchedule();
  @override
  Future<void> saveRestartSchedule(RestartSchedule r) => _write(() => inner.saveRestartSchedule(r), what: 'timed restart', gated: true);
  @override
  Future<WifiSettings> wifiSettings() => inner.wifiSettings();
  @override
  Future<void> saveWifiSettings(WifiSettings w) => _write(() => inner.saveWifiSettings(w), risky: true, what: 'Wi-Fi settings');
  @override
  Future<UssdReply> sendUssd(String code) => inner.sendUssd(code);
  @override
  Future<void> cancelUssd() => inner.cancelUssd();
  @override
  Future<List<SmsMessage>> smsInbox() => inner.smsInbox();
  @override
  Future<void> reboot() => _write(() => inner.reboot(), what: 'reboot', gated: true);
}

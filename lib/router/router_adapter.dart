/// Common interface every router model implements.
/// The screens only talk to this, so adding a new router (Huawei, ZTE, ...)
/// means writing one new adapter file, nothing else.
library;

class ConnectedDevice {
  final String mac; // upper case, AA:BB:CC:DD:EE:FF
  final String ip;
  final String hostname;
  final String interface; // "wlan", "lan", ...

  const ConnectedDevice({
    required this.mac,
    required this.ip,
    required this.hostname,
    required this.interface,
  });
}

class RouterStatus {
  final String networkType; // e.g. LTE+
  final int signalLevel; // 0..5
  final String operatorName;
  final bool simReady;

  const RouterStatus({
    required this.networkType,
    required this.signalLevel,
    required this.operatorName,
    required this.simReady,
  });
}

enum RouterErrorKind {
  unreachable, // cannot reach the router at all
  wrongPasswordOrBusy, // router refused the login
  locked, // too many failed logins, router is waiting
  notAuthorized, // session expired or another session took over
  unsupported, // this router can't do that
  failed, // anything else
}

class RouterException implements Exception {
  final RouterErrorKind kind;
  final String message;
  final int? waitSeconds; // for [RouterErrorKind.locked]
  final int? attempts;

  RouterException(this.kind, this.message, {this.waitSeconds, this.attempts});

  @override
  String toString() => message;
}

class WifiSettings {
  final bool enabled;
  final String ssid;
  final String password;
  final bool hidden;
  final String authType; // router value, kept as-is when saving
  final String cipher; // router value, kept as-is when saving

  const WifiSettings({
    required this.enabled,
    required this.ssid,
    required this.password,
    required this.hidden,
    required this.authType,
    required this.cipher,
  });

  bool get isOpen => authType == '0';
}

class SmsMessage {
  final String id;
  final bool read;
  final String sender;
  final String date; // as the router reports it, e.g. 2026/12/01 14:50:11
  final String text;

  const SmsMessage({
    required this.id,
    required this.read,
    required this.sender,
    required this.date,
    required this.text,
  });
}

class UssdReply {
  final String text;
  final bool needsReply; // the network is waiting for an answer (a menu)

  const UssdReply(this.text, this.needsReply);
}

abstract class RouterAdapter {
  String get modelName;
  String get host;
  bool get isLoggedIn;

  /// Throws [RouterException] when it can't log in.
  Future<void> login(String username, String password);
  Future<void> logout();

  Future<RouterStatus> status();
  Future<List<ConnectedDevice>> devices();

  /// MACs (upper case) that currently have an enabled block rule.
  Future<Set<String>> blockedMacs();
  Future<void> block(String mac);
  Future<void> unblock(String mac);

  // Optional features. Adapters that can't do one keep the default, which says so.
  Future<WifiSettings> wifiSettings() => _unsupported();
  Future<void> saveWifiSettings(WifiSettings s) => _unsupported();
  Future<UssdReply> sendUssd(String code) => _unsupported();
  Future<void> cancelUssd() => _unsupported();
  Future<List<SmsMessage>> smsInbox() => _unsupported();
  Future<void> reboot() => _unsupported();

  static Future<T> _unsupported<T>() =>
      Future.error(RouterException(RouterErrorKind.unsupported, 'الراوتر ده مش بيدعم الميزة دي.'));
}

String normalizeMac(String value) {
  final hex = value.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '').toUpperCase();
  if (hex.length != 12) {
    throw RouterException(RouterErrorKind.failed, 'عنوان MAC غير صحيح: $value');
  }
  final parts = <String>[];
  for (var i = 0; i < 12; i += 2) {
    parts.add(hex.substring(i, i + 2));
  }
  return parts.join(':');
}

/// Common interface every router model implements.
/// The screens only talk to this, so adding a new router (Huawei, ZTE, ...)
/// means writing one new adapter file, nothing else.
library;

import '../l10n.dart';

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

/// Hardware and load numbers; any field the router doesn't report is null.
class SystemInfo {
  final String maker;
  final String model;
  final String firmware;
  final int? uptimeSeconds;
  final double? cpuPercent;
  final int? memTotalKb;
  final int? memFreeKb;
  final double? temperatureC;

  const SystemInfo({
    required this.maker,
    required this.model,
    required this.firmware,
    this.uptimeSeconds,
    this.cpuPercent,
    this.memTotalKb,
    this.memFreeKb,
    this.temperatureC,
  });

  double? get memUsedPercent =>
      memTotalKb == null || memFreeKb == null || memTotalKb == 0 ? null : (1 - memFreeKb! / memTotalKb!) * 100;
}

/// One Wi-Fi band's radio settings (advanced page).
class WifiRadio {
  final String band; // '2.4' or '5'
  final bool enabled;
  final int channel; // 0 = auto
  final String bandwidth; // router code, see [bandwidthName]
  final int txPower; // percent
  final int connected;
  final Map<String, dynamic> raw; // every field, sent back on save

  const WifiRadio({
    required this.band,
    required this.enabled,
    required this.channel,
    required this.bandwidth,
    required this.txPower,
    required this.connected,
    required this.raw,
  });

  static String bandwidthName(String band, String code) {
    const m24 = {'0': '20 MHz', '1': '20/40 MHz', '2': '40 MHz'};
    const m5 = {'0': '20 MHz', '1': '40 MHz', '2': '80 MHz', '3': '20/40/80 MHz', '4': '160 MHz'};
    return (band == '5' ? m5 : m24)[code] ?? code;
  }
}

/// LAN, DHCP and DNS settings.
class LanConfig {
  final String lanIp;
  final String netMask;
  final bool dhcp;
  final String dns1;
  final String dns2;
  final String start;
  final String end;
  final int leaseHours;
  const LanConfig({
    required this.lanIp,
    required this.netMask,
    required this.dhcp,
    required this.dns1,
    required this.dns2,
    required this.start,
    required this.end,
    required this.leaseHours,
  });
}

/// A fixed IP for a device (DHCP reservation).
class StaticLease {
  final String ip;
  final String mac;
  const StaticLease(this.ip, this.mac);
}

/// What the Wi-Fi radio knows about one connected device, when the router
/// reports it. Any field can be missing.
class StationInfo {
  final String mac;
  final String band;
  final int? rssi; // dBm
  final int? rateMbps;
  final int? connectedSeconds;
  const StationInfo({required this.mac, required this.band, this.rssi, this.rateMbps, this.connectedSeconds});
}

/// Features a router model can offer. The UI shows "not supported on this
/// model" for anything missing instead of hiding it silently.
enum Feature {
  devices, block, wifi, wifi5g, radios, lan, leases, urlFilter, timedRestart, ussd, sms, reboot,
  traffic, signal, system, stations, perDeviceSpeed, perDeviceUsage, speedLimit, qos, guestWifi,
  mesh, vpn, dsl, portForwarding, wifi6g, parentalRouter, configBackup,
}

class WanTraffic {
  final double rxBytes; // total received since the router started
  final double txBytes;
  final int uptimeSeconds;
  final String wanIp;
  final DateTime at;

  WanTraffic({required this.rxBytes, required this.txBytes, required this.uptimeSeconds, required this.wanIp})
      : at = DateTime.now();
}

class SignalInfo {
  final int level; // 0..5
  final int? rsrp; // dBm, -80 good, -110 bad
  final int? sinr; // dB, >13 good, <0 bad
  final int? rsrq;
  final String band;
  final String networkType;
  final String routerTime; // router clock, e.g. 2026-12-16 14:03:15
  final double flowDownMb; // router's own cumulative counter
  final double flowUpMb;

  const SignalInfo({
    this.flowDownMb = 0,
    this.flowUpMb = 0,
    required this.level,
    this.rsrp,
    this.sinr,
    this.rsrq,
    required this.band,
    required this.networkType,
    required this.routerTime,
  });
}

/// One blocked website on the router (URL filter).
class UrlRule {
  final String url;
  final String remark;
  final String ipVersion; // IPV4 / IPV6
  final bool enabled;
  const UrlRule({required this.url, this.remark = '', this.ipVersion = 'IPV4', this.enabled = true});
}

/// Router's own timed restart.
class RestartSchedule {
  final bool enabled;
  final int hour;
  final int minute;
  final List<int> days; // 1 = Monday ... 7 = Sunday
  const RestartSchedule({required this.enabled, required this.hour, required this.minute, required this.days});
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

  /// Readable name for the security type the router reports.
  String get securityName {
    switch (authType) {
      case '0':
        return tr('مفتوحة (من غير باسورد)');
      case '1':
        return 'WPA-PSK';
      case '2':
        return 'WPA2-PSK';
      case '3':
        return 'WPA/WPA2-PSK';
      case '4':
        return 'WPA3';
      case '5':
        return 'WPA2/WPA3';
      default:
        return 'WPA2';
    }
  }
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
  Set<Feature> get features => {Feature.devices, Feature.block};
  bool supports(Feature f) => features.contains(f);
  Future<List<WifiRadio>> radios() => _unsupported();
  Future<void> saveRadio(WifiRadio r, {bool? enabled, int? channel, String? bandwidth, int? txPower}) => _unsupported();
  Future<LanConfig> lanConfig() => _unsupported();
  Future<void> saveLanConfig(LanConfig c) => _unsupported();
  Future<List<StaticLease>> leases() => _unsupported();
  Future<void> saveLeases(List<StaticLease> l) => _unsupported();
  Future<List<StationInfo>> stations() => _unsupported();
  Future<SystemInfo> systemInfo() => _unsupported();
  Future<WanTraffic> traffic() => _unsupported();
  Future<SignalInfo> signal() => _unsupported();
  Future<List<UrlRule>> urlRules() => _unsupported();
  Future<void> saveUrlRules(List<UrlRule> rules) => _unsupported();
  Future<RestartSchedule> restartSchedule() => _unsupported();
  Future<void> saveRestartSchedule(RestartSchedule r) => _unsupported();
  Future<WifiSettings> wifiSettings() => _unsupported();
  Future<void> saveWifiSettings(WifiSettings w) => _unsupported();
  Future<UssdReply> sendUssd(String code) => _unsupported();
  Future<void> cancelUssd() => _unsupported();
  Future<List<SmsMessage>> smsInbox() => _unsupported();
  Future<void> reboot() => _unsupported();

  static Future<T> _unsupported<T>() =>
      Future.error(RouterException(RouterErrorKind.unsupported, tr('الراوتر ده مش بيدعم الميزة دي.')));
}

String normalizeMac(String value) {
  final hex = value.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '').toUpperCase();
  if (hex.length != 12) {
    throw RouterException(RouterErrorKind.failed, trf('عنوان MAC غير صحيح: {0}', [value]));
  }
  final parts = <String>[];
  for (var i = 0; i < 12; i += 2) {
    parts.add(hex.substring(i, i + 2));
  }
  return parts.join(':');
}

/// Like [normalizeMac] but returns null instead of throwing.
String? tryMac(String value) {
  try {
    return normalizeMac(value);
  } catch (_) {
    return null;
  }
}

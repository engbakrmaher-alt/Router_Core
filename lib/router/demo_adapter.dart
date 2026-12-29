import 'dart:math';

import 'router_adapter.dart';

/// Fake router for trying the app without one (Demo mode).
class DemoAdapter extends RouterAdapter {
  final _rnd = Random();
  final Set<String> _blocked = {'5A:11:22:33:44:55'};
  double _rx = 4.2e9, _tx = 3.1e8;
  final _start = DateTime.now().subtract(const Duration(days: 2, hours: 5));
  List<UrlRule> _urls = [const UrlRule(url: 'tiktok.com'), const UrlRule(url: 'tiktok.com', ipVersion: 'IPV6')];
  RestartSchedule _restart = const RestartSchedule(enabled: true, hour: 4, minute: 0, days: [1, 2, 3, 4, 5, 6, 7]);
  WifiSettings _wifi = const WifiSettings(enabled: true, ssid: 'Home WiFi', password: 'demo-pass-2026', hidden: false, authType: '3', cipher: '2');

  @override
  String get modelName => 'Demo Router';
  @override
  String get host => 'demo';
  @override
  bool get isLoggedIn => true;

  @override
  Set<Feature> get features => {
        Feature.devices, Feature.block, Feature.wifi, Feature.urlFilter, Feature.timedRestart, Feature.reboot,
        Feature.traffic, Feature.signal, Feature.system, Feature.stations, Feature.radios,
      };

  @override
  Future<void> login(String username, String password) async {}
  @override
  Future<void> logout() async {}

  @override
  Future<RouterStatus> status() async =>
      const RouterStatus(networkType: '4G+', signalLevel: 4, operatorName: 'Demo Mobile', simReady: true);

  static const _devs = [
    ('F0:18:98:11:22:33', '192.168.0.101', 'iPhone-Ahmed', 'wlan'),
    ('8C:77:12:44:55:66', '192.168.0.102', 'Galaxy-S24', 'wlan'),
    ('3C:A9:F4:77:88:99', '192.168.0.103', 'DESKTOP-OFFICE', 'lan'),
    ('A8:23:FE:12:34:56', '192.168.0.104', 'LG-WebOS-TV', 'wlan'),
    ('24:0A:C4:65:43:21', '192.168.0.105', 'ESP-Plug', 'wlan'),
    ('7C:BB:8A:AA:BB:CC', '192.168.0.106', 'Switch', 'wlan'),
    ('5A:11:22:33:44:55', '192.168.0.107', '', 'wlan'),
  ];

  @override
  Future<List<ConnectedDevice>> devices() async =>
      [for (final d in _devs) ConnectedDevice(mac: d.$1, ip: d.$2, hostname: d.$3, interface: d.$4)];

  @override
  Future<Set<String>> blockedMacs() async => {..._blocked};
  @override
  Future<void> block(String mac) async => _blocked.add(mac);
  @override
  Future<void> unblock(String mac) async => _blocked.remove(mac);

  @override
  Future<WanTraffic> traffic() async {
    _rx += 1e6 + _rnd.nextDouble() * 3e6;
    _tx += 1e5 + _rnd.nextDouble() * 3e5;
    return WanTraffic(rxBytes: _rx, txBytes: _tx, uptimeSeconds: DateTime.now().difference(_start).inSeconds, wanIp: '10.0.0.2');
  }

  @override
  Future<SignalInfo> signal() async => SignalInfo(
        level: 4, rsrp: -92, sinr: 14, rsrq: -10, band: '3', networkType: '4G+', routerTime: '${DateTime.now()}',
        flowDownMb: _rx / 1048576, flowUpMb: _tx / 1048576);

  @override
  Future<SystemInfo> systemInfo() async => SystemInfo(
        maker: 'Demo', model: 'Router X1', firmware: '1.0', uptimeSeconds: DateTime.now().difference(_start).inSeconds,
        cpuPercent: 10 + _rnd.nextDouble() * 20, memTotalKb: 262144, memFreeKb: 120000, temperatureC: 48);

  @override
  Future<List<StationInfo>> stations() async => [
        for (final d in _devs)
          if (d.$4 == 'wlan') StationInfo(mac: d.$1, band: d.$1.startsWith('A8') ? '5' : '2.4', rssi: -45 - _rnd.nextInt(35), rateMbps: 72 + _rnd.nextInt(300)),
      ];

  @override
  Future<List<UrlRule>> urlRules() async => _urls;
  @override
  Future<void> saveUrlRules(List<UrlRule> rules) async => _urls = rules;
  @override
  Future<RestartSchedule> restartSchedule() async => _restart;
  @override
  Future<void> saveRestartSchedule(RestartSchedule r) async => _restart = r;
  @override
  Future<WifiSettings> wifiSettings() async => _wifi;
  @override
  Future<void> saveWifiSettings(WifiSettings w) async => _wifi = w;
  @override
  Future<void> reboot() async {}

  @override
  Future<List<WifiRadio>> radios() async => [
        const WifiRadio(band: '2.4', enabled: true, channel: 0, bandwidth: '1', txPower: 100, connected: 5, raw: {}),
        const WifiRadio(band: '5', enabled: true, channel: 36, bandwidth: '2', txPower: 75, connected: 1, raw: {}),
      ];
  @override
  Future<void> saveRadio(WifiRadio r, {bool? enabled, int? channel, String? bandwidth, int? txPower}) async {}
}

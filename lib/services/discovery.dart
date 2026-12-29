import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import '../l10n.dart';

class FoundRouter {
  final String host;
  final String maker;
  final String model;
  final bool supported; // we have full control for it
  FoundRouter(this.host, this.maker, this.model, this.supported);
}

/// Finds the router on the current network: tries the ".1" address of every
/// local subnet plus the usual defaults, then guesses the brand from the
/// router's login page.
class Discovery {
  static const _defaults = ['192.168.0.1', '192.168.1.1', '192.168.8.1', '192.168.100.1', '10.0.0.1', '192.168.2.1'];

  static Future<List<FoundRouter>> scan() async {
    final hosts = <String>{};
    try {
      for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final a in i.addresses) {
          final p = a.address.split('.');
          if (p.length == 4 && !a.isLoopback) hosts.add('${p[0]}.${p[1]}.${p[2]}.1');
        }
      }
    } catch (_) {}
    hosts.addAll(_defaults);
    final results = await Future.wait(hosts.map(_probe));
    return [for (final r in results) if (r != null) r];
  }

  static Future<FoundRouter?> _probe(String host) async {
    try {
      final res = await http.get(Uri.parse('http://$host/')).timeout(Duration(seconds: 2));
      final body = res.body.length > 20000 ? res.body.substring(0, 20000) : res.body;
      final id = identify(body, res.headers['server'] ?? '');
      // A ZLT answers its API too; that confirms it.
      if (id.$1 == 'ZLT' || body.contains('http.cgi')) {
        return FoundRouter(host, 'ZLT', id.$2.isEmpty ? 'S50' : id.$2, true);
      }
      return FoundRouter(host, id.$1, id.$2, false);
    } catch (_) {
      return null;
    }
  }

  /// (maker, model) from the page text, best effort.
  static (String, String) identify(String html, String server) {
    final t = '$html $server';
    final title = RegExp(r'<title>([^<]*)</title>', caseSensitive: false).firstMatch(html)?.group(1)?.trim() ?? '';
    final checks = <(String, RegExp)>[
      ('ZLT', RegExp(r'ZLT|Z-?LT\b', caseSensitive: false)),
      ('Huawei', RegExp(r'huawei|HG8\d{3}|B\d{3}[sh]?-|EchoLife', caseSensitive: false)),
      ('ZTE', RegExp(r'\bZTE\b|ZXHN|MF\d{3}', caseSensitive: false)),
      ('TP-Link', RegExp(r'tp-?link|Archer|TL-[WM]', caseSensitive: false)),
      ('Nokia', RegExp(r'nokia|G-\d{4}', caseSensitive: false)),
      ('D-Link', RegExp(r'd-?link|DIR-\d+', caseSensitive: false)),
      ('Tenda', RegExp(r'tenda', caseSensitive: false)),
      ('Xiaomi', RegExp(r'xiaomi|miwifi', caseSensitive: false)),
      ('MikroTik', RegExp(r'mikrotik|routeros', caseSensitive: false)),
      ('Netgear', RegExp(r'netgear', caseSensitive: false)),
      ('Asus', RegExp(r'\basus\b|RT-[A-Z]{1,2}\d', caseSensitive: false)),
    ];
    for (final c in checks) {
      if (c.$2.hasMatch(t)) {
        final model = RegExp(r'(HG8\d{3}\w*|ZXHN \w+|MF\d{3}\w*|Archer \w+|DIR-\d+\w*|S50|RT-\w+|B\d{3}\w*)').firstMatch(t)?.group(1) ?? '';
        return (c.$1, model);
      }
    }
    return (title.isEmpty ? tr('غير معروف') : title, '');
  }
}

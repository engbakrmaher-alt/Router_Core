import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:router_control/router/crypto_bits.dart';
import 'package:router_control/router/zte_adapter.dart';

// Values from a HAR of a ZTE F679L. The token belongs to a session that has
// long expired, and the encrypted value is only the router's LAN address.
const _token = 'YBx5QGjjyNOtV1n6hwhO7bfn';
const _routerKey = '''-----BEGIN PUBLIC KEY-----
MIICIjANBgkqhkiG9w0BAQEFAAOCAg8AMIICCgKCAgEAwlo/vZBnSJ2MyJ0dbNcw
DvzPqBN+O/BPvLX93GIJVSZmquJHD9X6Xn6VYeM9mRKzjEbXPlv73Dj/gjjtNj9j
Tq2QVyW2Sd4ZkY9e3h1ALCCCfkbjnmSqedyrcvXriTeW+J65jhBje6lTJbafmC5q
bGiItjt0OeOkT+Vb4S7hYPSWIjeYYBh+7Y/fg25Rt2a+RgC8dahvJ3ttB1LHXADr
oCm6q7G+lpbRAlpC8jjc0rZdS0c6HcBoYgzW8vxjj2fTuFy3CZZTrpPyTv/C8K6B
hjTnjRe6ocgFVyQ0RIYfx2hxSJcuauR57OzfMzlgFQv3RAXguDZtuVUFLO2sAiwL
ELph3Acfy9Eh58SHcswZvsOSXY0JNb0XeRM9gxpntLRfM6TB7f9hYtYTDw5oKdyN
BY+nnEa/IpBUjndGDrSs3Z4BxRbYcJEwkKQZkvw/5TpQYbkD6sTRVSlZPaXSjeCl
0hsLCttqwJqRZcjbWXrINBYFw8PYE14Xr9BCyPgqocdQh7FgvasVgG6u5mLR1PBZ
o4EFF/LdY0yvMG5rl9egBk1XD/UMayhRtmSQEUzYt3eEWLBbqJB6MbVJ2ygcv5EL
ReDY0SWXw1PIEbHeP51A/MyB6kwSgZwdoQW3JiaPnGHMaE0NqfAYPNiGJLMsmvT/
rNUI/8iSCW+WvSzx9tByUxsCAwEAAQ==
-----END PUBLIC KEY-----''';
const _testKey = '''-----BEGIN PUBLIC KEY-----
MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQDTvpEla7oj9JzAWdZiA47RabHC
eUAxXaIGuD9myMbCh4JqvljF0SoeVdQZUJTSK+z8XObYYFAOoxhUKDRsKOM7N8XN
l3Pr25vqhmZ7Y6Y1WEhHWfbI/gGF/xVAg4j/avPMtH6pssZ6cnPlc1p4QaD59ct7
XPAteeRTQeHqPwQaPQIDAQAB
-----END PUBLIC KEY-----''';

void main() {
  test('AES matches a known vector', () {
    final a = Aes(List.generate(32, (i) => i));
    final c = a.encryptBlock(const [0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff]);
    expect(c.map((b) => b.toRadixString(16).padLeft(2, '0')).join(), '8ea2b7ca516745bfeafc49904b496089');
    expect(a.decryptBlock(c)[5], 0x55);
  });

  test('ZTE encrypted field decodes with the page token', () {
    expect(zteDecode('c20pbJ3npFb8OCIGwZlFoA==', _token), '192.168.1.1');
  });

  test('CBC round trip', () {
    final a = Aes(List.filled(32, 7));
    final iv = List.filled(16, 3);
    final c = a.cbcEncrypt(utf8.encode('192.168.1.254'), iv);
    expect(utf8.decode(a.cbcDecrypt(c, iv)), '192.168.1.254');
  });

  test('router public key parses as 4096 bits', () {
    final k = RsaPublicKey.fromPem(_routerKey);
    expect(k.n.bitLength, 4096);
    expect(k.e, BigInt.from(65537));
    expect(base64.decode(k.encryptBase64(utf8.encode('x' * 64))).length, 512);
  });

  test('RSA PKCS#1 v1.5 decrypts back', () {
    final k = RsaPublicKey.fromPem(_testKey);
    expect(k.n, BigInt.parse('d3be91256bba23f49cc059d662038ed169b1c27940315da206b83f66c8c6c287826abe58c5d12a1e55d4195094d22becfc5ce6d860500ea3185428346c28e33b37c5cd9773ebdb9bea86667b63a63558484759f6c8fe0185ff15408388ff6af3ccb47ea9b2c67a7273e5735a7841a0f9f5cb7b5cf02d79e45341e1ea3f041a3d', radix: 16));
    final d = BigInt.parse('914a7cbbe99c72d980c9779b63ebbf0eb07099d9ab1374851e0944efd92a91067c959400c3d3cf0bbba6eaabe1420983f67224b029fe24dd026f949acbf08e61af51be71c0b9a73e6d8f8ee6f4a78582322abc84ba0e55a3c921eba2c4dd37c87bc7c6c4a29073696a0d4bcfee3e0e2107fc2e164ffd73594d5ce607e20194fd', radix: 16);
    final c = base64.decode(k.encryptBase64(utf8.encode('hello')));
    var m = BigInt.zero;
    for (final b in c) {
      m = (m << 8) | BigInt.from(b);
    }
    final p = m.modPow(d, k.n);
    final bytes = <int>[];
    var v = p;
    while (v > BigInt.zero) {
      bytes.insert(0, (v & BigInt.from(255)).toInt());
      v = v >> 8;
    }
    expect(bytes.first, 2);
    expect(utf8.decode(bytes.sublist(bytes.indexOf(0) + 1)), 'hello');
  });

  test('XML instances parse and decode', () {
    const xml = '<ajax_response_xml_root><IF_ERRORSTR>SUCC</IF_ERRORSTR><OBJ_X_ID><Instance>'
        '<ParaName>_InstID</ParaName><ParaValue>DEV.1</ParaValue>'
        '<ParaName>IPAddr</ParaName><ParaValue>c20pbJ3npFb8OCIGwZlFoA==</ParaValue>'
        '<ParaName>HostName</ParaName><ParaValue>Bakr&#39;s phone</ParaValue>'
        '</Instance></OBJ_X_ID><encode>IPAddr</encode></ajax_response_xml_root>';
    final l = ZteAdapter.instances(xml, 'OBJ_X_ID', token: _token);
    expect(l.length, 1);
    expect(l.first['IPAddr'], '192.168.1.1');
    expect(l.first['HostName'], "Bakr's phone");
    expect(ZteAdapter.errorOf(xml), isNull);
    expect(ZteAdapter.tokenIn('var _sessionTmpToken = "\\x41\\x42";'), 'AB');
  });

  test('topology reply gives online devices', () {
    final l = ZteAdapter.parseTopology({
      'slave': [],
      'master': {'DeviceName': 'ZTE:F679L'},
      'ad': {
        'num': 2,
        '1': {'HostName': 'TV', 'Essid': '', 'OnlineStatus': '1', 'MacAddr': '7c:64:6c:00:00:01', 'IpAddr': '192.168.1.4'},
        '2': {'HostName': 'Phone', 'Essid': 'WE_X', 'OnlineStatus': '1', 'MacAddr': 'b6:66:74:00:00:02', 'IpAddr': '192.168.1.3'},
        '3': {'HostName': 'Old', 'Essid': 'WE_X', 'OnlineStatus': '0', 'MacAddr': 'b6:66:74:00:00:03', 'IpAddr': '192.168.1.9'},
      },
    });
    expect(l.length, 2);
    expect(l.firstWhere((d) => d.hostname == 'TV').interface, 'lan');
    expect(l.firstWhere((d) => d.hostname == 'Phone').interface, 'wlan');
  });
}

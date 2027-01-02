/// Small crypto pieces the ZTE web interface needs, in plain Dart so the
/// app needs no extra packages:
/// * AES-256-CBC with zero padding (the router encrypts some values it
///   sends, like the LAN address, with a key made from the page token).
/// * RSA PKCS#1 v1.5 encryption with the router's public key (every change
///   the web page sends carries a "Check" header made this way).
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

class Aes {
  static final Uint8List _sbox = Uint8List(256);
  static final Uint8List _inv = Uint8List(256);
  static bool _ready = false;

  static int _rotl8(int x, int s) => ((x << s) | (x >> (8 - s))) & 0xFF;

  static void _init() {
    if (_ready) return;
    var p = 1, q = 1;
    do {
      p = (p ^ ((p << 1) & 0xFF) ^ ((p & 0x80) != 0 ? 0x1B : 0)) & 0xFF;
      q ^= (q << 1) & 0xFF;
      q ^= (q << 2) & 0xFF;
      q ^= (q << 4) & 0xFF;
      if ((q & 0x80) != 0) q ^= 0x09;
      q &= 0xFF;
      final x = q ^ _rotl8(q, 1) ^ _rotl8(q, 2) ^ _rotl8(q, 3) ^ _rotl8(q, 4);
      _sbox[p] = (x ^ 0x63) & 0xFF;
    } while (p != 1);
    _sbox[0] = 0x63;
    for (var i = 0; i < 256; i++) {
      _inv[_sbox[i]] = i;
    }
    _ready = true;
  }

  static int _xt(int a) => ((a << 1) ^ ((a & 0x80) != 0 ? 0x1B : 0)) & 0xFF;
  static int _mul(int a, int b) {
    var r = 0;
    while (b > 0) {
      if ((b & 1) != 0) r ^= a;
      a = _xt(a);
      b >>= 1;
    }
    return r;
  }

  final List<Uint8List> _rk = [];
  late final int _rounds;

  Aes(List<int> key) {
    _init();
    final nk = key.length ~/ 4;
    if (key.length != 16 && key.length != 24 && key.length != 32) throw ArgumentError('AES key must be 16, 24 or 32 bytes');
    _rounds = nk + 6;
    final total = 4 * (_rounds + 1);
    final w = List<List<int>>.generate(total, (_) => [0, 0, 0, 0]);
    for (var i = 0; i < nk; i++) {
      w[i] = [key[4 * i], key[4 * i + 1], key[4 * i + 2], key[4 * i + 3]];
    }
    var rcon = 1;
    for (var i = nk; i < total; i++) {
      var t = [...w[i - 1]];
      if (i % nk == 0) {
        t = [_sbox[t[1]] ^ rcon, _sbox[t[2]], _sbox[t[3]], _sbox[t[0]]];
        rcon = _xt(rcon);
      } else if (nk > 6 && i % nk == 4) {
        t = [_sbox[t[0]], _sbox[t[1]], _sbox[t[2]], _sbox[t[3]]];
      }
      w[i] = [for (var j = 0; j < 4; j++) w[i - nk][j] ^ t[j]];
    }
    for (var r = 0; r <= _rounds; r++) {
      final k = Uint8List(16);
      for (var c = 0; c < 4; c++) {
        for (var row = 0; row < 4; row++) {
          k[row + 4 * c] = w[4 * r + c][row];
        }
      }
      _rk.add(k);
    }
  }

  void _add(Uint8List s, int round) {
    final k = _rk[round];
    for (var i = 0; i < 16; i++) {
      s[i] ^= k[i];
    }
  }

  Uint8List encryptBlock(List<int> input) {
    final s = Uint8List.fromList(input);
    _add(s, 0);
    for (var round = 1; round <= _rounds; round++) {
      for (var i = 0; i < 16; i++) {
        s[i] = _sbox[s[i]];
      }
      final t = Uint8List.fromList(s);
      for (var r = 0; r < 4; r++) {
        for (var c = 0; c < 4; c++) {
          s[r + 4 * c] = t[r + 4 * ((c + r) % 4)];
        }
      }
      if (round != _rounds) {
        for (var c = 0; c < 4; c++) {
          final a0 = s[4 * c], a1 = s[4 * c + 1], a2 = s[4 * c + 2], a3 = s[4 * c + 3];
          s[4 * c] = _mul(a0, 2) ^ _mul(a1, 3) ^ a2 ^ a3;
          s[4 * c + 1] = a0 ^ _mul(a1, 2) ^ _mul(a2, 3) ^ a3;
          s[4 * c + 2] = a0 ^ a1 ^ _mul(a2, 2) ^ _mul(a3, 3);
          s[4 * c + 3] = _mul(a0, 3) ^ a1 ^ a2 ^ _mul(a3, 2);
        }
      }
      _add(s, round);
    }
    return s;
  }

  Uint8List decryptBlock(List<int> input) {
    final s = Uint8List.fromList(input);
    _add(s, _rounds);
    for (var round = _rounds - 1; round >= 0; round--) {
      final t = Uint8List.fromList(s);
      for (var r = 0; r < 4; r++) {
        for (var c = 0; c < 4; c++) {
          s[r + 4 * c] = t[r + 4 * ((c - r + 4) % 4)];
        }
      }
      for (var i = 0; i < 16; i++) {
        s[i] = _inv[s[i]];
      }
      _add(s, round);
      if (round != 0) {
        for (var c = 0; c < 4; c++) {
          final a0 = s[4 * c], a1 = s[4 * c + 1], a2 = s[4 * c + 2], a3 = s[4 * c + 3];
          s[4 * c] = _mul(a0, 14) ^ _mul(a1, 11) ^ _mul(a2, 13) ^ _mul(a3, 9);
          s[4 * c + 1] = _mul(a0, 9) ^ _mul(a1, 14) ^ _mul(a2, 11) ^ _mul(a3, 13);
          s[4 * c + 2] = _mul(a0, 13) ^ _mul(a1, 9) ^ _mul(a2, 14) ^ _mul(a3, 11);
          s[4 * c + 3] = _mul(a0, 11) ^ _mul(a1, 13) ^ _mul(a2, 9) ^ _mul(a3, 14);
        }
      }
    }
    return s;
  }

  /// CBC with zero padding (CryptoJS.pad.ZeroPadding).
  Uint8List cbcDecrypt(List<int> data, List<int> iv) {
    final out = BytesBuilder();
    var prev = iv.sublist(0, 16);
    for (var i = 0; i + 16 <= data.length; i += 16) {
      final block = data.sublist(i, i + 16);
      final d = decryptBlock(block);
      for (var j = 0; j < 16; j++) {
        d[j] ^= prev[j];
      }
      out.add(d);
      prev = block;
    }
    final b = out.toBytes();
    var end = b.length;
    while (end > 0 && b[end - 1] == 0) {
      end--;
    }
    return Uint8List.sublistView(b, 0, end);
  }

  Uint8List cbcEncrypt(List<int> data, List<int> iv) {
    final padded = Uint8List(((data.length + 15) ~/ 16) * 16)..setRange(0, data.length, data);
    final out = BytesBuilder();
    var prev = Uint8List.fromList(iv.sublist(0, 16));
    for (var i = 0; i < padded.length; i += 16) {
      final x = Uint8List(16);
      for (var j = 0; j < 16; j++) {
        x[j] = padded[i + j] ^ prev[j];
      }
      prev = encryptBlock(x);
      out.add(prev);
    }
    return out.toBytes();
  }
}

/// The ZTE page's getDecodeValue: key = SHA-256(token), iv = SHA-256 of the
/// token reversed (first 16 bytes), AES-256-CBC, zero padding, base64.
String zteDecode(String base64Value, String token) {
  try {
    final key = sha256.convert(utf8.encode(token)).bytes;
    final iv = sha256.convert(utf8.encode(token.split('').reversed.join())).bytes;
    final plain = Aes(key).cbcDecrypt(base64.decode(base64Value), iv);
    return utf8.decode(plain, allowMalformed: true);
  } catch (_) {
    return base64Value;
  }
}

/// RSA public key from a PEM "PUBLIC KEY" (SubjectPublicKeyInfo) block.
class RsaPublicKey {
  final BigInt n;
  final BigInt e;
  RsaPublicKey(this.n, this.e);

  int get bytes => (n.bitLength + 7) ~/ 8;

  static RsaPublicKey fromPem(String pem) {
    final b64 = pem.replaceAll(RegExp(r'-----[^-]+-----'), '').replaceAll(RegExp(r'\s'), '');
    final der = base64.decode(b64);
    var pos = 0;
    (int, int) header() {
      final tag = der[pos++];
      var len = der[pos++];
      if (len & 0x80 != 0) {
        final n = len & 0x7F;
        len = 0;
        for (var i = 0; i < n; i++) {
          len = (len << 8) | der[pos++];
        }
      }
      return (tag, len);
    }

    BigInt integer() {
      final (tag, len) = header();
      if (tag != 0x02) throw const FormatException('bad key');
      var v = BigInt.zero;
      for (var i = 0; i < len; i++) {
        v = (v << 8) | BigInt.from(der[pos + i]);
      }
      pos += len;
      return v;
    }

    header(); // SEQUENCE (SPKI)
    final (t1, l1) = header(); // SEQUENCE (algorithm)
    if (t1 != 0x30) throw const FormatException('bad key');
    pos += l1;
    final (t2, _) = header(); // BIT STRING
    if (t2 != 0x03) throw const FormatException('bad key');
    pos++; // unused bits byte
    header(); // SEQUENCE (RSAPublicKey)
    final n = integer();
    final e = integer();
    return RsaPublicKey(n, e);
  }

  /// PKCS#1 v1.5 (type 2) encryption, result in base64 like JSEncrypt.
  String encryptBase64(List<int> message, {Random? random}) {
    final k = bytes;
    if (message.length > k - 11) throw ArgumentError('message too long');
    final rnd = random ?? Random.secure();
    final em = Uint8List(k);
    em[1] = 2;
    final psLen = k - 3 - message.length;
    for (var i = 0; i < psLen; i++) {
      em[2 + i] = 1 + rnd.nextInt(255);
    }
    em[2 + psLen] = 0;
    em.setRange(3 + psLen, k, message);
    var m = BigInt.zero;
    for (final b in em) {
      m = (m << 8) | BigInt.from(b);
    }
    var c = m.modPow(e, n);
    final out = Uint8List(k);
    for (var i = k - 1; i >= 0; i--) {
      out[i] = (c & BigInt.from(0xFF)).toInt();
      c = c >> 8;
    }
    return base64.encode(out);
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../state.dart';
import '../ui.dart' show fmtBytes, fmtRate;
import '../l10n.dart';
import '../platform_bits.dart';

/// Control the network from anywhere through your own Telegram bot.
/// The app (best: the Windows copy left running at home) asks Telegram for
/// new messages and only obeys the one chat that paired with the code.
class TelegramRemote {
  final AppState app;
  TelegramRemote(this.app);

  static const _secure = FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));

  bool running = false;
  String? lastError;
  String pairCode = '';
  int _offset = 0;
  http.Client? _client;
  List<String> _listed = []; // MACs in the order /devices showed them

  Future<String?> readToken() => _secure.read(key: 'tgToken');
  Future<void> saveToken(String? t) =>
      t == null || t.isEmpty ? _secure.delete(key: 'tgToken') : _secure.write(key: 'tgToken', value: t.trim());

  int? get chatId => (app.storage.readObject('telegram')['chat'] as num?)?.toInt();
  bool get enabled => app.storage.readObject('telegram')['on'] == true;

  Future<void> setEnabled(bool on) async {
    final o = app.storage.readObject('telegram')..['on'] = on;
    await app.storage.writeObject('telegram', o);
    on ? start() : stop();
  }

  Future<void> unpair() async {
    final o = app.storage.readObject('telegram')..remove('chat');
    await app.storage.writeObject('telegram', o);
    pairCode = _newCode();
  }

  String _newCode() => (100000 + Random.secure().nextInt(900000)).toString();

  Future<void> start() async {
    if (running) return;
    final token = await readToken();
    if (token == null || token.isEmpty) {
      lastError = tr('حط توكن البوت الأول');
      return;
    }
    if (pairCode.isEmpty) pairCode = _newCode();
    running = true;
    lastError = null;
    _client = http.Client();
    unawaited(_loop(token));
  }

  void stop() {
    running = false;
    _client?.close();
    _client = null;
  }

  Future<void> _loop(String token) async {
    while (running) {
      if (NetGate.offline) {
        await Future<void>.delayed(const Duration(seconds: 30));
        continue;
      }
      try {
        final res = await _client!
            .get(Uri.parse('https://api.telegram.org/bot$token/getUpdates?timeout=25&offset=$_offset'))
            .timeout(Duration(seconds: 35));
        final j = jsonDecode(res.body) as Map<String, dynamic>;
        if (j['ok'] != true) {
          lastError = res.statusCode == 401 ? tr('التوكن غلط') : trf('تليجرام رفض: {0}', [j['description']]);
          if (res.statusCode == 401) {
            running = false;
            break;
          }
          await Future<void>.delayed(Duration(seconds: 10));
          continue;
        }
        lastError = null;
        for (final u in (j['result'] as List)) {
          _offset = (u['update_id'] as int) + 1;
          final msg = u['message'];
          if (msg is! Map) continue;
          final chat = (msg['chat']?['id'] as num?)?.toInt();
          final text = '${msg['text'] ?? ''}'.trim();
          if (chat == null || text.isEmpty) continue;
          await _handle(token, chat, text);
        }
      } catch (_) {
        if (!running) break;
        lastError = tr('مفيش اتصال بتليجرام، هحاول تاني');
        await Future<void>.delayed(Duration(seconds: 10));
      }
    }
  }

  Future<void> _send(String token, int chat, String text) async {
    if (NetGate.offline) return;
    try {
      await http.post(
        Uri.parse('https://api.telegram.org/bot$token/sendMessage'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'chat_id': chat, 'text': text}),
      );
    } catch (_) {}
  }

  /// Sends an alert to the paired chat (new device, data almost finished).
  Future<void> notify(String text) async {
    final chat = chatId;
    if (!running || chat == null) return;
    final token = await readToken();
    if (token != null) await _send(token, chat, '🔔 $text');
  }

  static String get help => tr('أوامر Router Core:\n/status حالة الشبكة\n/devices الأجهزة بالأرقام\n/block 3 اقطع النت عن جهاز رقم 3\n/unblock 3 رجّع النت\n/pause 3 30 وقّف 30 دقيقة\n/familyoff وقّف النت عن ملفات العيلة\n/familyon رجّعه\n/usage استهلاك الباقة\n/reboot yes ريستارت للراوتر');

  Future<void> _handle(String token, int chat, String text) async {
    final parts = text.split(RegExp(r'\s+'));
    final cmd = parts.first.toLowerCase().split('@').first;

    // Pairing: only "/start CODE" with the code shown in the app links a chat.
    if (chatId == null) {
      if (cmd == '/start' && parts.length > 1 && parts[1] == pairCode) {
        final o = app.storage.readObject('telegram')..['chat'] = chat;
        await app.storage.writeObject('telegram', o);
        app.addEvent('info', tr('تليجرام اتربط بالتطبيق'));
        await _send(token, chat, trf('✅ اتربطت بـ Router Core.\n\n{0}', [help]));
      } else {
        await _send(token, chat, tr('ابعت /start ومعاه الكود اللي ظاهر في التطبيق.'));
      }
      return;
    }
    if (chat != chatId) return; // ignore strangers silently

    try {
      final reply = await _run(cmd, parts.skip(1).toList());
      await _send(token, chat, reply);
    } catch (e) {
      await _send(token, chat, '⚠️ $e');
    }
  }

  String? _macAt(List<String> args) {
    final n = args.isEmpty ? null : int.tryParse(args.first);
    if (n == null || n < 1 || n > _listed.length) return null;
    return _listed[n - 1];
  }

  Future<String> _run(String cmd, List<String> args) async {
    final s = app;
    switch (cmd) {
      case '/start':
      case '/help':
        return help;
      case '/status':
        await s.refresh(silent: true);
        final st = s.status;
        return trf('{0}\n{1} {2}  إشارة {3}/5\nمتصل: {4}  محظور: {5}  جديد: {6}\nالسرعة: ⬇ {7}  ⬆ {8}', [s.error == null ? tr('🟢 الشبكة شغالة') : '🔴 ${s.error}', st?.networkType ?? '', st?.operatorName ?? '', st?.signalLevel ?? '-', s.online.length, s.blocked.length, s.unknownCount, fmtRate(s.speed.down), fmtRate(s.speed.up)]);
      case '/devices':
        await s.refresh(silent: true);
        _listed = [...s.devices.map((d) => d.mac), ...s.blocked.where((m) => !s.devices.any((d) => d.mac == m))];
        if (_listed.isEmpty) return tr('مفيش أجهزة');
        final b = StringBuffer(tr('الأجهزة:\n'));
        for (var i = 0; i < _listed.length; i++) {
          final m = _listed[i];
          b.writeln('${i + 1}. ${s.blocked.contains(m) ? '⛔' : '🟢'} ${s.nameOf(m)}${s.isNew(m) ? tr(' (جديد)') : ''}');
        }
        b.write(tr('\nاستخدم /block رقم أو /unblock رقم'));
        return b.toString();
      case '/block':
      case '/unblock':
      case '/pause':
        final mac = _macAt(args);
        if (mac == null) return tr('ابعت /devices الأول وبعدين رقم الجهاز');
        if (cmd != '/unblock' && s.devices.any((d) => d.mac == mac && s.isMine(d))) {
          return tr('ده الجهاز اللي شغال عليه التطبيق، مش هقطع عنه.');
        }
        if (cmd == '/pause') {
          final mins = args.length > 1 ? int.tryParse(args[1]) ?? 30 : 30;
          await s.setBlocked(mac, true, pauseFor: Duration(minutes: mins.clamp(1, 24 * 60)));
          return trf('⏸ {0} موقوف {1} دقيقة', [s.nameOf(mac), mins]);
        }
        await s.setBlocked(mac, cmd == '/block');
        return cmd == '/block' ? trf('⛔ اتقطع النت عن {0}', [s.nameOf(mac)]) : trf('✅ رجع النت لـ {0}', [s.nameOf(mac)]);
      case '/familyoff':
      case '/familyon':
        if (s.profiles.isEmpty) return tr('مفيش ملفات عيلة في التطبيق');
        for (final p in s.profiles) {
          p.paused = cmd == '/familyoff';
        }
        await s.saveProfiles();
        await s.applySchedulesNow();
        return cmd == '/familyoff' ? tr('⏸ النت موقوف عن العيلة') : tr('▶️ النت رجع للعيلة');
      case '/usage':
        final q = s.storage.quotaGb;
        return trf('الاستهلاك من {0}/{1}: {2}{3}', [s.periodStart.day, s.periodStart.month, fmtBytes(s.usedBytes), q > 0 ? trf(' من {0} جيجا', [q]) : '']);
      case '/reboot':
        if (args.isEmpty || args.first != 'yes') return tr('للتأكيد ابعت: /reboot yes');
        await s.guarded(s.router.reboot);
        s.addEvent('info', tr('ريستارت للراوتر من تليجرام'));
        return tr('🔄 الراوتر بيعمل ريستارت');
      default:
        return trf('أمر مش معروف.\n\n{0}', [help]);
    }
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui.dart';
import 'common.dart';

/// Set up control from outside the home through the user's own Telegram bot.
class RemoteScreen extends StatefulWidget {
  const RemoteScreen({super.key});

  @override
  State<RemoteScreen> createState() => _RemoteScreenState();
}

class _RemoteScreenState extends State<RemoteScreen> {
  final _token = TextEditingController();
  bool _hasToken = false;

  @override
  void initState() {
    super.initState();
    AppScope.read(context).remote.readToken().then((t) {
      if (mounted) setState(() => _hasToken = t != null && t.isNotEmpty);
    });
  }

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final r = s.remote;
    final p = context.pal;
    final paired = r.chatId != null;

    Widget step(int n, String title, String body) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CircleAvatar(radius: 13, backgroundColor: p.accentSoft, child: Text('$n', style: TextStyle(color: p.primary, fontWeight: FontWeight.w800))),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                Text(body, style: TextStyle(color: p.muted, fontSize: 12.5, height: 1.5)),
              ]),
            ),
          ]),
        );

    return SubPage(
      title: 'التحكم من بره البيت',
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        PageHeading('تحكم', 'من تليجرام تقدر تشوف الشبكة وتقطع النت وانت في أي مكان.', highlight: 'من أي مكان'),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            step(1, 'اعمل بوت', 'في تليجرام افتح @BotFather، ابعت /newbot، واختار اسم. هيديك "توكن".'),
            step(2, 'حط التوكن هنا', 'انسخه والصقه تحت. بيتحفظ مشفّر على الجهاز ده بس.'),
            step(3, 'اربط', 'افتح البوت بتاعك وابعتله /start ومعاه الكود اللي هيظهر.'),
            step(4, 'سيب التطبيق شغال', 'الأحسن نسخة الويندوز على كمبيوتر في البيت، عشان الموبايل ممكن يقفل التطبيق.'),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: TextField(
            controller: _token,
            obscureText: true,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              labelText: _hasToken ? 'التوكن محفوظ (اكتب جديد لو عايز تغيّره)' : 'توكن البوت',
              prefixIcon: const Icon(Icons.key_rounded),
              suffixIcon: IconButton(
                icon: Icon(Icons.check_rounded, color: p.primary),
                onPressed: () async {
                  if (_token.text.trim().isEmpty) return;
                  await r.saveToken(_token.text);
                  _token.clear();
                  setState(() => _hasToken = true);
                  if (r.enabled) {
                    r.stop();
                    await r.start();
                  }
                  if (context.mounted) snack(context, 'التوكن اتحفظ');
                },
              ),
            ),
          ),
        ),
        AppCard(
          child: Row(children: [
            IconTile(Icons.send_rounded, color: p.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('تشغيل التحكم من تليجرام', style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                Text(r.lastError ?? (r.running ? 'شغال' : 'مقفول'),
                    style: TextStyle(color: r.lastError != null ? p.danger : p.muted, fontSize: 12.5)),
              ]),
            ),
            Switch(
              value: r.enabled,
              onChanged: !_hasToken
                  ? null
                  : (v) async {
                      await r.setEnabled(v);
                      setState(() {});
                    },
            ),
          ]),
        ),
        if (r.enabled && !paired && r.pairCode.isNotEmpty)
          AppCard(
            color: p.accentSoft,
            child: Column(children: [
              Text('ابعت للبوت:', style: TextStyle(color: p.muted)),
              const SizedBox(height: 6),
              SelectableText('/start ${r.pairCode}',
                  textDirection: TextDirection.ltr,
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: p.primary, letterSpacing: 1)),
              TextButton.icon(
                onPressed: () => Clipboard.setData(ClipboardData(text: '/start ${r.pairCode}')),
                icon: const Icon(Icons.copy_rounded),
                label: const Text('انسخ'),
              ),
              TextButton(onPressed: () => setState(() {}), child: const Text('بعته؟ دوس هنا تتأكد')),
            ]),
          ),
        if (paired)
          AppCard(
            child: Row(children: [
              Icon(Icons.link_rounded, color: p.success),
              const SizedBox(width: 10),
              Expanded(child: Text('مربوط بحسابك على تليجرام', style: TextStyle(color: p.text, fontWeight: FontWeight.w700))),
              TextButton(
                onPressed: () async {
                  await r.unpair();
                  setState(() {});
                },
                child: Text('فك الربط', style: TextStyle(color: p.danger)),
              ),
            ]),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
          child: Text(
            'الأوامر: /status  /devices  /block رقم  /unblock رقم  /pause رقم دقايق  /familyoff  /familyon  /usage  /reboot yes\n'
            'البوت بيرد على حسابك انت بس. أي حد تاني يبعتله، التطبيق بيتجاهله.',
            style: TextStyle(color: p.muted, fontSize: 12, height: 1.7),
          ),
        ),
      ]),
    );
  }
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n.dart';
import '../services/toolkit.dart';
import '../state.dart';
import '../ui.dart';
import 'common.dart';

/// Local API, webhooks, start with Windows, and what each permission is for.
class IntegrationsScreen extends StatefulWidget {
  const IntegrationsScreen({super.key});
  @override
  State<IntegrationsScreen> createState() => _IntegrationsScreenState();
}

class _IntegrationsScreenState extends State<IntegrationsScreen> {
  bool? _autostart;
  List<String> _ips = [];

  static const _runKey = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';

  @override
  void initState() {
    super.initState();
    Toolkit.localIps().then((v) => mounted ? setState(() => _ips = v) : null);
    if (Platform.isWindows) {
      Process.run('reg', ['query', _runKey, '/v', 'RouterCore']).then((r) => mounted ? setState(() => _autostart = r.exitCode == 0) : null);
    }
  }

  Future<void> _setAutostart(bool on) async {
    final r = on
        ? await Process.run('reg', ['add', _runKey, '/v', 'RouterCore', '/t', 'REG_SZ', '/d', '"${Platform.resolvedExecutable}"', '/f'])
        : await Process.run('reg', ['delete', _runKey, '/v', 'RouterCore', '/f']);
    if (mounted) setState(() => _autostart = r.exitCode == 0 ? on : _autostart);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final api = s.api;
    return SubPage(
      title: L('الربط والتكامل', 'Integrations'),
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        PageHeading(L('ربط', 'Connect'), L('API محلي للقراءة فقط، وWebhooks موقّعة، وتشغيل مع الويندوز. كله مقفول من الأول.', 'A read-only local API, signed webhooks and start with Windows. All off by default.'),
            highlight: L('الأنظمة', 'systems')),
        if (Platform.isWindows)
          AppCard(
            child: Row(children: [
              IconTile(Icons.power_settings_new_rounded, color: p.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(L('شغّل التطبيق مع الويندوز', 'Start with Windows'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                  Text(L('عشان المواعيد والتنبيهات تشتغل على طول', 'So schedules and alerts always run'), style: TextStyle(color: p.muted, fontSize: 12.5)),
                ]),
              ),
              Switch(value: _autostart ?? false, onChanged: _autostart == null ? null : _setAutostart),
            ]),
          ),
        SectionTitle(L('API محلي (قراءة فقط)', 'Local API (read-only)')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(api.running ? L('شغال على المنفذ ${ApiServerPort.port}', 'Running on port ${ApiServerPort.port}') : L('مقفول', 'Off'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
              Switch(
                value: api.running,
                onChanged: (v) async {
                  if (v &&
                      await confirmDialog(context, L('تشغيل الـ API؟', 'Start the API?'),
                              L('أي جهاز على الشبكة معاه مفتاح يقدر يقرأ حالة الشبكة وأسامي الأجهزة. مفيش أي أمر تعديل. بيستهلك شوية بطارية لو على الموبايل.',
                                  'Any device on the network with a key can read the network status and device names. No changes are possible. Uses a little battery on phones.')) !=
                          true) {
                    return;
                  }
                  try {
                    v ? await api.start() : await api.stop();
                  } catch (e) {
                    if (context.mounted) snack(context, '$e', error: true);
                  }
                  setState(() {});
                },
              ),
            ]),
            if (api.running)
              SelectableText(
                  [for (final ip in _ips) 'http://$ip:${ApiServerPort.port}/api/status'].join('\n'),
                  style: TextStyle(color: p.muted, fontSize: 12, fontFamily: 'monospace')),
            const SizedBox(height: 8),
            Text(L('المسارات: /api/status • /api/devices • /metrics (Prometheus). ابعت المفتاح في Authorization: Bearer.',
                'Paths: /api/status • /api/devices • /metrics (Prometheus). Send the key as Authorization: Bearer.'), style: TextStyle(color: p.muted, fontSize: 12)),
          ]),
        ),
        SectionTitle(L('مفاتيح الوصول', 'Access keys'),
            trailing: TextButton.icon(onPressed: () => _newToken(context), icon: const Icon(Icons.add_rounded), label: Text(L('مفتاح جديد', 'New key')))),
        for (final t in api.tokens)
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            child: Row(children: [
              Icon(Icons.key_rounded, color: ((t['expires'] as num).toInt() > DateTime.now().millisecondsSinceEpoch) ? p.primary : p.muted),
              const SizedBox(width: 10),
              Expanded(
                child: Text('${t['name']}  •  ${L('ينتهي', 'expires')} ${DateTime.fromMillisecondsSinceEpoch((t['expires'] as num).toInt()).toString().split(' ').first}',
                    style: TextStyle(color: p.text)),
              ),
              TextButton(onPressed: () async {
                await api.revoke('${t['id']}');
                setState(() {});
              }, child: Text(L('إلغاء', 'Revoke'), style: TextStyle(color: p.danger))),
            ]),
          ),
        SectionTitle(L('Webhooks', 'Webhooks'), trailing: TextButton.icon(onPressed: () => _newHook(context), icon: const Icon(Icons.add_rounded), label: Text(L('إضافة', 'Add')))),
        for (final h in api.hooks)
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            child: Row(children: [
              Icon(Icons.webhook_rounded, color: p.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${h['url']}', textDirection: TextDirection.ltr, style: TextStyle(color: p.text, fontSize: 13)),
                  GestureDetector(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: '${h['secret']}'));
                      snack(context, L('اتنسخ سر التوقيع', 'Signing secret copied'));
                    },
                    child: Text(L('دوس لنسخ سر التوقيع • ${(h['kinds'] as List).isEmpty ? 'كل الأحداث' : (h['kinds'] as List).join(', ')}', 'Tap to copy the signing secret • ${(h['kinds'] as List).isEmpty ? 'all events' : (h['kinds'] as List).join(', ')}'),
                        style: TextStyle(color: p.muted, fontSize: 12)),
                  ),
                  Text(
                      [
                        h['lastOk'] == null ? L('لسه ما وصلش رد سليم', 'No good reply yet') : L('آخر رد سليم ${fmtAgo(DateTime.fromMillisecondsSinceEpoch((h['lastOk'] as num).toInt()))}', 'Last good reply ${fmtAgo(DateTime.fromMillisecondsSinceEpoch((h['lastOk'] as num).toInt()))}'),
                        if (h['criticalOnly'] == true) L('الحرجة بس', 'critical only'),
                        if (((h['minGap'] as num?) ?? 0) > 0) L('مرة كل ${h['minGap']} ث', 'at most every ${h['minGap']} s'),
                      ].join(' • '),
                      style: TextStyle(color: p.muted, fontSize: 11.5)),
                  if (h['lastError'] != null) Text('⚠️ ${h['lastError']}', style: TextStyle(color: p.warning, fontSize: 11.5)),
                ]),
              ),
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'test') {
                    final r = await api.sendTest(h);
                    if (context.mounted) snack(context, L('نتيجة الاختبار: $r', 'Test result: $r'));
                  } else if (v == 'critical') {
                    h['criticalOnly'] = h['criticalOnly'] != true;
                    await api.updateHook(h);
                  } else if (v.startsWith('gap')) {
                    h['minGap'] = int.parse(v.substring(3));
                    await api.updateHook(h);
                  } else if (v == 'delete') {
                    await api.removeHook('${h['id']}');
                  }
                  setState(() {});
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'test', child: Text(L('ابعت حدث تجريبي (من غير بيانات حقيقية)', 'Send a test event (no real data)'))),
                  PopupMenuItem(value: 'critical', child: Text(h['criticalOnly'] == true ? L('ابعت كل الأحداث', 'Send every event') : L('الحرجة بس', 'Critical only'))),
                  PopupMenuItem(value: 'gap0', child: Text(L('من غير حد للمعدل', 'No rate limit'))),
                  PopupMenuItem(value: 'gap60', child: Text(L('مرة كل دقيقة بالكتير', 'At most once a minute'))),
                  PopupMenuItem(value: 'gap600', child: Text(L('مرة كل 10 دقايق بالكتير', 'At most every 10 minutes'))),
                  PopupMenuItem(value: 'delete', child: Text(L('امسح', 'Delete'), style: TextStyle(color: p.danger))),
                ],
              ),
            ]),
          ),
        if (api.outbox.isNotEmpty) ...[
          SectionTitle(L('مستني يتبعت (${api.outbox.length})', 'Waiting to send (${api.outbox.length})')),
          for (final q in [...api.outbox])
            AppCard(
              padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
              child: Row(children: [
                Expanded(
                  child: Text('${q['kind']} → ${q['url']} • ${L('محاولات', 'tries')}: ${q['tries']}', textDirection: TextDirection.ltr, style: TextStyle(color: p.text, fontSize: 12.5)),
                ),
                IconButton(
                  tooltip: L('امسحه قبل ما يتبعت', 'Delete before it is sent'),
                  icon: Icon(Icons.close_rounded, color: p.muted),
                  onPressed: () {
                    api.dropQueued(q);
                    setState(() {});
                  },
                ),
              ]),
            ),
        ],
        SectionTitle(L('سجل النشاط', 'Activity log')),
        for (final l in api.log.take(25))
          ListTile(
            dense: true,
            leading: const Icon(Icons.history_rounded, size: 18),
            title: Text('${l['who']}: ${l['what']}', style: TextStyle(color: p.text, fontSize: 13)),
            subtitle: Text(fmtAgo(DateTime.fromMillisecondsSinceEpoch((l['at'] as num).toInt())), style: TextStyle(color: p.muted, fontSize: 11)),
          ),
        SectionTitle(L('للمطورين', 'For developers')),
        AppCard(
          child: SelectableText(
            'GET /api/status  → {"internet":true,"online":7,"download_bps":...}\n'
            'GET /api/devices → [{"name":"...","ip":"...","wired":false,"blocked":false}]\n'
            'GET /metrics     → Prometheus text format\n\n'
            'curl -H "Authorization: Bearer rc_xxx" http://IP:${ApiServerPort.port}/api/status\n\n'
            'Home Assistant (configuration.yaml):\n'
            'rest:\n  - resource: http://IP:${ApiServerPort.port}/api/status\n    headers: {Authorization: "Bearer rc_xxx"}\n    sensor:\n      - name: router_online\n        value_template: "{{ value_json.online }}"\n\n'
            'Webhook: POST JSON {"event","text","time","router"}\n'
            'Header X-RouterCore-Signature: sha256=HMAC_SHA256(secret, body)',
            style: TextStyle(fontFamily: 'monospace', fontSize: 11.5, color: p.text),
          ),
        ),
        SectionTitle(L('الأذونات اللي التطبيق بيطلبها', 'Permissions the app uses')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final (t, d) in [
              (L('الإنترنت والشبكة', 'Internet & network'), L('عشان يكلم الراوتر ويعمل اختبار السرعة', 'To talk to the router and run speed tests')),
              (L('الإشعارات', 'Notifications'), L('للتنبيهات زي جهاز جديد أو الباقة', 'For alerts like new devices or the plan')),
              (L('البصمة', 'Biometrics'), L('لفتح قفل التطبيق بس لو شغلته', 'Only to unlock the app if you enable the lock')),
              (L('الملفات', 'Files'), L('لما تحفظ أو ترجّع نسخة أو تصدّر تقرير بنفسك', 'Only when you save, restore or export yourself')),
              (L('الشبكة المحلية (آيفون)', 'Local network (iPhone)'), L('لازم عشان يوصل للراوتر', 'Required to reach the router')),
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: '$t: ', style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                  TextSpan(text: d, style: TextStyle(color: p.muted)),
                ])),
              ),
          ]),
        ),
      ]),
    );
  }

  Future<void> _newToken(BuildContext context) async {
    final s = AppScope.read(context);
    final name = TextEditingController(text: 'Home Assistant');
    var days = 90;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: InputDecoration(labelText: L('لمين المفتاح؟', 'Who is it for?'))),
            const SizedBox(height: 8),
            Wrap(spacing: 6, children: [
              for (final x in const [7, 30, 90, 365]) ChoiceChip(label: Text(L('$x يوم', '$x days')), selected: days == x, onSelected: (_) => set(() => days = x)),
            ]),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(L('إلغاء', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(L('اعمل', 'Create'))),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final t = await s.api.createToken(name.text, days);
    await Clipboard.setData(ClipboardData(text: t));
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(L('المفتاح (هيظهر مرة واحدة)', 'Key (shown once)')),
        content: SelectableText(t, style: const TextStyle(fontFamily: 'monospace')),
        actions: [FilledButton(onPressed: () => Navigator.pop(d), child: Text(L('اتنسخ، تمام', 'Copied, OK')))],
      ),
    );
    setState(() {});
  }

  Future<void> _newHook(BuildContext context) async {
    final s = AppScope.read(context);
    final url = TextEditingController(text: 'http://');
    final kinds = <String>{};
    const all = ['new', 'block', 'unblock', 'outage', 'schedule', 'config', 'security', 'info'];
    final sample = s.api.payload(AppEvent(DateTime.now(), 'new', L('جهاز جديد اتصل: مثال', 'New device joined: example')));
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(controller: url, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'URL')),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 4, children: [
                for (final k in all) FilterChip(label: Text(k), selected: kinds.contains(k), onSelected: (v) => set(() => v ? kinds.add(k) : kinds.remove(k))),
              ]),
              const SizedBox(height: 8),
              Text(L('البيانات اللي هتطلع من الجهاز (مثال):', 'Data that will leave this device (example):')),
              Container(
                padding: const EdgeInsets.all(8),
                color: d.pal.accentSoft,
                child: Text(const JsonEncoder.withIndent('  ').convert(sample), style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(L('إلغاء', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(L('إضافة', 'Add'))),
          ],
        ),
      ),
    );
    final u = Uri.tryParse(url.text.trim());
    if (ok != true || u == null || !u.hasScheme || u.host.isEmpty) return;
    await s.api.addHook(url.text.trim(), kinds.toList());
    setState(() {});
  }
}

class ApiServerPort {
  static const port = 8788;
}

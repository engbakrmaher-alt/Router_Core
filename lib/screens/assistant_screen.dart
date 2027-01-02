import 'package:flutter/material.dart';

import '../l10n.dart';
import '../services/assistant.dart';
import '../ui.dart';
import 'common.dart';

class _Msg {
  final bool me;
  final String text;
  AssistantReply? pending;
  String? sources; // which data the answer used
  bool? rated;
  String q = '';
  _Msg(this.me, this.text, [this.pending]);
}

/// Which data an answer is built on, so live numbers are told apart from
/// general advice.
String? answerSources(String input) {
  final t = input.toLowerCase();
  bool has(List<String> w) => w.any(t.contains);
  if (has(['متصل', 'أجهزة', 'اجهزة', 'device', 'who'])) return L('بيانات حية: قايمة الأجهزة من الراوتر دلوقتي', 'Live data: device list from the router now');
  if (has(['استهلاك', 'باقة', 'usage', 'quota', 'plan'])) return L('بيانات حية: عداد الاستهلاك وسجل آخر الأيام', 'Live data: usage counter and recent days');
  if (has(['بطيء', 'بطئ', 'slow', 'إشارة', 'signal', 'عطل'])) return L('بيانات حية: الإشارة والسرعة الحالية وآخر اختبارات السرعة', 'Live data: signal, current speed and recent speed tests');
  if (has(['تقرير', 'report', 'ملخص', 'summary'])) return L('بيانات حية: سجل آخر 7 أيام على الجهاز ده', 'Live data: the last 7 days recorded on this device');
  if (has(['نصايح', 'نصيحة', 'tips', 'ازاي', 'how'])) return L('شرح عام، مش مبني على قراءات شبكتك', 'General advice, not based on your readings');
  return null;
}

const _simple = {
  'RSRP': ('قوة الإشارة، الأقرب للصفر أحسن', 'signal power; closer to zero is better'),
  'SINR': ('نقاء الإشارة من التشويش، الأعلى أحسن', 'signal clarity; higher is better'),
  'DNS': ('دليل بيحوّل اسم الموقع لعنوان', 'the directory that turns site names into addresses'),
  'Ping': ('وقت رد الإشارة، الأقل أحسن', 'reply time; lower is better'),
  'Mbps': ('وحدة السرعة', 'speed unit'),
  'DHCP': ('اللي بيدي الأجهزة عناوينها', 'what hands out device addresses'),
};

class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key});

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final _ctl = TextEditingController();
  final _scroll = ScrollController();
  final List<_Msg> _msgs = [];
  late final Assistant _a = Assistant(AppScope.read(context));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final saved = AppScope.read(context).storage.readList('assistantChat');
      setState(() {
        for (final m in saved) {
          _msgs.add(_Msg(m['me'] == true, '${m['text']}'));
        }
        if (_msgs.isEmpty) _msgs.add(_Msg(false, _a.help()));
      });
    });
  }

  bool get _beginner => AppScope.read(context).storage.readObject('assistantCfg')['mode'] != 'pro';

  String _daily() {
    final s = AppScope.read(context);
    final today = DateTime.now();
    final outs = s.history.outages.where((o) => DateTime.fromMillisecondsSinceEpoch(o.start).day == today.day && DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(o.start)).inHours < 24).length;
    return L('ملخص النهارده:\n• الاستهلاك: ${fmtBytes(s.usedToday)}\n• الأجهزة المتصلة: ${s.online.length} (${s.unknownCount} جديد)\n• الانقطاعات: $outs\n• الإشارة: RSRP ${s.signal?.rsrp ?? '-'} • SINR ${s.signal?.sinr ?? '-'}\n• التوفر آخر 7 أيام: ${s.availability().toStringAsFixed(1)}%',
        'Today:\n• Usage: ${fmtBytes(s.usedToday)}\n• Devices online: ${s.online.length} (${s.unknownCount} new)\n• Outages: $outs\n• Signal: RSRP ${s.signal?.rsrp ?? '-'} • SINR ${s.signal?.sinr ?? '-'}\n• 7-day availability: ${s.availability().toStringAsFixed(1)}%');
  }

  String _explain(String text) {
    if (!_beginner) return text;
    final found = [for (final e in _simple.entries) if (text.contains(e.key)) '${e.key}: ${L(e.value.$1, e.value.$2)}'];
    return found.isEmpty ? text : '$text\n\n${L('معاني:', 'Meanings:')}\n${found.join('\n')}';
  }

  void _persist() {
    final s = AppScope.read(context);
    s.storage.writeList('assistantChat', [
      for (final m in _msgs.skip(_msgs.length > 50 ? _msgs.length - 50 : 0)) {'me': m.me, 'text': m.text},
    ]);
  }

  Future<void> _send(String text) async {
    if (text.trim().isEmpty) return;
    _ctl.clear();
    setState(() => _msgs.add(_Msg(true, text)));
    if (text == L('ملخص النهارده', 'Today\'s summary')) {
      setState(() => _msgs.add(_Msg(false, _daily())..sources = L('بيانات حية من الجهاز ده', 'Live data from this device')));
      _persist();
      return;
    }
    final r = await _a.ask(text);
    final src = answerSources(text);
    final msg = _Msg(false, _explain(r.text), r.confirm != null ? r : null)
      ..sources = src ?? (r.text == _a.help() ? L('مش فاهم الطلب. اكتب اسم الجهاز أو الحاجة اللي عايزها بالظبط (مثلاً: "اقطع النت عن موبايل أحمد").', 'I did not get that. Name the device or thing exactly (e.g. "block Ahmed\'s phone").') : null)
      ..q = text;
    setState(() => _msgs.add(msg));
    _persist();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  Future<void> _rate(_Msg m, bool good) async {
    final s = AppScope.read(context);
    setState(() => m.rated = good);
    await s.storage.writeList('assistantFeedback', [
      {'at': DateTime.now().millisecondsSinceEpoch, 'q': m.q, 'good': good},
      ...s.storage.readList('assistantFeedback').take(199),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = AppScope.of(context);
    final chips = [
      L('ملخص النهارده', 'Today\'s summary'),
      L('مين متصل؟', 'Who is connected?'),
      L('الاستهلاك عامل إيه؟', 'How is my usage?'),
      L('النت بطيء ليه؟', 'Why is it slow?'),
      L('اعملي تقرير', 'Report'),
      L('نصايح', 'Tips'),
    ];
    return SubPage(
      title: L('المساعد الذكي', 'Smart assistant'),
      actions: [
        PopupMenuButton<String>(
          onSelected: (v) async {
            if (v == 'clear') {
              await s.storage.writeList('assistantChat', []);
              setState(() {
                _msgs.clear();
                _msgs.add(_Msg(false, _a.help()));
              });
            } else {
              await s.storage.writeObject('assistantCfg', {...s.storage.readObject('assistantCfg'), 'mode': v});
              setState(() {});
            }
          },
          itemBuilder: (_) => [
            CheckedPopupMenuItem(value: 'beginner', checked: _beginner, child: Text(L('شرح للمبتدئين', 'Beginner explanations'))),
            CheckedPopupMenuItem(value: 'pro', checked: !_beginner, child: Text(L('تفاصيل للمحترفين', 'Pro details'))),
            PopupMenuItem(value: 'clear', child: Text(L('امسح ذاكرة المحادثة', 'Clear chat memory'))),
          ],
        ),
      ],
      body: Column(children: [
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.all(16),
            itemCount: _msgs.length,
            itemBuilder: (_, i) {
              final m = _msgs[i];
              return Align(
                alignment: m.me ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 520),
                  margin: const EdgeInsets.symmetric(vertical: 5),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: m.me ? p.header : p.card,
                    borderRadius: BorderRadius.circular(16),
                    border: m.me ? null : Border.all(color: p.border),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(m.text, style: TextStyle(color: m.me ? Colors.white : p.text, height: 1.55)),
                    if (!m.me && m.sources != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text('ⓘ ${m.sources}', style: TextStyle(color: p.muted, fontSize: 11.5)),
                      ),
                    if (!m.me && m.q.isNotEmpty)
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: L('مفيد', 'Helpful'),
                          icon: Icon(m.rated == true ? Icons.thumb_up_alt_rounded : Icons.thumb_up_alt_outlined, size: 16, color: p.muted),
                          onPressed: () => _rate(m, true),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: L('مش مفيد', 'Not helpful'),
                          icon: Icon(m.rated == false ? Icons.thumb_down_alt_rounded : Icons.thumb_down_alt_outlined, size: 16, color: p.muted),
                          onPressed: () => _rate(m, false),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: L('حوّلها لتذكرة متابعة', 'Turn into a follow-up ticket'),
                          icon: Icon(Icons.playlist_add_rounded, size: 18, color: p.muted),
                          onPressed: () async {
                            await s.tickets.add({'title': m.q, 'cat': L('من المساعد', 'From assistant'), 'steps': m.text, 'first': DateTime.now().millisecondsSinceEpoch, 'router': s.router.modelName});
                            if (context.mounted) snack(context, L('اتضافت للتذاكر', 'Added to tickets'));
                          },
                        ),
                      ]),
                    if (m.pending != null) ...[
                      const SizedBox(height: 8),
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        FilledButton(
                          onPressed: () async {
                            final r = m.pending!;
                            setState(() => m.pending = null);
                            try {
                              final done = await r.confirm!();
                              await s.storage.writeList('assistantApplied', [
                                {'at': DateTime.now().millisecondsSinceEpoch, 'what': done},
                                ...s.storage.readList('assistantApplied').take(99),
                              ]);
                              setState(() => _msgs.add(_Msg(false, '✅ $done')));
                            } catch (e) {
                              setState(() => _msgs.add(_Msg(false, '⚠️ $e')));
                            }
                          },
                          child: Text(m.pending!.confirmLabel ?? L('أيوه', 'Yes')),
                        ),
                        const SizedBox(width: 8),
                        TextButton(onPressed: () => setState(() => m.pending = null), child: Text(L('لأ', 'No'))),
                      ]),
                    ],
                  ]),
                ),
              );
            },
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            for (final c in chips) Padding(padding: const EdgeInsetsDirectional.only(end: 6), child: ActionChip(label: Text(c), onPressed: () => _send(c))),
          ]),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _ctl,
                  onSubmitted: _send,
                  decoration: InputDecoration(hintText: L('اكتب طلبك بالعربي أو English', 'Ask in Arabic or English'), contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12)),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(onPressed: () => _send(_ctl.text), icon: const Icon(Icons.send_rounded)),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(L('المساعد شغال على جهازك ومبيبعتش بياناتك لأي حد، وبيعرف بس اللي الراوتر بيديه. مش بينفذ أي تغيير من غير موافقتك.', 'The assistant runs on your device, sends your data nowhere, and knows only what the router reports. It changes nothing without your OK.'),
              style: TextStyle(color: p.muted, fontSize: 11)),
        ),
      ]),
    );
  }
}

import 'package:flutter/material.dart';

import '../l10n.dart';
import '../services/assistant.dart';
import '../ui.dart';
import 'common.dart';

class _Msg {
  final bool me;
  final String text;
  AssistantReply? pending;
  _Msg(this.me, this.text, [this.pending]);
}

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
    WidgetsBinding.instance.addPostFrameCallback((_) => setState(() => _msgs.add(_Msg(false, _a.help()))));
  }

  Future<void> _send(String text) async {
    if (text.trim().isEmpty) return;
    _ctl.clear();
    setState(() => _msgs.add(_Msg(true, text)));
    final r = await _a.ask(text);
    setState(() => _msgs.add(_Msg(false, r.text, r.confirm != null ? r : null)));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final chips = [
      L('مين متصل؟', 'Who is connected?'),
      L('الاستهلاك عامل إيه؟', 'How is my usage?'),
      L('النت بطيء ليه؟', 'Why is it slow?'),
      L('اعملي تقرير', 'Report'),
      L('نصايح', 'Tips'),
    ];
    return SubPage(
      title: L('المساعد الذكي', 'Smart assistant'),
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
                    if (m.pending != null) ...[
                      const SizedBox(height: 8),
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        FilledButton(
                          onPressed: () async {
                            final r = m.pending!;
                            setState(() => m.pending = null);
                            try {
                              final done = await r.confirm!();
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
          child: Text(L('المساعد شغال على جهازك ومبيبعتش بياناتك لأي حد.', 'The assistant runs on your device and sends your data nowhere.'),
              style: TextStyle(color: p.muted, fontSize: 11)),
        ),
      ]),
    );
  }
}

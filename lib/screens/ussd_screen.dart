import 'package:flutter/material.dart';

import '../router/router_adapter.dart';
import '../session.dart';
import '../ui.dart';

class UssdScreen extends StatefulWidget {
  final SessionGuard guard;
  const UssdScreen({super.key, required this.guard});

  @override
  State<UssdScreen> createState() => _UssdScreenState();
}

class _UssdScreenState extends State<UssdScreen> {
  final _code = TextEditingController();
  final _reply = TextEditingController();
  late Map<String, String> _shortcuts;
  UssdReply? _result;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _shortcuts = widget.guard.storage.ussdShortcuts;
  }

  Future<void> _send(String code) async {
    final c = code.trim();
    if (!RegExp(r'^[0-9*#]+$').hasMatch(c)) {
      setState(() => _error = 'الكود بيتكون من أرقام و* و# بس، زي *566#');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await widget.guard.run(() => widget.guard.router.sendUssd(c));
      _result = r;
      _reply.clear();
    } on RouterException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _cancel() async {
    try {
      await widget.guard.run(widget.guard.router.cancelUssd);
    } on RouterException {
      // nothing to do: the session ends on the network side anyway
    }
    if (mounted) setState(() => _result = null);
  }

  Future<void> _addShortcut() async {
    final name = TextEditingController();
    final code = TextEditingController(text: _code.text.trim());
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('اختصار جديد'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: 'الاسم (مثلاً: رصيدي)')),
          const SizedBox(height: 10),
          TextField(
            controller: code,
            keyboardType: TextInputType.phone,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(labelText: 'الكود'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty || code.text.trim().isEmpty) return;
    _shortcuts[name.text.trim()] = code.text.trim();
    await widget.guard.storage.saveUssdShortcuts(_shortcuts);
    setState(() {});
  }

  Future<void> _removeShortcut(String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('امسح "$name"؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('لأ')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('امسح')),
        ],
      ),
    );
    if (ok != true) return;
    _shortcuts.remove(name);
    await widget.guard.storage.saveUssdShortcuts(_shortcuts);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الرصيد والباقة', style: TextStyle(fontWeight: FontWeight.w800))),
      body: LuxBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            const Text('الأكواد بتتبعت من شريحة الراوتر نفسه. دوس دوسة طويلة على أي اختصار عشان تمسحه.',
                style: TextStyle(color: AppColors.muted, fontSize: 13)),
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final e in _shortcuts.entries)
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: _busy ? null : () => _send(e.value),
                  onLongPress: () => _removeShortcut(e.key),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      color: AppColors.gold.withValues(alpha: 0.08),
                      border: Border.all(color: AppColors.gold.withValues(alpha: 0.35)),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(e.key, style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text(e.value,
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(color: AppColors.gold, fontSize: 12)),
                    ]),
                  ),
                ),
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: _addShortcut,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.muted.withValues(alpha: 0.4)),
                  ),
                  child: const Icon(Icons.add_rounded, color: AppColors.muted),
                ),
              ),
            ]),
            const SizedBox(height: 18),
            TextField(
              controller: _code,
              keyboardType: TextInputType.phone,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'أو اكتب كود', prefixIcon: Icon(Icons.dialpad_rounded)),
              onSubmitted: _send,
            ),
            const SizedBox(height: 14),
            GoldButton(
              label: 'ابعت الكود',
              icon: Icons.send_rounded,
              busy: _busy,
              onPressed: () => _send(_code.text),
            ),
            if (_busy) ...[
              const SizedBox(height: 10),
              const Text('مستني رد الشبكة... ممكن ياخد لحد 15 ثانية',
                  textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
            ],
            if (_error != null) ...[
              const SizedBox(height: 14),
              GlassCard(
                margin: EdgeInsets.zero,
                borderColor: AppColors.danger.withValues(alpha: 0.45),
                child: Text(_error!),
              ),
            ],
            if (_result != null) ...[
              const SizedBox(height: 16),
              GlassCard(
                margin: EdgeInsets.zero,
                borderColor: AppColors.gold.withValues(alpha: 0.4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Row(children: [
                    Icon(Icons.mark_chat_read_rounded, color: AppColors.gold),
                    SizedBox(width: 8),
                    Text('رد الشبكة', style: TextStyle(fontWeight: FontWeight.w800)),
                  ]),
                  const SizedBox(height: 10),
                  SelectableText(_result!.text, style: const TextStyle(height: 1.6, fontSize: 15)),
                  if (_result!.needsReply) ...[
                    const SizedBox(height: 14),
                    TextField(
                      controller: _reply,
                      keyboardType: TextInputType.phone,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(labelText: 'ردك (رقم الاختيار)'),
                    ),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(
                        child: GoldButton(
                          label: 'رد',
                          busy: _busy,
                          onPressed: () => _send(_reply.text),
                        ),
                      ),
                      const SizedBox(width: 10),
                      TextButton(onPressed: _cancel, child: const Text('إنهاء')),
                    ]),
                  ],
                ]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

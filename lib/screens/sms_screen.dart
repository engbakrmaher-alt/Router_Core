import 'package:flutter/material.dart';

import '../router/router_adapter.dart';
import '../session.dart';
import '../ui.dart';

class SmsScreen extends StatefulWidget {
  final SessionGuard guard;
  const SmsScreen({super.key, required this.guard});

  @override
  State<SmsScreen> createState() => _SmsScreenState();
}

class _SmsScreenState extends State<SmsScreen> {
  List<SmsMessage> _messages = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _messages = await widget.guard.run(widget.guard.router.smsInbox);
    } on RouterException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('رسايل الشريحة', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(icon: const Icon(Icons.refresh_rounded, color: AppColors.gold), onPressed: _load),
        ],
      ),
      body: LuxBackground(
        child: _loading
            ? const Center(child: CircularProgressIndicator(color: AppColors.gold))
            : RefreshIndicator(
                color: AppColors.gold,
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.only(top: 6, bottom: 28),
                  children: [
                    if (_error != null)
                      GlassCard(
                        borderColor: AppColors.danger.withValues(alpha: 0.45),
                        child: Text(_error!),
                      ),
                    if (_error == null && _messages.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 80),
                        child: Center(child: Text('مفيش رسايل', style: TextStyle(color: AppColors.muted))),
                      ),
                    for (final m in _messages)
                      GlassCard(
                        borderColor: m.read ? null : AppColors.gold.withValues(alpha: 0.4),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Expanded(
                              child: Text(m.sender,
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
                            ),
                            if (!m.read) const Pill('جديدة', AppColors.gold),
                          ]),
                          const SizedBox(height: 2),
                          Text(m.date,
                              textDirection: TextDirection.ltr,
                              style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                          const SizedBox(height: 8),
                          SelectableText(m.text, style: const TextStyle(height: 1.6)),
                        ]),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}

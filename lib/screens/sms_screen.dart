import 'package:flutter/material.dart';

import '../router/router_adapter.dart';
import '../state.dart';
import '../ui.dart';
import '../l10n.dart';

class SmsScreen extends StatefulWidget {
  final AppState guard;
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
      _messages = await widget.guard.guarded(widget.guard.router.smsInbox);
    } on RouterException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('رسايل الشريحة'), style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(icon: Icon(Icons.refresh_rounded, color: context.pal.primary), onPressed: _load),
        ],
      ),
      body: LuxBackground(
        child: _loading
            ? Center(child: CircularProgressIndicator(color: context.pal.primary))
            : RefreshIndicator(
                color: context.pal.primary,
                onRefresh: _load,
                child: ListView(
                  padding: EdgeInsets.only(top: 6, bottom: 28),
                  children: [
                    if (_error != null)
                      AppCard(
                        borderColor: context.pal.danger.withValues(alpha: 0.45),
                        child: Text(_error!),
                      ),
                    if (_error == null && _messages.isEmpty)
                      Padding(
                        padding: EdgeInsets.only(top: 80),
                        child: Center(child: Text(tr('مفيش رسايل'), style: TextStyle(color: context.pal.muted))),
                      ),
                    for (final m in _messages)
                      AppCard(
                        borderColor: m.read ? null : context.pal.primary.withValues(alpha: 0.4),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Expanded(
                              child: Text(m.sender,
                                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
                            ),
                            if (!m.read) Pill(tr('جديدة'), context.pal.primary),
                          ]),
                          SizedBox(height: 2),
                          Text(m.date,
                              textDirection: TextDirection.ltr,
                              style: TextStyle(color: context.pal.muted, fontSize: 12)),
                          SizedBox(height: 8),
                          SelectableText(m.text, style: TextStyle(height: 1.6)),
                        ]),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}

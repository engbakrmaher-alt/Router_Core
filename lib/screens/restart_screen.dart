import 'package:flutter/material.dart';

import '../router/router_adapter.dart';
import '../ui.dart';
import 'common.dart';
import '../l10n.dart';

/// The router's own timed restart: works even when the app is closed.
class RestartScreen extends StatefulWidget {
  const RestartScreen({super.key});

  @override
  State<RestartScreen> createState() => _RestartScreenState();
}

class _RestartScreenState extends State<RestartScreen> {
  bool _loaded = false;
  bool _on = false;
  int _minute = 4 * 60;
  Set<int> _days = {1, 2, 3, 4, 5, 6, 7};
  String? _error;
  bool _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _load();
    }
  }

  Future<void> _load() async {
    final s = AppScope.read(context);
    try {
      final r = await s.guarded(s.router.restartSchedule);
      if (!mounted) return;
      setState(() {
        _on = r.enabled;
        _minute = r.hour * 60 + r.minute;
        if (r.days.isNotEmpty) _days = r.days.toSet();
        _error = null;
      });
    } on RouterException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _save() async {
    if (_on && _days.isEmpty) {
      snack(context, tr('اختار يوم واحد على الأقل'), error: true);
      return;
    }
    final s = AppScope.read(context);
    setState(() => _saving = true);
    try {
      await s.guarded(() => s.router.saveRestartSchedule(
          RestartSchedule(enabled: _on, hour: _minute ~/ 60, minute: _minute % 60, days: _days.toList())));
      s.addEvent('info', _on ? trf('ريستارت تلقائي {0} الساعة {1}', [fmtDays(_days.toList()), fmtMinutes(_minute)]) : tr('اتقفل الريستارت التلقائي'));
      if (mounted) snack(context, tr('اتحفظ في الراوتر'));
    } on RouterException catch (e) {
      if (mounted) snack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SubPage(
      title: tr('ريستارت تلقائي'),
      body: ListView(padding: EdgeInsets.only(bottom: 30), children: [
        PageHeading(tr('ريستارت'), tr('الراوتر نفسه يعمل ريستارت في الميعاد ده، حتى والتطبيق مقفول. بيحل مشاكل البطء والتهنيج.'), highlight: tr('تلقائي')),
        if (_error != null) ErrorBox(_error!, onRetry: _load),
        AppCard(
          child: Row(children: [
            IconTile(Icons.restart_alt_rounded, color: p.primary),
            SizedBox(width: 12),
            Expanded(child: Text(tr('تشغيل'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
            Switch(value: _on, onChanged: (v) => setState(() => _on = v)),
          ]),
        ),
        if (_on) ...[
          AppCard(
            onTap: () async {
              final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: _minute ~/ 60, minute: _minute % 60));
              if (t != null) setState(() => _minute = t.hour * 60 + t.minute);
            },
            child: Row(children: [
              IconTile(Icons.schedule_rounded, color: p.primary),
              SizedBox(width: 12),
              Expanded(child: Text(tr('الساعة'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
              Text(fmtMinutes(_minute), style: TextStyle(fontWeight: FontWeight.w800, color: p.primary, fontSize: 18)),
            ]),
          ),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('الأيام'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
              SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final d in [6, 7, 1, 2, 3, 4, 5])
                  FilterChip(
                    selected: _days.contains(d),
                    showCheckmark: false,
                    label: Text(kDayNames[d]!),
                    onSelected: (v) => setState(() => v ? _days.add(d) : _days.remove(d)),
                  ),
              ]),
            ]),
          ),
        ],
        Padding(
          padding: EdgeInsets.all(16),
          child: PrimaryButton(label: tr('حفظ في الراوتر'), icon: Icons.save_rounded, busy: _saving, onPressed: _error == null ? _save : null),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 20),
          child: Text(tr('اختار وقت محدش بيستخدم فيه النت، زي 4 الفجر. الريستارت بياخد حوالي دقيقتين.'),
              style: TextStyle(color: p.muted, fontSize: 12, height: 1.6)),
        ),
      ]),
    );
  }
}

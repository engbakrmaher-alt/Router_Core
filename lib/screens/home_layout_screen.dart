import 'package:flutter/material.dart';

import '../l10n.dart';
import '../prefs.dart';
import '../ui.dart';

String homeSectionName(String id) => switch (id) {
      'health' => L('حالة الشبكة', 'Network health'),
      'internet' => L('حالة النت', 'Internet status'),
      'speed' => L('السرعة دلوقتي', 'Live speed'),
      'stats' => L('الأرقام السريعة', 'Quick stats'),
      'plan' => L('الباقة والتجديد', 'Data plan'),
      'system' => L('حالة الراوتر (المعالج والذاكرة)', 'Router health (CPU, memory)'),
      'manage' => L('زرار إدارة الشبكة', 'Manage button'),
      'tools' => L('الأدوات', 'Tools'),
      _ => id,
    };

/// Reorder (drag) and show/hide the home page sections.
class HomeLayoutScreen extends StatefulWidget {
  const HomeLayoutScreen({super.key});

  @override
  State<HomeLayoutScreen> createState() => _HomeLayoutScreenState();
}

class _HomeLayoutScreenState extends State<HomeLayoutScreen> {
  late List<String> _order = Prefs.homeOrder;
  late Set<String> _hidden = Prefs.homeHidden;

  Future<void> _save() => Prefs.saveHome(_order, _hidden);

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SubPage(
      title: L('تخصيص الرئيسية', 'Customize home'),
      actions: [
        TextButton(
          onPressed: () async {
            setState(() {
              _order = [...Prefs.homeSections];
              _hidden = {};
            });
            await _save();
          },
          child: Text(L('الافتراضي', 'Reset'), style: TextStyle(color: p.onHeader)),
        ),
      ],
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
          child: Text(L('اسحب من ⠿ عشان ترتب، والمفتاح يظهر أو يخفي القسم.', 'Drag ⠿ to reorder; the switch shows or hides a section.'),
              style: TextStyle(color: p.muted, fontSize: 12.5)),
        ),
        Expanded(
          child: ReorderableListView(
            padding: const EdgeInsets.only(bottom: 30),
            buildDefaultDragHandles: false,
            onReorder: (a, b) {
              setState(() {
                if (b > a) b--;
                _order.insert(b, _order.removeAt(a));
              });
              _save();
            },
            children: [
              for (var i = 0; i < _order.length; i++)
                AppCard(
                  key: ValueKey(_order[i]),
                  padding: const EdgeInsets.fromLTRB(6, 4, 10, 4),
                  child: Row(children: [
                    ReorderableDragStartListener(
                      index: i,
                      child: Padding(padding: const EdgeInsets.all(10), child: Icon(Icons.drag_indicator_rounded, color: p.muted)),
                    ),
                    Expanded(
                      child: Text(homeSectionName(_order[i]),
                          style: TextStyle(fontWeight: FontWeight.w700, color: _hidden.contains(_order[i]) ? p.muted : p.text)),
                    ),
                    if (_order[i] == 'system' && !Prefs.pro.value)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: Pill(L('الوضع الاحترافي', 'Pro mode'), p.muted),
                      ),
                    Switch(
                      value: !_hidden.contains(_order[i]),
                      onChanged: (v) {
                        setState(() => v ? _hidden.remove(_order[i]) : _hidden.add(_order[i]));
                        _save();
                      },
                    ),
                  ]),
                ),
            ],
          ),
        ),
      ]),
    );
  }
}

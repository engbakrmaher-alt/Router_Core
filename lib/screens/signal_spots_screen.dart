import 'package:flutter/material.dart';

import '../l10n.dart';
import '../records.dart';
import '../services/insights.dart';
import '../state.dart';
import '../ui.dart';
import 'common.dart';

/// Walk-around survey: save the 4G signal (and this phone's Wi-Fi signal)
/// at named spots, in one or two rounds, then compare spots side by side.
class SignalSpotsScreen extends StatefulWidget {
  const SignalSpotsScreen({super.key});
  @override
  State<SignalSpotsScreen> createState() => _SignalSpotsScreenState();
}

class _SignalSpotsScreenState extends State<SignalSpotsScreen> {
  bool _busy = false;
  int _round = 1;
  String? _a, _b;

  Records _rec(AppState s) => Records(s.storage, 'signalSpots', max: 200);

  Future<void> _measure(AppState s) async {
    final ctl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(L('اسم المكان', 'Spot name')),
        content: TextField(controller: ctl, autofocus: true, decoration: InputDecoration(hintText: L('مثلاً: جنب الشباك، الصالة، الدور التاني', 'e.g. by the window, living room, 2nd floor'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(L('إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, ctl.text.trim()), child: Text(L('قيس', 'Measure'))),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    setState(() => _busy = true);
    final rsrp = <double>[], sinr = <double>[], rsrq = <double>[], wifi = <double>[];
    String band = '', type = '';
    final mine = s.devices.where(s.isMine).map((d) => d.mac).toSet();
    for (var i = 0; i < 5; i++) {
      try {
        final g = await s.router.signal();
        if (g.rsrp != null) rsrp.add(g.rsrp!.toDouble());
        if (g.sinr != null) sinr.add(g.sinr!.toDouble());
        if (g.rsrq != null) rsrq.add(g.rsrq!.toDouble());
        band = g.band;
        type = g.networkType;
      } catch (_) {}
      try {
        for (final st in await s.router.stations()) {
          if (mine.contains(st.mac) && st.rssi != null) wifi.add(st.rssi!.toDouble());
        }
      } catch (_) {}
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    await _rec(s).add({
      'name': name,
      'round': _round,
      'rsrp': rsrp.isEmpty ? null : summarize(rsrp).median,
      'sinr': sinr.isEmpty ? null : summarize(sinr).median,
      'rsrq': rsrq.isEmpty ? null : summarize(rsrq).median,
      'wifi': wifi.isEmpty ? null : summarize(wifi).median,
      'n': rsrp.length,
      'band': band,
      'type': type,
    });
    if (mounted) setState(() => _busy = false);
  }

  static String _quality(int n) => n >= 5
      ? L('قياس ثابت', 'Steady reading')
      : n >= 3
          ? L('قياس مقبول', 'OK reading')
          : L('قياس ضعيف (عينات قليلة)', 'Weak reading (few samples)');

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final all = _rec(s).all;
    final byId = {for (final x in all) '${x['id']}': x};
    final a = byId[_a], b = byId[_b];

    String v(Object? x, String unit) => x == null ? '-' : '${(x as num).toStringAsFixed(0)} $unit';

    Widget spot(Map<String, dynamic> x) {
      final sel = _a == x['id'] || _b == x['id'];
      return AppCard(
        borderColor: sel ? p.accent : null,
        onTap: () => setState(() {
          final id = '${x['id']}';
          if (_a == id) {
            _a = null;
          } else if (_b == id) {
            _b = null;
          } else if (_a == null) {
            _a = id;
          } else {
            _b = id;
          }
        }),
        child: Row(children: [
          IconTile(Icons.place_rounded, color: sel ? p.accent : p.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${x['name']}  •  ${L('جولة', 'round')} ${x['round']}', style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
              Text('RSRP ${v(x['rsrp'], 'dBm')} • SINR ${v(x['sinr'], 'dB')}${x['wifi'] != null ? ' • Wi-Fi ${v(x['wifi'], 'dBm')}' : ''}',
                  textDirection: TextDirection.ltr, style: TextStyle(color: p.muted, fontSize: 12.5)),
              Text(_quality((x['n'] as num?)?.toInt() ?? 0), style: TextStyle(color: p.muted, fontSize: 11.5)),
            ]),
          ),
          IconButton(
            tooltip: L('امسح', 'Delete'),
            onPressed: () async {
              await _rec(s).remove('${x['id']}');
              setState(() {});
            },
            icon: Icon(Icons.delete_outline, color: p.muted),
          ),
        ]),
      );
    }

    Widget cmp(String label, String k, {bool higherBetter = true}) {
      final x = a?[k] as num?, y = b?[k] as num?;
      final win = x == null || y == null ? 0 : ((higherBetter ? x > y : x < y) ? 1 : (x == y ? 0 : 2));
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(label, style: TextStyle(color: p.muted))),
          Expanded(child: Text(x?.toStringAsFixed(0) ?? '-', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, color: win == 1 ? p.primary : p.text))),
          Expanded(child: Text(y?.toStringAsFixed(0) ?? '-', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, color: win == 2 ? p.primary : p.text))),
        ]),
      );
    }

    return SubPage(
      title: L('أحسن مكان للراوتر', 'Best spot for the router'),
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        PageHeading(L('قياس', 'Placement'), L('حط الراوتر في مكان، استنى دقيقة، وقيس. كرر في أماكن تانية وقارن.', 'Put the router somewhere, wait a minute, measure. Repeat elsewhere and compare.'),
            highlight: L('الأماكن', 'survey')),
        AppCard(
          child: Column(children: [
            Row(children: [
              Expanded(child: Text(L('الجولة', 'Round'), style: TextStyle(color: p.text))),
              SegmentedButton<int>(
                segments: const [ButtonSegment(value: 1, label: Text('1')), ButtonSegment(value: 2, label: Text('2'))],
                selected: {_round},
                onSelectionChanged: (x) => setState(() => _round = x.first),
              ),
            ]),
            const SizedBox(height: 8),
            PrimaryButton(label: _busy ? L('بنقيس 10 ثواني...', 'Measuring for 10 seconds...') : L('قيس المكان ده', 'Measure this spot'), busy: _busy, icon: Icons.add_location_alt_rounded, onPressed: _busy ? null : () => _measure(s)),
            const SizedBox(height: 6),
            Text(L('RSRP أعلى (أقرب للصفر) أحسن، وSINR أعلى أحسن. الجولة التانية تفيد لو عايز تقارن بالنهار وبالليل.',
                    'Higher RSRP (closer to zero) is better, and higher SINR is better. A second round helps compare day and night.'),
                style: TextStyle(color: p.muted, fontSize: 12)),
          ]),
        ),
        if (a != null && b != null) ...[
          SectionTitle(L('مقارنة', 'Comparison')),
          AppCard(
            child: Column(children: [
              Row(children: [
                const Expanded(child: SizedBox()),
                Expanded(child: Text('${a['name']}', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
                Expanded(child: Text('${b['name']}', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
              ]),
              cmp('RSRP', 'rsrp'),
              cmp('SINR', 'sinr'),
              cmp('RSRQ', 'rsrq'),
              cmp('Wi-Fi', 'wifi'),
            ]),
          ),
        ] else if (all.length >= 2)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            child: Text(L('اختار مكانين عشان تقارنهم.', 'Pick two spots to compare.'), style: TextStyle(color: p.muted)),
          ),
        for (final x in all) spot(x),
      ]),
    );
  }
}

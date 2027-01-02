import 'package:flutter/material.dart';

import '../l10n.dart';
import '../ui.dart';
import 'common.dart';
import 'destinations.dart';
import 'devices_screen.dart';

/// Search across devices, pages, family profiles and the activity log.
class SearchButton extends StatelessWidget {
  const SearchButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: L('بحث', 'Search'),
        icon: const Icon(Icons.search_rounded),
        onPressed: () {
          final s = AppScope.read(context);
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => AppScope(state: s, child: const SearchScreen())));
        },
      );
}

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  String _q = '';
  final _ctl = TextEditingController();

  List<String> _history(dynamic s) => [for (final e in (s.storage.readObject('ui')['searchHist'] as List? ?? const [])) '$e'];
  List<Destination> _recent(dynamic s) {
    final ids = [for (final e in (s.storage.readObject('ui')['recent'] as List? ?? const [])) '$e'];
    final all = allDestinations(s);
    return [for (final id in ids) ...all.where((d) => d.id == id)];
  }

  void _remember(dynamic s, String q) {
    q = q.trim();
    if (q.length < 2) return;
    final h = _history(s)..remove(q);
    h.insert(0, q);
    s.storage.writeObject('ui', {...s.storage.readObject('ui'), 'searchHist': h.take(10).toList()});
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final q = _q.trim().toLowerCase();
    bool hit(String v) => v.toLowerCase().contains(q);

    final pages = q.isEmpty ? <Destination>[] : [for (final d in allDestinations(s)) if (hit(d.title) || d.keywords.any(hit)) d];
    final macs = <String>{...s.devices.map((d) => d.mac), ...s.blocked};
    final devices = q.isEmpty
        ? <String>[]
        : [
            for (final m in macs)
              if (hit(s.nameOf(m)) || hit(m) || s.devices.any((d) => d.mac == m && (hit(d.ip) || hit(d.hostname)))) m
          ];
    final profiles = q.isEmpty ? [] : [for (final pr in s.profiles) if (hit(pr.name)) pr];
    final events = q.isEmpty ? [] : [for (final e in s.events) if (hit(e.text)) e].take(10).toList();
    final empty = q.isNotEmpty && pages.isEmpty && devices.isEmpty && profiles.isEmpty && events.isEmpty;

    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: TextField(
          controller: _ctl,
          autofocus: true,
          onChanged: (v) => setState(() => _q = v),
          onSubmitted: (v) => _remember(AppScope.read(context), v),
          style: TextStyle(color: p.onHeader),
          cursorColor: p.onHeader,
          decoration: InputDecoration(
            hintText: L('دوّر على جهاز، صفحة، إعداد...', 'Search devices, pages, settings...'),
            hintStyle: TextStyle(color: p.onHeader.withValues(alpha: 0.6)),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
          ),
        ),
      ),
      body: ListView(padding: const EdgeInsets.only(top: 8, bottom: 30), children: [
        if (q.isEmpty && _history(s).isNotEmpty) ...[
          SectionTitle(L('بحثت قبل كده', 'Recent searches'),
              trailing: TextButton(onPressed: () async {
                await s.storage.writeObject('ui', {...s.storage.readObject('ui'), 'searchHist': []});
                setState(() {});
              }, child: Text(L('امسح', 'Clear')))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(spacing: 6, children: [for (final h in _history(s)) ActionChip(label: Text(h), onPressed: () => setState(() {
                  _q = h;
                  _ctl.text = h;
                }))]),
          ),
        ],
        if (q.isEmpty && _recent(s).isNotEmpty) ...[
          SectionTitle(L('فتحتها مؤخراً', 'Recently opened')),
          for (final d in _recent(s))
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              onTap: () => d.open(context),
              child: Row(children: [IconTile(d.icon, size: 38), const SizedBox(width: 12), Expanded(child: Text(d.title, style: TextStyle(color: p.text, fontWeight: FontWeight.w700)))]),
            ),
        ],
        if (q.isEmpty)
          Padding(
            padding: const EdgeInsets.all(40),
            child: Column(children: [
              Icon(Icons.manage_search_rounded, size: 60, color: p.muted.withValues(alpha: 0.5)),
              const SizedBox(height: 10),
              Text(L('اكتب اسم جهاز أو IP أو صفحة زي "واي فاي"', 'Type a device name, IP or a page like "Wi-Fi"'),
                  textAlign: TextAlign.center, style: TextStyle(color: p.muted)),
            ]),
          ),
        if (empty) Padding(padding: const EdgeInsets.all(40), child: Center(child: Text(L('مفيش نتايج', 'No results'), style: TextStyle(color: p.muted)))),
        if (pages.isNotEmpty) SectionTitle(L('الصفحات والإعدادات', 'Pages & settings')),
        for (final d in pages)
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            onTap: () {
              _remember(s, _q);
              d.open(context);
            },
            child: Row(children: [
              IconTile(d.icon, size: 38),
              const SizedBox(width: 12),
              Expanded(child: Text(d.title, style: TextStyle(fontWeight: FontWeight.w700, color: p.text))),
              ForwardChevron(color: p.muted),
            ]),
          ),
        if (devices.isNotEmpty) SectionTitle(L('الأجهزة', 'Devices')),
        for (final m in devices) DeviceTile(mac: m, device: s.devices.where((d) => d.mac == m).firstOrNull),
        if (profiles.isNotEmpty) SectionTitle(L('ملفات العيلة', 'Family profiles')),
        for (final pr in profiles)
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(children: [
              Icon(Icons.family_restroom_rounded, color: p.primary),
              const SizedBox(width: 12),
              Expanded(child: Text(pr.name, style: TextStyle(fontWeight: FontWeight.w700, color: p.text))),
              Text(L('${pr.macs.length} جهاز', '${pr.macs.length} devices'), style: TextStyle(color: p.muted)),
            ]),
          ),
        if (events.isNotEmpty) SectionTitle(L('النشاط', 'Activity')),
        for (final e in events)
          ListTile(
            leading: Icon(Icons.history_rounded, color: p.muted),
            title: Text(e.text, style: TextStyle(color: p.text, fontSize: 14)),
            subtitle: Text(fmtAgo(e.at), style: TextStyle(color: p.muted, fontSize: 12)),
          ),
      ]),
    );
  }
}

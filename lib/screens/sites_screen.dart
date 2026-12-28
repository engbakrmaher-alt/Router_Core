import 'package:flutter/material.dart';

import '../router/router_adapter.dart';
import '../ui.dart';
import 'common.dart';

/// Block websites for the whole network, using the router's URL filter.
class SitesScreen extends StatefulWidget {
  const SitesScreen({super.key});

  @override
  State<SitesScreen> createState() => _SitesScreenState();
}

class _SitesScreenState extends State<SitesScreen> {
  List<UrlRule>? _rules;
  String? _error;
  bool _saving = false;

  static const _presets = {
    'فيسبوك': ['facebook.com', 'm.facebook.com', 'fbcdn.net'],
    'تيك توك': ['tiktok.com', 'tiktokv.com', 'tiktokcdn.com'],
    'إنستجرام': ['instagram.com', 'cdninstagram.com'],
    'يوتيوب': ['youtube.com', 'googlevideo.com', 'ytimg.com'],
    'ببجي': ['pubgmobile.com', 'igamecj.com'],
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_rules == null && _error == null) _load();
  }

  Future<void> _load() async {
    final s = AppScope.read(context);
    try {
      final r = await s.guarded(s.router.urlRules);
      if (mounted) setState(() => _rules = r);
    } on RouterException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  /// Sites are grouped by address; each is saved for IPv4 and IPv6.
  Map<String, List<UrlRule>> get _bySite {
    final m = <String, List<UrlRule>>{};
    for (final r in _rules ?? const <UrlRule>[]) {
      m.putIfAbsent(_norm(r.url), () => []).add(r);
    }
    return m;
  }

  static String _norm(String u) => u.toLowerCase().replaceFirst(RegExp(r'^https?://'), '').replaceFirst(RegExp(r'^www\.'), '').split('/').first;

  Future<void> _save(List<UrlRule> next, String okMsg) async {
    final s = AppScope.read(context);
    setState(() => _saving = true);
    try {
      await s.guarded(() => s.router.saveUrlRules(next));
      setState(() => _rules = next);
      s.addEvent('info', okMsg);
      if (mounted) snack(context, okMsg);
    } on RouterException catch (e) {
      if (mounted) snack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _add(List<String> sites, String label) async {
    final cur = [...?_rules];
    final have = cur.map((r) => '${_norm(r.url)}|${r.ipVersion}').toSet();
    for (final raw in sites) {
      final site = _norm(raw);
      if (site.isEmpty || !site.contains('.')) continue;
      for (final v in const ['IPV4', 'IPV6']) {
        if (have.add('$site|$v')) cur.add(UrlRule(url: site, ipVersion: v, remark: 'RC'));
      }
    }
    await _save(cur, 'اتحجب: $label');
  }

  Future<void> _remove(String site) async {
    final ok = await confirmDialog(context, 'فك الحجب؟', 'الموقع $site هيرجع يفتح لكل الأجهزة.');
    if (ok != true) return;
    await _save([for (final r in _rules!) if (_norm(r.url) != site) r], 'اتفك الحجب عن $site');
  }

  Future<void> _addDialog() async {
    final c = TextEditingController();
    final r = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('احجب موقع'),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: TextInputType.url,
          textDirection: TextDirection.ltr,
          decoration: const InputDecoration(labelText: 'عنوان الموقع', hintText: 'example.com'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('احجب')),
        ],
      ),
    );
    if (r != null && r.trim().isNotEmpty) await _add([r.trim()], _norm(r.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final sites = _bySite;
    final used = _rules?.length ?? 0;
    return SubPage(
      title: 'حجب المواقع',
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        PageHeading('حجب', 'المواقع دي مش هتفتح على أي جهاز في الشبكة. الحجب من الراوتر نفسه.', highlight: 'المواقع'),
        if (_error != null) ErrorBox(_error!, onRetry: _load),
        if (_rules == null && _error == null) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
        if (_rules != null) ...[
          const SectionTitle('حجب سريع'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final e in _presets.entries)
                ActionChip(
                  avatar: Icon(Icons.block_rounded, size: 17, color: p.danger),
                  label: Text(e.key),
                  onPressed: _saving ? null : () => _add(e.value, e.key),
                ),
            ]),
          ),
          SectionTitle('المحجوب دلوقتي (${sites.length})',
              trailing: Text('$used / 32 قاعدة', style: TextStyle(color: used > 28 ? p.danger : p.muted, fontSize: 12))),
          if (sites.isEmpty) AppCard(child: Text('مفيش مواقع محجوبة', style: TextStyle(color: p.muted))),
          for (final e in sites.entries)
            AppCard(
              padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
              child: Row(children: [
                IconTile(Icons.public_off_rounded, color: p.danger, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(e.key, textDirection: TextDirection.ltr, style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                    Text(e.value.map((r) => r.ipVersion == 'IPV6' ? 'IPv6' : 'IPv4').toSet().join(' + '),
                        style: TextStyle(color: p.muted, fontSize: 12)),
                  ]),
                ),
                IconButton(
                  tooltip: 'فك الحجب',
                  onPressed: _saving ? null : () => _remove(e.key),
                  icon: Icon(Icons.delete_outline_rounded, color: p.danger),
                ),
              ]),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: PrimaryButton(label: 'احجب موقع', icon: Icons.add_rounded, busy: _saving, onPressed: _addDialog),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              'الحجب بيشتغل على كل الأجهزة. بعض التطبيقات بتستخدم عناوين كتير، فممكن تحتاج تحجب أكتر من عنوان. '
              'الحجب بيأثر على الشبكة كلها، فلو الراوتر مشترك اتفق مع الباقيين الأول.',
              style: TextStyle(color: p.muted, fontSize: 12, height: 1.6),
            ),
          ),
        ],
      ]),
    );
  }
}

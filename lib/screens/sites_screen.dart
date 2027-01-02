import 'package:flutter/material.dart';

import '../router/router_adapter.dart';
import '../ui.dart';
import 'common.dart';
import '../l10n.dart';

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

  static Map<String, List<String>> get _presets => {
        L('المراهنات', 'Betting'): ['1xbet.com', 'bet365.com', 'melbet.com', 'linebet.com', 'betway.com'],
        L('سناب شات', 'Snapchat'): ['snapchat.com', 'sc-cdn.net', 'snapkit.co'],
        L('نتفليكس', 'Netflix'): ['netflix.com', 'nflxvideo.net', 'nflximg.net'],
        L('روبلوكس', 'Roblox'): ['roblox.com', 'rbxcdn.com'],
    tr('فيسبوك'): ['facebook.com', 'm.facebook.com', 'fbcdn.net'],
    tr('تيك توك'): ['tiktok.com', 'tiktokv.com', 'tiktokcdn.com'],
    tr('إنستجرام'): ['instagram.com', 'cdninstagram.com'],
    tr('يوتيوب'): ['youtube.com', 'googlevideo.com', 'ytimg.com'],
    tr('ببجي'): ['pubgmobile.com', 'igamecj.com'],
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
      for (final v in ['IPV4', 'IPV6']) {
        if (have.add('$site|$v')) cur.add(UrlRule(url: site, ipVersion: v, remark: 'RC'));
      }
    }
    await _save(cur, trf('اتحجب: {0}', [label]));
  }

  Future<void> _remove(String site) async {
    final ok = await confirmDialog(context, tr('فك الحجب؟'), trf('الموقع {0} هيرجع يفتح لكل الأجهزة.', [site]));
    if (ok != true) return;
    await _save([for (final r in _rules!) if (_norm(r.url) != site) r], trf('اتفك الحجب عن {0}', [site]));
  }

  Future<void> _addDialog() async {
    final c = TextEditingController();
    final r = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(tr('احجب موقع')),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: TextInputType.url,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(labelText: tr('عنوان الموقع'), hintText: 'example.com'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(d, c.text), child: Text(tr('احجب'))),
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
      title: tr('حجب المواقع'),
      body: ListView(padding: EdgeInsets.only(bottom: 30), children: [
        PageHeading(tr('حجب'), tr('المواقع دي مش هتفتح على أي جهاز في الشبكة. الحجب من الراوتر نفسه.'), highlight: tr('المواقع')),
        if (_error != null) ErrorBox(_error!, onRetry: _load),
        if (_rules == null && _error == null) Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
        if (_rules != null) ...[
          SectionTitle(tr('حجب سريع')),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final e in _presets.entries)
                ActionChip(
                  avatar: Icon(Icons.block_rounded, size: 17, color: p.danger),
                  label: Text(e.key),
                  onPressed: _saving ? null : () => _add(e.value, e.key),
                ),
            ]),
          ),
          if ((_rules?.length ?? 0) != (_rules ?? []).map((r) => '${_norm(r.url)}|${r.ipVersion}').toSet().length)
            AppCard(
              color: p.warning.withValues(alpha: 0.08),
              child: Row(children: [
                Icon(Icons.content_copy_rounded, color: p.warning),
                const SizedBox(width: 10),
                Expanded(child: Text(L('في قواعد مكررة بتاخد أماكن من الـ 32.', 'Some rules are duplicated and use up the 32 slots.'), style: TextStyle(color: p.text))),
                TextButton(
                  onPressed: _saving
                      ? null
                      : () {
                          final seen = <String>{};
                          _save([for (final r in _rules!) if (seen.add('${_norm(r.url)}|${r.ipVersion}')) r], L('اتشالت القواعد المكررة', 'Duplicates removed'));
                        },
                  child: Text(L('شيل المكرر', 'Remove duplicates')),
                ),
              ]),
            ),
          SectionTitle(trf('المحجوب دلوقتي ({0})', [sites.length]),
              trailing: Text(trf('{0} / 32 قاعدة', [used]), style: TextStyle(color: used > 28 ? p.danger : p.muted, fontSize: 12))),
          if (sites.isEmpty) AppCard(child: Text(tr('مفيش مواقع محجوبة'), style: TextStyle(color: p.muted))),
          for (final e in sites.entries)
            AppCard(
              padding: EdgeInsets.fromLTRB(14, 8, 6, 8),
              child: Row(children: [
                IconTile(Icons.public_off_rounded, color: p.danger, size: 40),
                SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(e.key, textDirection: TextDirection.ltr, style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                    Text(e.value.map((r) => r.ipVersion == 'IPV6' ? 'IPv6' : 'IPv4').toSet().join(' + '),
                        style: TextStyle(color: p.muted, fontSize: 12)),
                  ]),
                ),
                IconButton(
                  tooltip: tr('فك الحجب'),
                  onPressed: _saving ? null : () => _remove(e.key),
                  icon: Icon(Icons.delete_outline_rounded, color: p.danger),
                ),
              ]),
            ),
          Padding(
            padding: EdgeInsets.all(16),
            child: PrimaryButton(label: tr('احجب موقع'), icon: Icons.add_rounded, busy: _saving, onPressed: _addDialog),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              tr('الحجب بيشتغل على كل الأجهزة. بعض التطبيقات بتستخدم عناوين كتير، فممكن تحتاج تحجب أكتر من عنوان. الحجب بيأثر على الشبكة كلها، فلو الراوتر مشترك اتفق مع الباقيين الأول.'),
              style: TextStyle(color: p.muted, fontSize: 12, height: 1.6),
            ),
          ),
        ],
      ]),
    );
  }
}

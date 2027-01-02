import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../extras.dart';
import '../l10n.dart';
import '../services/insights.dart';
import '../state.dart';
import '../ui.dart';
import 'common.dart';

/// Tags, notes, IP history, random-MAC notice, merge/split and smart
/// device details, shown inside a device's sheet.
class DeviceExtrasSection extends StatefulWidget {
  final String mac;
  const DeviceExtrasSection({super.key, required this.mac});
  @override
  State<DeviceExtrasSection> createState() => _DeviceExtrasSectionState();
}

class _DeviceExtrasSectionState extends State<DeviceExtrasSection> {
  late final TextEditingController _note;
  bool _smartOpen = false;

  @override
  void initState() {
    super.initState();
    _note = TextEditingController(text: Extras.note(AppScope.read(context), widget.mac));
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _addTag(AppState s) async {
    final ctl = TextEditingController();
    String? tag;
    int days = 0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(L('وسم', 'Tag')),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final t in Extras.kTagPresets) ChoiceChip(label: Text(Extras.tagName(t)), selected: tag == t, onSelected: (_) => set(() => tag = t)),
            ]),
            TextField(controller: ctl, decoration: InputDecoration(labelText: L('أو اكتب وسم', 'Or type a tag')), onChanged: (_) => set(() => tag = null)),
            const SizedBox(height: 8),
            DropdownButton<int>(
              value: days,
              items: [
                DropdownMenuItem(value: 0, child: Text(L('دايم', 'Permanent'))),
                DropdownMenuItem(value: 1, child: Text(L('ينتهي بعد يوم', 'Ends after a day'))),
                DropdownMenuItem(value: 7, child: Text(L('ينتهي بعد أسبوع', 'Ends after a week'))),
                DropdownMenuItem(value: 30, child: Text(L('ينتهي بعد شهر', 'Ends after a month'))),
              ],
              onChanged: (v) => set(() => days = v ?? 0),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L('إلغاء', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(L('إضافة', 'Add'))),
          ],
        ),
      ),
    );
    final t = tag ?? ctl.text.trim();
    if (ok != true || t.isEmpty) return;
    await Extras.addTag(s, widget.mac, t, until: days == 0 ? null : DateTime.now().add(Duration(days: days)));
    setState(() {});
  }

  Future<void> _merge(AppState s) async {
    final others = <String>{...s.known, ...s.devices.map((d) => d.mac)}..remove(widget.mac);
    final pick = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(L('ادمج سجل جهاز تاني هنا', 'Merge another record into this one')),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(L('مفيد لما موبايل يغيّر عنوان MAC (خصوصية) ويظهر كجهاز جديد. اتأكد إنه نفس الجهاز الأول.', 'Useful when a phone changes its MAC (privacy) and shows as new. Make sure it is the same device first.'),
                style: const TextStyle(fontSize: 12.5)),
          ),
          for (final m in others)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, m),
              child: Text('${s.nameOf(m)}  •  ${shownMac(m)}${isRandomMac(m) ? ' • ${L('عشوائي', 'random')}' : ''}'),
            ),
        ],
      ),
    );
    if (pick == null || !mounted) return;
    final ok = await confirmDialog(context, L('تدمج السجلين؟', 'Merge the records?'),
        L('"${s.nameOf(pick)}" هيتحسب من ضمن "${s.nameOf(widget.mac)}". القياسات الأصلية مش بتتمسح، وتقدر تفصلهم تاني.', '"${s.nameOf(pick)}" will count as "${s.nameOf(widget.mac)}". Original measurements are kept and you can split them again.'));
    if (ok != true) return;
    await Extras.merge(s, widget.mac, pick);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final mac = widget.mac;
    final tags = Extras.tagsOf(s, mac);
    final ips = Extras.ipHistory(s, mac);
    final merged = Extras.mergedInto(s, mac);
    final primary = Extras.primaryOf(s, mac);
    final d = s.devices.where((x) => x.mac == mac).firstOrNull;
    final mine = d != null && s.isMine(d);
    final smart = Extras.smart(s, mac);

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (mine)
        _notice(p, Icons.admin_panel_settings_rounded, p.primary,
            L('ده الجهاز اللي بيدير الشبكة دلوقتي. التطبيق هيحذرك قبل ما تقطع عنه.', 'This device is managing the network now. The app warns before blocking it.')),
      if (isRandomMac(mac))
        _notice(p, Icons.shuffle_rounded, p.warning,
            L('عنوان MAC عشوائي: الجهاز بيغيّره للخصوصية، فممكن يظهر كجهاز جديد على كل شبكة أو كل فترة. الاسم والصانع مش مضمونين.', 'Random MAC: the device changes it for privacy, so it may look new on each network or over time. Name and maker may be unknown.')),
      if (primary != mac)
        _notice(p, Icons.merge_rounded, p.muted, L('السجل ده مدموج في "${s.nameOf(primary)}".', 'This record is merged into "${s.nameOf(primary)}".')),
      Text(L('الوسوم', 'Tags'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
      const SizedBox(height: 6),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final t in tags)
          InputChip(
            label: Text('${Extras.tagName('${t['t']}')}${t['until'] != null ? ' ⏳' : ''}'),
            onDeleted: () async {
              await Extras.removeTag(s, mac, '${t['t']}');
              setState(() {});
            },
          ),
        ActionChip(avatar: const Icon(Icons.add_rounded, size: 16), label: Text(L('وسم', 'Tag')), onPressed: () => _addTag(s)),
      ]),
      const SizedBox(height: 12),
      TextField(
        controller: _note,
        maxLines: 2,
        decoration: InputDecoration(
          labelText: L('ملاحظة (صاحبه، وظيفته...) اختياري', 'Note (owner, purpose...) optional'),
          suffixIcon: IconButton(
            icon: const Icon(Icons.save_outlined),
            onPressed: () async {
              await Extras.setNote(s, mac, _note.text);
              if (context.mounted) snack(context, L('اتحفظت', 'Saved'));
            },
          ),
        ),
      ),
      if (ips.length > 1) ...[
        const SizedBox(height: 12),
        Text(L('العناوين اللي أخدها', 'Addresses it had'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
        for (final x in ips.reversed.take(6))
          Text('${shownIp('${x['ip']}')}  •  ${fmtAgo(DateTime.fromMillisecondsSinceEpoch((x['at'] as num).toInt()))}', style: TextStyle(color: p.muted, fontSize: 12.5)),
      ],
      const SizedBox(height: 8),
      Row(children: [
        TextButton.icon(onPressed: () => _merge(s), icon: const Icon(Icons.merge_type_rounded, size: 18), label: Text(L('ادمج سجل', 'Merge a record'))),
        if (merged.isNotEmpty)
          PopupMenuButton<String>(
            tooltip: L('افصل', 'Split'),
            onSelected: (m) async {
              await Extras.split(s, m);
              setState(() {});
            },
            itemBuilder: (_) => [for (final m in merged) PopupMenuItem(value: m, child: Text(L('افصل ${s.nameOf(m)}', 'Split ${s.nameOf(m)}')))],
            child: Padding(padding: const EdgeInsets.all(8), child: Text(L('افصل (${merged.length})', 'Split (${merged.length})'), style: TextStyle(color: p.primary))),
          ),
      ]),
      InkWell(
        onTap: () => setState(() => _smartOpen = !_smartOpen),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            Icon(Icons.lightbulb_outline_rounded, color: p.primary, size: 20),
            const SizedBox(width: 8),
            Expanded(child: Text(L('بيانات جهاز ذكي / مهم', 'Smart or important device details'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
            Icon(_smartOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: p.muted),
          ]),
        ),
      ),
      if (_smartOpen) _SmartForm(mac: mac, data: smart, onSaved: () => setState(() {})),
    ]);
  }

  Widget _notice(Palette p, IconData i, Color c, String t) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: c.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(i, color: c, size: 18),
          const SizedBox(width: 8),
          Expanded(child: Text(t, style: TextStyle(color: p.text, fontSize: 12.5, height: 1.45))),
        ]),
      );
}

class _SmartForm extends StatefulWidget {
  final String mac;
  final Map<String, dynamic> data;
  final VoidCallback onSaved;
  const _SmartForm({required this.mac, required this.data, required this.onSaved});
  @override
  State<_SmartForm> createState() => _SmartFormState();
}

class _SmartFormState extends State<_SmartForm> {
  late final Map<String, TextEditingController> c = {
    for (final k in ['fw', 'power', 'conn', 'support']) k: TextEditingController(text: '${widget.data[k] ?? ''}'),
  };
  late bool important = widget.data['important'] == true;
  late int offline = (widget.data['offlineMin'] as num?)?.toInt() ?? 30;
  late int? mFrom = (widget.data['maintFrom'] as num?)?.toInt();
  late int? mTo = (widget.data['maintTo'] as num?)?.toInt();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final labels = {
      'fw': L('نسخة السوفتوير', 'Firmware version'),
      'power': L('مصدر الكهربا (فيشة، بطارية...)', 'Power (plug, battery...)'),
      'conn': L('طريقة الاتصال (واي فاي 2.4، كابل، Zigbee...)', 'Connection (2.4 GHz Wi-Fi, cable, Zigbee...)'),
      'support': L('جهة الدعم (رقم أو موقع)', 'Support contact (number or site)'),
    };
    return Column(children: [
      for (final k in c.keys) TextField(controller: c[k], decoration: InputDecoration(labelText: labels[k], isDense: true)),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: important,
        title: Text(L('نبّهني لو اختفى من الشبكة', 'Alert me if it leaves the network')),
        onChanged: (v) => setState(() => important = v),
      ),
      if (important)
        Row(children: [
          Expanded(child: Text(L('بعد', 'After'), style: TextStyle(color: p.text))),
          DropdownButton<int>(
            value: offline,
            items: [for (final n in [10, 30, 60, 180, 720]) DropdownMenuItem(value: n, child: Text(n < 60 ? L('$n دقيقة', '$n min') : L('${n ~/ 60} ساعة', '${n ~/ 60} h')))],
            onChanged: (v) => setState(() => offline = v ?? 30),
          ),
        ]),
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(L('فترة صيانة يومية (من غير تنبيه)', 'Daily maintenance window (no alerts)')),
        subtitle: Text(mFrom == null || mTo == null ? L('مفيش', 'None') : '${fmtMinutes(mFrom!)} - ${fmtMinutes(mTo!)}'),
        trailing: mFrom == null ? const Icon(Icons.add_rounded) : IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(() => mFrom = mTo = null)),
        onTap: () async {
          final a = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 3, minute: 0));
          if (a == null || !context.mounted) return;
          final b = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 4, minute: 0));
          if (b == null) return;
          setState(() {
            mFrom = a.hour * 60 + a.minute;
            mTo = b.hour * 60 + b.minute;
          });
        },
      ),
      Align(
        alignment: AlignmentDirectional.centerEnd,
        child: FilledButton(
          onPressed: () async {
            await Extras.setSmart(s, widget.mac, {
              for (final e in c.entries) if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
              'important': important,
              'offlineMin': offline,
              if (mFrom != null) 'maintFrom': mFrom,
              if (mTo != null) 'maintTo': mTo,
            });
            widget.onSaved();
            if (context.mounted) snack(context, L('اتحفظ', 'Saved'));
          },
          child: Text(L('احفظ', 'Save')),
        ),
      ),
    ]);
  }
}

/// All devices grouped by tag, a temporary view group, sorting by how
/// regular they are, and importing tags from a file.
class DeviceGroupsScreen extends StatefulWidget {
  const DeviceGroupsScreen({super.key});
  @override
  State<DeviceGroupsScreen> createState() => _DeviceGroupsScreenState();
}

class _DeviceGroupsScreenState extends State<DeviceGroupsScreen> {
  String? _tag;
  bool _byRegular = true;
  final Set<String> _view = {};
  bool _viewOnly = false;

  Future<void> _import(AppState s) async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final b = r?.files.single.bytes;
    if (b == null) return;
    try {
      final j = jsonDecode(utf8.decode(b));
      final map = j is Map && j['tags'] is Map ? Map<String, dynamic>.from(j['tags'] as Map) : Map<String, dynamic>.from(j as Map);
      final (n, conflicts) = await Extras.importTags(s, map);
      if (!mounted) return;
      await confirmDialog(context, L('اتضاف $n وسم', '$n tags added'),
          conflicts.isEmpty ? L('مفيش تعارض.', 'No conflicts.') : L('اتساب ${conflicts.length} (موجود قبل كده أو MAC غلط):\n${conflicts.take(10).join('\n')}', 'Skipped ${conflicts.length} (already there or bad MAC):\n${conflicts.take(10).join('\n')}'),
          ok: L('تمام', 'OK'));
      setState(() {});
    } catch (e) {
      if (mounted) snack(context, L('الملف لازم يكون JSON بالشكل {"MAC": ["وسم"]}', 'The file must be JSON like {"MAC": ["tag"]}'), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final tags = Extras.allTags(s).toList()..sort();
    final online = {for (final d in s.online) d.mac};
    var macs = <String>{...s.devices.map((d) => d.mac), ...s.known}.toList();
    if (_tag != null) macs = [for (final m in macs) if (Extras.tagsOf(s, m).any((t) => t['t'] == _tag)) m];
    if (_viewOnly) macs = [for (final m in macs) if (_view.contains(m)) m];
    final reg = {for (final m in macs) m: regularity([for (final se in s.history.sessions) if (se.mac == m) se.start])};
    macs.sort(_byRegular ? (a, b) => reg[b]!.compareTo(reg[a]!) : (a, b) => s.nameOf(a).compareTo(s.nameOf(b)));

    return SubPage(
      title: L('الوسوم والمجموعات', 'Tags & groups'),
      actions: [IconButton(tooltip: L('استورد وسوم من ملف', 'Import tags from a file'), onPressed: () => _import(s), icon: const Icon(Icons.file_upload_outlined))],
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            ChoiceChip(label: Text(L('الكل', 'All')), selected: _tag == null, onSelected: (_) => setState(() => _tag = null)),
            for (final t in tags) ChoiceChip(label: Text(Extras.tagName(t)), selected: _tag == t, onSelected: (_) => setState(() => _tag = t)),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            FilterChip(label: Text(L('الأكثر انتظاماً الأول', 'Most regular first')), selected: _byRegular, onSelected: (v) => setState(() => _byRegular = v)),
            const SizedBox(width: 6),
            FilterChip(label: Text(L('مجموعة العرض بس (${_view.length})', 'View group only (${_view.length})')), selected: _viewOnly, onSelected: (v) => setState(() => _viewOnly = v)),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
          child: Text(L('مجموعة العرض مؤقتة: علّم أجهزة من أي مكان وشوفها مع بعض. بتتمسح لما تقفل الصفحة.', 'The view group is temporary: tick devices from anywhere and see them together. It clears when you leave.'),
              style: TextStyle(color: p.muted, fontSize: 12)),
        ),
        for (final m in macs)
          AppCard(
            padding: const EdgeInsets.fromLTRB(8, 4, 12, 4),
            child: Row(children: [
              Checkbox(value: _view.contains(m), onChanged: (v) => setState(() => v == true ? _view.add(m) : _view.remove(m))),
              Icon(Icons.circle, size: 10, color: online.contains(m) ? p.primary : p.muted),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.nameOf(m), style: TextStyle(fontWeight: FontWeight.w700, color: p.text)),
                  Text(
                      '${L('منتظم', 'regular')} ${(reg[m]! * 100).toStringAsFixed(0)}% • ${Extras.tagsOf(s, m).map((t) => Extras.tagName('${t['t']}')).join('، ')}${isRandomMac(m) ? ' • ${L('MAC عشوائي', 'random MAC')}' : ''}',
                      style: TextStyle(color: p.muted, fontSize: 12)),
                ]),
              ),
            ]),
          ),
      ]),
    );
  }
}

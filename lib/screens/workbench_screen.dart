import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n.dart';
import '../records.dart';
import '../ui.dart';
import 'common.dart';

String _d(int? ms) => ms == null ? '--' : DateTime.fromMillisecondsSinceEpoch(ms).toString().split(' ').first;

Future<int?> _pickDate(BuildContext context, int? current) async {
  final d = await showDatePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2045),
      initialDate: current == null ? DateTime.now() : DateTime.fromMillisecondsSinceEpoch(current));
  return d?.millisecondsSinceEpoch;
}

Future<void> _saveBytes(BuildContext context, String name, Uint8List bytes) async {
  final path = await FilePicker.platform.saveFile(fileName: name, bytes: bytes);
  if (path != null && !Platform.isAndroid && !Platform.isIOS) await File(path).writeAsBytes(bytes);
  if (path != null && context.mounted) snack(context, L('اتحفظ', 'Saved'));
}

/// Sites, equipment inventory, trouble tickets, support contacts and manuals.
class WorkbenchScreen extends StatelessWidget {
  const WorkbenchScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    void open(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AppScope(state: s, child: w)));
    Widget tile(IconData i, String t, String sub, Widget w) => AppCard(
          onTap: () => open(w),
          child: Row(children: [
            IconTile(i, color: p.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t, style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                Text(sub, style: TextStyle(color: p.muted, fontSize: 12.5)),
              ]),
            ),
            ForwardChevron(color: p.muted),
          ]),
        );
    final openTickets = s.tickets.all.where((t) => t['closed'] == null).length;
    return SubPage(
      title: L('الأماكن والمعدات والأعطال', 'Sites, equipment & tickets'),
      body: ListView(padding: const EdgeInsets.only(top: 12, bottom: 30), children: [
        tile(Icons.location_city_rounded, L('الأماكن', 'Sites'), L('البيت، المكتب، الفروع: اسم ونوع اتصال وشركة لكل مكان', 'Home, office, branches: name, connection and provider'), const SitesListScreen()),
        tile(Icons.inventory_rounded, L('جرد المعدات', 'Equipment inventory'), L('${s.equipment.all.length} جهاز • ضمان وصيانة وملصق QR', '${s.equipment.all.length} items • warranty, maintenance, QR label'), const InventoryScreen()),
        tile(Icons.confirmation_number_rounded, L('تذاكر الأعطال', 'Trouble tickets'), L('$openTickets مفتوحة', '$openTickets open'), const TicketsScreen()),
        tile(Icons.support_agent_rounded, L('أرقام الدعم الفني', 'Support contacts'), L('لكل شركة ومزوّد', 'Per provider'), const ContactsScreen()),
        tile(Icons.menu_book_rounded, L('كتيبات الراوتر', 'Router manuals'), L('ملفات PDF تحتفظ بيها على الجهاز', 'PDF files kept on the device'), const ManualsScreen()),
      ]),
    );
  }
}

// ------------------------------------------------------------------ sites

class SitesListScreen extends StatefulWidget {
  const SitesListScreen({super.key});
  @override
  State<SitesListScreen> createState() => _SitesListScreenState();
}

class _SitesListScreenState extends State<SitesListScreen> {
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final sites = Records(s.storage, 'sites');
    final routers = s.storage.routers;
    return SubPage(
      title: L('الأماكن', 'Sites'),
      body: ListView(padding: const EdgeInsets.only(top: 12, bottom: 30), children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(L('كل مكان ليه راوتر محفوظ. التطبيق بيتحكم في راوتر واحد في المرة: اللي انت متصل بشبكته.', 'Each site has a saved router. The app controls one router at a time: the one whose network you are on.'),
              style: TextStyle(color: p.muted, fontSize: 12.5)),
        ),
        for (final r in routers)
          Builder(builder: (_) {
            final meta = sites.all.where((x) => x['host'] == r['host']).firstOrNull ?? {'host': r['host']};
            final current = r['host'] == s.router.host;
            return AppCard(
              onTap: () => _edit(context, sites, Map<String, dynamic>.from(meta)),
              child: Row(children: [
                IconTile(current ? Icons.location_on_rounded : Icons.location_city_rounded, color: current ? p.success : p.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${meta['name'] ?? r['name']}', style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                    Text([r['host'], if (meta['isp'] != null) meta['isp'], if (meta['link'] != null) meta['link'], if (current) L('متصل دلوقتي', 'current')].join('  •  '),
                        style: TextStyle(color: p.muted, fontSize: 12.5)),
                    if ((meta['note'] ?? '').toString().isNotEmpty) Text('${meta['note']}', style: TextStyle(color: p.muted, fontSize: 12)),
                  ]),
                ),
                const Icon(Icons.edit_rounded, size: 18),
              ]),
            );
          }),
      ]),
    );
  }

  Future<void> _edit(BuildContext context, Records sites, Map<String, dynamic> m) async {
    final name = TextEditingController(text: '${m['name'] ?? ''}');
    final isp = TextEditingController(text: '${m['isp'] ?? ''}');
    final link = TextEditingController(text: '${m['link'] ?? ''}');
    final note = TextEditingController(text: '${m['note'] ?? ''}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('${m['host']}'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: InputDecoration(labelText: L('اسم المكان (البيت، المكتب...)', 'Site name (Home, Office...)'))),
            TextField(controller: isp, decoration: InputDecoration(labelText: L('الشركة', 'Provider'))),
            TextField(controller: link, decoration: InputDecoration(labelText: L('نوع الاتصال (4G، فايبر، ADSL)', 'Connection type (4G, fiber, ADSL)'))),
            TextField(controller: note, maxLines: 3, decoration: InputDecoration(labelText: L('وصف', 'Description'))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(L('إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(L('حفظ', 'Save'))),
        ],
      ),
    );
    if (ok != true) return;
    m
      ..['name'] = name.text
      ..['isp'] = isp.text.isEmpty ? null : isp.text
      ..['link'] = link.text.isEmpty ? null : link.text
      ..['note'] = note.text;
    m['id'] ??= Records.newId();
    await sites.put(m);
    setState(() {});
  }
}

// ------------------------------------------------------------- inventory

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});
  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  static const _types = ['router', 'ap', 'switch', 'extender', 'camera', 'other'];
  String _type(String t) => switch (t) {
        'router' => L('راوتر رئيسي', 'Main router'),
        'ap' => L('نقطة وصول', 'Access point'),
        'switch' => L('سويتش', 'Switch'),
        'extender' => L('مقوي', 'Extender'),
        'camera' => L('كاميرا', 'Camera'),
        _ => L('أخرى', 'Other'),
      };

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final items = s.equipment.all;
    final now = DateTime.now().millisecondsSinceEpoch;
    final replace = [
      for (final e in items)
        if (((e['warranty'] as num?)?.toInt() ?? now) < now || ((e['bought'] as num?)?.toInt() ?? now) < DateTime.now().subtract(const Duration(days: 365 * 5)).millisecondsSinceEpoch) e
    ];
    return SubPage(
      title: L('جرد المعدات', 'Equipment'),
      actions: [
        IconButton(tooltip: L('استيراد CSV', 'Import CSV'), icon: const Icon(Icons.upload_file_rounded), onPressed: () => _import(context)),
        IconButton(tooltip: L('إضافة', 'Add'), icon: const Icon(Icons.add_rounded), onPressed: () => _edit(context, {})),
      ],
      body: ListView(padding: const EdgeInsets.only(top: 12, bottom: 30), children: [
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.all(30),
            child: Text(L('سجّل الراوتر والمقويات والسويتشات برقمها التسلسلي وتاريخ الشراء والضمان.', 'Record routers, extenders and switches with serial, purchase date and warranty.'),
                textAlign: TextAlign.center, style: TextStyle(color: p.muted)),
          ),
        if (replace.isNotEmpty)
          AppCard(
            color: p.warning.withValues(alpha: 0.08),
            child: Text(L('مقترح تغييرها (ضمان خلص أو عمرها أكتر من 5 سنين): ${replace.map((e) => e['name']).join('، ')}', 'Suggested to replace (warranty over or older than 5 years): ${replace.map((e) => e['name']).join(', ')}'),
                style: TextStyle(color: p.text)),
          ),
        for (final e in items)
          AppCard(
            onTap: () => _edit(context, e),
            child: Row(children: [
              IconTile(e['type'] == 'router' ? Icons.router_rounded : (e['type'] == 'switch' ? Icons.lan_rounded : Icons.wifi_rounded), color: p.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${e['name']}', style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                  Text('${_type('${e['type']}')}  •  S/N ${e['serial'] ?? '-'}', style: TextStyle(color: p.muted, fontSize: 12.5)),
                  Text(L('ضمان لحد ${_d((e['warranty'] as num?)?.toInt())}  •  صيانة جاية ${_d((e['nextMaint'] as num?)?.toInt())}',
                      'Warranty ${_d((e['warranty'] as num?)?.toInt())}  •  next maintenance ${_d((e['nextMaint'] as num?)?.toInt())}'), style: TextStyle(color: p.muted, fontSize: 12)),
                ]),
              ),
              IconButton(tooltip: L('ملصق QR', 'QR label'), icon: const Icon(Icons.qr_code_2_rounded), onPressed: () => _qr(context, e)),
            ]),
          ),
      ]),
    );
  }

  Future<void> _edit(BuildContext context, Map<String, dynamic> e) async {
    final s = AppScope.read(context);
    final name = TextEditingController(text: '${e['name'] ?? ''}');
    final serial = TextEditingController(text: '${e['serial'] ?? ''}');
    final model = TextEditingController(text: '${e['model'] ?? ''}');
    final notes = TextEditingController(text: '${e['notes'] ?? ''}');
    var type = '${e['type'] ?? 'router'}';
    int? bought = (e['bought'] as num?)?.toInt(), warranty = (e['warranty'] as num?)?.toInt(), lastMaint = (e['lastMaint'] as num?)?.toInt(), nextMaint = (e['nextMaint'] as num?)?.toInt();
    final r = await showDialog<String>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: name, decoration: InputDecoration(labelText: L('الاسم', 'Name'))),
              DropdownButtonFormField<String>(
                initialValue: type,
                items: [for (final t in _types) DropdownMenuItem(value: t, child: Text(_type(t)))],
                onChanged: (v) => set(() => type = v ?? type),
                decoration: InputDecoration(labelText: L('النوع', 'Type')),
              ),
              TextField(controller: model, decoration: InputDecoration(labelText: L('الموديل', 'Model'))),
              TextField(controller: serial, decoration: InputDecoration(labelText: L('الرقم التسلسلي', 'Serial number'))),
              for (final (label, get, put) in [
                (L('تاريخ الشراء', 'Purchase date'), () => bought, (int? v) => bought = v),
                (L('نهاية الضمان', 'Warranty end'), () => warranty, (int? v) => warranty = v),
                (L('آخر صيانة', 'Last maintenance'), () => lastMaint, (int? v) => lastMaint = v),
                (L('الصيانة الجاية (تذكير)', 'Next maintenance (reminder)'), () => nextMaint, (int? v) => nextMaint = v),
              ])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(label),
                  trailing: Text(_d(get())),
                  onTap: () async {
                    final v = await _pickDate(d, get());
                    if (v != null) set(() => put(v));
                  },
                ),
              TextField(controller: notes, maxLines: 3, decoration: InputDecoration(labelText: L('ملاحظات فنية', 'Technical notes'))),
            ]),
          ),
          actions: [
            if (e['id'] != null) TextButton(onPressed: () => Navigator.pop(d, 'del'), child: Text(L('امسح', 'Delete'), style: TextStyle(color: d.pal.danger))),
            TextButton(onPressed: () => Navigator.pop(d), child: Text(L('إلغاء', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(d, 'save'), child: Text(L('حفظ', 'Save'))),
          ],
        ),
      ),
    );
    if (r == 'del') await s.equipment.remove('${e['id']}');
    if (r == 'save' && name.text.trim().isNotEmpty) {
      e
        ..['name'] = name.text.trim()
        ..['type'] = type
        ..['model'] = model.text
        ..['serial'] = serial.text
        ..['notes'] = notes.text
        ..['bought'] = bought
        ..['warranty'] = warranty
        ..['lastMaint'] = lastMaint
        ..['nextMaint'] = nextMaint
        ..['maintWarned'] = false;
      e['id'] == null ? await s.equipment.add(e) : await s.equipment.put(e);
    }
    setState(() {});
  }

  /// QR with name, model and serial only (never passwords).
  Future<void> _qr(BuildContext context, Map<String, dynamic> e) async {
    final text = 'RouterCore|${e['name']}|${e['model'] ?? ''}|${e['serial'] ?? ''}';
    await showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('${e['name']}'),
        content: SizedBox(
          width: 240,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(color: Colors.white, padding: const EdgeInsets.all(10), child: QrImageView(data: text, size: 200)),
            const SizedBox(height: 8),
            Text('${e['model'] ?? ''}  •  S/N ${e['serial'] ?? ''}', textAlign: TextAlign.center),
            Text(L('الملصق مفيهوش باسوردات', 'The label contains no passwords'), style: TextStyle(color: d.pal.muted, fontSize: 12)),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(L('تمام', 'OK')))],
      ),
    );
  }

  /// CSV columns: name,type,model,serial,purchase(yyyy-mm-dd),warranty(yyyy-mm-dd)
  Future<void> _import(BuildContext context) async {
    final s = AppScope.read(context);
    final f = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final b = f?.files.single.bytes;
    if (b == null || !context.mounted) return;
    final lines = utf8.decode(b, allowMalformed: true).replaceAll('\uFEFF', '').split(RegExp(r'\r?\n')).where((l) => l.trim().isNotEmpty).toList();
    if (lines.isNotEmpty && lines.first.toLowerCase().contains('name')) lines.removeAt(0);
    final rows = [for (final l in lines) l.split(',').map((x) => x.trim()).toList()];
    final ok = await confirmDialog(context, L('استيراد ${rows.length} جهاز؟', 'Import ${rows.length} items?'),
        rows.take(8).map((r) => '• ${r.isNotEmpty ? r[0] : ''} ${r.length > 3 ? r[3] : ''}').join('\n') + (rows.length > 8 ? '\n…' : ''));
    if (ok != true) return;
    int? date(List<String> r, int i) => r.length > i ? DateTime.tryParse(r[i])?.millisecondsSinceEpoch : null;
    for (final r in rows) {
      if (r.isEmpty || r[0].isEmpty) continue;
      await s.equipment.add({
        'name': r[0],
        'type': r.length > 1 && _types.contains(r[1]) ? r[1] : 'other',
        'model': r.length > 2 ? r[2] : '',
        'serial': r.length > 3 ? r[3] : '',
        'bought': date(r, 4),
        'warranty': date(r, 5),
      });
    }
    setState(() {});
  }
}

// ---------------------------------------------------------------- tickets

class TicketsScreen extends StatefulWidget {
  const TicketsScreen({super.key});
  @override
  State<TicketsScreen> createState() => _TicketsScreenState();
}

class _TicketsScreenState extends State<TicketsScreen> {
  static List<String> get cats => [L('مفيش نت', 'No internet'), L('بطء', 'Slow'), L('واي فاي', 'Wi-Fi'), L('جهاز معين', 'One device'), L('الراوتر', 'Router'), L('أخرى', 'Other')];

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final all = s.tickets.all;
    final byCat = <String, int>{};
    for (final t in all) {
      byCat['${t['cat']}'] = (byCat['${t['cat']}'] ?? 0) + 1;
    }
    return SubPage(
      title: L('تذاكر الأعطال', 'Trouble tickets'),
      actions: [
        IconButton(tooltip: L('تصدير CSV', 'Export CSV'), icon: const Icon(Icons.ios_share_rounded), onPressed: () => _export(context)),
        IconButton(tooltip: L('تذكرة جديدة', 'New ticket'), icon: const Icon(Icons.add_rounded), onPressed: () => _edit(context, {})),
      ],
      body: ListView(padding: const EdgeInsets.only(top: 12, bottom: 30), children: [
        if (byCat.isNotEmpty)
          AppCard(
            child: Wrap(spacing: 8, runSpacing: 6, children: [
              for (final e in byCat.entries) Pill('${e.key}: ${e.value}', e.value >= 3 ? p.danger : p.primary),
            ]),
          ),
        if (all.isEmpty) Padding(padding: const EdgeInsets.all(30), child: Center(child: Text(L('مفيش تذاكر', 'No tickets'), style: TextStyle(color: p.muted)))),
        for (final t in all)
          AppCard(
            onTap: () => _edit(context, t),
            child: Row(children: [
              Icon(t['closed'] == null ? Icons.radio_button_unchecked_rounded : Icons.check_circle_rounded, color: t['closed'] == null ? p.warning : p.success),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('#${t['ref']}  ${t['title']}', style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                  Text('${t['cat']}  •  ${t['router'] ?? ''}  •  ${_d((t['first'] as num?)?.toInt())}${t['isp'] != null && '${t['isp']}'.isNotEmpty ? '  •  ${L('شكوى', 'complaint')} ${t['isp']}' : ''}',
                      style: TextStyle(color: p.muted, fontSize: 12.5)),
                ]),
              ),
            ]),
          ),
      ]),
    );
  }

  Future<void> _edit(BuildContext context, Map<String, dynamic> t) async {
    final s = AppScope.read(context);
    final title = TextEditingController(text: '${t['title'] ?? ''}');
    final steps = TextEditingController(text: '${t['steps'] ?? ''}');
    final result = TextEditingController(text: '${t['result'] ?? ''}');
    final isp = TextEditingController(text: '${t['isp'] ?? ''}');
    final ispStatus = TextEditingController(text: '${t['ispStatus'] ?? ''}');
    var cat = '${t['cat'] ?? cats.first}';
    var closed = t['closed'] != null;
    var attach = t['attach'] as String?;
    final r = await showDialog<String>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text(t['ref'] == null ? L('تذكرة جديدة', 'New ticket') : '#${t['ref']}'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: title, decoration: InputDecoration(labelText: L('المشكلة', 'Problem'))),
              DropdownButtonFormField<String>(
                initialValue: cats.contains(cat) ? cat : cats.first,
                items: [for (final c in cats) DropdownMenuItem(value: c, child: Text(c))],
                onChanged: (v) => set(() => cat = v ?? cat),
                decoration: InputDecoration(labelText: L('النوع', 'Category')),
              ),
              TextField(controller: steps, maxLines: 4, decoration: InputDecoration(labelText: L('خطوات الإصلاح اللي اتجربت', 'Fix steps tried'))),
              TextField(controller: result, maxLines: 2, decoration: InputDecoration(labelText: L('النتيجة', 'Result'))),
              TextField(controller: isp, decoration: InputDecoration(labelText: L('رقم شكوى الشركة', 'Provider complaint number'))),
              TextField(controller: ispStatus, decoration: InputDecoration(labelText: L('حالة الشكوى', 'Complaint status'))),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: () {
                  set(() => attach = _measurements(s));
                },
                icon: const Icon(Icons.attachment_rounded),
                label: Text(attach == null ? L('أرفق القياسات الحالية', 'Attach current measurements') : L('القياسات مرفقة ✅', 'Measurements attached ✅')),
              ),
              SwitchListTile(contentPadding: EdgeInsets.zero, value: closed, onChanged: (v) => set(() => closed = v), title: Text(L('اتحلت', 'Solved'))),
            ]),
          ),
          actions: [
            if (t['id'] != null) TextButton(onPressed: () => Navigator.pop(d, 'del'), child: Text(L('امسح', 'Delete'), style: TextStyle(color: d.pal.danger))),
            TextButton(onPressed: () => Navigator.pop(d, 'copy'), child: Text(L('انسخ ملخص للدعم', 'Copy support summary'))),
            FilledButton(onPressed: () => Navigator.pop(d, 'save'), child: Text(L('حفظ', 'Save'))),
          ],
        ),
      ),
    );
    if (r == 'del') await s.tickets.remove('${t['id']}');
    if (r == 'save' || r == 'copy') {
      t
        ..['title'] = title.text.trim().isEmpty ? cat : title.text.trim()
        ..['cat'] = cat
        ..['steps'] = steps.text
        ..['result'] = result.text
        ..['isp'] = isp.text
        ..['ispStatus'] = ispStatus.text
        ..['attach'] = attach
        ..['router'] = t['router'] ?? s.router.modelName
        ..['first'] = t['first'] ?? DateTime.now().millisecondsSinceEpoch
        ..['closed'] = closed ? (t['closed'] ?? DateTime.now().millisecondsSinceEpoch) : null;
      t['ref'] ??= 'RC-${DateTime.now().millisecondsSinceEpoch.toString().substring(5)}';
      t['id'] == null ? await s.tickets.add(t) : await s.tickets.put(t);
      if (r == 'copy') {
        await Clipboard.setData(ClipboardData(text: _summary(s, t)));
        if (context.mounted) snack(context, L('اتنسخ الملخص', 'Summary copied'));
      }
    }
    setState(() {});
  }

  static String _measurements(dynamic s) =>
      'Signal ${s.signal?.rsrp ?? '-'} dBm / SINR ${s.signal?.sinr ?? '-'} • ${s.status?.networkType ?? ''} • Internet ${s.internetOk == true ? 'up' : 'down'} • '
      'Devices ${s.online.length} • CPU ${s.system?.cpuPercent?.toStringAsFixed(0) ?? '-'}% • Availability 7d ${s.availability().toStringAsFixed(1)}%';

  /// Short technical summary for a support agent (no passwords or MACs).
  static String _summary(dynamic s, Map<String, dynamic> t) => [
        'Ticket ${t['ref']}: ${t['title']} (${t['cat']})',
        'Router: ${s.router.modelName} ${s.system?.firmware ?? ''}',
        'Since: ${_d((t['first'] as num?)?.toInt())}',
        if ('${t['isp']}'.isNotEmpty) 'Complaint: ${t['isp']} ${t['ispStatus'] ?? ''}',
        if ('${t['steps']}'.isNotEmpty) 'Tried: ${t['steps']}',
        if (t['attach'] != null) 'Measurements: ${t['attach']}',
      ].join('\n');

  Future<void> _export(BuildContext context) async {
    final s = AppScope.read(context);
    final b = StringBuffer('\uFEFFref,title,category,router,opened,closed,complaint,status,result\n');
    for (final t in s.tickets.all) {
      String q(Object? v) => '"${'${v ?? ''}'.replaceAll('"', "'")}"';
      b.writeln([q(t['ref']), q(t['title']), q(t['cat']), q(t['router']), q(_d((t['first'] as num?)?.toInt())), q(_d((t['closed'] as num?)?.toInt())), q(t['isp']), q(t['ispStatus']), q(t['result'])].join(','));
    }
    await _saveBytes(context, 'RouterCore-tickets.csv', Uint8List.fromList(utf8.encode(b.toString())));
  }
}

// --------------------------------------------------------------- contacts

class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key});
  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final all = s.contacts.all;
    return SubPage(
      title: L('أرقام الدعم', 'Support contacts'),
      actions: [IconButton(icon: const Icon(Icons.add_rounded), onPressed: () => _edit(context, {}))],
      body: ListView(padding: const EdgeInsets.only(top: 12, bottom: 30), children: [
        if (all.isEmpty)
          Padding(
            padding: const EdgeInsets.all(30),
            child: Text(L('ضيف أرقام خدمة العملاء لكل شركة. مثلاً اتصالات (e&): 333 من الخط.', 'Add support numbers for each provider, e.g. e& Egypt: 333 from the line.'),
                textAlign: TextAlign.center, style: TextStyle(color: p.muted)),
          ),
        for (final c in all)
          AppCard(
            onTap: () => _edit(context, c),
            child: Row(children: [
              IconTile(Icons.support_agent_rounded, color: p.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${c['name']}', style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                  Text('${c['phone']}  ${c['note'] ?? ''}', style: TextStyle(color: p.muted, fontSize: 12.5)),
                ]),
              ),
              IconButton(icon: Icon(Icons.call_rounded, color: p.success), onPressed: () => launchUrl(Uri(scheme: 'tel', path: '${c['phone']}'))),
            ]),
          ),
      ]),
    );
  }

  Future<void> _edit(BuildContext context, Map<String, dynamic> c) async {
    final s = AppScope.read(context);
    final name = TextEditingController(text: '${c['name'] ?? ''}');
    final phone = TextEditingController(text: '${c['phone'] ?? ''}');
    final note = TextEditingController(text: '${c['note'] ?? ''}');
    final r = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: InputDecoration(labelText: L('الشركة', 'Provider'))),
          TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: L('الرقم', 'Number'))),
          TextField(controller: note, decoration: InputDecoration(labelText: L('ملاحظة (ساعات العمل...)', 'Note (hours...)'))),
        ]),
        actions: [
          if (c['id'] != null) TextButton(onPressed: () => Navigator.pop(d, 'del'), child: Text(L('امسح', 'Delete'))),
          FilledButton(onPressed: () => Navigator.pop(d, 'save'), child: Text(L('حفظ', 'Save'))),
        ],
      ),
    );
    if (r == 'del') await s.contacts.remove('${c['id']}');
    if (r == 'save' && name.text.isNotEmpty) {
      c
        ..['name'] = name.text
        ..['phone'] = phone.text
        ..['note'] = note.text;
      c['id'] == null ? await s.contacts.add(c) : await s.contacts.put(c);
    }
    setState(() {});
  }
}

// ---------------------------------------------------------------- manuals

class ManualsScreen extends StatefulWidget {
  const ManualsScreen({super.key});
  @override
  State<ManualsScreen> createState() => _ManualsScreenState();
}

class _ManualsScreenState extends State<ManualsScreen> {
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    return SubPage(
      title: L('كتيبات الراوتر', 'Router manuals'),
      actions: [
        IconButton(
          icon: const Icon(Icons.add_rounded),
          onPressed: () async {
            final f = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['pdf']);
            final path = f?.files.single.path;
            if (path == null) return;
            final dir = await getApplicationDocumentsDirectory();
            final name = path.split(Platform.pathSeparator).last;
            final dst = File('${dir.path}/manual_${DateTime.now().millisecondsSinceEpoch}_$name');
            await File(path).copy(dst.path);
            await s.manuals.add({'name': name, 'path': dst.path, 'model': s.router.modelName});
            setState(() {});
          },
        ),
      ],
      body: ListView(padding: const EdgeInsets.only(top: 12, bottom: 30), children: [
        if (s.manuals.all.isEmpty)
          Padding(
            padding: const EdgeInsets.all(30),
            child: Text(L('ضيف كتيب الراوتر الرسمي (PDF) عشان يبقى معاك من غير نت.', 'Add the official router manual (PDF) to keep it offline.'),
                textAlign: TextAlign.center, style: TextStyle(color: p.muted)),
          ),
        for (final m in s.manuals.all)
          AppCard(
            onTap: () => launchUrl(Uri.file('${m['path']}')),
            child: Row(children: [
              IconTile(Icons.picture_as_pdf_rounded, color: p.danger),
              const SizedBox(width: 12),
              Expanded(child: Text('${m['name']}\n${m['model'] ?? ''}', style: TextStyle(color: p.text))),
              IconButton(icon: Icon(Icons.delete_outline_rounded, color: p.danger), onPressed: () async {
                try {
                  await File('${m['path']}').delete();
                } catch (_) {}
                await s.manuals.remove('${m['id']}');
                setState(() {});
              }),
            ]),
          ),
      ]),
    );
  }
}

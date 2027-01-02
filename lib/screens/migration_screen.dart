import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../extras.dart';
import '../l10n.dart';
import '../router/router_adapter.dart';
import '../services/router_backup.dart';
import '../services/rules_engine.dart';
import '../state.dart';
import '../ui.dart';
import 'common.dart';

int? _ipNum(String ip) {
  final p = ip.split('.');
  if (p.length != 4) return null;
  var n = 0;
  for (final x in p) {
    final v = int.tryParse(x);
    if (v == null || v < 0 || v > 255) return null;
    n = n * 256 + v;
  }
  return n;
}

/// Problems between fixed IPs and the DHCP settings (outside the subnet,
/// or inside the dynamic range where DHCP may hand them to someone else).
List<String> leaseProblems(LanConfig lan, List<StaticLease> leases) {
  final out = <String>[];
  final ip = _ipNum(lan.lanIp), mask = _ipNum(lan.netMask), a = _ipNum(lan.start), b = _ipNum(lan.end);
  if (ip == null || mask == null) return out;
  for (final l in leases) {
    final x = _ipNum(l.ip);
    if (x == null) {
      out.add(L('${l.ip}: عنوان مش صحيح', '${l.ip}: not a valid address'));
    } else if ((x & mask) != (ip & mask)) {
      out.add(L('${l.ip} (${l.mac}): برّه شبكة الراوتر ${lan.lanIp}', '${l.ip} (${l.mac}): outside the router network ${lan.lanIp}'));
    } else if (a != null && b != null && x >= a && x <= b) {
      out.add(L('${l.ip} (${l.mac}): جوه نطاق DHCP (${lan.start} - ${lan.end})، ممكن يتدي لجهاز تاني قبل ما الراوتر يحجزه',
          '${l.ip} (${l.mac}): inside the DHCP range (${lan.start} - ${lan.end}); it may go to another device first'));
    } else if (x == ip) {
      out.add(L('${l.ip}: نفس عنوان الراوتر', '${l.ip}: same as the router address'));
    }
  }
  return out;
}

/// Move names, tags, rules and router settings from an old router to a
/// new one, with a check before and a checklist.
class MigrationScreen extends StatefulWidget {
  const MigrationScreen({super.key});
  @override
  State<MigrationScreen> createState() => _MigrationScreenState();
}

class _MigrationScreenState extends State<MigrationScreen> {
  Map<String, dynamic>? _pkg;
  List<String> _checks = [];
  bool _busy = false;
  List<String> _localProblems = [];

  static List<(String, String)> get _steps => [
        ('backup', L('خد نسخة من الراوتر القديم بالزرار اللي تحت', 'Export a package from the old router below')),
        ('note', L('اكتب عنوان ونطاق الراوتر القديم (موجود في الملف)', 'Note the old router address and range (in the file)')),
        ('connect', L('وصّل الراوتر الجديد واتصل بيه من التطبيق', 'Connect the new router and log in from the app')),
        ('check', L('اعمل "فحص قبل النقل" وصلّح أي تعارض', 'Run "Check before moving" and fix conflicts')),
        ('apply', L('طبّق الأسامي والقواعد، وبعدين إعدادات الراوتر', 'Apply names and rules, then router settings')),
        ('wifi', L('حط اسم وباسورد الواي فاي بنفسك (مش بيتنقلوا)', 'Set the Wi-Fi name and password yourself (not moved)')),
        ('test', L('جرّب النت من جهازين وتأكد إن الحجب شغال', 'Test from two devices and check blocking works')),
      ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkHere());
  }

  Future<void> _checkHere() async {
    final s = AppScope.read(context);
    try {
      final lan = await s.router.lanConfig();
      final leases = await s.router.leases();
      _localProblems = leaseProblems(lan, leases);
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _export(AppState s) async {
    setState(() => _busy = true);
    try {
      final data = await RouterBackup.collect(s);
      final wifi = data['wifi'];
      if (wifi is Map) data['wifi'] = {...wifi}..remove('password');
      try {
        final lan = await s.router.lanConfig();
        data['lanFull'] = {'ip': lan.lanIp, 'mask': lan.netMask, 'start': lan.start, 'end': lan.end, 'dhcp': lan.dhcp};
      } catch (_) {}
      final pkg = {
        'app': 'Router Core',
        'kind': 'migration',
        'saved': DateTime.now().toIso8601String(),
        'fromModel': s.router.modelName,
        'fromHost': s.router.host,
        'profile': {'host': s.router.host, 'user': s.storage.username},
        'router': data,
        'names': s.aliases,
        'notes': s.storage.readObject('devNotes'),
        'tags': {for (final e in s.storage.readObject('devTags').entries) e.key: [for (final t in Extras.tagsOf(s, e.key)) t['t']]},
        'profiles': s.storage.readList('profiles'),
        'rules': RulesEngine.rules(s),
        'site': Extras.site(s),
      };
      final bytes = Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent('  ').convert(pkg)));
      final path = await FilePicker.platform.saveFile(fileName: 'RouterCore-move-${s.router.modelName.replaceAll(' ', '_')}.json', bytes: bytes);
      if (path != null && !Platform.isAndroid && !Platform.isIOS) await File(path).writeAsBytes(bytes);
      if (path != null && mounted) snack(context, L('اتحفظ من غير باسورد الراوتر ولا الواي فاي', 'Saved without router or Wi-Fi passwords'));
    } catch (e) {
      if (mounted) snack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final bytes = r?.files.single.bytes;
    if (bytes == null) return;
    try {
      final j = jsonDecode(utf8.decode(bytes));
      if (j is! Map || j['app'] != 'Router Core' || (j['kind'] != 'migration' && j['kind'] != 'tags')) {
        throw L('ده مش ملف نقل من Router Core', 'Not a Router Core move file');
      }
      setState(() => _pkg = Map<String, dynamic>.from(j));
      await _precheck();
    } catch (e) {
      if (mounted) snack(context, '$e', error: true);
    }
  }

  Future<void> _precheck() async {
    final s = AppScope.read(context);
    final pkg = _pkg;
    if (pkg == null) return;
    final out = <String>[];
    final router = Map<String, dynamic>.from(pkg['router'] as Map? ?? const {});
    if (pkg['fromModel'] != null && pkg['fromModel'] != s.router.modelName) {
      out.add(L('الموديل مختلف (${pkg['fromModel']} ← ${s.router.modelName}). إعدادات القنوات وقوة الإرسال مش هتتنقل.', 'Different model (${pkg['fromModel']} → ${s.router.modelName}). Channel and power settings won\'t move.'));
    }
    try {
      final lan = await s.router.lanConfig();
      final old = Map<String, dynamic>.from(router['lanFull'] as Map? ?? const {});
      if (old['ip'] != null && old['ip'] != lan.lanIp) {
        out.add(L('عنوان الراوتر القديم ${old['ip']} والجديد ${lan.lanIp}. العناوين الثابتة لازم تكون في شبكة الجديد.', 'Old router was ${old['ip']}, new is ${lan.lanIp}. Fixed IPs must be in the new network.'));
      }
      final leases = [for (final x in (router['leases'] as List? ?? const [])) if (x is Map) StaticLease('${x['ip']}', '${x['mac']}')];
      out.addAll(leaseProblems(lan, leases));
    } catch (_) {
      out.add(L('مش قادر أقرا DHCP من الراوتر الجديد، هنتخطى فحص العناوين.', 'Can\'t read DHCP from the new router; address check skipped.'));
    }
    final urls = (router['urls'] as List? ?? const []).length;
    if (urls > 32) out.add(L('فيه $urls موقع محجوب، والراوتر ده بياخد 32 بس.', '$urls blocked sites; this router takes 32.'));
    if (!s.router.supports(Feature.urlFilter) && urls > 0) out.add(L('الراوتر الجديد مش بيدعم حجب المواقع.', 'The new router has no site blocking.'));
    if (!s.router.supports(Feature.leases) && (router['leases'] as List? ?? const []).isNotEmpty) out.add(L('الراوتر الجديد مش بيدعم العناوين الثابتة.', 'The new router has no fixed IPs.'));
    out.add(L('مش بيتنقل أبداً: باسورد الراوتر، باسورد الواي فاي، إعدادات القنوات الخاصة بالموديل، سجل الاستهلاك.', 'Never moved: router password, Wi-Fi password, model-specific radio settings, usage history.'));
    setState(() => _checks = out);
  }

  Future<void> _applyLocal() async {
    final s = AppScope.read(context);
    final pkg = _pkg!;
    var n = 0;
    for (final e in (pkg['names'] as Map? ?? const {}).entries) {
      if ('${e.value}'.trim().isEmpty) continue;
      await s.rename('${e.key}', '${e.value}');
      n++;
    }
    for (final e in (pkg['notes'] as Map? ?? const {}).entries) {
      if (Extras.note(s, '${e.key}').isEmpty) await Extras.setNote(s, '${e.key}', '${e.value}');
    }
    final (added, conflicts) = await Extras.importTags(s, Map<String, dynamic>.from(pkg['tags'] as Map? ?? const {}));
    if (pkg['profiles'] is List && s.profiles.isEmpty) {
      await s.storage.writeList('profiles', [for (final x in pkg['profiles'] as List) if (x is Map) Map<String, dynamic>.from(x)]);
      s.profiles = [for (final x in s.storage.readList('profiles')) Profile.fromJson(x)];
      await s.saveProfiles();
    }
    var rules = 0;
    List<String> needs = [];
    if (pkg['rules'] is List && (pkg['rules'] as List).isNotEmpty) {
      (rules, needs) = await RulesEngine.import(s, jsonEncode({'rules': pkg['rules']}));
    }
    if (pkg['site'] is Map && Extras.site(s).isEmpty) await Extras.setSite(s, Map<String, dynamic>.from(pkg['site'] as Map));
    if (!mounted) return;
    await confirmDialog(
        context,
        L('اتنقل', 'Moved'),
        L('$n اسم • $added وسم • $rules قاعدة (مقفولة لحد ما تراجعها)${conflicts.isEmpty ? '' : '\nتعارض في ${conflicts.length} وسم (اتساب القديم)'}${needs.isEmpty ? '' : '\nقواعد محتاجة تعديل لأن أجهزتها مش هنا: ${needs.join('، ')}'}',
            '$n names • $added tags • $rules rules (off until you review them)${conflicts.isEmpty ? '' : '\n${conflicts.length} tag conflicts (kept existing)'}${needs.isEmpty ? '' : '\nRules needing edits because their devices are not here: ${needs.join(', ')}'}'),
        ok: L('تمام', 'OK'));
  }

  Future<void> _applyRouter() async {
    final s = AppScope.read(context);
    final router = Map<String, dynamic>.from(_pkg!['router'] as Map? ?? const {});
    final parts = <String>{
      if (router['urls'] is List && s.router.supports(Feature.urlFilter)) 'urls',
      if (router['leases'] is List && s.router.supports(Feature.leases)) 'leases',
      if (router['restart'] is Map && s.router.supports(Feature.timedRestart)) 'restart',
    };
    if (parts.isEmpty) {
      snack(context, L('مفيش إعدادات تتنقل للراوتر ده', 'Nothing can be moved to this router'), error: true);
      return;
    }
    final ok = await confirmDialog(context, L('طبّق على الراوتر الجديد؟', 'Apply to the new router?'),
        L('هيتكتب: ${parts.join('، ')}. التطبيق هياخد نسخة من إعدادات الراوتر الأول.', 'Will write: ${parts.join(', ')}. The app snapshots the router first.'));
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      s.markSelfChange();
      final done = await RouterBackup.restore(s, router, parts);
      if (mounted) snack(context, L('اتطبق: ${done.join('، ')}', 'Applied: ${done.join(', ')}'));
    } catch (e) {
      if (mounted) snack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final done = {for (final e in (s.storage.readObject('moveChecklist')['done'] as List? ?? const [])) '$e'};
    return SubPage(
      title: L('نقل لراوتر جديد', 'Move to a new router'),
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        PageHeading(L('نقل', 'Move'), L('الأسامي والوسوم والقواعد والمواقع المحجوبة والعناوين الثابتة، من غير باسوردات.', 'Names, tags, rules, blocked sites and fixed IPs, without passwords.'),
            highlight: L('الإعدادات', 'settings')),
        if (_localProblems.isNotEmpty) ...[
          SectionTitle(L('تعارض في الراوتر الحالي', 'Conflicts on this router')),
          AppCard(
            borderColor: p.warning,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final x in _localProblems) Text('• $x', style: TextStyle(color: p.text, height: 1.5))]),
          ),
        ],
        SectionTitle(L('من الراوتر القديم', 'From the old router')),
        AppCard(
          child: Column(children: [
            PrimaryButton(label: L('صدّر ملف نقل من الراوتر ده', 'Export a move file from this router'), icon: Icons.upload_file_rounded, busy: _busy, onPressed: _busy ? null : () => _export(s)),
            const SizedBox(height: 6),
            Text(L('نفس الملف ينفع كملف تعريف للاتصال: فيه العنوان واسم المستخدم بس.', 'The same file works as a connection profile: address and user name only.'), style: TextStyle(color: p.muted, fontSize: 12)),
          ]),
        ),
        SectionTitle(L('على الراوتر الجديد', 'On the new router')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            PrimaryButton(label: L('افتح ملف النقل وافحص', 'Open the move file and check'), outlined: true, icon: Icons.fact_check_rounded, onPressed: _busy ? null : _open),
            if (_pkg != null) ...[
              const SizedBox(height: 10),
              Text(L('من ${_pkg!['fromModel'] ?? '-'} • ${_pkg!['saved'] ?? ''}', 'From ${_pkg!['fromModel'] ?? '-'} • ${_pkg!['saved'] ?? ''}'), style: TextStyle(color: p.muted, fontSize: 12.5)),
              const SizedBox(height: 6),
              for (final c in _checks) Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text('• $c', style: TextStyle(color: p.text, height: 1.45))),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: PrimaryButton(label: L('الأسامي والقواعد', 'Names & rules'), onPressed: _busy ? null : _applyLocal)),
                const SizedBox(width: 8),
                Expanded(child: PrimaryButton(label: L('إعدادات الراوتر', 'Router settings'), outlined: true, onPressed: _busy ? null : _applyRouter)),
              ]),
            ],
          ]),
        ),
        SectionTitle(L('قايمة خطوات النقل', 'Move checklist')),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (final st in _steps)
              CheckboxListTile(
                value: done.contains(st.$1),
                title: Text(st.$2, style: TextStyle(color: p.text, fontSize: 13.5)),
                onChanged: (v) async {
                  final d = {...done};
                  if (v == true) {
                    d.add(st.$1);
                  } else {
                    d.remove(st.$1);
                  }
                  await s.storage.writeObject('moveChecklist', {'done': d.toList()});
                  setState(() {});
                },
              ),
          ]),
        ),
      ]),
    );
  }
}

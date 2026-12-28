import 'package:flutter/material.dart';

import '../router/router_adapter.dart';
import '../state.dart';
import '../ui.dart';
import 'common.dart';
import 'shell.dart';

enum _Filter { all, online, blocked, fresh }

class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  _Filter _filter = _Filter.all;
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;

    // Blocked devices that dropped off the network still need to show up.
    final rows = <({String mac, ConnectedDevice? d})>[
      for (final d in s.devices) (mac: d.mac, d: d),
      for (final m in s.blocked)
        if (!s.devices.any((d) => d.mac == m)) (mac: m, d: null),
    ];
    final q = _q.toLowerCase();
    final shown = rows.where((r) {
      final isBlocked = s.blocked.contains(r.mac);
      final ok = switch (_filter) {
        _Filter.all => true,
        _Filter.online => !isBlocked && r.d != null,
        _Filter.blocked => isBlocked,
        _Filter.fresh => s.isNew(r.mac),
      };
      if (!ok) return false;
      if (q.isEmpty) return true;
      return s.nameOf(r.mac, r.d?.hostname).toLowerCase().contains(q) ||
          r.mac.toLowerCase().contains(q) ||
          (r.d?.ip ?? '').contains(q);
    }).toList();

    final strangers = [for (final d in s.devices) if (s.isNew(d.mac) && !s.blocked.contains(d.mac) && !s.isMine(d)) d];

    return TabPage(
      title: 'إدارة الأجهزة',
      onRefresh: () => s.refresh(),
      actions: [
        const EventsButton(),
        IconButton(tooltip: 'تحديث', icon: const Icon(Icons.refresh_rounded), onPressed: () => s.refresh()),
      ],
      children: [
        PageHeading('أجهزة', 'شوف مين على الشبكة، سمّي الأجهزة، واقطع النت عن أي حد بلمسة.', highlight: 'شبكتك'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          child: TextField(
            onChanged: (v) => setState(() => _q = v),
            decoration: const InputDecoration(
              hintText: 'دوّر بالاسم أو الـ IP أو الـ MAC',
              prefixIcon: Icon(Icons.search_rounded),
              contentPadding: EdgeInsets.symmetric(vertical: 12),
            ),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(children: [
            for (final f in _Filter.values)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: ChoiceChip(
                  selected: _filter == f,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _filter = f),
                  label: Text(switch (f) {
                    _Filter.all => 'الكل ${rows.length}',
                    _Filter.online => 'متصل ${s.online.length}',
                    _Filter.blocked => 'محظور ${s.blocked.length}',
                    _Filter.fresh => 'جديد ${s.unknownCount}',
                  }),
                ),
              ),
          ]),
        ),
        if (s.error != null) ErrorBox(s.error!, onRetry: s.refresh),
        if (strangers.isNotEmpty)
          AppCard(
            color: p.warning.withValues(alpha: 0.08),
            borderColor: p.warning.withValues(alpha: 0.4),
            child: Row(children: [
              Icon(Icons.gpp_maybe_rounded, color: p.warning),
              const SizedBox(width: 10),
              Expanded(
                child: Text('${strangers.length} جهاز غريب على الشبكة. لو مش عارفهم اقطع عنهم.',
                    style: TextStyle(color: p.text, height: 1.4)),
              ),
              TextButton(
                onPressed: () => _blockStrangers(context, s, strangers),
                child: Text('احظرهم', style: TextStyle(color: p.danger, fontWeight: FontWeight.w800)),
              ),
            ]),
          ),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.all(50),
            child: Column(children: [
              Icon(Icons.devices_other_rounded, size: 52, color: p.muted.withValues(alpha: 0.5)),
              const SizedBox(height: 10),
              Text('مفيش أجهزة هنا', style: TextStyle(color: p.muted)),
            ]),
          ),
        for (final r in shown) DeviceTile(mac: r.mac, device: r.d),
      ],
    );
  }

  Future<void> _blockStrangers(BuildContext context, AppState s, List<ConnectedDevice> list) async {
    final ok = await confirmDialog(
      context,
      'حظر الأجهزة الغريبة؟',
      'هيتقطع النت عن ${list.length} جهاز:\n${list.map((d) => '• ${s.nameOf(d.mac, d.hostname)} (${d.ip})').join('\n')}\n\nتقدر ترجّعهم من تبويب "محظور".',
      ok: 'احظر',
      danger: true,
    );
    if (ok != true || !context.mounted) return;
    for (final d in list) {
      if (!context.mounted) return;
      await toggleDevice(context, s, d.mac, true);
    }
  }
}

class DeviceTile extends StatelessWidget {
  final String mac;
  final ConnectedDevice? device;
  const DeviceTile({super.key, required this.mac, this.device});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final d = device;
    final blocked = s.blocked.contains(mac);
    final mine = d != null && s.isMine(d);
    final fresh = s.isNew(mac);
    final until = s.pauses[mac];
    final busy = s.working.contains(mac);
    final color = blocked ? p.danger : p.primary;

    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      borderColor: blocked ? p.danger.withValues(alpha: 0.35) : null,
      onTap: () => openDeviceSheet(context, mac),
      child: Row(children: [
        IconTile(blocked ? Icons.block_rounded : deviceIcon(d?.hostname ?? '', d?.interface ?? ''), color: color),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.nameOf(mac, d?.hostname),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.text)),
            const SizedBox(height: 3),
            Text(
              until != null
                  ? 'موقوف لحد ${fmtClock(DateTime.fromMillisecondsSinceEpoch(until))}'
                  : (d == null ? 'مش متصل دلوقتي' : '${d.ip}  •  ${d.interface == 'lan' ? 'كابل' : 'واي فاي'}'),
              style: TextStyle(color: p.muted, fontSize: 12.5),
            ),
            if (mine || fresh) ...[
              const SizedBox(height: 6),
              Wrap(spacing: 6, children: [
                if (mine) Pill('جهازك', p.primary, icon: Icons.star_rounded),
                if (fresh) Pill('جديد', p.warning, icon: Icons.fiber_new_rounded),
              ]),
            ],
          ]),
        ),
        busy
            ? const SizedBox(width: 52, height: 24, child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
            : Switch(value: !blocked, onChanged: (allow) => toggleDevice(context, s, mac, !allow)),
      ]),
    );
  }
}

Future<void> openDeviceSheet(BuildContext context, String mac) {
  final s = AppScope.read(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (c) => AppScope(state: s, child: _DeviceSheet(mac: mac, host: context)),
  );
}

class _DeviceSheet extends StatefulWidget {
  final String mac;
  final BuildContext host; // the page under the sheet, still alive after it closes
  const _DeviceSheet({required this.mac, required this.host});

  @override
  State<_DeviceSheet> createState() => _DeviceSheetState();
}

class _DeviceSheetState extends State<_DeviceSheet> {
  late final TextEditingController _name;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: AppScope.read(context).aliases[widget.mac] ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final mac = widget.mac;
    final d = s.devices.where((x) => x.mac == mac).firstOrNull;
    final blocked = s.blocked.contains(mac);
    final profile = s.profiles.where((x) => x.macs.contains(mac)).firstOrNull;

    Widget info(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            SizedBox(width: 110, child: Text(k, style: TextStyle(color: p.muted, fontSize: 13))),
            Expanded(
              child: Text(v,
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.end,
                  style: TextStyle(fontWeight: FontWeight.w700, color: p.text, fontSize: 13)),
            ),
          ]),
        );

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(
            child: Container(
              width: 42,
              height: 4,
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(color: p.border, borderRadius: BorderRadius.circular(4)),
            ),
          ),
          Center(
            child: IconTile(blocked ? Icons.block_rounded : deviceIcon(d?.hostname ?? '', d?.interface ?? ''),
                color: blocked ? p.danger : p.primary, size: 64),
          ),
          const SizedBox(height: 10),
          Text(s.nameOf(mac, d?.hostname),
              textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Amiri', fontSize: 24, color: p.text)),
          const SizedBox(height: 10),
          AppCard(
            margin: EdgeInsets.zero,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Column(children: [
              info('الحالة', blocked ? 'محظور' : (d == null ? 'مش متصل' : 'متصل')),
              if (d != null) info('IP', d.ip),
              info('MAC', mac),
              if (d != null && d.hostname.isNotEmpty && d.hostname != '*') info('اسم الجهاز', d.hostname),
              if (d != null) info('الاتصال', d.interface == 'lan' ? 'كابل' : 'واي فاي'),
              if (profile != null) info('الملف', profile.name),
            ]),
          ),
          if (s.history.sessionsOf(mac).isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('سجل الاتصال', style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
            const SizedBox(height: 4),
            for (final se in s.history.sessionsOf(mac).take(5))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Icon(Icons.circle, size: 8, color: p.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${fmtAgo(DateTime.fromMillisecondsSinceEpoch(se.start))} ← ${fmtClock(DateTime.fromMillisecondsSinceEpoch(se.end))}'
                      '  (${Duration(milliseconds: se.end - se.start).inMinutes} د)',
                      style: TextStyle(color: p.muted, fontSize: 12.5),
                    ),
                  ),
                ]),
              ),
          ],
          const SizedBox(height: 14),
          TextField(
            controller: _name,
            decoration: InputDecoration(
              labelText: 'سمّي الجهاز (مثلاً: موبايل أحمد)',
              prefixIcon: const Icon(Icons.edit_rounded),
              suffixIcon: IconButton(
                icon: Icon(Icons.check_rounded, color: p.primary),
                onPressed: () async {
                  await s.rename(mac, _name.text);
                  await s.markKnown([mac]);
                  if (context.mounted) Navigator.pop(context);
                },
              ),
            ),
          ),
          if (!blocked) ...[
            const SizedBox(height: 16),
            Text('إيقاف مؤقت', style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final dur in const [Duration(minutes: 15), Duration(minutes: 30), Duration(hours: 1), Duration(hours: 2)])
                ActionChip(
                  avatar: Icon(Icons.timer_outlined, size: 17, color: p.primary),
                  label: Text(fmtDuration(dur)),
                  onPressed: () {
                    Navigator.pop(context);
                    toggleDevice(widget.host, s, mac, true, pauseFor: dur);
                  },
                ),
            ]),
            const SizedBox(height: 6),
            Text('النت بيرجع لوحده طول ما التطبيق شغال على نفس الشبكة.',
                style: TextStyle(color: p.muted, fontSize: 12)),
          ],
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              Icon(Icons.speed_rounded, color: p.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'تحديد سرعة الجهاز: الراوتر عنده الخاصية دي، بس لسه محتاج أعرف صيغة أمرها. هتتضاف في تحديث جاي.',
                  style: TextStyle(color: p.text, fontSize: 12.5, height: 1.5),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 16),
          PrimaryButton(
            label: blocked ? 'رجّع النت' : 'اقطع النت',
            icon: blocked ? Icons.wifi_rounded : Icons.block_rounded,
            danger: !blocked,
            onPressed: () {
              Navigator.pop(context);
              toggleDevice(widget.host, s, mac, !blocked);
            },
          ),
          if (s.isNew(mac)) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: () async {
                await s.markKnown([mac]);
                if (context.mounted) Navigator.pop(context);
              },
              child: const Text('ده جهاز معروف (موثوق)'),
            ),
          ],
        ]),
      ),
    );
  }
}

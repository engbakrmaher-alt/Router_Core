import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../router/router_adapter.dart';
import '../state.dart';
import '../prefs.dart';
import '../services/oui.dart';
import '../ui.dart';
import 'common.dart';
import 'shell.dart';
import '../l10n.dart';
import 'device_extras.dart';
import 'ribbon.dart';

enum _Filter { all, online, blocked, fresh }

class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  late _Filter _filter = _Filter.values[(AppScope.read(context).storage.readObject('ui')['devFilter'] as num?)?.toInt() ?? 0];
  String _q = '';
  final Set<String> _sel = {};

  void _toggleSel(String mac) => setState(() => _sel.contains(mac) ? _sel.remove(mac) : _sel.add(mac));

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
    }).toList()
      ..sort((a, b) => (s.favorites.contains(b.mac) ? 1 : 0) - (s.favorites.contains(a.mac) ? 1 : 0));

    final strangers = [for (final d in s.devices) if (s.isNew(d.mac) && !s.blocked.contains(d.mac) && !s.isMine(d)) d];

    return TabPage(
      icon: Icons.devices_outlined,
      title: tr('إدارة الأجهزة'),
      onRefresh: () => s.refresh(),
      actions: [
        IconButton(tooltip: tr('تحديث'), icon: Icon(Icons.refresh_rounded), onPressed: () => s.refresh()),
      ],
      children: [
        AppCard(
          margin: EdgeInsets.fromLTRB(12, 0, 12, 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextField(
            onChanged: (v) => setState(() => _q = v),
            decoration: InputDecoration(
              hintText: tr('دوّر بالاسم أو الـ IP أو الـ MAC'),
              prefixIcon: Icon(Icons.search_rounded),
              contentPadding: EdgeInsets.symmetric(vertical: 12),
            ),
          ),
        SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final f in _Filter.values)
              Padding(
                padding: EdgeInsetsDirectional.only(end: 8),
                child: ChoiceChip(
                  selected: _filter == f,
                  showCheckmark: false,
                  onSelected: (_) {
                    setState(() => _filter = f);
                    final st = AppScope.read(context).storage;
                    st.writeObject('ui', {...st.readObject('ui'), 'devFilter': f.index});
                  },
                  label: Text(switch (f) {
                    _Filter.all => trf('الكل {0}', [rows.length]),
                    _Filter.online => trf('متصل {0}', [s.online.length]),
                    _Filter.blocked => trf('محظور {0}', [s.blocked.length]),
                    _Filter.fresh => trf('جديد {0}', [s.unknownCount]),
                  }),
                ),
              ),
          ]),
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
              SizedBox(width: 10),
              Expanded(
                child: Text(trf('{0} جهاز غريب على الشبكة. لو مش عارفهم اقطع عنهم.', [strangers.length]),
                    style: TextStyle(color: p.text, height: 1.4)),
              ),
              TextButton(
                onPressed: () => _blockStrangers(context, s, strangers),
                child: Text(tr('احظرهم'), style: TextStyle(color: p.danger, fontWeight: FontWeight.w800)),
              ),
            ]),
          ),
        if (shown.isEmpty)
          Padding(
            padding: EdgeInsets.all(50),
            child: Column(children: [
              Icon(Icons.devices_other_rounded, size: 52, color: p.muted.withValues(alpha: 0.5)),
              SizedBox(height: 10),
              Text(tr('مفيش أجهزة هنا'), style: TextStyle(color: p.muted)),
            ]),
          ),
        if (_sel.isNotEmpty)
          AppCard(
            color: p.accentSoft,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(L('اخترت ${_sel.length} جهاز', '${_sel.length} selected'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text))),
                TextButton(onPressed: () => setState(_sel.clear), child: Text(L('إلغاء', 'Cancel'))),
              ]),
              Wrap(spacing: 8, runSpacing: 6, children: [
                ActionChip(avatar: Icon(Icons.block_rounded, size: 17, color: p.danger), label: Text(L('اقطع النت', 'Block')), onPressed: () => _bulk(context, s, true)),
                ActionChip(avatar: Icon(Icons.wifi_rounded, size: 17, color: p.success), label: Text(L('رجّع النت', 'Unblock')), onPressed: () => _bulk(context, s, false)),
                ActionChip(avatar: Icon(Icons.verified_rounded, size: 17, color: p.primary), label: Text(L('موثوقين', 'Trust')), onPressed: () async {
                  await s.markKnown(_sel);
                  setState(_sel.clear);
                }),
                ActionChip(avatar: Icon(Icons.star_rounded, size: 17, color: p.warning), label: Text(L('مفضلة', 'Favourite')), onPressed: () async {
                  for (final m in _sel) {
                    if (!s.favorites.contains(m)) await s.toggleFavorite(m);
                  }
                  setState(_sel.clear);
                }),
              ]),
            ]),
          ),
        LayoutBuilder(builder: (context, c) {
          final list = shown.isEmpty
              ? null
              : RibbonCard(
                  icon: Icons.devices_outlined,
                  title: L('أجهزة شبكتك', 'Your network devices'),
                  child: Column(children: [
                    for (final r in shown)
                      DeviceTile(flat: true, mac: r.mac, device: r.d, selected: _sel.isEmpty ? null : _sel.contains(r.mac), onSelect: () => _toggleSel(r.mac)),
                  ]),
                );
          final seen = _filter == _Filter.all && q.isEmpty && s.offlineKnown.isNotEmpty
              ? RibbonCard(
                  icon: Icons.history_rounded,
                  title: L('آخر ظهور', 'Last seen'),
                  child: Column(children: [
                    for (final (mac, at) in s.offlineKnown.take(15))
                      InkWell(
                        onTap: () => openDeviceSheet(context, mac),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.border))),
                          child: Row(children: [
                            IconTile(s.blocked.contains(mac) ? Icons.block_rounded : iconFor(s, mac), size: 38),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(s.nameOf(mac), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.text, fontWeight: FontWeight.w800)),
                                Text(L('غير متصل • ${fmtAgo(at)}', 'Offline • ${fmtAgo(at)}'), style: TextStyle(color: p.muted, fontSize: 12)),
                              ]),
                            ),
                            if (s.blocked.contains(mac))
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(10)),
                                child: Text(L('محظور', 'Blocked'), style: TextStyle(color: p.primary, fontWeight: FontWeight.w800, fontSize: 11.5)),
                              ),
                          ]),
                        ),
                      ),
                  ]),
                )
              : null;
          if (c.maxWidth >= 860 && list != null && seen != null) {
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: list), Expanded(child: seen)]);
          }
          return Column(children: [if (list != null) list, if (seen != null) seen]);
        }),
      ],
    );
  }

  Future<void> _bulk(BuildContext context, AppState s, bool block) async {
    final list = [..._sel];
    final ok = await confirmDialog(context, block ? L('قطع النت عن ${list.length} جهاز؟', 'Block ${list.length} devices?') : L('رجوع النت لـ ${list.length} جهاز؟', 'Unblock ${list.length} devices?'),
        list.map((m) => '• ${s.nameOf(m)}').join('\n'), danger: block);
    if (ok != true || !context.mounted) return;
    for (final m in list) {
      if (!context.mounted) return;
      await toggleDevice(context, s, m, block);
    }
    setState(_sel.clear);
  }

  Future<void> _blockStrangers(BuildContext context, AppState s, List<ConnectedDevice> list) async {
    final ok = await confirmDialog(
      context,
      tr('حظر الأجهزة الغريبة؟'),
      trf('هيتقطع النت عن {0} جهاز:\n{1}\n\nتقدر ترجّعهم من تبويب "محظور".', [list.length, list.map((d) => '• ${s.nameOf(d.mac, d.hostname)} (${d.ip})').join('\n')]),
      ok: tr('احظر'),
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
  final bool? selected; // non-null = selection mode
  final VoidCallback? onSelect;
  final bool flat; // a row inside a card instead of its own card
  const DeviceTile({super.key, required this.mac, this.device, this.selected, this.onSelect, this.flat = false});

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

    Widget wrap(Widget row) => flat
        ? InkWell(
            onTap: selected != null ? onSelect : () => openDeviceSheet(context, mac),
            child: Container(
              padding: EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: selected == true ? p.accentSoft : null,
                border: Border(bottom: BorderSide(color: p.border)),
              ),
              child: row,
            ),
          )
        : AppCard(
            color: selected == true ? p.accentSoft : null,
            padding: EdgeInsets.fromLTRB(14, 12, 8, 12),
            borderColor: blocked ? p.danger.withValues(alpha: 0.35) : null,
            onTap: selected != null ? onSelect : () => openDeviceSheet(context, mac),
            child: row,
          );
    return GestureDetector(
      onLongPress: onSelect,
      child: wrap(Row(children: [
        if (selected != null) Checkbox(value: selected, onChanged: (_) => onSelect?.call()),
        IconTile(blocked ? Icons.block_rounded : iconFor(s, mac, d?.hostname, d?.interface ?? ''), color: flat ? p.primary : color, size: flat ? 38 : 46),
        SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (s.favorites.contains(mac)) Padding(padding: const EdgeInsetsDirectional.only(end: 4), child: Icon(Icons.star_rounded, size: 17, color: p.warning)),
              Flexible(
                child: Text(s.nameOf(mac, d?.hostname),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: flat ? 15 : 16, fontWeight: FontWeight.w800, color: p.text)),
              ),
            ]),
            SizedBox(height: 3),
            Text(
              until != null
                  ? trf('موقوف لحد {0}', [fmtClock(DateTime.fromMillisecondsSinceEpoch(until))])
                  : (d == null ? tr('مش متصل دلوقتي') : [if (Prefs.pro.value) shownIp(d.ip), d.interface == 'lan' ? tr('كابل') : tr('واي فاي'), if (Oui.vendor(mac) != null) Oui.vendor(mac)!].join('  •  ')),
              style: TextStyle(color: p.muted, fontSize: 12.5),
            ),
            if (mine || fresh) ...[
              SizedBox(height: 6),
              Wrap(spacing: 6, children: [
                if (mine) Pill(tr('جهازك'), p.primary, icon: Icons.star_rounded),
                if (fresh) Pill(tr('جديد'), p.warning, icon: Icons.fiber_new_rounded),
              ]),
            ],
          ]),
        ),
        busy
            ? SizedBox(width: 52, height: 24, child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
            : Switch(value: !blocked, onChanged: (allow) => toggleDevice(context, s, mac, !allow)),
      ])),
    );
  }
}

Future<void> openDeviceSheet(BuildContext context, String mac) {
  final s = AppScope.read(context);
  if (MediaQuery.of(context).size.width >= 900) {
    // Desktop: a side panel next to the list instead of a bottom sheet
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'close',
      barrierColor: Colors.black26,
      pageBuilder: (c, a1, a2) => Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Material(
          color: context.pal.card,
          elevation: 8,
          child: SizedBox(
            width: 440,
            height: double.infinity,
            child: SafeArea(child: AppScope(state: s, child: _DeviceSheet(mac: mac, host: context))),
          ),
        ),
      ),
    );
  }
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

    Widget info(String k, String v) => GestureDetector(
        onLongPress: () {
          Clipboard.setData(ClipboardData(text: v));
          snack(context, L('اتنسخ: $v', 'Copied: $v'));
        },
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            SizedBox(width: 110, child: Text(k, style: TextStyle(color: p.muted, fontSize: 13))),
            Expanded(
              child: Text(v,
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.end,
                  style: TextStyle(fontWeight: FontWeight.w700, color: p.text, fontSize: 13)),
            ),
          ]),
        ));

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(
            child: Container(
              width: 42,
              height: 4,
              margin: EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(color: p.border, borderRadius: BorderRadius.circular(4)),
            ),
          ),
          Center(
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => _pickIcon(context, s, mac),
              child: Stack(children: [
                IconTile(blocked ? Icons.block_rounded : iconFor(s, mac, d?.hostname, d?.interface ?? ''),
                    color: blocked ? p.danger : p.primary, size: 64),
                PositionedDirectional(
                  end: 0,
                  bottom: 0,
                  child: CircleAvatar(radius: 11, backgroundColor: p.card, child: Icon(Icons.edit_rounded, size: 13, color: p.primary)),
                ),
              ]),
            ),
          ),
          SizedBox(height: 10),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Flexible(
              child: Text(s.nameOf(mac, d?.hostname),
                  textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 24, color: p.text)),
            ),
            IconButton(
              tooltip: L('مفضل', 'Favourite'),
              onPressed: () => s.toggleFavorite(mac),
              icon: Icon(s.favorites.contains(mac) ? Icons.star_rounded : Icons.star_outline_rounded, color: p.warning),
            ),
          ]),
          Text('${kindLabel(iconFor(s, mac, d?.hostname, d?.interface ?? ''))}${Oui.label(mac) != null ? '  •  ${Oui.label(mac)}' : ''}',
              textAlign: TextAlign.center, style: TextStyle(color: p.muted, fontSize: 13)),
          SizedBox(height: 10),
          AppCard(
            margin: EdgeInsets.zero,
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Column(children: [
              info(tr('الحالة'), blocked ? tr('محظور') : (d == null ? tr('مش متصل') : tr('متصل'))),
              if (d != null) info('IP', shownIp(d.ip)),
              if (Prefs.pro.value) info('MAC', shownMac(mac)),
              if (s.connectedFor(mac) != null && d != null) info(L('متصل من', 'Connected for'), fmtLength(s.connectedFor(mac)!)),
              if (s.stations[mac]?.rssi != null) info(L('قوة الإشارة', 'Signal'), '${s.stations[mac]!.rssi} dBm (${signalWord(s.stations[mac]!.rssi!)})'),
              if ((s.rssiHistory[mac]?.length ?? 0) > 2)
                info(L('الإشارة (الجلسة دي)', 'Signal (this session)'),
                    'min ${s.rssiHistory[mac]!.reduce((a, b) => a < b ? a : b)} / max ${s.rssiHistory[mac]!.reduce((a, b) => a > b ? a : b)} dBm'),
              if (s.stations[mac]?.rateMbps != null) info(L('سرعة الربط', 'Link rate'), '${s.stations[mac]!.rateMbps} Mbps'),
              if (s.stations[mac] != null) info(L('التردد', 'Band'), '${s.stations[mac]!.band} GHz'),
              if (Prefs.pro.value && d != null && d.hostname.isNotEmpty && d.hostname != '*') info(tr('اسم الجهاز'), d.hostname),
              if (d != null) info(tr('الاتصال'), d.interface == 'lan' ? tr('كابل') : tr('واي فاي')),
              if (profile != null) info(tr('الملف'), profile.name),
            ]),
          ),
          if (s.history.sessionsOf(mac).isNotEmpty) ...[
            SizedBox(height: 12),
            Text(tr('سجل الاتصال'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
            SizedBox(height: 4),
            for (final se in s.history.sessionsOf(mac).take(5))
              Padding(
                padding: EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Icon(Icons.circle, size: 8, color: p.accent),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      trf('{0} ← {1}  ({2} د)', [fmtAgo(DateTime.fromMillisecondsSinceEpoch(se.start)), fmtClock(DateTime.fromMillisecondsSinceEpoch(se.end)), Duration(milliseconds: se.end - se.start).inMinutes]),
                      style: TextStyle(color: p.muted, fontSize: 12.5),
                    ),
                  ),
                ]),
              ),
          ],
          SizedBox(height: 14),
          TextField(
            controller: _name,
            decoration: InputDecoration(
              labelText: tr('سمّي الجهاز (مثلاً: موبايل أحمد)'),
              prefixIcon: Icon(Icons.edit_rounded),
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
            SizedBox(height: 16),
            Text(tr('إيقاف مؤقت'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
            SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final dur in [Duration(minutes: 15), Duration(minutes: 30), Duration(hours: 1), Duration(hours: 2)])
                ActionChip(
                  avatar: Icon(Icons.timer_outlined, size: 17, color: p.primary),
                  label: Text(fmtDuration(dur)),
                  onPressed: () {
                    Navigator.pop(context);
                    toggleDevice(widget.host, s, mac, true, pauseFor: dur);
                  },
                ),
            ]),
            SizedBox(height: 6),
            Text(tr('النت بيرجع لوحده طول ما التطبيق شغال على نفس الشبكة.'),
                style: TextStyle(color: p.muted, fontSize: 12)),
          ],
          SizedBox(height: 14),
          Container(
            padding: EdgeInsets.all(12),
            decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              Icon(Icons.speed_rounded, color: p.primary),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('تحديد سرعة الجهاز: الراوتر عنده الخاصية دي، بس لسه محتاج أعرف صيغة أمرها. هتتضاف في تحديث جاي.'),
                  style: TextStyle(color: p.text, fontSize: 12.5, height: 1.5),
                ),
              ),
            ]),
          ),
          SizedBox(height: 12),
          DeviceExtrasSection(mac: mac),
          SizedBox(height: 16),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: s.neverBlock.contains(mac),
            onChanged: (_) => s.toggleNeverBlock(mac),
            title: Text(L('جهاز مهم: القواعد التلقائية متقطعش عنه', 'Essential device: automation never cuts it'), style: const TextStyle(fontSize: 14)),
            subtitle: Text(L('للأجهزة الشغل أو الطوارئ', 'For work or emergency devices'), style: TextStyle(color: p.muted, fontSize: 12)),
          ),
          PrimaryButton(
            label: blocked ? tr('رجّع النت') : tr('اقطع النت'),
            icon: blocked ? Icons.wifi_rounded : Icons.block_rounded,
            danger: !blocked,
            onPressed: () {
              Navigator.pop(context);
              toggleDevice(widget.host, s, mac, !blocked);
            },
          ),
          if (s.isNew(mac)) ...[
            SizedBox(height: 8),
            TextButton(
              onPressed: () async {
                await s.markKnown([mac]);
                if (context.mounted) Navigator.pop(context);
              },
              child: Text(tr('ده جهاز معروف (موثوق)')),
            ),
          ],
        ]),
      ),
    );
  }
}


String fmtLength(Duration d) {
  if (d.inDays > 0) return L('${d.inDays} يوم ${d.inHours % 24} س', '${d.inDays}d ${d.inHours % 24}h');
  if (d.inHours > 0) return L('${d.inHours} س ${d.inMinutes % 60} د', '${d.inHours}h ${d.inMinutes % 60}m');
  return L('${d.inMinutes} دقيقة', '${d.inMinutes} min');
}

String signalWord(int rssi) => rssi >= -55
    ? L('ممتازة', 'excellent')
    : rssi >= -67
        ? L('كويسة', 'good')
        : rssi >= -75
            ? L('متوسطة', 'fair')
            : L('ضعيفة', 'weak');

Future<void> _pickIcon(BuildContext context, AppState s, String mac) async {
  final p = context.pal;
  final r = await showModalBottomSheet<int>(
    context: context,
    builder: (c) => Padding(
      padding: const EdgeInsets.all(20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(L('اختار أيقونة الجهاز', 'Choose an icon'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 22, color: p.text)),
        const SizedBox(height: 12),
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (var i = 0; i < kDeviceIcons.length; i++)
            InkWell(onTap: () => Navigator.pop(c, i), child: IconTile(kDeviceIcons[i], size: 52)),
        ]),
        const SizedBox(height: 10),
        TextButton(onPressed: () => Navigator.pop(c, -1), child: Text(L('تلقائي', 'Automatic'))),
      ]),
    ),
  );
  if (r == null) return;
  await s.setIcon(mac, r < 0 ? null : r);
}

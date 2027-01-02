import 'package:flutter/material.dart';

import '../router/router_adapter.dart';
import '../state.dart';
import '../prefs.dart';
import '../ui.dart';
import 'common.dart';
import 'shell.dart';
import '../l10n.dart';

const kAvatars = [
  Icons.face_rounded,
  Icons.face_3_rounded,
  Icons.face_6_rounded,
  Icons.child_care_rounded,
  Icons.elderly_rounded,
  Icons.person_rounded,
  Icons.groups_rounded,
  Icons.work_rounded,
];

/// Parental controls: family profiles, schedules and "pause internet".
class FamilyScreen extends StatelessWidget {
  const FamilyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final allPaused = s.profiles.isNotEmpty && s.profiles.every((x) => x.paused);

    return TabPage(
      icon: Icons.family_restroom_outlined,
      title: tr('الرقابة الأبوية'),
      actions: [EventsButton()],
      onRefresh: () => s.refresh(),
      children: [
        PageHeading(tr('تحكم'), tr('اعمل ملف لكل فرد، حط أجهزته فيه، وحدد مواعيد النت.'), highlight: tr('العيلة')),
        AppCard(
          child: Row(children: [
            IconTile(Icons.pause_circle_filled_rounded, color: allPaused ? p.danger : p.primary),
            SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('إيقاف النت للعيلة'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text, fontSize: 15.5)),
                Text(allPaused ? tr('النت موقوف عن كل الملفات') : tr('وقّف النت عن كل أجهزة الملفات مرة واحدة'),
                    style: TextStyle(color: p.muted, fontSize: 12.5)),
              ]),
            ),
            Switch(
              value: allPaused,
              onChanged: s.profiles.isEmpty
                  ? null
                  : (v) async {
                      for (final x in s.profiles) {
                        x.paused = v;
                      }
                      await s.saveProfiles();
                      await _apply(context, s);
                    },
            ),
          ]),
        ),
        AppCard(
          child: Column(children: [
            Row(children: [
              IconTile(s.automationPaused ? Icons.play_circle_rounded : Icons.pause_circle_outline_rounded, color: s.automationPaused ? p.warning : p.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(L('إيقاف كل القواعد التلقائية', 'Pause all automation'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                  Text(L('المواعيد والحدود مش هتطبق لحد ما ترجعها، ومن غير ما تتمسح', 'Schedules and limits stop until resumed, nothing is deleted'),
                      style: TextStyle(color: p.muted, fontSize: 12.5)),
                ]),
              ),
              Switch(value: s.automationPaused, onChanged: s.setAutomationPaused),
            ]),
            const Divider(),
            Row(children: [
              Expanded(
                child: TextButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AppScope(state: s, child: const WeekCalendarScreen()))),
                  icon: const Icon(Icons.calendar_view_week_rounded),
                  label: Text(L('التقويم الأسبوعي', 'Weekly calendar')),
                ),
              ),
              Expanded(
                child: TextButton.icon(
                  onPressed: () => _holidays(context, s),
                  icon: const Icon(Icons.beach_access_rounded),
                  label: Text(L('الإجازات (${s.holidays.length})', 'Holidays (${s.holidays.length})')),
                ),
              ),
            ]),
            Builder(builder: (context) {
              final off = s.wantedOff;
              return Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                    off.isEmpty
                        ? L('دلوقتي: القواعد مش قافلة النت عن أي جهاز', 'Right now: rules are not cutting any device')
                        : L('دلوقتي: القواعد قافلة النت عن ${off.map(s.nameOf).join('، ')}', 'Right now: rules cut ${off.map(s.nameOf).join(', ')}'),
                    style: TextStyle(color: p.muted, fontSize: 12.5)),
              );
            }),
          ]),
        ),
        SectionTitle(tr('ملفات العيلة'),
            trailing: TextButton.icon(
              onPressed: () => _editProfile(context, s, null),
              icon: Icon(Icons.add_rounded),
              label: Text(tr('ملف جديد')),
            )),
        if (s.profiles.isEmpty)
          AppCard(
            onTap: () => _editProfile(context, s, null),
            child: Column(children: [
              Icon(Icons.family_restroom_rounded, size: 48, color: p.primary.withValues(alpha: 0.6)),
              SizedBox(height: 8),
              Text(tr('ابدأ بملف لكل فرد (مثلاً: أحمد، الأولاد)'), style: TextStyle(color: p.text)),
              SizedBox(height: 4),
              Text(tr('بعدين حط أجهزته وحدد مواعيد النوم والمذاكرة'), style: TextStyle(color: p.muted, fontSize: 12.5)),
            ]),
          ),
        for (final pr in s.profiles) _ProfileCard(profile: pr),
        Padding(
          padding: EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.info_outline_rounded, size: 18, color: p.muted),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                tr('المواعيد بيطبقها التطبيق نفسه: لازم يكون شغال على نفس الشبكة. الأضمن تسيب نسخة الويندوز مفتوحة على كمبيوتر في الشبكة. الموبايل ممكن يوقف التطبيق وهو في الخلفية.'),
                style: TextStyle(color: p.muted, fontSize: 12, height: 1.6),
              ),
            ),
          ]),
        ),
      ],
    );
  }
}

Future<void> _apply(BuildContext context, AppState s) async {
  try {
    await s.applySchedulesNow();
  } on RouterException catch (e) {
    if (context.mounted) snack(context, e.message, error: true);
  }
}

class _ProfileCard extends StatelessWidget {
  final Profile profile;
  const _ProfileCard({required this.profile});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final pr = profile;
    final rule = s.activeRuleFor(pr);
    final off = rule != null;
    return AppCard(
      onTap: () => _editProfile(context, s, pr),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: p.accentSoft,
            child: Icon(kAvatars[pr.avatar % kAvatars.length], color: p.primary),
          ),
          SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(pr.name, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16.5, color: p.text)),
              Text(trf('{0} جهاز  •  {1} موعد', [pr.macs.length, pr.schedules.length]) +
                  (pr.dailyMinutes > 0 ? L('  •  النهارده ${s.minutesToday(pr)} من ${pr.dailyMinutes} د', '  •  today ${s.minutesToday(pr)}/${pr.dailyMinutes} min') : ''),
                  style: TextStyle(color: p.muted, fontSize: 12.5)),
            ]),
          ),
          Pill(off ? trf('النت مقفول: {0}', [rule]) : tr('النت شغال'), off ? p.danger : p.success, dot: true),
        ]),
        SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () async {
                pr.paused = !pr.paused;
                await s.saveProfiles();
                if (context.mounted) await _apply(context, s);
              },
              icon: Icon(pr.paused ? Icons.play_arrow_rounded : Icons.pause_rounded),
              label: Text(pr.paused ? tr('رجّع النت') : tr('وقّف النت')),
            ),
          ),
          SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _editSchedule(context, s, pr, null),
              icon: Icon(Icons.schedule_rounded),
              label: Text(tr('موعد جديد')),
            ),
          ),
        ]),
        if (pr.extraUntil > DateTime.now().millisecondsSinceEpoch)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Pill(L('وقت إضافي لحد ${fmtClock(DateTime.fromMillisecondsSinceEpoch(pr.extraUntil))}', 'Extra time until ${fmtClock(DateTime.fromMillisecondsSinceEpoch(pr.extraUntil))}'), p.success, icon: Icons.more_time_rounded),
          ),
        if (off)
          Wrap(spacing: 6, children: [
            for (final m in const [15, 30, 60])
              ActionChip(
                avatar: const Icon(Icons.more_time_rounded, size: 17),
                label: Text(L('+$m د', '+$m min')),
                onPressed: () => s.giveExtraTime(pr, Duration(minutes: m)),
              ),
          ]),
        for (final (a, b) in s.conflictsOf(pr))
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(children: [
              Icon(Icons.warning_amber_rounded, size: 17, color: p.warning),
              const SizedBox(width: 6),
              Expanded(
                child: Text(L('"${a.name}" و"${b.name}" متداخلين. الأولوية: النت بيتقفل لو أي واحد فيهم شغال.', '"${a.name}" and "${b.name}" overlap. Priority: internet is off if either is active.'),
                    style: TextStyle(color: p.warning, fontSize: 12)),
              ),
            ]),
          ),
        if (pr.schedules.isNotEmpty) ...[
          SizedBox(height: 8),
          for (final sc in pr.schedules)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(
                sc.name.contains(tr('نوم')) ? Icons.bedtime_rounded : Icons.school_rounded,
                color: sc.enabled ? p.primary : p.muted,
              ),
              title: Text(sc.name, style: TextStyle(fontWeight: FontWeight.w700, color: p.text)),
              subtitle: Text('${fmtDays(sc.days)}  •  ${fmtMinutes(sc.start)} ← ${fmtMinutes(sc.end)}',
                  style: TextStyle(color: p.muted, fontSize: 12)),
              trailing: Switch(
                value: sc.enabled,
                onChanged: (v) async {
                  sc.enabled = v;
                  await s.saveProfiles();
                  if (context.mounted) await _apply(context, s);
                },
              ),
              onTap: () => _editSchedule(context, s, pr, sc),
            ),
        ],
      ]),
    );
  }
}

Future<void> _editProfile(BuildContext context, AppState s, Profile? existing) async {
  final name = TextEditingController(text: existing?.name ?? '');
  var avatar = existing?.avatar ?? 0;
  var dailyMin = existing?.dailyMinutes ?? 0;
  final macs = <String>{...?existing?.macs};
  final p = context.pal;
  final all = <String>{...s.devices.map((d) => d.mac), ...s.blocked, ...macs}.toList();

  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(c).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(existing == null ? tr('ملف جديد') : tr('تعديل الملف'),
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 24, color: p.text)),
            SizedBox(height: 12),
            TextField(
              controller: name,
              decoration: InputDecoration(labelText: tr('الاسم'), prefixIcon: Icon(Icons.badge_outlined)),
            ),
            SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (var i = 0; i < kAvatars.length; i++)
                InkWell(
                  onTap: () => set(() => avatar = i),
                  borderRadius: BorderRadius.circular(30),
                  child: CircleAvatar(
                    radius: 22,
                    backgroundColor: avatar == i ? p.header : p.accentSoft,
                    child: Icon(kAvatars[i], color: avatar == i ? Colors.white : p.primary),
                  ),
                ),
            ]),
            SizedBox(height: 14),
            Text(L('وقت النت في اليوم', 'Daily internet time'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final m in const [0, 60, 120, 180, 240, 360])
                ChoiceChip(
                  label: Text(m == 0 ? L('من غير حد', 'No limit') : L('${m ~/ 60} ساعة', '${m ~/ 60} h')),
                  selected: dailyMin == m,
                  showCheckmark: false,
                  onSelected: (_) => set(() => dailyMin = m),
                ),
            ]),
            const SizedBox(height: 14),
            Text(tr('الأجهزة'), style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
            if (all.isEmpty) Text(tr('مفيش أجهزة متصلة دلوقتي'), style: TextStyle(color: p.muted)),
            for (final m in all)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: macs.contains(m),
                onChanged: (v) => set(() => v == true ? macs.add(m) : macs.remove(m)),
                title: Text(s.nameOf(m)),
                subtitle: Text(m, textDirection: TextDirection.ltr, style: TextStyle(color: p.muted, fontSize: 11.5)),
                secondary: Icon(deviceIcon(s.devices.where((d) => d.mac == m).firstOrNull?.hostname ?? '', ''),
                    color: p.primary),
              ),
            SizedBox(height: 12),
            PrimaryButton(
              label: tr('حفظ'),
              icon: Icons.check_rounded,
              onPressed: () {
                if (name.text.trim().isEmpty) return;
                Navigator.pop(c, true);
              },
            ),
            if (existing != null)
              TextButton(
                onPressed: () async {
                  s.profiles.remove(existing);
                  existing.macs.clear();
                  existing.paused = false;
                  await s.saveProfiles();
                  if (c.mounted) Navigator.pop(c, false);
                },
                child: Text(tr('امسح الملف'), style: TextStyle(color: p.danger)),
              ),
          ]),
        ),
      ),
    ),
  );
  if (saved == true) {
    final pr = existing ?? Profile(id: '${DateTime.now().microsecondsSinceEpoch}', name: '');
    pr.name = name.text.trim();
    pr.avatar = avatar;
    pr.dailyMinutes = dailyMin;
    pr.macs = macs.toList();
    if (existing == null) s.profiles.add(pr);
    await s.saveProfiles();
  }
  if (context.mounted) await _apply(context, s);
}

Future<void> _editSchedule(BuildContext context, AppState s, Profile pr, Schedule? existing) async {
  final p = context.pal;
  final name = TextEditingController(text: existing?.name ?? tr('وقت النوم'));
  var days = <int>{...(existing?.days ?? [1, 2, 3, 4, 5, 6, 7])};
  var start = existing?.start ?? 22 * 60;
  var end = existing?.end ?? 7 * 60;
  var holidayOff = existing?.holidayOff ?? false;
  String? from = existing?.from, to = existing?.to;

  Future<int?> pick(BuildContext c, int v) async {
    final t = await showTimePicker(context: c, initialTime: TimeOfDay(hour: v ~/ 60, minute: v % 60));
    return t == null ? null : t.hour * 60 + t.minute;
  }

  final res = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(c).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('موعد قفل النت'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 24, color: p.text)),
          SizedBox(height: 4),
          Text(trf('النت هيتقفل عن أجهزة "{0}" في الوقت ده', [pr.name]), style: TextStyle(color: p.muted, fontSize: 12.5)),
          SizedBox(height: 12),
          Wrap(spacing: 8, children: [
            for (final preset in [
              (tr('وقت النوم'), [1, 2, 3, 4, 5, 6, 7], 22 * 60, 7 * 60),
              (tr('أيام الدراسة'), [7, 1, 2, 3, 4], 8 * 60, 14 * 60),
              (tr('وقت المذاكرة'), [7, 1, 2, 3, 4], 17 * 60, 20 * 60),
            ])
              ActionChip(
                label: Text(preset.$1),
                onPressed: () => set(() {
                  name.text = preset.$1;
                  days = {...preset.$2};
                  start = preset.$3;
                  end = preset.$4;
                }),
              ),
          ]),
          SizedBox(height: 12),
          TextField(controller: name, decoration: InputDecoration(labelText: tr('اسم الموعد'))),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: holidayOff,
            onChanged: (v) => set(() => holidayOff = v),
            title: Text(L('ميشتغلش في الإجازات', 'Skip on holidays')),
          ),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () async {
                  final d = await showDatePicker(context: c, firstDate: DateTime(2024), lastDate: DateTime(2035), initialDate: DateTime.now());
                  set(() => from = d == null ? null : _day(d));
                },
                child: Text(from == null ? L('من تاريخ (اختياري)', 'From date (optional)') : from!),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: () async {
                  final d = await showDatePicker(context: c, firstDate: DateTime(2024), lastDate: DateTime(2035), initialDate: DateTime.now());
                  set(() => to = d == null ? null : _day(d));
                },
                child: Text(to == null ? L('لحد تاريخ (اختياري)', 'To date (optional)') : to!),
              ),
            ),
          ]),
          SizedBox(height: 12),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final d in [6, 7, 1, 2, 3, 4, 5])
              FilterChip(
                selected: days.contains(d),
                showCheckmark: false,
                label: Text(kDayNames[d]!),
                onSelected: (v) => set(() => v ? days.add(d) : days.remove(d)),
              ),
          ]),
          SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () async {
                  final v = await pick(c, start);
                  if (v != null) set(() => start = v);
                },
                child: Text(trf('من {0}', [fmtMinutes(start)])),
              ),
            ),
            SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: () async {
                  final v = await pick(c, end);
                  if (v != null) set(() => end = v);
                },
                child: Text(trf('لحد {0}', [fmtMinutes(end)])),
              ),
            ),
          ]),
          SizedBox(height: 16),
          PrimaryButton(
            label: tr('حفظ'),
            icon: Icons.check_rounded,
            onPressed: () {
              if (days.isNotEmpty && start != end) Navigator.pop(c, 'save');
            },
          ),
          if (existing != null)
            TextButton(
              onPressed: () => Navigator.pop(c, 'delete'),
              child: Text(tr('امسح الموعد'), style: TextStyle(color: p.danger)),
            ),
        ]),
      ),
    ),
  );
  if (res == 'save') {
    final sc = existing ?? Schedule(name: '', days: [], start: 0, end: 0);
    sc
      ..name = name.text.trim().isEmpty ? tr('موعد') : name.text.trim()
      ..days = days.toList()
      ..start = start
      ..end = end
      ..holidayOff = holidayOff
      ..from = from
      ..to = to;
    if (existing == null) pr.schedules.add(sc);
  } else if (res == 'delete' && existing != null) {
    pr.schedules.remove(existing);
  } else {
    return;
  }
  await s.saveProfiles();
  if (context.mounted) await _apply(context, s);
}


String _day(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

Future<void> _holidays(BuildContext context, AppState s) async {
  final days = {...s.holidays};
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(L('الإجازات الرسمية والدراسية', 'Holidays'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 22, color: c.pal.text)),
          Text(L('المواعيد اللي عليها "ميشتغلش في الإجازات" مش هتتطبق في الأيام دي.', 'Schedules marked "Skip on holidays" won\'t run on these days.'), style: TextStyle(color: c.pal.muted, fontSize: 12.5)),
          const SizedBox(height: 10),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final d in days.toList()..sort()) InputChip(label: Text(d), onDeleted: () => set(() => days.remove(d))),
          ]),
          const SizedBox(height: 10),
          PrimaryButton(
            outlined: true,
            label: L('أضف يوم أو فترة', 'Add a day or range'),
            icon: Icons.add_rounded,
            onPressed: () async {
              final r = await showDateRangePicker(context: c, firstDate: DateTime(2024), lastDate: DateTime(2035));
              if (r == null) return;
              set(() {
                for (var d = r.start; !d.isAfter(r.end); d = d.add(const Duration(days: 1))) {
                  days.add(_day(d));
                }
              });
            },
          ),
          const SizedBox(height: 8),
          PrimaryButton(label: L('حفظ', 'Save'), onPressed: () async {
            await s.setHolidays(days);
            if (c.mounted) Navigator.pop(c);
          }),
        ]),
      ),
    ),
  );
}

/// Week grid: which hours each profile has internet (green) or not.
class WeekCalendarScreen extends StatelessWidget {
  const WeekCalendarScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final order = [for (var i = 0; i < 7; i++) ((Prefs.weekStart - 1 + i) % 7) + 1];
    final monday = DateTime.now().subtract(Duration(days: DateTime.now().weekday - 1));
    return SubPage(
      title: L('التقويم الأسبوعي', 'Weekly calendar'),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        if (s.profiles.isEmpty) Padding(padding: const EdgeInsets.all(30), child: Center(child: Text(L('اعمل ملف عيلة الأول', 'Create a family profile first'), style: TextStyle(color: p.muted)))),
        for (final pr in s.profiles) ...[
          Padding(padding: const EdgeInsets.fromLTRB(6, 14, 6, 6), child: Text(pr.name, style: TextStyle(fontWeight: FontWeight.w800, color: p.text, fontSize: 16))),
          AppCard(
            margin: EdgeInsets.zero,
            padding: const EdgeInsets.all(8),
            child: Column(children: [
              Row(children: [
                const SizedBox(width: 44),
                for (final h in const [0, 6, 12, 18]) Expanded(child: Text('$h', style: TextStyle(fontSize: 10, color: p.muted))),
              ]),
              for (final wd in order)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(children: [
                    SizedBox(width: 44, child: Text(kDayNames[wd]!, style: TextStyle(fontSize: 12, color: p.text))),
                    for (var h = 0; h < 24; h++)
                      Expanded(
                        child: Container(
                          height: 16,
                          margin: const EdgeInsets.symmetric(horizontal: 0.5),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(2),
                            color: pr.schedules.any((sc) => sc.activeAt(DateTime(monday.year, monday.month, monday.day + wd - 1, h, 30)))
                                ? p.danger.withValues(alpha: 0.75)
                                : p.accent.withValues(alpha: 0.55),
                          ),
                        ),
                      ),
                  ]),
                ),
            ]),
          ),
        ],
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Container(width: 12, height: 12, color: p.accent.withValues(alpha: 0.55)),
            const SizedBox(width: 6),
            Text(L('النت متاح', 'Allowed'), style: TextStyle(color: p.muted, fontSize: 12)),
            const SizedBox(width: 16),
            Container(width: 12, height: 12, color: p.danger.withValues(alpha: 0.75)),
            const SizedBox(width: 6),
            Text(L('النت مقفول', 'Blocked'), style: TextStyle(color: p.muted, fontSize: 12)),
          ]),
        ),
      ]),
    );
  }
}

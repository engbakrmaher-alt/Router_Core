import 'package:flutter/material.dart';

import '../router/router_adapter.dart';
import '../state.dart';
import '../ui.dart';
import 'common.dart';
import 'shell.dart';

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
      title: 'الرقابة الأبوية',
      actions: const [EventsButton()],
      onRefresh: () => s.refresh(),
      children: [
        PageHeading('تحكم', 'اعمل ملف لكل فرد، حط أجهزته فيه، وحدد مواعيد النت.', highlight: 'العيلة'),
        AppCard(
          child: Row(children: [
            IconTile(Icons.pause_circle_filled_rounded, color: allPaused ? p.danger : p.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('إيقاف النت للعيلة', style: TextStyle(fontWeight: FontWeight.w800, color: p.text, fontSize: 15.5)),
                Text(allPaused ? 'النت موقوف عن كل الملفات' : 'وقّف النت عن كل أجهزة الملفات مرة واحدة',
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
        SectionTitle('ملفات العيلة',
            trailing: TextButton.icon(
              onPressed: () => _editProfile(context, s, null),
              icon: const Icon(Icons.add_rounded),
              label: const Text('ملف جديد'),
            )),
        if (s.profiles.isEmpty)
          AppCard(
            onTap: () => _editProfile(context, s, null),
            child: Column(children: [
              Icon(Icons.family_restroom_rounded, size: 48, color: p.primary.withValues(alpha: 0.6)),
              const SizedBox(height: 8),
              Text('ابدأ بملف لكل فرد (مثلاً: أحمد، الأولاد)', style: TextStyle(color: p.text)),
              const SizedBox(height: 4),
              Text('بعدين حط أجهزته وحدد مواعيد النوم والمذاكرة', style: TextStyle(color: p.muted, fontSize: 12.5)),
            ]),
          ),
        for (final pr in s.profiles) _ProfileCard(profile: pr),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.info_outline_rounded, size: 18, color: p.muted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'المواعيد بيطبقها التطبيق نفسه: لازم يكون شغال على نفس الشبكة. '
                'الأضمن تسيب نسخة الويندوز مفتوحة على كمبيوتر في الشبكة. '
                'الموبايل ممكن يوقف التطبيق وهو في الخلفية.',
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
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(pr.name, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16.5, color: p.text)),
              Text('${pr.macs.length} جهاز  •  ${pr.schedules.length} موعد', style: TextStyle(color: p.muted, fontSize: 12.5)),
            ]),
          ),
          Pill(off ? 'النت مقفول: $rule' : 'النت شغال', off ? p.danger : p.success, dot: true),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () async {
                pr.paused = !pr.paused;
                await s.saveProfiles();
                if (context.mounted) await _apply(context, s);
              },
              icon: Icon(pr.paused ? Icons.play_arrow_rounded : Icons.pause_rounded),
              label: Text(pr.paused ? 'رجّع النت' : 'وقّف النت'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _editSchedule(context, s, pr, null),
              icon: const Icon(Icons.schedule_rounded),
              label: const Text('موعد جديد'),
            ),
          ),
        ]),
        if (pr.schedules.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final sc in pr.schedules)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(
                sc.name.contains('نوم') ? Icons.bedtime_rounded : Icons.school_rounded,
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
            Text(existing == null ? 'ملف جديد' : 'تعديل الملف',
                style: TextStyle(fontFamily: 'Amiri', fontSize: 24, color: p.text)),
            const SizedBox(height: 12),
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'الاسم', prefixIcon: Icon(Icons.badge_outlined)),
            ),
            const SizedBox(height: 12),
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
            const SizedBox(height: 14),
            Text('الأجهزة', style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
            if (all.isEmpty) Text('مفيش أجهزة متصلة دلوقتي', style: TextStyle(color: p.muted)),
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
            const SizedBox(height: 12),
            PrimaryButton(
              label: 'حفظ',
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
                child: Text('امسح الملف', style: TextStyle(color: p.danger)),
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
    pr.macs = macs.toList();
    if (existing == null) s.profiles.add(pr);
    await s.saveProfiles();
  }
  if (context.mounted) await _apply(context, s);
}

Future<void> _editSchedule(BuildContext context, AppState s, Profile pr, Schedule? existing) async {
  final p = context.pal;
  final name = TextEditingController(text: existing?.name ?? 'وقت النوم');
  var days = <int>{...(existing?.days ?? const [1, 2, 3, 4, 5, 6, 7])};
  var start = existing?.start ?? 22 * 60;
  var end = existing?.end ?? 7 * 60;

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
          Text('موعد قفل النت', style: TextStyle(fontFamily: 'Amiri', fontSize: 24, color: p.text)),
          const SizedBox(height: 4),
          Text('النت هيتقفل عن أجهزة "${pr.name}" في الوقت ده', style: TextStyle(color: p.muted, fontSize: 12.5)),
          const SizedBox(height: 12),
          Wrap(spacing: 8, children: [
            for (final preset in const [
              ('وقت النوم', [1, 2, 3, 4, 5, 6, 7], 22 * 60, 7 * 60),
              ('أيام الدراسة', [7, 1, 2, 3, 4], 8 * 60, 14 * 60),
              ('وقت المذاكرة', [7, 1, 2, 3, 4], 17 * 60, 20 * 60),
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
          const SizedBox(height: 12),
          TextField(controller: name, decoration: const InputDecoration(labelText: 'اسم الموعد')),
          const SizedBox(height: 12),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final d in const [6, 7, 1, 2, 3, 4, 5])
              FilterChip(
                selected: days.contains(d),
                showCheckmark: false,
                label: Text(kDayNames[d]!),
                onSelected: (v) => set(() => v ? days.add(d) : days.remove(d)),
              ),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () async {
                  final v = await pick(c, start);
                  if (v != null) set(() => start = v);
                },
                child: Text('من ${fmtMinutes(start)}'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: () async {
                  final v = await pick(c, end);
                  if (v != null) set(() => end = v);
                },
                child: Text('لحد ${fmtMinutes(end)}'),
              ),
            ),
          ]),
          const SizedBox(height: 16),
          PrimaryButton(
            label: 'حفظ',
            icon: Icons.check_rounded,
            onPressed: () {
              if (days.isNotEmpty && start != end) Navigator.pop(c, 'save');
            },
          ),
          if (existing != null)
            TextButton(
              onPressed: () => Navigator.pop(c, 'delete'),
              child: Text('امسح الموعد', style: TextStyle(color: p.danger)),
            ),
        ]),
      ),
    ),
  );
  if (res == 'save') {
    final sc = existing ?? Schedule(name: '', days: [], start: 0, end: 0);
    sc
      ..name = name.text.trim().isEmpty ? 'موعد' : name.text.trim()
      ..days = days.toList()
      ..start = start
      ..end = end;
    if (existing == null) pr.schedules.add(sc);
  } else if (res == 'delete' && existing != null) {
    pr.schedules.remove(existing);
  } else {
    return;
  }
  await s.saveProfiles();
  if (context.mounted) await _apply(context, s);
}

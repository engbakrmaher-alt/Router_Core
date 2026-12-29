import 'package:flutter/material.dart';

import '../ui.dart';
import 'common.dart';
import 'ussd_screen.dart';
import '../l10n.dart';

class UsageScreen extends StatelessWidget {
  const UsageScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final quota = s.storage.quotaGb;
    final used = s.usedBytes;
    final quotaBytes = quota * 1024 * 1024 * 1024;
    final ratio = quota > 0 ? (used / quotaBytes).clamp(0.0, 1.0) : 0.0;
    final color = ratio > 0.9 ? p.danger : (ratio > 0.75 ? p.warning : p.accent);
    final start = s.periodStart;
    final end = s.periodEnd;
    final daysTotal = end.difference(start).inDays;
    final daysLeft = end.difference(DateTime.now()).inDays + 1;
    final daysGone = (daysTotal - daysLeft + 1).clamp(1, daysTotal);
    final perDay = used / daysGone;
    final projected = perDay * daysTotal;
    final sig = s.signal;

    return SubPage(
      title: tr('استهلاك الباقة'),
      body: ListView(padding: EdgeInsets.only(bottom: 30), children: [
        PageHeading(tr('استهلاك'), tr('الأرقام من عدّاد الراوتر نفسه، فبتشمل كل الأجهزة.'), highlight: tr('الباقة')),
        AppCard(
          padding: EdgeInsets.all(22),
          child: Column(children: [
            SizedBox(
              width: 190,
              height: 190,
              child: Stack(alignment: Alignment.center, children: [
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: quota > 0 ? ratio : null,
                    strokeWidth: 14,
                    strokeCap: StrokeCap.round,
                    backgroundColor: p.accentSoft,
                    color: color,
                  ),
                ),
                Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(fmtBytes(used), style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: p.text)),
                  Text(quota > 0 ? trf('من {0} ج.ب', [quota.toStringAsFixed(quota % 1 == 0 ? 0 : 1)]) : tr('حدد حجم باقتك'),
                      style: TextStyle(color: p.muted)),
                  if (quota > 0)
                    Text('${(ratio * 100).toStringAsFixed(0)}%', style: TextStyle(color: color, fontWeight: FontWeight.w800)),
                ]),
              ]),
            ),
            SizedBox(height: 16),
            Text(trf('الدورة: {0}/{1} ← {2}/{3}  •  فاضل {4} يوم', [start.day, start.month, end.day, end.month, daysLeft]),
                style: TextStyle(color: p.muted, fontSize: 13)),
            if (quota > 0 && ratio > 0.8) ...[
              SizedBox(height: 10),
              Pill(tr('قربت تخلص الباقة'), p.danger, icon: Icons.warning_amber_rounded),
            ],
          ]),
        ),
        Row(children: [
          Expanded(child: _tile(context, tr('متوسط يومي'), fmtBytes(perDay), EdgeInsetsDirectional.fromSTEB(16, 6, 6, 6))),
          Expanded(child: _tile(context, tr('متوقع للشهر'), fmtBytes(projected), EdgeInsetsDirectional.fromSTEB(6, 6, 16, 6))),
        ]),
        if (sig != null)
          Row(children: [
            Expanded(
                child: _tile(context, tr('تحميل (عداد الراوتر)'), fmtBytes(sig.flowDownMb * 1024 * 1024),
                    EdgeInsetsDirectional.fromSTEB(16, 6, 6, 6))),
            Expanded(
                child: _tile(context, tr('رفع (عداد الراوتر)'), fmtBytes(sig.flowUpMb * 1024 * 1024),
                    EdgeInsetsDirectional.fromSTEB(6, 6, 16, 6))),
          ]),
        Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: PrimaryButton(label: tr('حدد الباقة ويوم التجديد'), icon: Icons.edit_calendar_rounded, onPressed: () => _plan(context)),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, 6, 16, 6),
          child: PrimaryButton(
            outlined: true,
            label: tr('اعرف رصيدك الحقيقي من الشركة'),
            icon: Icons.dialpad_rounded,
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => AppScope(state: s, child: UssdScreen(guard: s)))),
          ),
        ),
        TextButton(
          onPressed: () async {
            final ok = await confirmDialog(context, tr('تصفير العداد؟'), tr('هنبدأ نعد الاستهلاك من الصفر من دلوقتي.'));
            if (ok == true) await s.resetUsage();
          },
          child: Text(tr('صفّر العداد'), style: TextStyle(color: p.muted)),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            tr('الحساب تقريبي: بيبدأ من أول مرة فتحت فيها التطبيق في الدورة دي. استهلاك كل جهاز لوحده مش متاح من الراوتر ده.'),
            style: TextStyle(color: p.muted, fontSize: 12, height: 1.6),
          ),
        ),
      ]),
    );
  }

  Widget _tile(BuildContext context, String label, String value, EdgeInsetsGeometry m) {
    final p = context.pal;
    return AppCard(
      margin: m,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(color: p.muted, fontSize: 12.5)),
        SizedBox(height: 4),
        Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: p.text)),
      ]),
    );
  }

  Future<void> _plan(BuildContext context) async {
    final s = AppScope.read(context);
    final gb = TextEditingController(text: s.storage.quotaGb > 0 ? '${s.storage.quotaGb}' : '');
    final day = TextEditingController(text: '${s.storage.billingDay}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('باقتك')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: gb,
            keyboardType: TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: tr('حجم الباقة بالجيجا'), suffixText: 'GB'),
          ),
          SizedBox(height: 10),
          TextField(
            controller: day,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: tr('يوم التجديد في الشهر (1-28)')),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('حفظ'))),
        ],
      ),
    );
    if (ok != true) return;
    final g = double.tryParse(gb.text.replaceAll(',', '.')) ?? 0;
    final d = (int.tryParse(day.text) ?? 1).clamp(1, 28);
    await s.storage.setPlan(g, d);
    await s.resetUsage();
  }
}

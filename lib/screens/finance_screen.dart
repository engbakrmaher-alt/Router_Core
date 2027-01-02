import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../l10n.dart';
import '../ui.dart';
import 'common.dart';

/// Plan money matters: add-on bundles, prices, payments, official readings,
/// and a calculator to compare plans. Nothing here pays or buys anything.
class FinanceScreen extends StatefulWidget {
  const FinanceScreen({super.key});
  @override
  State<FinanceScreen> createState() => _FinanceScreenState();
}

class _FinanceScreenState extends State<FinanceScreen> {
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final gb = 1024 * 1024 * 1024;
    final pays = s.payments.all;
    final price = (s.storage.readObject('plan2')['price'] as num?)?.toDouble() ?? 0;
    final costPerGb = price > 0 && s.storage.quotaGb > 0 ? price / s.storage.quotaGb : null;
    final off = s.officialReading;
    final offGb = (off['gb'] as num?)?.toDouble();
    final sig = s.signal;
    final ratio = sig == null || sig.flowUpMb <= 0 ? null : sig.flowDownMb / sig.flowUpMb;
    final avg = s.averageDaily;
    final spread = _spread(s.history.dailySeries(14));
    final now = DateTime.now().millisecondsSinceEpoch;
    final bill = (s.storage.readObject('bill')['day'] as num?)?.toInt();

    Widget kv(String k, String v, {Color? c}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            Expanded(child: Text(k, style: TextStyle(color: p.muted))),
            Text(v, style: TextStyle(fontWeight: FontWeight.w800, color: c ?? p.text)),
          ]),
        );

    return SubPage(
      title: L('الباقة والتكلفة', 'Plan & costs'),
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        PageHeading(L('فلوس', 'Plan'), L('سعر الباقة، الباقات الإضافية، المدفوعات، وقراءة الشركة الرسمية. كله بتدخله بإيدك ومفيش أي دفع من التطبيق.',
            'Plan price, add-ons, payments and the official reading. You enter everything; the app never pays anything.'), highlight: L('الباقة', 'costs')),
        AppCard(
          child: Column(children: [
            kv(L('الباقة الأساسية', 'Main plan'), '${s.storage.quotaGb} GB'),
            kv(L('مع الإضافات', 'With add-ons'), '${s.totalQuotaGb.toStringAsFixed(1)} GB'),
            kv(L('المستهلك (حسب التطبيق)', 'Used (app count)'), fmtBytes(s.planUsedBytes)),
            kv(L('التقدير اليومي', 'Daily estimate'), L('${fmtBytes(avg)} ± ${fmtBytes(spread)}', '${fmtBytes(avg)} ± ${fmtBytes(spread)}')),
            if (ratio != null) kv(L('نسبة التحميل للرفع', 'Download : upload'), '${ratio.toStringAsFixed(1)} : 1'),
            kv(L('سعر الباقة', 'Plan price'), price > 0 ? price.toStringAsFixed(0) : L('حدد', 'Set')),
            if (costPerGb != null) kv(L('تكلفة الجيجا', 'Cost per GB'), costPerGb.toStringAsFixed(2)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 6, children: [
              ActionChip(label: Text(L('سعر الباقة', 'Plan price')), onPressed: () async {
                final v = await _num(context, L('سعر الباقة الشهري', 'Monthly plan price'));
                if (v != null) await s.storage.writeObject('plan2', {...s.storage.readObject('plan2'), 'price': v});
                setState(() {});
              }),
              ActionChip(label: Text(L('ميعاد الفاتورة', 'Bill day')), onPressed: () async {
                final v = await _num(context, L('يوم دفع الفاتورة في الشهر (1-28)', 'Bill day of month (1-28)'));
                if (v != null) await s.storage.writeObject('bill', {'day': v.clamp(1, 28).toInt()});
                setState(() {});
              }),
              ActionChip(label: Text(L('أيام مش محسوبة', 'Uncounted days')), onPressed: () => _excluded(context)),
            ]),
            if (bill != null) Align(alignment: AlignmentDirectional.centerStart, child: Text(L('هنفكرك قبل يوم $bill بيومين', 'Reminder 2 days before day $bill'), style: TextStyle(color: p.muted, fontSize: 12))),
          ]),
        ),
        SectionTitle(L('قراءة الشركة الرسمية', 'Official reading')),
        AppCard(
          child: Column(children: [
            Text(L('اكتب الاستهلاك اللي الشركة بتقوله (من الرسالة أو *566#) عشان تشوف الفرق مع عداد التطبيق.',
                'Enter what your provider reports (SMS or USSD) to compare with the app\'s count.'), style: TextStyle(color: p.muted, fontSize: 12.5)),
            if (offGb != null) ...[
              kv(L('الرسمي', 'Official'), '${offGb.toStringAsFixed(2)} GB  •  ${fmtAgo(DateTime.fromMillisecondsSinceEpoch((off['at'] as num).toInt()))}'),
              kv(L('حسب التطبيق', 'App count'), fmtBytes(s.planUsedBytes)),
              kv(L('الفرق', 'Difference'), fmtBytes((s.planUsedBytes - offGb * gb).abs()),
                  c: (s.planUsedBytes - offGb * gb).abs() > gb ? p.warning : p.success),
            ],
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(onPressed: () async {
                final v = await _num(context, L('الاستهلاك الرسمي بالجيجا', 'Official usage in GB'));
                if (v != null) await s.storage.writeObject('official', {'gb': v, 'at': DateTime.now().millisecondsSinceEpoch});
                setState(() {});
              }, child: Text(L('إدخال قراءة', 'Enter reading'))),
            ),
          ]),
        ),
        SectionTitle(L('باقات إضافية', 'Add-on bundles'), trailing: TextButton.icon(onPressed: () => _addon(context), icon: const Icon(Icons.add_rounded), label: Text(L('إضافة', 'Add')))),
        for (final a in s.addons.all)
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            child: Row(children: [
              Icon(Icons.add_box_rounded, color: ((a['expires'] as num).toInt() > now) ? p.primary : p.muted),
              const SizedBox(width: 10),
              Expanded(
                child: Text('${a['gb']} GB  •  ${L('لحد', 'until')} ${DateTime.fromMillisecondsSinceEpoch((a['expires'] as num).toInt()).toString().split(' ').first}${a['price'] != null ? '  •  ${a['price']}' : ''}',
                    style: TextStyle(color: p.text)),
              ),
              IconButton(icon: Icon(Icons.delete_outline_rounded, color: p.danger), onPressed: () async {
                await s.addons.remove('${a['id']}');
                setState(() {});
              }),
            ]),
          ),
        SectionTitle(L('المدفوعات', 'Payments'), trailing: TextButton.icon(onPressed: () => _payment(context), icon: const Icon(Icons.add_rounded), label: Text(L('تسجيل', 'Record')))),
        if (pays.isNotEmpty)
          AppCard(child: kv(L('إجمالي المدفوع (آخر 12 شهر)', 'Total paid (12 months)'),
              pays.where((x) => (x['at'] as num).toInt() > DateTime.now().subtract(const Duration(days: 365)).millisecondsSinceEpoch).fold<double>(0, (t, x) => t + ((x['amount'] as num?)?.toDouble() ?? 0)).toStringAsFixed(0))),
        for (final x in pays.take(24))
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            child: Row(children: [
              Icon(x['receipt'] != null ? Icons.receipt_long_rounded : Icons.payments_outlined, color: p.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${x['amount']}  •  ${x['note'] ?? ''}', style: TextStyle(color: p.text, fontWeight: FontWeight.w700)),
                  Text(DateTime.fromMillisecondsSinceEpoch((x['at'] as num).toInt()).toString().split(' ').first, style: TextStyle(color: p.muted, fontSize: 12)),
                ]),
              ),
              IconButton(icon: Icon(Icons.delete_outline_rounded, color: p.danger), onPressed: () async {
                await s.payments.remove('${x['id']}');
                setState(() {});
              }),
            ]),
          ),
        SectionTitle(L('قارن الباقات', 'Compare plans')),
        const _PlanCalc(),
      ]),
    );
  }

  static double _spread(List<double> v) {
    final x = v.where((e) => e > 0).toList();
    if (x.length < 2) return 0;
    final m = x.reduce((a, b) => a + b) / x.length;
    var sq = 0.0;
    for (final e in x) {
      sq += (e - m) * (e - m);
    }
    return math.sqrt(sq / (x.length - 1));
  }

  Future<double?> _num(BuildContext context, String label) async {
    final c = TextEditingController();
    final r = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        content: TextField(controller: c, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: label)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(L('إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, c.text), child: Text(L('حفظ', 'Save'))),
        ],
      ),
    );
    return r == null ? null : double.tryParse(r.replaceAll(',', '.'));
  }

  Future<void> _addon(BuildContext context) async {
    final s = AppScope.read(context);
    final gbv = await _num(context, L('حجم الباقة الإضافية (جيجا)', 'Add-on size (GB)'));
    if (gbv == null || !context.mounted) return;
    final days = await _num(context, L('صالحة كام يوم؟', 'Valid for how many days?'));
    if (days == null || !context.mounted) return;
    final price = await _num(context, L('السعر (اختياري)', 'Price (optional)'));
    await s.addons.add({'gb': gbv, 'expires': DateTime.now().add(Duration(days: days.round())).millisecondsSinceEpoch, 'price': price});
    setState(() {});
  }

  Future<void> _payment(BuildContext context) async {
    final s = AppScope.read(context);
    final amount = await _num(context, L('المبلغ', 'Amount'));
    if (amount == null || !context.mounted) return;
    final note = TextEditingController();
    String? receipt;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: note, decoration: InputDecoration(labelText: L('ملاحظة (زي: شحن فودافون كاش)', 'Note'))),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () async {
                final f = await FilePicker.platform.pickFiles(type: FileType.any);
                final path = f?.files.single.path;
                if (path == null) return;
                // keep a private copy so the receipt stays even if the original is deleted
                final dir = await getApplicationDocumentsDirectory();
                final dst = File('${dir.path}/receipt_${DateTime.now().millisecondsSinceEpoch}_${path.split(Platform.pathSeparator).last}');
                await File(path).copy(dst.path);
                set(() => receipt = dst.path);
              },
              icon: const Icon(Icons.attach_file_rounded),
              label: Text(receipt == null ? L('أرفق إيصال', 'Attach receipt') : L('اترفق ✅', 'Attached ✅')),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(L('إلغاء', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(L('حفظ', 'Save'))),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await s.payments.add({'amount': amount, 'note': note.text, 'receipt': receipt, 'at': DateTime.now().millisecondsSinceEpoch});
    setState(() {});
  }

  Future<void> _excluded(BuildContext context) async {
    final s = AppScope.read(context);
    final r = await showDateRangePicker(context: context, firstDate: DateTime(2024), lastDate: DateTime(2035),
        helpText: L('أيام الشركة مش بتحسبها (زي عروض مجانية)', 'Days your provider doesn\'t count'));
    if (r == null) return;
    final d = {...s.excludedDays};
    for (var x = r.start; !x.isAfter(r.end); x = x.add(const Duration(days: 1))) {
      d.add('${x.year}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}');
    }
    await s.setExcludedDays(d);
    setState(() {});
  }
}

/// Which of a few plans the user types fits their real usage best.
class _PlanCalc extends StatefulWidget {
  const _PlanCalc();
  @override
  State<_PlanCalc> createState() => _PlanCalcState();
}

class _PlanCalcState extends State<_PlanCalc> {
  final List<(TextEditingController, TextEditingController)> _rows = [
    (TextEditingController(text: '140'), TextEditingController(text: '300')),
    (TextEditingController(text: '250'), TextEditingController(text: '450')),
  ];

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final monthGb = s.averageDaily * 30 / (1024 * 1024 * 1024);
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(L('استهلاكك المتوقع في الشهر: ${monthGb.toStringAsFixed(0)} GB. اكتب باقات (حجم وسعر) والتطبيق يقولك تكفي ولا لأ وتكلفة الجيجا.',
            'Your expected monthly usage: ${monthGb.toStringAsFixed(0)} GB. Enter plans (size, price) to see if they fit and their cost per GB.'),
            style: TextStyle(color: p.muted, fontSize: 12.5)),
        const SizedBox(height: 8),
        for (final (g, pr) in _rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Expanded(child: TextField(controller: g, keyboardType: TextInputType.number, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'GB'))),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: pr, keyboardType: TextInputType.number, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: L('السعر', 'Price')))),
              const SizedBox(width: 8),
              Builder(builder: (_) {
                final gv = double.tryParse(g.text) ?? 0, pv = double.tryParse(pr.text) ?? 0;
                final fits = gv >= monthGb;
                final days = monthGb > 0 ? (gv / (monthGb / 30)).floor() : 0;
                return SizedBox(
                  width: 110,
                  child: Column(children: [
                    Pill(fits ? L('تكفي', 'Fits') : L('تخلص يوم $days', 'Lasts $days d'), fits ? p.success : p.danger),
                    if (gv > 0 && pv > 0) Text('${(pv / gv).toStringAsFixed(2)}/GB', style: TextStyle(color: p.muted, fontSize: 11)),
                  ]),
                );
              }),
            ]),
          ),
        TextButton.icon(
          onPressed: () => setState(() => _rows.add((TextEditingController(), TextEditingController()))),
          icon: const Icon(Icons.add_rounded),
          label: Text(L('باقة تانية', 'Another plan')),
        ),
        Text(L('التطبيق مش بيرشح شركة أو باقة معينة.', 'The app doesn\'t recommend any provider or plan.'), style: TextStyle(color: p.muted, fontSize: 11.5)),
      ]),
    );
  }
}

import 'package:flutter/material.dart';

import '../l10n.dart';
import '../services/insights.dart';
import '../ui.dart';
import 'common.dart';

String _act(String k) => switch (k) {
      'sd' => L('فيديو عادي SD', 'SD video'),
      'hd' => L('فيديو HD', 'HD video'),
      'uhd' => L('فيديو 4K', '4K video'),
      'call' => L('مكالمة فيديو', 'Video call'),
      'voice' => L('مكالمة صوت', 'Voice call'),
      'game' => L('لعب أونلاين', 'Online gaming'),
      'music' => L('موسيقى', 'Music'),
      'web' => L('تصفح وسوشيال', 'Browsing & social'),
      _ => k,
    };

/// Plain calculators: data for an activity, time to move a file, the
/// speed several activities need, and a "line vs device speed" lesson.
class CalculatorsScreen extends StatefulWidget {
  const CalculatorsScreen({super.key});
  @override
  State<CalculatorsScreen> createState() => _CalculatorsScreenState();
}

class _CalculatorsScreenState extends State<CalculatorsScreen> {
  String _activity = 'hd';
  double _hours = 2;
  int _days = 30;
  double _fileMb = 1000;
  double _speed = 20;
  final Map<String, int> _mix = {'hd': 1, 'call': 0, 'game': 0, 'web': 2};
  double _line = 30;
  int _devices = 4;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final mbDay = (kActivityMbPerHour[_activity] ?? 0) * _hours;
    final secs = transferSeconds(_fileMb, _speed);
    final need = minimumMbps(_mix);
    final share = sharePerDevice(_line, _devices);

    Widget slider(String label, double v, ValueChanged<double> on, {double min = 0, double max = 100, int? div, String unit = ''}) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$label: ${v.toStringAsFixed(v < 10 ? 1 : 0)} $unit', style: TextStyle(color: p.text)),
            Slider(value: v.clamp(min, max).toDouble(), min: min, max: max, divisions: div, onChanged: (x) => setState(() => on(x))),
          ],
        );

    Widget result(String t) => Container(
          width: double.infinity,
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(12)),
          child: Text(digits(t), style: TextStyle(fontWeight: FontWeight.w800, color: p.text, height: 1.5)),
        );

    String time(double s) {
      if (!s.isFinite) return '∞';
      if (s < 60) return L('${s.toStringAsFixed(0)} ثانية', '${s.toStringAsFixed(0)} seconds');
      if (s < 3600) return L('${(s / 60).toStringAsFixed(1)} دقيقة', '${(s / 60).toStringAsFixed(1)} minutes');
      return L('${(s / 3600).toStringAsFixed(1)} ساعة', '${(s / 3600).toStringAsFixed(1)} hours');
    }

    return SubPage(
      title: L('حاسبات النت', 'Internet calculators'),
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        SectionTitle(L('هستهلك كام؟', 'How much data?')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            DropdownButton<String>(
              isExpanded: true,
              value: _activity,
              items: [for (final k in kActivityMbPerHour.keys) DropdownMenuItem(value: k, child: Text(_act(k)))],
              onChanged: (x) => setState(() => _activity = x ?? 'hd'),
            ),
            slider(L('ساعات في اليوم', 'Hours a day'), _hours, (x) => _hours = x, min: 0.5, max: 12, div: 23),
            slider(L('أيام', 'Days'), _days.toDouble(), (x) => _days = x.round(), min: 1, max: 31, div: 30),
            result(L('في اليوم حوالي ${fmtBytes(mbDay * 1e6)} • في $_days يوم حوالي ${fmtBytes(mbDay * _days * 1e6)}',
                'About ${fmtBytes(mbDay * 1e6)} a day • about ${fmtBytes(mbDay * _days * 1e6)} in $_days days')),
            Text(L('أرقام تقريبية، بتفرق حسب التطبيق والجودة.', 'Rough numbers; they vary by app and quality.'), style: TextStyle(color: p.muted, fontSize: 11.5)),
          ]),
        ),
        SectionTitle(L('الملف ده هياخد قد إيه؟', 'How long for a file?')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            slider(L('حجم الملف', 'File size'), _fileMb, (x) => _fileMb = x, min: 10, max: 50000, unit: 'MB'),
            slider(L('السرعة', 'Speed'), _speed, (x) => _speed = x, min: 1, max: 500, unit: 'Mbps'),
            result(L('حوالي ${time(secs)}', 'About ${time(secs)}')),
            const SizedBox(height: 8),
            Text(
                L('Mbps (ميجابت) غير MB/s (ميجابايت): البايت = 8 بت. يعني ${_speed.toStringAsFixed(0)} Mbps = ${mbpsToMBps(_speed).toStringAsFixed(1)} MB/s، وده اللي برامج التحميل بتعرضه.',
                    'Mbps (megabits) is not MB/s (megabytes): 1 byte = 8 bits. So ${_speed.toStringAsFixed(0)} Mbps = ${mbpsToMBps(_speed).toStringAsFixed(1)} MB/s, which is what download apps show.'),
                style: TextStyle(color: p.muted, fontSize: 12.5, height: 1.5)),
          ]),
        ),
        SectionTitle(L('محتاج سرعة قد إيه؟', 'What speed do I need?')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(L('كام حاجة شغالة في نفس الوقت:', 'How many at the same time:'), style: TextStyle(color: p.muted)),
            for (final k in kActivityMbps.keys)
              Row(children: [
                Expanded(child: Text(_act(k), style: TextStyle(color: p.text))),
                IconButton(onPressed: () => setState(() => _mix[k] = ((_mix[k] ?? 0) - 1).clamp(0, 20).toInt()), icon: const Icon(Icons.remove_circle_outline)),
                Text('${_mix[k] ?? 0}', style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                IconButton(onPressed: () => setState(() => _mix[k] = ((_mix[k] ?? 0) + 1).clamp(0, 20).toInt()), icon: const Icon(Icons.add_circle_outline)),
              ]),
            result(L('أقل سرعة مريحة: حوالي ${need.toStringAsFixed(0)} Mbps (فيها 25% زيادة احتياطي)', 'Comfortable minimum: about ${need.toStringAsFixed(0)} Mbps (25% headroom included)')),
          ]),
        ),
        SectionTitle(L('سرعة الخط وسرعة الجهاز', 'Line speed vs device speed')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                L('سرعة الخط هي اللي جاية من الشركة للراوتر، وبتتقسم على كل الأجهزة. سرعة الجهاز هي اللي بين جهازك والراوتر (واي فاي أو كابل) وممكن تكون أعلى أو أقل. جرّب تحرّك الأرقام وشوف نصيب كل جهاز لو كلهم بيحمّلوا مع بعض:',
                    'Line speed is what comes from the provider to the router, shared by every device. Device speed is between your device and the router (Wi-Fi or cable) and can be higher or lower. Move the numbers to see each device\'s share when all download at once:'),
                style: TextStyle(color: p.muted, fontSize: 12.5, height: 1.5)),
            slider(L('سرعة الخط', 'Line speed'), _line, (x) => _line = x, min: 1, max: 300, unit: 'Mbps'),
            slider(L('أجهزة بتحمّل في نفس الوقت', 'Devices downloading at once'), _devices.toDouble(), (x) => _devices = x.round(), min: 1, max: 20, div: 19),
            result(L('نصيب كل جهاز حوالي ${share.toStringAsFixed(1)} Mbps. حتى لو الواي فاي بيقول 300 Mbps، مش هتاخد أكتر من كده.',
                'Each device gets about ${share.toStringAsFixed(1)} Mbps. Even if Wi-Fi says 300 Mbps, you won\'t get more than this.')),
            Text(L('دي محاكاة بس، مفيش أي تغيير بيتعمل في الراوتر.', 'Simulation only; nothing changes on the router.'), style: TextStyle(color: p.muted, fontSize: 11.5)),
          ]),
        ),
        SectionTitle(L('إزاي تقرا أرقام الألعاب والمكالمات', 'Reading numbers for games and calls')),
        AppCard(
          child: Text(
              L('الألعاب: أهم حاجة الاستجابة (ping) تكون أقل من 60 ms والتذبذب (jitter) أقل من 15 ms. السرعة نفسها مش مهمة قوي (3 Mbps كفاية).\n\n'
                  'مكالمات الفيديو: محتاجة رفع ثابت 1.5 Mbps على الأقل واستجابة أقل من 150 ms، وفقد الحزم يفضل أقل من 1%. لو الصورة بتقطع والصوت كويس، غالباً الرفع ضعيف.\n\n'
                  'Bufferbloat: لو الاستجابة بتعلى جداً وقت التحميل، الألعاب والمكالمات هتتأثر حتى لو السرعة عالية.',
                  'Games: latency (ping) under 60 ms and jitter under 15 ms matter most. Speed itself matters little (3 Mbps is enough).\n\n'
                  'Video calls: need a steady upload of at least 1.5 Mbps and latency under 150 ms; packet loss should stay under 1%. If video freezes but audio is fine, upload is usually weak.\n\n'
                  'Bufferbloat: if latency jumps during downloads, games and calls suffer even on a fast line.'),
              style: TextStyle(color: p.text, height: 1.6)),
        ),
      ]),
    );
  }
}

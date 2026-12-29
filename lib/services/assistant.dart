import 'dart:io';

import '../l10n.dart';
import '../state.dart';
import '../ui.dart' show fmtBytes, fmtRate;

class AssistantReply {
  final String text;
  /// A sensitive action waiting for the user's yes.
  final Future<String> Function()? confirm;
  final String? confirmLabel;
  AssistantReply(this.text, {this.confirm, this.confirmLabel});
}

/// Built-in assistant that understands short Arabic or English requests and
/// analyses the network locally (no data leaves the device).
class Assistant {
  final AppState s;
  Assistant(this.s);

  static bool _has(String t, List<String> words) => words.any(t.contains);

  String? _findMac(String t) {
    final macs = <String>{...s.devices.map((d) => d.mac), ...s.blocked};
    String? best;
    var bestLen = 0;
    for (final m in macs) {
      final n = s.nameOf(m).toLowerCase();
      for (final part in n.split(RegExp(r'\s+'))) {
        if (part.length >= 3 && t.contains(part) && part.length > bestLen) {
          best = m;
          bestLen = part.length;
        }
      }
      if (n.length >= 3 && t.contains(n)) return m;
    }
    return best;
  }

  Future<AssistantReply> ask(String input) async {
    final t = input.trim().toLowerCase();
    if (t.isEmpty) return AssistantReply(help());

    if (_has(t, ['مساعدة', 'help', 'تعمل ايه', 'تقدر'])) return AssistantReply(help());

    if (_has(t, ['مين متصل', 'الأجهزة', 'الاجهزة', 'devices', 'who is', "who's"])) {
      final list = s.online;
      if (list.isEmpty) return AssistantReply(L('مفيش أجهزة متصلة دلوقتي.', 'No devices are connected now.'));
      return AssistantReply(
          '${L('متصل دلوقتي ${list.length} جهاز:', '${list.length} devices online:')}\n${list.map((d) => '• ${s.nameOf(d.mac, d.hostname)}${s.isNew(d.mac) ? L(' (جديد)', ' (new)') : ''}').join('\n')}');
    }

    final cut = _has(t, ['اقطع', 'احظر', 'وقف النت عن', 'وقّف النت عن', 'block', 'cut']);
    final restore = _has(t, ['رجع النت', 'رجّع النت', 'فك الحظر', 'unblock', 'restore']);
    if (cut || restore) {
      final mac = _findMac(t);
      if (mac == null) return AssistantReply(L('مش لاقي الجهاز ده. اكتب اسمه زي ما هو ظاهر في الأجهزة.', 'I can\'t find that device. Use its name as shown in Devices.'));
      final name = s.nameOf(mac);
      if (cut && s.devices.any((d) => d.mac == mac && s.isMine(d))) {
        return AssistantReply(L('ده الجهاز اللي شغال عليه التطبيق. مش هقطع عنه.', 'That\'s the device running the app; I won\'t cut it.'));
      }
      return AssistantReply(
        cut ? L('عايز تقطع النت عن "$name"؟', 'Cut internet for "$name"?') : L('عايز ترجّع النت لـ "$name"؟', 'Restore internet for "$name"?'),
        confirmLabel: cut ? L('اقطع', 'Cut') : L('رجّع', 'Restore'),
        confirm: () async {
          await s.setBlocked(mac, cut);
          return cut ? L('اتقطع النت عن $name.', 'Internet cut for $name.') : L('النت رجع لـ $name.', 'Internet restored for $name.');
        },
      );
    }

    if (_has(t, ['ريستارت', 'restart', 'reboot', 'اعمل اعادة'])) {
      return AssistantReply(L('ريستارت للراوتر؟ النت هيفصل دقيقتين عن كل الأجهزة.', 'Restart the router? Every device loses internet for about two minutes.'),
          confirmLabel: L('ريستارت', 'Restart'), confirm: () async {
        await s.guarded(s.router.reboot);
        s.addEvent('info', L('ريستارت من المساعد', 'Restart from the assistant'));
        return L('الراوتر بيعمل ريستارت.', 'The router is restarting.');
      });
    }

    if (_has(t, ['وقف العيلة', 'وقّف العيلة', 'family off', 'pause family'])) {
      return AssistantReply(L('أوقف النت عن كل ملفات العيلة؟', 'Pause internet for all family profiles?'), confirmLabel: L('وقّف', 'Pause'),
          confirm: () async {
        for (final p in s.profiles) {
          p.paused = true;
        }
        await s.saveProfiles();
        await s.applySchedulesNow();
        return L('النت موقوف عن العيلة.', 'Family internet paused.');
      });
    }

    if (_has(t, ['استهلاك', 'باقة', 'الباقه', 'usage', 'data', 'quota'])) return AssistantReply(usageReport());
    if (_has(t, ['سرعة', 'سرعه', 'speed'])) {
      return AssistantReply(L('السرعة دلوقتي: تحميل ${fmtRate(s.speed.down)}، رفع ${fmtRate(s.speed.up)}. لو عايز قياس حقيقي افتح "اختبار السرعة".',
          'Speed now: down ${fmtRate(s.speed.down)}, up ${fmtRate(s.speed.up)}. For a real measurement open "Speed test".'));
    }
    if (_has(t, ['ليه', 'مشكلة', 'مشكله', 'بطيء', 'بطئ', 'واقع', 'مش شغال', 'slow', 'problem', 'not working', 'why'])) {
      return AssistantReply(await diagnose());
    }
    if (_has(t, ['تقرير', 'ملخص', 'report', 'summary', 'حالة', 'status'])) return AssistantReply(smartReport());
    if (_has(t, ['نصيحة', 'نصايح', 'حسن', 'تحسين', 'improve', 'tips', 'advice'])) return AssistantReply(tips());

    return AssistantReply(L('مفهمتش قصدك.\n\n', 'I didn\'t get that.\n\n') + help());
  }

  String help() => L(
      'جرّب تكتب:\n• مين متصل؟\n• اقطع النت عن موبايل أحمد\n• رجّع النت لموبايل أحمد\n• الاستهلاك عامل إيه؟\n• النت بطيء ليه؟\n• اعملي تقرير\n• نصايح لتحسين الشبكة\n• ريستارت للراوتر',
      'Try:\n• Who is connected?\n• Block Ahmed\'s phone\n• Unblock Ahmed\'s phone\n• How is my usage?\n• Why is the internet slow?\n• Give me a report\n• Tips to improve the network\n• Restart the router');

  String usageReport() {
    final b = StringBuffer();
    b.writeln(L('استهلكت ${fmtBytes(s.usedBytes)} من أول الدورة.', 'You used ${fmtBytes(s.usedBytes)} this cycle.'));
    b.writeln(L('النهارده: ${fmtBytes(s.usedToday)}، والمتوسط اليومي ${fmtBytes(s.averageDaily)}.', 'Today: ${fmtBytes(s.usedToday)}, daily average ${fmtBytes(s.averageDaily)}.'));
    final rem = s.remainingBytes;
    if (rem == null) {
      b.write(L('حدد حجم الباقة من "استهلاك الباقة" عشان أحسبلك إمتى هتخلص.', 'Set your plan size in "Data usage" so I can forecast when it runs out.'));
    } else {
      b.writeln(L('المتبقي ${fmtBytes(rem)} و${s.daysToRenewal} يوم للتجديد.', '${fmtBytes(rem)} left, ${s.daysToRenewal} days to renewal.'));
      final dep = s.depletionDate;
      if (dep != null && dep.isBefore(s.periodEnd)) {
        b.write(L('⚠️ بالمعدل ده الباقة هتخلص يوم ${dep.day}/${dep.month} قبل التجديد. حاول متعديش ${fmtBytes(s.suggestedDaily ?? 0)} في اليوم.',
            '⚠️ At this rate the plan runs out on ${dep.day}/${dep.month}, before renewal. Try to stay under ${fmtBytes(s.suggestedDaily ?? 0)} a day.'));
      } else {
        b.write(L('👍 بالمعدل ده الباقة هتكفي لحد التجديد.', '👍 At this rate the plan lasts until renewal.'));
      }
    }
    return b.toString().trim();
  }

  Future<String> diagnose() async {
    final out = <String>[];
    if (s.error != null) return L('مش واصل للراوتر: ${s.error}\nاتأكد إنك على الواي فاي بتاعه.', 'Can\'t reach the router: ${s.error}\nMake sure you are on its Wi-Fi.');
    var dnsOk = true;
    try {
      await InternetAddress.lookup('google.com').timeout(const Duration(seconds: 5));
    } catch (_) {
      dnsOk = false;
    }
    final st = s.status;
    if (st != null && !st.simReady) out.add(L('❌ الشريحة مش جاهزة: شيلها وركّبها تاني.', '❌ SIM not ready: remove and reinsert it.'));
    if (!dnsOk) out.add(L('❌ مفيش نت خالص: جرّب ريستارت، ولو استمر اتأكد إن الباقة مخلصتش.', '❌ No internet at all: restart; if it continues check your plan isn\'t used up.'));
    final rsrp = s.signal?.rsrp;
    final sinr = s.signal?.sinr;
    if (rsrp != null && rsrp < -105) out.add(L('⚠️ إشارة الشبكة ضعيفة ($rsrp dBm): حط الراوتر جنب شباك أو أعلى.', '⚠️ Weak mobile signal ($rsrp dBm): move the router near a window or higher.'));
    if (sinr != null && sinr < 3) out.add(L('⚠️ التشويش عالي (SINR $sinr): غيّر مكان الراوتر.', '⚠️ High interference (SINR $sinr): move the router.'));
    if (s.online.length > 12) out.add(L('⚠️ ${s.online.length} جهاز شغالين مع بعض، ده بيقسم السرعة.', '⚠️ ${s.online.length} devices share the speed.'));
    if ((s.system?.cpuPercent ?? 0) > 85) out.add(L('⚠️ معالج الراوتر مضغوط: ريستارت ممكن يساعد.', '⚠️ The router CPU is busy: a restart may help.'));
    final weakWifi = s.stations.values.where((x) => (x.rssi ?? 0) < -75 && x.rssi != null).toList();
    if (weakWifi.isNotEmpty) out.add(L('⚠️ ${weakWifi.length} جهاز إشارة الواي فاي عندهم ضعيفة: قرّبهم من الراوتر.', '⚠️ ${weakWifi.length} devices have weak Wi-Fi: move them closer.'));
    final down = s.history.downtime(days: 1);
    if (down.inMinutes > 5) out.add(L('ℹ️ النت فصل ${down.inMinutes} دقيقة آخر 24 ساعة.', 'ℹ️ The internet was down ${down.inMinutes} min in the last 24 hours.'));
    if (out.isEmpty) return L('✅ مفيش مشكلة واضحة: الراوتر والشريحة والإشارة والنت كويسين. لو لسه بطيء جرّب "اختبار السرعة".', '✅ No clear problem: router, SIM, signal and internet look fine. If it is still slow, run a speed test.');
    return out.join('\n');
  }

  String smartReport() {
    final b = StringBuffer(L('📋 ملخص الشبكة\n', '📋 Network summary\n'));
    b.writeln(L('• متصل ${s.online.length} جهاز، ومحظور ${s.blocked.length}.', '• ${s.online.length} online, ${s.blocked.length} blocked.'));
    if (s.unknownCount > 0) b.writeln(L('• ${s.unknownCount} جهاز جديد محتاج مراجعة.', '• ${s.unknownCount} new devices to review.'));
    b.writeln(L('• حالة الشبكة ${s.healthScore}%.', '• Network health ${s.healthScore}%.'));
    b.writeln(L('• النت فصل ${s.history.downtime().inMinutes} دقيقة آخر 7 أيام.', '• Internet down ${s.history.downtime().inMinutes} min in the last 7 days.'));
    final hours = s.history.hourAverages;
    var peak = 0;
    for (var i = 1; i < 24; i++) {
      if (hours[i] > hours[peak]) peak = i;
    }
    if (hours[peak] > 0) b.writeln(L('• أزحم وقت حوالي الساعة $peak.', '• Busiest around $peak:00.'));
    b.write(usageReport());
    return b.toString();
  }

  String tips() {
    final t = <String>[];
    if ((s.signal?.rsrp ?? 0) < -100 && s.signal?.rsrp != null) t.add(L('حط الراوتر جنب شباك ناحية برج الشبكة.', 'Place the router by a window facing the cell tower.'));
    if (s.online.length > 8) t.add(L('وقّف الأجهزة اللي مش محتاجها أو اعمل مواعيد للأطفال.', 'Pause devices you don\'t need or add schedules for kids.'));
    if (s.unknownCount > 0) t.add(L('راجع الأجهزة الجديدة واحظر اللي مش عارفه.', 'Review new devices and block ones you don\'t know.'));
    t.add(L('فعّل الريستارت التلقائي من الراوتر الساعة 4 الفجر.', 'Turn on the router\'s scheduled restart at 4 AM.'));
    t.add(L('سيب قناة الواي فاي على "تلقائي".', 'Keep the Wi-Fi channel on "Auto".'));
    t.add(L('غيّر باسورد الواي فاي كل كام شهر وخليه 10 حروف على الأقل.', 'Change the Wi-Fi password every few months; use at least 10 characters.'));
    return t.map((x) => '• $x').join('\n');
  }
}

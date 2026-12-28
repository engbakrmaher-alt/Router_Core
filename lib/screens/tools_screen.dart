import 'package:flutter/material.dart';

import '../router/router_adapter.dart';
import '../session.dart';
import '../ui.dart';
import 'diagnostics_screen.dart';
import 'sms_screen.dart';
import 'ussd_screen.dart';
import 'wifi_screen.dart';

class ToolsScreen extends StatelessWidget {
  final SessionGuard guard;
  const ToolsScreen({super.key, required this.guard});

  Future<void> _reboot(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('إعادة تشغيل الراوتر'),
        content: const Text('النت هيقف عند الكل حوالي دقيقتين لحد ما الراوتر يرجع. نكمّل؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('لأ')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('أعد التشغيل')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await guard.run(guard.router.reboot);
      messenger.showSnackBar(const SnackBar(
        content: Text('الراوتر بيعيد التشغيل. استنى دقيقتين وادخل تاني.'),
      ));
      if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } on RouterException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message), backgroundColor: AppColors.danger));
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = <_Tool>[
      _Tool(Icons.wifi_rounded, 'الواي فاي', 'الاسم والباسورد وQR',
          () => _open(context, WifiScreen(guard: guard))),
      _Tool(Icons.account_balance_wallet_rounded, 'الرصيد والباقة', 'أكواد USSD',
          () => _open(context, UssdScreen(guard: guard))),
      _Tool(Icons.sms_rounded, 'الرسايل', 'رسايل الشريحة',
          () => _open(context, SmsScreen(guard: guard))),
      _Tool(Icons.restart_alt_rounded, 'إعادة تشغيل', 'بيحل أغلب مشاكل البطء', () => _reboot(context)),
      _Tool(Icons.bug_report_rounded, 'سجل التشخيص', 'ردود الراوتر',
          () => _open(context, const DiagnosticsScreen())),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('الأدوات', style: TextStyle(fontWeight: FontWeight.w800))),
      body: LuxBackground(
        child: GridView.count(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          crossAxisCount: 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 1.05,
          children: [
            for (final t in items)
              GlassCard(
                margin: EdgeInsets.zero,
                onTap: t.onTap,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(15),
                        color: AppColors.gold.withValues(alpha: 0.10),
                        border: Border.all(color: AppColors.gold.withValues(alpha: 0.35)),
                      ),
                      child: Icon(t.icon, color: AppColors.gold),
                    ),
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(t.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(t.subtitle, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                    ]),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _open(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
}

class _Tool {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  _Tool(this.icon, this.title, this.subtitle, this.onTap);
}

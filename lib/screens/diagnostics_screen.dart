import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../router/zlt_adapter.dart';
import '../ui.dart';

/// Shows the last router replies (no passwords, tokens or session ids),
/// so a refused login can be explained and copied into a chat.
class DiagnosticsScreen extends StatefulWidget {
  const DiagnosticsScreen({super.key});

  @override
  State<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends State<DiagnosticsScreen> {
  @override
  Widget build(BuildContext context) {
    final lines = ZltAdapter.diagnostics.reversed.toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('سجل التشخيص', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            tooltip: 'نسخ',
            icon: const Icon(Icons.copy_rounded, color: AppColors.gold),
            onPressed: lines.isEmpty
                ? null
                : () async {
                    await Clipboard.setData(ClipboardData(text: ZltAdapter.diagnostics.join('\n')));
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context)
                        .showSnackBar(const SnackBar(content: Text('اتنسخ. ابعته في الشات.')));
                  },
          ),
          IconButton(
            tooltip: 'مسح',
            icon: const Icon(Icons.delete_outline_rounded, color: AppColors.danger),
            onPressed: () => setState(ZltAdapter.diagnostics.clear),
          ),
        ],
      ),
      body: LuxBackground(
        child: lines.isEmpty
            ? const Center(
                child: Text('السجل فاضي. جرّب تدخل على الراوتر الأول.',
                    style: TextStyle(color: AppColors.muted)))
            : ListView(
                padding: const EdgeInsets.only(top: 8, bottom: 24),
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
                    child: Text(
                      'آخر ردود الراوتر. مفيهاش باسوردات ولا أكواد سرية، فتقدر تنسخها وتبعتها.',
                      style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                    ),
                  ),
                  for (final l in lines)
                    GlassCard(
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                      child: Text(
                        l,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 12, color: AppColors.text),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

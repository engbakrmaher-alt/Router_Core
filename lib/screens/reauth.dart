import 'package:flutter/material.dart';

import '../l10n.dart';
import 'lock_screen.dart';

/// Asks for the app PIN (or fingerprint) again before showing or copying
/// something sensitive. Returns true right away when no app lock is set.
Future<bool> reauth(BuildContext context, {String? why}) async {
  if (!await AppLock.enabled) return true;
  if (await AppLock.canBiometric && await AppLock.biometric()) return true;
  if (!context.mounted) return false;
  final ctl = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(L('أكّد إنه إنت', 'Confirm it\'s you')),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        if (why != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(why)),
        TextField(
          controller: ctl,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: L('رمز التطبيق', 'App PIN')),
          onSubmitted: (_) async => Navigator.pop(c, await AppLock.check(ctl.text)),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L('إلغاء', 'Cancel'))),
        FilledButton(onPressed: () async => Navigator.pop(c, await AppLock.check(ctl.text)), child: Text(L('تأكيد', 'Confirm'))),
      ],
    ),
  );
  return ok == true;
}

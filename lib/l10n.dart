import 'package:flutter/widgets.dart';

import 'l10n_en.dart';

/// Current UI language: 'ar' or 'en'.
final appLang = ValueNotifier<String>('ar');

bool get isEnglish => appLang.value == 'en';

/// Translates an Arabic UI string. Arabic is the source language; English
/// comes from [kEn]. Unknown strings fall back to the Arabic text.
String tr(String ar) => isEnglish ? (kEn[ar] ?? ar) : ar;

/// Same as [tr] for strings with values: '{0}', '{1}'... are replaced.
String trf(String ar, List<Object?> args) {
  var s = tr(ar);
  for (var i = 0; i < args.length; i++) {
    s = s.replaceAll('{$i}', '${args[i]}');
  }
  return s;
}

/// Inline pair for new code: L('عربي', 'English').
// ignore: non_constant_identifier_names
String L(String ar, String en) => isEnglish ? en : ar;

/// Rebuilds every widget under [context] after a language switch, without
/// losing state (screens stay where they are).
void rebuildAll(BuildContext context) {
  void walk(Element e) {
    e.markNeedsBuild();
    e.visitChildren(walk);
  }

  (context as Element).visitChildren(walk);
}

/// Show Arabic-Indic digits (٠١٢) instead of 0-9, in Arabic only.
bool kArabicDigits = false;

String digits(String s) {
  if (!kArabicDigits || isEnglish) return s;
  const a = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
  return s.replaceAllMapped(RegExp(r'[0-9]'), (m) => a[int.parse(m[0]!)]);
}

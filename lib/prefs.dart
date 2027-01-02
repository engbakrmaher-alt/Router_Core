import 'package:flutter/material.dart';

import 'l10n.dart';
import 'storage.dart';
import 'ui.dart';

/// App-wide appearance and mode settings, kept in notifiers so the whole
/// app reacts when they change.
class Prefs {
  static final themeMode = ValueNotifier<ThemeMode>(ThemeMode.light);
  static final themeId = ValueNotifier<String>('ribbon');
  static final pro = ValueNotifier<bool>(false);
  static final railExpanded = ValueNotifier<bool>(true);
  static final privacy = ValueNotifier<bool>(false);
  static final demo = ValueNotifier<bool>(false);
  static final readOnly = ValueNotifier<bool>(false);
  static final highContrast = ValueNotifier<bool>(false);
  static final reduceMotion = ValueNotifier<bool>(false);
  static final compact = ValueNotifier<bool>(false);
  static bool secureScreen = false;
  static bool lowData = false;
  static bool binaryUnits = false; // GiB instead of GB
  static bool westernDigits = true;
  static int weekStart = 6; // 6 = Saturday, 7 = Sunday, 1 = Monday
  static int idleLockMinutes = 2;
  static int retentionDays = 30;
  static int lastTab = 0;
  static String goal = '';
  static bool onboarded = false;

  static late AppStorage _s;

  static void load(AppStorage s) {
    _s = s;
    final m = s.readObject('appearance');
    themeMode.value = switch (m['mode']) {
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => s.darkMode ? ThemeMode.dark : ThemeMode.light,
    };
    themeId.value = kThemes.containsKey(m['theme']) ? '${m['theme']}' : 'ribbon';
    // 0.10: the new Ribbon Flow design replaces the old default look once
    if (m['design'] != 'ribbon') {
      if (themeId.value == 'forest') themeId.value = 'ribbon';
      s.writeObject('appearance', {...m, 'theme': themeId.value, 'design': 'ribbon'});
    }
    appLang.value = m['lang'] == 'en' ? 'en' : 'ar';
    pro.value = m['pro'] == true;
    railExpanded.value = m['rail'] != false;
    privacy.value = m['privacy'] == true;
    onboarded = m['onboarded'] == true;
    readOnly.value = m['readOnly'] == true;
    highContrast.value = m['contrast'] == true;
    reduceMotion.value = m['motion'] == true;
    compact.value = m['compact'] == true;
    secureScreen = m['secure'] == true;
    lowData = m['lowData'] == true;
    binaryUnits = m['gib'] == true;
    westernDigits = m['digits'] != 'arabic';
    weekStart = (m['week'] as num?)?.toInt() ?? 6;
    idleLockMinutes = (m['idle'] as num?)?.toInt() ?? 2;
    retentionDays = (m['retention'] as num?)?.toInt() ?? 30;
    lastTab = (m['lastTab'] as num?)?.toInt() ?? 0;
    goal = '${m['goal'] ?? ''}';
    kBinaryUnits = binaryUnits;
    kArabicDigits = !westernDigits;
  }

  static Future<void> save() {
    kBinaryUnits = binaryUnits;
    kArabicDigits = !westernDigits;
    return _save();
  }

  static Future<void> _save() => _s.writeObject('appearance', {
        'mode': switch (themeMode.value) { ThemeMode.dark => 'dark', ThemeMode.system => 'system', _ => 'light' },
        'theme': themeId.value,
        'design': 'ribbon',
        'lang': appLang.value,
        'pro': pro.value,
        'rail': railExpanded.value,
        'privacy': privacy.value,
        'onboarded': onboarded,
        'readOnly': readOnly.value,
        'contrast': highContrast.value,
        'motion': reduceMotion.value,
        'compact': compact.value,
        'secure': secureScreen,
        'lowData': lowData,
        'gib': binaryUnits,
        'digits': westernDigits ? 'western' : 'arabic',
        'week': weekStart,
        'idle': idleLockMinutes,
        'retention': retentionDays,
        'lastTab': lastTab,
        'goal': goal,
      });

  // ---- home layout: order of sections and which are hidden
  static const homeSections = ['health', 'internet', 'speed', 'stats', 'plan', 'system', 'manage', 'tools'];

  static List<String> get homeOrder {
    final saved = [for (final e in (_s.readObject('home')['order'] as List? ?? const [])) '$e'];
    final out = [for (final id in saved) if (homeSections.contains(id)) id];
    for (final id in homeSections) {
      if (!out.contains(id)) out.add(id);
    }
    return out;
  }

  static Set<String> get homeHidden => {for (final e in (_s.readObject('home')['hidden'] as List? ?? const [])) '$e'};

  static Future<void> saveHome(List<String> order, Set<String> hidden) =>
      _s.writeObject('home', {'order': order, 'hidden': hidden.toList()});
}

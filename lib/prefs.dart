import 'package:flutter/material.dart';

import 'l10n.dart';
import 'storage.dart';
import 'ui.dart';

/// App-wide appearance and mode settings, kept in notifiers so the whole
/// app reacts when they change.
class Prefs {
  static final themeMode = ValueNotifier<ThemeMode>(ThemeMode.light);
  static final themeId = ValueNotifier<String>('forest');
  static final pro = ValueNotifier<bool>(false);
  static final railExpanded = ValueNotifier<bool>(true);
  static final privacy = ValueNotifier<bool>(false);
  static final demo = ValueNotifier<bool>(false);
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
    themeId.value = kThemes.containsKey(m['theme']) ? '${m['theme']}' : 'forest';
    appLang.value = m['lang'] == 'en' ? 'en' : 'ar';
    pro.value = m['pro'] == true;
    railExpanded.value = m['rail'] != false;
    privacy.value = m['privacy'] == true;
    onboarded = m['onboarded'] == true;
  }

  static Future<void> save() => _s.writeObject('appearance', {
        'mode': switch (themeMode.value) { ThemeMode.dark => 'dark', ThemeMode.system => 'system', _ => 'light' },
        'theme': themeId.value,
        'lang': appLang.value,
        'pro': pro.value,
        'rail': railExpanded.value,
        'privacy': privacy.value,
        'onboarded': onboarded,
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

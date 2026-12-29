import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import '../l10n.dart';

/// Checks GitHub Releases for a newer build.
/// The CI bakes its run number into the app with --dart-define=APP_BUILD=N
/// and tags each release v0.4.N, so comparing numbers is enough.
class AppUpdate {
  final int build;
  final String tag;
  final String notes;
  final String? apkUrl;
  final String? windowsUrl;
  final String pageUrl;

  AppUpdate({
    required this.build,
    required this.tag,
    required this.notes,
    required this.apkUrl,
    required this.windowsUrl,
    required this.pageUrl,
  });

  /// The file for the platform we're running on.
  String get downloadUrl => (Platform.isWindows ? windowsUrl : apkUrl) ?? pageUrl;
}

class Updater {
  static const repo = 'engbakrmaher-alt/Router_Core';
  static const currentBuild = int.fromEnvironment('APP_BUILD', defaultValue: 0);
  static const versionName = String.fromEnvironment('APP_VERSION', defaultValue: '0.4');

  /// Returns the latest release, or null if there's nothing newer.
  /// Throws a readable message when GitHub can't be reached.
  static Future<AppUpdate?> check({bool includeSame = false}) async {
    final http.Response res;
    try {
      res = await http.get(
        Uri.parse('https://api.github.com/repos/$repo/releases/latest'),
        headers: {'Accept': 'application/vnd.github+json'},
      ).timeout(Duration(seconds: 12));
    } catch (_) {
      throw tr('مش قادر أوصل لـ GitHub. اتأكد إن النت شغال.');
    }
    if (res.statusCode != 200) throw trf('GitHub رد بخطأ {0}', [res.statusCode]);
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    final tag = '${j['tag_name'] ?? ''}';
    final build = int.tryParse(tag.split('.').last) ?? 0;
    String? apk;
    String? win;
    for (final a in (j['assets'] as List? ?? [])) {
      final name = '${a['name']}'.toLowerCase();
      final url = '${a['browser_download_url']}';
      if (name.endsWith('.apk')) apk = url;
      if (name.endsWith('.zip') && name.contains('windows')) win = url;
    }
    final u = AppUpdate(
      build: build,
      tag: tag,
      notes: '${j['body'] ?? ''}',
      apkUrl: apk,
      windowsUrl: win,
      pageUrl: '${j['html_url'] ?? 'https://github.com/$repo/releases'}',
    );
    if (includeSame || build > currentBuild) return u;
    return null;
  }
}

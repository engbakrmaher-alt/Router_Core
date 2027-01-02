import 'package:flutter/material.dart';

import '../l10n.dart';
import '../prefs.dart';
import '../state.dart';
import 'common.dart';
import 'assistant_screen.dart';
import 'finance_screen.dart';
import 'glossary.dart';
import 'integrations_screen.dart';
import 'monitor_screen.dart';
import 'tools_hub_screen.dart';
import 'workbench_screen.dart';
import 'diagnostics_screen.dart';
import 'help_screen.dart';
import 'network_screen.dart';
import 'stats_screen.dart';
import 'home_layout_screen.dart';
import 'remote_screen.dart';
import 'report_screen.dart';
import 'restart_screen.dart';
import 'settings_screen.dart';
import 'sites_screen.dart';
import 'sms_screen.dart';
import 'speed_test_screen.dart';
import 'usage_screen.dart';
import 'ussd_screen.dart';
import 'wifi_screen.dart';
import '../extras.dart';
import 'advanced_control_screen.dart';
import 'automations_screen.dart';
import 'calculators_screen.dart';
import 'capabilities_screen.dart';
import 'device_extras.dart';
import 'guest_screen.dart';
import 'insights_screen.dart';
import 'latency_lab_screen.dart';
import 'migration_screen.dart';
import 'privacy_center_screen.dart';
import 'release_center_screen.dart';
import 'reports_center_screen.dart';
import 'signal_spots_screen.dart';
import 'workday_screen.dart';

/// Lets pages outside the shell switch its tabs.
class ShellNav {
  static void Function(int tab)? goTab;
  static VoidCallback? openMenu;
  static bool wide = false;
  static int current = 0; // selected main tab, shown in every page's tab bar
}

class Destination {
  final String id;
  final IconData icon;
  final String title;
  final List<String> keywords;
  final int? tab; // one of the main tabs
  final Widget Function()? page;
  final bool proOnly;
  const Destination(this.id, this.icon, this.title, {this.keywords = const [], this.tab, this.page, this.proOnly = false});

  void open(BuildContext context) {
    final s = AppScope.read(context);
    final rec = [for (final e in (s.storage.readObject('ui')['recent'] as List? ?? const [])) '$e']..remove(id);
    rec.insert(0, id);
    s.storage.writeObject('ui', {...s.storage.readObject('ui'), 'recent': rec.take(8).toList()});
    if (tab != null) {
      Navigator.of(context).popUntil((r) => r.isFirst);
      ShellNav.goTab?.call(tab!);
    } else if (page != null) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => AppScope(state: s, child: page!())));
    }
  }
}

List<Destination> mainTabs() => [
      Destination('home', Icons.home_rounded, L('الرئيسية', 'Home'), tab: 0, keywords: ['dashboard', tr('لوحة')]),
      Destination('devices', Icons.devices_rounded, L('الأجهزة', 'Devices'), tab: 1, keywords: ['block', tr('حظر'), tr('قطع')]),
      Destination('map', Icons.hub_rounded, L('خريطة الشبكة', 'Network map'), tab: 2, keywords: ['map']),
      Destination('family', Icons.family_restroom_rounded, L('الرقابة الأبوية', 'Parental controls'),
          tab: 3, keywords: ['schedule', tr('مواعيد'), tr('عيلة'), 'family']),
      Destination('security', Icons.shield_rounded, L('مركز الأمان', 'Security center'), tab: 4, keywords: ['security', tr('أمان')]),
    ];

List<Destination> toolPages(AppState s) => [
      Destination('assistant', Icons.auto_awesome_rounded, L('المساعد الذكي', 'Smart assistant'),
          keywords: ['ai', 'ذكاء', 'مساعد', 'assistant'], page: () => const AssistantScreen()),
      Destination('stats', Icons.bar_chart_rounded, L('الإحصائيات', 'Statistics'),
          keywords: ['stats', 'إحصائيات', 'pdf', 'csv', 'excel', 'تصدير'], page: () => const StatsScreen()),
      Destination('network', Icons.settings_ethernet_rounded, L('إعدادات الشبكة المتقدمة', 'Advanced network'),
          keywords: ['dns', 'dhcp', '5ghz', 'channel', 'قناة', 'ip'], page: () => const NetworkScreen()),
      Destination('usage', Icons.data_usage_rounded, L('استهلاك الباقة', 'Data usage'),
          keywords: ['quota', tr('باقة'), tr('جيجا'), 'plan'], page: () => UsageScreen()),
      Destination('wifi', Icons.wifi_rounded, L('إعدادات الواي فاي', 'Wi-Fi settings'),
          keywords: ['wifi', 'ssid', 'password', tr('باسورد'), tr('واي فاي')], page: () => WifiScreen(guard: s)),
      Destination('speed', Icons.speed_rounded, L('اختبار السرعة', 'Speed test'), keywords: ['speed', tr('سرعة')], page: () => SpeedTestScreen()),
      Destination('trouble', Icons.healing_rounded, L('تشخيص الأعطال', 'Troubleshoot'),
          keywords: ['signal', tr('إشارة'), tr('عطل')], page: () => TroubleshootScreen()),
      Destination('ussd', Icons.dialpad_rounded, L('الرصيد والباقات', 'Balance & bundles'),
          keywords: ['ussd', tr('رصيد'), 'balance'], page: () => UssdScreen(guard: s)),
      Destination('sites', Icons.public_off_rounded, L('حجب المواقع', 'Block sites'),
          keywords: ['url', 'facebook', tr('فيسبوك'), tr('موقع')], page: () => SitesScreen()),
      Destination('sms', Icons.sms_outlined, L('رسائل الشريحة', 'SIM messages'), keywords: ['sms', tr('رسائل')], page: () => SmsScreen(guard: s), proOnly: true),
      Destination('report', Icons.insights_rounded, L('التقرير الأسبوعي', 'Weekly report'), keywords: ['report', tr('تقرير')], page: () => ReportScreen()),
      Destination('restart', Icons.restart_alt_rounded, L('ريستارت تلقائي', 'Scheduled restart'),
          keywords: ['reboot', tr('ريستارت')], page: () => RestartScreen()),
      Destination('remote', Icons.send_rounded, L('التحكم من بره البيت', 'Remote control'),
          keywords: ['telegram', tr('تليجرام')], page: () => RemoteScreen()),
      Destination('layout', Icons.dashboard_customize_outlined, L('تخصيص الرئيسية', 'Customize home'), page: () => HomeLayoutScreen()),
      Destination('log', Icons.bug_report_outlined, L('سجل التشخيص', 'Diagnostics log'), keywords: ['log'], page: () => DiagnosticsScreen(), proOnly: true),
      Destination('tools', Icons.handyman_rounded, L('أدوات الشبكة', 'Network tools'),
          keywords: ['subnet', 'port', 'tls', 'cgnat', 'wan', 'أدوات', 'منفذ'], page: () => const ToolsHubScreen()),
      Destination('finance', Icons.account_balance_wallet_rounded, L('الباقة والتكلفة', 'Plan & costs'),
          keywords: ['price', 'سعر', 'فاتورة', 'bill', 'payment', 'دفع'], page: () => const FinanceScreen()),
      Destination('workbench', Icons.inventory_rounded, L('الأماكن والمعدات والأعطال', 'Sites, equipment & tickets'),
          keywords: ['inventory', 'جرد', 'ticket', 'تذكرة', 'عطل', 'ضمان'], page: () => const WorkbenchScreen(), proOnly: true),
      Destination('integrations', Icons.hub_rounded, L('الربط والتكامل', 'Integrations'),
          keywords: ['api', 'webhook', 'home assistant', 'windows', 'startup'], page: () => const IntegrationsScreen(), proOnly: true),
      Destination('monitor', Icons.fullscreen_rounded, L('شاشة المراقبة', 'Monitor mode'), keywords: ['fullscreen', 'شاشة'], page: () => const MonitorScreen()),
      Destination('share', Icons.ios_share_rounded, L('مشاركة حالة الشبكة', 'Share status'), keywords: ['image', 'صورة'], page: () => const ShareCardScreen()),
      Destination('compare', Icons.compare_rounded, L('مقارنة جهازين', 'Compare devices'), keywords: ['compare', 'مقارنة'], page: () => const CompareScreen()),
      Destination('glossary', Icons.menu_book_rounded, L('معاني الكلمات الفنية', 'Glossary'), keywords: ['rsrp', 'dns', 'معنى'], page: () => const GlossaryScreen()),
      Destination('help', Icons.help_outline_rounded, L('المساعدة والدعم', 'Help & support'),
          keywords: ['help', 'faq', 'bug', 'مشكلة', 'دليل'], page: () => const HelpScreen()),
      Destination('insights', Icons.query_stats_rounded, L('تحليل أعمق', 'Insights'),
          keywords: ['heatmap', 'percentile', 'خريطة حرارية', 'توقع', 'forecast', 'فجوات'], page: () => const InsightsScreen()),
      if (Extras.flag(s, 'latencyLab'))
        Destination('latency', Icons.network_ping_rounded, L('معمل الاستجابة', 'Latency lab'),
            keywords: ['ping', 'dns', 'tls', 'tcp', 'ipv6', 'استجابة'], page: () => const LatencyLabScreen()),
      Destination('calc', Icons.calculate_outlined, L('حاسبات النت', 'Internet calculators'),
          keywords: ['mbps', 'MB/s', 'حاسبة', 'calculator', 'ألعاب', 'games'], page: () => const CalculatorsScreen()),
      if (Extras.flag(s, 'signalSpots'))
        Destination('spots', Icons.add_location_alt_rounded, L('أحسن مكان للراوتر', 'Best spot for the router'),
            keywords: ['rsrp', 'sinr', 'مكان', 'placement', 'تغطية', 'coverage'], page: () => const SignalSpotsScreen()),
      if (Extras.flag(s, 'rules2'))
        Destination('automation', Icons.account_tree_rounded, L('الأتمتة المتقدمة', 'Advanced automation'),
            keywords: ['rules', 'قاعدة', 'قواعد', 'automation', 'أتمتة'], page: () => const AutomationsScreen()),
      Destination('reportsCenter', Icons.summarize_rounded, L('مركز التقارير', 'Reports center'),
          keywords: ['pdf', 'goals', 'أهداف', 'صيانة', 'maintenance', 'أرشيف'], page: () => const ReportsCenterScreen()),
      Destination('groups', Icons.label_rounded, L('الوسوم والمجموعات', 'Tags & groups'), keywords: ['tags', 'وسم', 'وسوم'], page: () => const DeviceGroupsScreen()),
      Destination('guest', Icons.co_present_rounded, L('وضع الضيوف', 'Guest mode'), keywords: ['guest', 'ضيوف', 'qr', 'كارت'], page: () => const GuestSetupScreen()),
      Destination('caps', Icons.fact_check_outlined, L('قدرات الراوتر', 'Router capabilities'),
          keywords: ['support', 'مدعوم', 'pmf', 'wpa3', 'mode', 'وضع'], page: () => const CapabilitiesScreen()),
      Destination('privacy', Icons.privacy_tip_outlined, L('الخصوصية والبيانات', 'Privacy & data'),
          keywords: ['privacy', 'خصوصية', 'offline', 'مساحة', 'storage'], page: () => const PrivacyCenterScreen()),
      Destination('advanced', Icons.tune_rounded, L('التحكم المتقدم', 'Advanced control'),
          keywords: ['window', 'طارئ', 'flags', 'تجريبي', 'compact', 'اهتزاز'], page: () => const AdvancedControlScreen()),
      Destination('migration', Icons.move_up_rounded, L('نقل لراوتر جديد', 'Move to a new router'),
          keywords: ['migrate', 'نقل', 'استبدال', 'replace'], page: () => const MigrationScreen(), proOnly: true),
      Destination('workday', Icons.work_history_rounded, L('يوم الشغل والموقع', 'Workday & site'),
          keywords: ['shift', 'وردية', 'تسليم', 'checklist', 'موقع'], page: () => const WorkdayScreen(), proOnly: true),
      Destination('releases', Icons.new_releases_outlined, L('الإصدارات والدعم', 'Releases & support'),
          keywords: ['install', 'تثبيت', 'security', 'ثغرة', 'requirements'], page: () => const ReleaseCenterScreen()),
      Destination('settings', Icons.settings_outlined, L('الإعدادات', 'Settings'),
          keywords: ['theme', tr('ثيم'), tr('لغة'), 'language', 'dark', tr('ليلي'), tr('قفل'), 'backup', tr('تحديث'), 'update'],
          page: () => SettingsScreen()),
    ];

List<Destination> allDestinations(AppState s) =>
    [...mainTabs(), for (final d in toolPages(s)) if (!d.proOnly || Prefs.pro.value) d];

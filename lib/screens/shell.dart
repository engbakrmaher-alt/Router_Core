import 'package:flutter/material.dart';

import '../router/router_adapter.dart';
import '../services/updater.dart';
import '../state.dart';
import '../storage.dart';
import '../ui.dart';
import 'common.dart';
import 'dashboard_screen.dart';
import 'devices_screen.dart';
import 'family_screen.dart';
import 'login_screen.dart';
import 'map_screen.dart';
import 'security_screen.dart';
import 'settings_screen.dart';

/// Main frame after login: five tabs at the bottom, like the reference design.
class Shell extends StatefulWidget {
  final RouterAdapter router;
  final AppStorage storage;
  const Shell({super.key, required this.router, required this.storage});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  late final AppState _state;
  int _tab = 0;
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _state = AppState(
      router: widget.router,
      storage: widget.storage,
      onSessionLost: _sessionLost,
      onAlert: (m) => _messenger.currentState?.showSnackBar(SnackBar(
        content: Row(children: [
          const Icon(Icons.notifications_active_rounded, color: Colors.white),
          const SizedBox(width: 10),
          Expanded(child: Text(m)),
        ]),
        duration: const Duration(seconds: 6),
        action: SnackBarAction(label: 'شوف', textColor: Colors.white, onPressed: () => _go(1)),
      )),
    )..start();
    _checkUpdateQuietly();
  }

  Future<void> _checkUpdateQuietly() async {
    try {
      final u = await Updater.check();
      if (u == null || !mounted) return;
      _messenger.currentState?.showSnackBar(SnackBar(
        content: Text('في تحديث جديد ${u.tag}'),
        duration: const Duration(seconds: 8),
        action: SnackBarAction(
          label: 'حدّث',
          textColor: Colors.white,
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => AppScope(state: _state, child: const SettingsScreen(openUpdate: true)),
          )),
        ),
      ));
    } catch (_) {}
  }

  void _sessionLost(String message) {
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => LoginScreen(storage: widget.storage)));
  }

  void _go(int i) => setState(() => _tab = i);

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _state.refresh(silent: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final pages = [
      DashboardScreen(onOpenTab: _go),
      const DevicesScreen(),
      const MapScreen(),
      const FamilyScreen(),
      const SecurityScreen(),
    ];
    return AppScope(
      state: _state,
      child: ScaffoldMessenger(
        key: _messenger,
        child: Scaffold(
          body: IndexedStack(index: _tab, children: pages),
          bottomNavigationBar: NavigationBarTheme(
            data: NavigationBarThemeData(
              backgroundColor: p.card,
              indicatorColor: p.accentSoft,
              labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
                    fontFamily: 'Tajawal',
                    fontSize: 12,
                    fontWeight: s.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w500,
                    color: s.contains(WidgetState.selected) ? p.primary : p.muted,
                  )),
              iconTheme: WidgetStateProperty.resolveWith(
                  (s) => IconThemeData(color: s.contains(WidgetState.selected) ? p.primary : p.muted)),
            ),
            child: NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: _go,
              height: 68,
              destinations: const [
                NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'الرئيسية'),
                NavigationDestination(icon: Icon(Icons.devices_outlined), selectedIcon: Icon(Icons.devices_rounded), label: 'الأجهزة'),
                NavigationDestination(icon: Icon(Icons.hub_outlined), selectedIcon: Icon(Icons.hub_rounded), label: 'الخريطة'),
                NavigationDestination(
                    icon: Icon(Icons.family_restroom_outlined), selectedIcon: Icon(Icons.family_restroom_rounded), label: 'العيلة'),
                NavigationDestination(icon: Icon(Icons.shield_outlined), selectedIcon: Icon(Icons.shield_rounded), label: 'الأمان'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Bell icon with a dot when there are events; opens the activity log.
class EventsButton extends StatelessWidget {
  const EventsButton({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final recent = s.events.where((e) => DateTime.now().difference(e.at).inHours < 24).length;
    return IconButton(
      tooltip: 'التنبيهات',
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (c) => AppScope(state: s, child: const _EventsSheet()),
      ),
      icon: Badge(
        isLabelVisible: recent > 0,
        backgroundColor: p.accent,
        label: Text('$recent', style: const TextStyle(color: Colors.black, fontSize: 10)),
        child: const Icon(Icons.notifications_none_rounded),
      ),
    );
  }
}

class _EventsSheet extends StatelessWidget {
  const _EventsSheet();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    IconData icon(String k) => switch (k) {
          'new' => Icons.fiber_new_rounded,
          'block' => Icons.block_rounded,
          'unblock' => Icons.wifi_rounded,
          'schedule' => Icons.schedule_rounded,
          _ => Icons.info_outline_rounded,
        };
    Color color(String k) => switch (k) {
          'new' => p.warning,
          'block' => p.danger,
          'unblock' => p.success,
          _ => p.primary,
        };
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.65,
      maxChildSize: 0.92,
      builder: (c, ctl) => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 12, 6),
          child: Row(children: [
            Expanded(child: Text('النشاط والتنبيهات', style: TextStyle(fontFamily: 'Amiri', fontSize: 22, color: p.text))),
            if (s.events.isNotEmpty) TextButton(onPressed: s.clearEvents, child: const Text('مسح')),
          ]),
        ),
        Expanded(
          child: s.events.isEmpty
              ? Center(child: Text('مفيش نشاط لسه', style: TextStyle(color: p.muted)))
              : ListView.builder(
                  controller: ctl,
                  itemCount: s.events.length,
                  itemBuilder: (_, i) {
                    final e = s.events[i];
                    return ListTile(
                      leading: IconTile(icon(e.kind), color: color(e.kind), size: 40),
                      title: Text(e.text, style: const TextStyle(fontSize: 14, height: 1.4)),
                      subtitle: Text(fmtAgo(e.at), style: TextStyle(color: p.muted, fontSize: 12)),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

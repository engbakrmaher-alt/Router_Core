import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../router/router_adapter.dart';
import '../router/safe_router.dart';
import '../services/updater.dart';
import '../state.dart';
import '../storage.dart';
import '../l10n.dart';
import '../prefs.dart';
import '../ui.dart';
import 'common.dart';
import 'dashboard_screen.dart';
import 'destinations.dart';
import 'devices_screen.dart';
import 'family_screen.dart';
import 'help_screen.dart';
import 'login_screen.dart';
import 'map_screen.dart';
import 'search_screen.dart';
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
  int _tab = Prefs.lastTab.clamp(0, 4);
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _state = AppState(
      router: SafeRouter(widget.router),
      storage: widget.storage,
      onSessionLost: _sessionLost,
      onAlert: (m) => _messenger.currentState?.showSnackBar(SnackBar(
        content: Row(children: [
          Icon(Icons.notifications_active_rounded, color: Colors.white),
          SizedBox(width: 10),
          Expanded(child: Text(m)),
        ]),
        duration: Duration(seconds: 6),
        action: SnackBarAction(label: tr('شوف'), textColor: Colors.white, onPressed: () => _go(1)),
      )),
    )..start();
    _checkUpdateQuietly();
    if (!Prefs.onboarded) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).push(MaterialPageRoute(builder: (_) => const GuideScreen(firstRun: true)));
      });
    }
  }

  Future<void> _checkUpdateQuietly() async {
    try {
      // the user can postpone optional update reminders for a while
      final until = (widget.storage.readObject('updateCfg')['snoozeUntil'] as num?)?.toInt() ?? 0;
      if (DateTime.now().millisecondsSinceEpoch < until) return;
      final u = await Updater.check();
      if (u == null || !mounted) return;
      _messenger.currentState?.showSnackBar(SnackBar(
        content: Text(trf('في تحديث جديد {0}', [u.tag])),
        duration: Duration(seconds: 8),
        action: SnackBarAction(
          label: tr('حدّث'),
          textColor: Colors.white,
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => AppScope(state: _state, child: SettingsScreen(openUpdate: true)),
          )),
        ),
      ));
    } catch (_) {}
  }

  void _sessionLost(String message) {
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => LoginScreen(storage: widget.storage)));
  }

  void _go(int i) {
    setState(() => _tab = i);
    Prefs.lastTab = i;
    Prefs.save();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _state.setBackground(false);
      _state.refresh(silent: true);
    }
    if (s == AppLifecycleState.paused || s == AppLifecycleState.hidden) _state.setBackground(true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _state.dispose();
    super.dispose();
  }

  final _scaffold = GlobalKey<ScaffoldState>();

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    ShellNav.goTab = _go;
    ShellNav.openMenu = () => _scaffold.currentState?.openDrawer();
    final pages = [
      DashboardScreen(onOpenTab: _go),
      DevicesScreen(),
      MapScreen(),
      FamilyScreen(),
      SecurityScreen(),
    ];
    final wide = MediaQuery.of(context).size.width >= 900;
    ShellNav.wide = wide;
    final tabs = mainTabs();
    return AppScope(
      state: _state,
      child: ScaffoldMessenger(
        key: _messenger,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyK, control: true): _openSearch,
            const SingleActivator(LogicalKeyboardKey.keyF, control: true): _openSearch,
            const SingleActivator(LogicalKeyboardKey.keyR, control: true): () => _state.refresh(),
            const SingleActivator(LogicalKeyboardKey.f5): () => _state.refresh(),
            for (var i = 0; i < 5; i++) SingleActivator(LogicalKeyboardKey(0x00000000031 + i), control: true): () => _go(i),
          },
          child: Focus(
            autofocus: true,
            child: Scaffold(
          key: _scaffold,
          drawer: wide ? null : Drawer(backgroundColor: p.card, child: SideMenu(selected: _tab, onTab: _go, inDrawer: true)),
          body: Column(children: [
            if (Prefs.demo.value)
              Material(
                color: p.warning,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: Row(children: [
                      const Icon(Icons.science_rounded, size: 18, color: Colors.black),
                      const SizedBox(width: 8),
                      Expanded(child: Text(L('وضع تجريبي: البيانات دي مش حقيقية', 'Demo mode: this data is not real'), style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w700))),
                      TextButton(
                        onPressed: () {
                          Prefs.demo.value = false;
                          Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => LoginScreen(storage: widget.storage, autoLogin: false)));
                        },
                        child: Text(L('خروج', 'Exit'), style: const TextStyle(color: Colors.black)),
                      ),
                    ]),
                  ),
                ),
              ),
            Expanded(child: wide
              ? Row(children: [
                  SideMenu(selected: _tab, onTab: _go),
                  Expanded(child: IndexedStack(index: _tab, children: pages)),
                ])
              : IndexedStack(index: _tab, children: pages)),
          ]),
          bottomNavigationBar: wide
              ? null
              : NavigationBarTheme(
                  data: NavigationBarThemeData(
                    backgroundColor: p.card,
                    indicatorColor: p.accentSoft,
                    labelTextStyle: WidgetStateProperty.resolveWith((st) => TextStyle(
                          fontFamily: 'Tajawal',
                          fontSize: 12,
                          fontWeight: st.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w500,
                          color: st.contains(WidgetState.selected) ? p.primary : p.muted,
                        )),
                    iconTheme: WidgetStateProperty.resolveWith(
                        (st) => IconThemeData(color: st.contains(WidgetState.selected) ? p.primary : p.muted)),
                  ),
                  child: NavigationBar(
                    selectedIndex: _tab,
                    onDestinationSelected: _go,
                    height: 68,
                    destinations: [
                      for (final (i, t) in tabs.indexed)
                        NavigationDestination(
                          icon: Icon(t.icon),
                          label: switch (i) {
                            2 => L('الخريطة', 'Map'),
                            3 => L('العيلة', 'Family'),
                            4 => L('الأمان', 'Security'),
                            _ => t.title,
                          },
                        ),
                    ],
                  ),
                ),
        ),
        ),
        ),
      ),
    );
  }

  void _openSearch() {
    final ctx = _scaffold.currentContext;
    if (ctx == null) return;
    Navigator.of(ctx).push(MaterialPageRoute(builder: (_) => AppScope(state: _state, child: const SearchScreen())));
  }
}

/// Collapsible side menu: main tabs and every tool. On wide screens it sits
/// beside the content; on phones it opens as a drawer.
class SideMenu extends StatelessWidget {
  final int selected;
  final void Function(int) onTab;
  final bool inDrawer;
  const SideMenu({super.key, required this.selected, required this.onTab, this.inDrawer = false});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = AppScope.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: Prefs.railExpanded,
      builder: (context, expandedPref, _) {
        final expanded = inDrawer || expandedPref;
        Widget item(Destination d, {bool active = false}) {
          final tile = InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              if (inDrawer) Navigator.of(context).pop();
              if (d.tab != null) {
                onTab(d.tab!);
              } else {
                d.open(context);
              }
            },
            child: Container(
              height: 46,
              padding: EdgeInsets.symmetric(horizontal: expanded ? 14 : 0),
              decoration: BoxDecoration(
                color: active ? p.accentSoft : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(mainAxisAlignment: expanded ? MainAxisAlignment.start : MainAxisAlignment.center, children: [
                Icon(d.icon, color: active ? p.primary : p.muted, size: 22),
                if (expanded) ...[
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(d.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: active ? p.primary : p.text, fontWeight: active ? FontWeight.w800 : FontWeight.w600)),
                  ),
                ],
              ]),
            ),
          );
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: 10, vertical: 2),
            child: expanded ? tile : Tooltip(message: d.title, child: tile),
          );
        }

        final tools = [for (final d in toolPages(s)) if (!d.proOnly || Prefs.pro.value) d];
        return AnimatedContainer(
          duration: Duration(milliseconds: 200),
          width: inDrawer ? null : (expanded ? 250 : 76),
          decoration: BoxDecoration(
            color: p.card,
            border: inDrawer ? null : BorderDirectional(end: BorderSide(color: p.border)),
          ),
          child: SafeArea(
            child: Column(children: [
              Padding(
                padding: EdgeInsets.fromLTRB(14, 16, 14, 12),
                child: Row(mainAxisAlignment: expanded ? MainAxisAlignment.start : MainAxisAlignment.center, children: [
                  RouterCoreLogo(size: 36),
                  if (expanded) ...[
                    SizedBox(width: 10),
                    Expanded(child: Text('Router Core', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: p.text))),
                  ],
                ]),
              ),
              Expanded(
                child: ListView(padding: EdgeInsets.zero, children: [
                  for (final d in mainTabs()) item(d, active: d.tab == selected),
                  Padding(padding: EdgeInsets.symmetric(horizontal: 18, vertical: 8), child: Divider(color: p.border)),
                  for (final d in tools) item(d),
                ]),
              ),
              if (!inDrawer)
                IconButton(
                  tooltip: expanded ? L('صغّر القائمة', 'Collapse menu') : L('كبّر القائمة', 'Expand menu'),
                  onPressed: () {
                    Prefs.railExpanded.value = !Prefs.railExpanded.value;
                    Prefs.save();
                  },
                  icon: Icon(
                    expanded ? Icons.keyboard_double_arrow_left_rounded : Icons.keyboard_double_arrow_right_rounded,
                    color: p.muted,
                    textDirection: Directionality.of(context),
                  ),
                ),
              SizedBox(height: 8),
            ]),
          ),
        );
      },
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
    final recent = s.unread;
    return IconButton(
      tooltip: tr('التنبيهات'),
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (c) => AppScope(state: s, child: _EventsSheet()),
      ),
      icon: Badge(
        isLabelVisible: recent > 0,
        backgroundColor: p.accent,
        label: Text('$recent', style: TextStyle(color: Colors.black, fontSize: 10)),
        child: Icon(Icons.notifications_none_rounded),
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
          padding: EdgeInsets.fromLTRB(20, 18, 12, 6),
          child: Row(children: [
            Expanded(child: Text(tr('النشاط والتنبيهات'), style: TextStyle(fontFamily: 'Amiri', fontSize: 22, color: p.text))),
            if (s.unread > 0) TextButton(onPressed: s.markAllRead, child: Text(L('اتقرت كلها', 'Mark all read'))),
            if (s.events.isNotEmpty) TextButton(onPressed: s.clearEvents, child: Text(tr('مسح'))),
          ]),
        ),
        Expanded(
          child: s.events.isEmpty
              ? Center(child: Text(tr('مفيش نشاط لسه'), style: TextStyle(color: p.muted)))
              : ListView.builder(
                  controller: ctl,
                  itemCount: s.events.length,
                  itemBuilder: (_, i) {
                    final e = s.events[i];
                    final lvl = [L('معلومة', 'Info'), L('تحذير', 'Warning'), L('مهم جداً', 'Critical')][e.level];
                    final target = switch (e.kind) { 'new' || 'block' || 'unblock' || 'conflict' => 1, 'schedule' => 3, 'security' || 'config' => 4, _ => null };
                    return ListTile(
                      tileColor: e.read ? null : p.accentSoft.withValues(alpha: 0.5),
                      onTap: () async {
                        e.read = true;
                        await s.storage.writeList('events', [for (final x in s.events) x.toJson()]);
                        if (!context.mounted) return;
                        Navigator.pop(context);
                        if (target != null) ShellNav.goTab?.call(target);
                      },
                      trailing: Pill(lvl, [p.muted, p.warning, p.danger][e.level]),
                      leading: IconTile(icon(e.kind), color: color(e.kind), size: 40),
                      title: Text(e.text, style: TextStyle(fontSize: 14, height: 1.4)),
                      subtitle: Text(fmtAgo(e.at), style: TextStyle(color: p.muted, fontSize: 12)),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n.dart';
import '../prefs.dart';
import '../state.dart';
import '../ui.dart';
import 'common.dart';
import 'destinations.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'shell.dart' show EventsButton;

/// "Ribbon Flow" design: plum top bar, a tab strip with a flowing ribbon
/// under it (computer) or a bottom bar with the ribbon (phone), a side list
/// of every section on wide screens, and a page heading with its icon.

const kWideBreak = 900.0;

/// Fill and icon colours for tiles, cycling purple, green, peach.
(Color, Color) ribbonTint(BuildContext context, int i) {
  final p = context.pal;
  final dark = Theme.of(context).brightness == Brightness.dark;
  final list = <(Color, Color)>[
    (p.primary, p.accentSoft),
    (const Color(0xFFC8643F), dark ? const Color(0xFF3A2519) : const Color(0xFFFBE5D9)),
    (const Color(0xFF2F8A57), dark ? const Color(0xFF1E3528) : const Color(0xFFE0F1E7)),
  ];
  return list[i % list.length];
}

List<Color> _waveColors(BuildContext context) => const [
      Color(0xFFEBB7B6),
      Color(0xFFBA9EF0),
      Color(0xFFFABFA3),
      Color(0xFFBA9EF0),
      Color(0xFFFABFA3),
      Color(0xFFBA9EF0),
      Color(0xFFEBB7B6),
    ];

String shortTab(int i) => switch (i) {
      0 => L('الرئيسية', 'Home'),
      1 => L('الأجهزة', 'Devices'),
      2 => L('الخريطة', 'Map'),
      3 => L('العيلة', 'Family'),
      _ => L('الأمان', 'Security'),
    };

const kTabIcons = [Icons.home_outlined, Icons.devices_outlined, Icons.hub_outlined, Icons.family_restroom_outlined, Icons.verified_user_outlined];

// ------------------------------------------------------------------ painters

/// The flowing ribbon line under the tabs.
class RibbonWavePainter extends CustomPainter {
  final List<Color> colors;
  final double thickness;
  RibbonWavePainter(this.colors, {this.thickness = 9});

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    final mid = size.height / 2;
    final amp = size.height * 0.28;
    final waves = math.max(1.5, size.width / 520);
    for (var x = 0.0; x <= size.width; x += 4) {
      final y = mid + amp * math.sin(x / size.width * waves * 2 * math.pi + 1.2);
      x == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.round
      ..shader = LinearGradient(colors: colors).createShader(Offset.zero & size);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant RibbonWavePainter old) => false;
}

/// Router drawing: Wi-Fi arcs, two antennas, a plum body with three lights.
class RouterArtPainter extends CustomPainter {
  final bool dark;
  final Color lights;
  RouterArtPainter({this.dark = false, this.lights = const Color(0xFF9EE6B0)});

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final arc = Paint()
      ..color = const Color(0xFFA98AE0)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.014
      ..strokeCap = StrokeCap.round;
    final c = Offset(w * 0.5, h * 0.36);
    canvas.drawArc(Rect.fromCircle(center: c, radius: w * 0.22), math.pi * 1.18, math.pi * 0.64, false, arc);
    canvas.drawArc(Rect.fromCircle(center: c, radius: w * 0.12), math.pi * 1.22, math.pi * 0.56, false, arc);
    // shadow
    canvas.drawOval(Rect.fromCenter(center: Offset(w * 0.5, h * 0.93), width: w * 0.86, height: h * 0.09),
        Paint()..color = (dark ? const Color(0xFF3A2A44) : const Color(0xFFDCCDEB)));
    // antennas
    final ant = Paint()..color = const Color(0xFF6C4A8C);
    canvas.drawRect(Rect.fromLTWH(w * 0.17, h * 0.27, w * 0.032, h * 0.42), ant);
    canvas.drawRect(Rect.fromLTWH(w * 0.80, h * 0.27, w * 0.032, h * 0.42), ant);
    // body
    final top = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.06, h * 0.66, w * 0.88, h * 0.07), Radius.circular(w * 0.02));
    canvas.drawRRect(top, Paint()..color = const Color(0xFF9F80B9));
    final body = RRect.fromRectAndCorners(Rect.fromLTWH(w * 0.06, h * 0.72, w * 0.88, h * 0.15),
        bottomLeft: Radius.circular(w * 0.04), bottomRight: Radius.circular(w * 0.04));
    canvas.drawRRect(body, Paint()..color = const Color(0xFF412455));
    final dot = Paint()..color = lights;
    for (var i = -1; i <= 1; i++) {
      canvas.drawCircle(Offset(w * 0.5 + i * w * 0.045, h * 0.795), w * 0.016, dot);
    }
  }

  @override
  bool shouldRepaint(covariant RouterArtPainter old) => old.dark != dark || old.lights != lights;
}

class RouterArt extends StatelessWidget {
  final double width;
  final Color? lights;
  const RouterArt({super.key, this.width = 200, this.lights});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        height: width * 0.86,
        child: CustomPaint(painter: RouterArtPainter(dark: Theme.of(context).brightness == Brightness.dark, lights: lights ?? const Color(0xFF9EE6B0))),
      );
}

/// The ribbon logo mark: a lavender swirl with a peach tail.
class RibbonLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final lav = Paint()
      ..color = const Color(0xFFB39DF5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.15
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(Rect.fromCircle(center: Offset(w * 0.36, h * 0.52), radius: w * 0.22), math.pi * 0.95, math.pi * 1.25, false, lav);
    final peach = Paint()
      ..color = const Color(0xFFFAB894)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.13
      ..strokeCap = StrokeCap.round;
    final path = Path()
      ..moveTo(w * 0.42, h * 0.48)
      ..quadraticBezierTo(w * 0.52, h * 0.82, w * 0.88, h * 0.56);
    canvas.drawPath(path, peach);
    canvas.drawArc(Rect.fromCircle(center: Offset(w * 0.78, h * 0.32), radius: w * 0.12), math.pi * 1.15, math.pi * 0.7, false,
        peach..strokeWidth = w * 0.035);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class RibbonLogo extends StatelessWidget {
  final double size;
  /// On computers the full-colour router mark is shown on its own light tile.
  final bool wide;
  const RibbonLogo({super.key, this.size = 44, this.wide = false});
  @override
  Widget build(BuildContext context) => wide
      ? Container(
          height: size * 0.9,
          padding: EdgeInsets.symmetric(horizontal: size * 0.14, vertical: size * 0.06),
          decoration: BoxDecoration(color: const Color(0xFFFFF7F5), borderRadius: BorderRadius.circular(size * 0.22)),
          child: Image.asset('assets/images/logo_full.png', fit: BoxFit.contain, filterQuality: FilterQuality.high),
        )
      : Container(
        width: size * 0.8,
        height: size * 0.8,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.2),
          border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Image.asset('assets/images/logo_mark.png', fit: BoxFit.cover, filterQuality: FilterQuality.high),
      );
}

// ------------------------------------------------------------------ pieces

AppState? _stateOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()?.notifier;

void _push(BuildContext context, AppState s, Widget page) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => AppScope(state: s, child: page)));

class RibbonTopBar extends StatelessWidget {
  final bool canBack;
  final AppState? state;
  final bool wide;
  const RibbonTopBar({super.key, required this.canBack, required this.state, required this.wide});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = state;
    final top = MediaQuery.paddingOf(context).top;
    const white = Colors.white;
    return Container(
      padding: EdgeInsets.fromLTRB(wide ? 18 : 10, top, wide ? 14 : 8, 0),
      height: 72 + top,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.centerStart,
          end: AlignmentDirectional.centerEnd,
          colors: [Color.lerp(p.header, Colors.white, 0.02)!, Color.lerp(p.header, Colors.black, 0.4)!],
        ),
      ),
      child: IconButtonTheme(
        data: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: white)),
        child: Row(children: [
          if (canBack)
            IconButton(
              tooltip: L('رجوع', 'Back'),
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const BackButtonIcon(),
            ),
          RibbonLogo(size: 48, wide: wide),
          const SizedBox(width: 8),
          Text('Router Core', style: const TextStyle(color: white, fontWeight: FontWeight.w800, fontSize: 21, letterSpacing: 0.4)),
          const SizedBox(width: 16),
          Expanded(
            child: wide && s != null
                ? Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Material(
                        color: const Color(0xFFF9F1F9),
                        borderRadius: BorderRadius.circular(22),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(22),
                          onTap: () => _push(context, s, const SearchScreen()),
                          child: SizedBox(
                            height: 40,
                            child: Row(children: [
                              const SizedBox(width: 14),
                              Icon(Icons.search_rounded, color: p.primary, size: 20),
                              const SizedBox(width: 8),
                              Text(L('ابحث عن إعداد أو جهاز...', 'Search a setting or device...'), style: const TextStyle(color: Color(0xFF7C6984), fontSize: 13.5)),
                            ]),
                          ),
                        ),
                      ),
                    ),
                  )
                : const SizedBox(),
          ),
          if (s != null) ...[
            const EventsButton(),
            IconButton(tooltip: L('الإعدادات', 'Settings'), onPressed: () => _push(context, s, SettingsScreen()), icon: const Icon(Icons.settings_outlined)),
            IconButton(tooltip: L('كل الأقسام', 'All sections'), onPressed: () => _push(context, s, const AllSectionsScreen()), icon: const Icon(Icons.menu_rounded)),
          ],
        ]),
      ),
    );
  }
}

/// Five main tabs above a ribbon (computer).
class RibbonTabStrip extends StatelessWidget {
  final int selected;
  final ValueChanged<int> onTab;
  const RibbonTabStrip({super.key, required this.selected, required this.onTab});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final strip = Theme.of(context).brightness == Brightness.dark ? p.card : const Color(0xFFFFF9FA);
    return Container(
      height: 80,
      color: strip,
      child: Stack(children: [
        Positioned(left: 0, right: 0, bottom: 10, height: 30, child: CustomPaint(painter: RibbonWavePainter(_waveColors(context), thickness: 10))),
        Row(children: [
          for (var i = 0; i < 5; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 5, 6, 22),
                child: _TabButton(i: i, selected: i == selected, onTap: () => onTab(i)),
              ),
            ),
        ]),
      ]),
    );
  }
}

class _TabButton extends StatelessWidget {
  final int i;
  final bool selected;
  final VoidCallback onTap;
  const _TabButton({required this.i, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final fg = selected ? Colors.white : p.text;
    return Material(
      color: selected ? p.header : Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(kTabIcons[i], color: fg, size: 22),
          const SizedBox(height: 2),
          Text(shortTab(i), maxLines: 1, style: TextStyle(color: selected ? Colors.white : p.muted, fontWeight: FontWeight.w800, fontSize: 11.5)),
        ]),
      ),
    );
  }
}

/// Bottom bar with the ribbon under it (phone).
class RibbonBottomNav extends StatelessWidget {
  final int selected;
  final ValueChanged<int> onTab;
  const RibbonBottomNav({super.key, required this.selected, required this.onTab});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final strip = Theme.of(context).brightness == Brightness.dark ? p.card : const Color(0xFFFFF9FA);
    return Container(
      color: strip,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 82,
          child: Stack(children: [
            Positioned(left: 0, right: 0, bottom: 2, height: 24, child: CustomPaint(painter: RibbonWavePainter(_waveColors(context), thickness: 8))),
            Row(children: [
              for (var i = 0; i < 5; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 6, 4, 20),
                    child: _TabButton(i: i, selected: i == selected, onTap: () => onTab(i)),
                  ),
                ),
            ]),
          ]),
        ),
      ),
    );
  }
}

class RibbonFooter extends StatelessWidget {
  const RibbonFooter({super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Center(
          child: Text('Router Core  ·  Ribbon Flow', textDirection: TextDirection.ltr, style: TextStyle(color: context.pal.muted.withValues(alpha: 0.8), fontSize: 10.5)),
        ),
      );
}

/// "Main sections" list beside the content on wide screens.
class RibbonSidebar extends StatelessWidget {
  final AppState state;
  final int? activeTab;
  final String? activeTitle;
  const RibbonSidebar({super.key, required this.state, this.activeTab, this.activeTitle});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final items = [...mainTabs(), for (final d in toolPages(state)) if (!d.proOnly || Prefs.pro.value) d];
    return Container(
      width: 228,
      margin: const EdgeInsetsDirectional.fromSTEB(24, 16, 0, 16),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.border),
        boxShadow: [BoxShadow(color: p.header.withValues(alpha: 0.07), offset: const Offset(0, 3))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
          child: Text(L('الأقسام الرئيسية', 'Main sections'), style: TextStyle(color: p.muted, fontWeight: FontWeight.w800, fontSize: 13)),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(8, 0, 8, 12), children: [
            for (final d in items)
              Builder(builder: (context) {
                final active = d.tab != null ? d.tab == activeTab : d.title == activeTitle;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 1),
                  child: Material(
                    color: active ? const Color(0xFFE9DAF7).withValues(alpha: Theme.of(context).brightness == Brightness.dark ? 0.2 : 1) : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => d.open(context),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        child: Row(children: [
                          Icon(d.icon, size: 18, color: p.primary),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(d.title,
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.text, fontWeight: FontWeight.w700, fontSize: 12.5)),
                          ),
                        ]),
                      ),
                    ),
                  ),
                );
              }),
          ]),
        ),
      ]),
    );
  }
}

/// Icon tile + title on the start side, connection status on the end side.
class RibbonPageHead extends StatelessWidget {
  final IconData icon;
  final String title;
  final List<Widget>? actions;
  const RibbonPageHead({super.key, required this.icon, required this.title, this.actions});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = _stateOf(context);
    final ok = s == null || s.error == null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
      child: Row(children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(12)),
          child: Icon(icon, color: p.primary, size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 23, color: p.text, height: 1.25)),
        ),
        if (actions != null)
          IconButtonTheme(
            data: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: p.primary)),
            child: IconTheme(data: IconThemeData(color: p.primary), child: Row(mainAxisSize: MainAxisSize.min, children: actions!)),
          ),
        if (s != null) ...[
          const SizedBox(width: 6),
          Container(width: 7, height: 7, decoration: BoxDecoration(color: ok ? p.success : p.danger, shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Text(ok ? L('متصل', 'Online') : L('مش متصل', 'Offline'), style: TextStyle(color: ok ? p.success : p.danger, fontWeight: FontWeight.w800, fontSize: 12)),
        ],
      ]),
    );
  }
}

IconData iconForTitle(AppState? s, String? title) {
  if (s != null && title != null) {
    for (final d in [...mainTabs(), ...toolPages(s)]) {
      if (d.title == title) return d.icon;
    }
  }
  return Icons.tune_rounded;
}

/// The whole page chrome. The shell uses it with [shell] = true (the tab
/// pages draw their own heading); every other page gets the heading here.
class RibbonFrame extends StatelessWidget {
  final String? title;
  final List<Widget>? actions;
  final Widget body;
  final IconData? icon;
  final bool shell;
  final int? selectedTab;
  final ValueChanged<int>? onTab;
  const RibbonFrame({super.key, this.title, this.actions, required this.body, this.icon, this.shell = false, this.selectedTab, this.onTab});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = _stateOf(context);
    final wide = MediaQuery.sizeOf(context).width >= kWideBreak;
    final tab = selectedTab ?? ShellNav.current;
    void go(int i) {
      if (onTab != null) {
        onTab!(i);
      } else {
        Navigator.of(context).popUntil((r) => r.isFirst);
        ShellNav.goTab?.call(i);
      }
    }

    final canBack = !shell && Navigator.of(context).canPop();
    Widget content = shell
        ? body
        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            RibbonPageHead(icon: icon ?? iconForTitle(s, title), title: title ?? '', actions: actions),
            Expanded(child: body),
          ]);
    if (wide) {
      content = Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (s != null) RibbonSidebar(state: s, activeTab: shell ? tab : null, activeTitle: shell ? null : title),
        Expanded(
          child: Column(children: [
            Expanded(child: content),
            const RibbonFooter(),
          ]),
        ),
      ]);
    }
    return Scaffold(
      backgroundColor: p.bg,
      body: Column(children: [
        RibbonTopBar(canBack: canBack, state: s, wide: wide),
        if (wide && s != null) RibbonTabStrip(selected: tab, onTab: go),
        Expanded(child: content),
        if (!wide && s != null) RibbonBottomNav(selected: tab, onTab: go),
        if (!wide) ColoredBox(color: p.bg, child: const SafeArea(top: false, child: RibbonFooter())),
      ]),
    );
  }
}

// ------------------------------------------------------------------ cards

/// Card with an icon + bold title header, like "Speed now" in the design.
class RibbonCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final Widget child;
  final Widget? trailing;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;
  const RibbonCard({super.key, required this.icon, required this.title, required this.child, this.trailing, this.margin = const EdgeInsets.symmetric(horizontal: 12, vertical: 6), this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AppCard(
      margin: margin,
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, color: p.primary, size: 22),
          const SizedBox(width: 8),
          Expanded(child: Text(title, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: p.text))),
          if (trailing != null) trailing!,
        ]),
        const SizedBox(height: 12),
        child,
      ]),
    );
  }
}

/// Bordered tile: tinted icon square + bold label.
class RibbonTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final int tint;
  const RibbonTile({super.key, required this.icon, required this.label, required this.onTap, this.tint = 0});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final (fg, bg) = ribbonTint(context, tint);
    return Material(
      color: Theme.of(context).brightness == Brightness.dark ? p.card : const Color(0xFFFFFCFC),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          height: 62,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: p.border)),
          child: Row(children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(9)),
              child: Icon(icon, size: 17, color: fg),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: p.text, height: 1.3))),
          ]),
        ),
      ),
    );
  }
}

/// Tiles in a grid: 2 columns on phones, more on wide screens.
class RibbonTileGrid extends StatelessWidget {
  final List<Widget> tiles;
  final int wideCols;
  const RibbonTileGrid({super.key, required this.tiles, this.wideCols = 5});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth > 900 ? wideCols : (c.maxWidth > 560 ? 3 : 2);
        const gap = 8.0;
        final w = (c.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(spacing: gap, runSpacing: gap, children: [for (final t in tiles) SizedBox(width: w, child: t)]);
      });
}

// ------------------------------------------------------------------ all sections

/// Every section grouped, with one search box (the "menu" page).
class AllSectionsScreen extends StatefulWidget {
  const AllSectionsScreen({super.key});
  @override
  State<AllSectionsScreen> createState() => _AllSectionsScreenState();
}

class _AllSectionsScreenState extends State<AllSectionsScreen> {
  String _q = '';

  static List<(String, IconData, List<String>)> get _groups => [
        (L('إدارة الشبكة', 'Network management'), Icons.settings_suggest_outlined, ['home', 'devices', 'map', 'family', 'wifi', 'network', 'groups']),
        (L('الأمان والتحكم', 'Security & control'), Icons.shield_outlined, ['security', 'sites', 'restart', 'remote', 'guest', 'advanced', 'privacy', 'automation']),
        (L('الذكاء والتحليلات', 'Insights & analytics'), Icons.auto_awesome_outlined, ['assistant', 'stats', 'insights', 'usage', 'report', 'reportsCenter', 'monitor']),
        (L('الباقات والتكلفة', 'Plans & costs'), Icons.account_balance_wallet_outlined, ['ussd', 'finance', 'sms']),
        (L('التشخيص والصيانة', 'Diagnostics & upkeep'), Icons.healing_outlined, ['speed', 'trouble', 'latency', 'log', 'tools', 'calc', 'spots', 'caps', 'workbench', 'workday']),
        (L('الربط والمشاركة', 'Connect & share'), Icons.share_outlined, ['integrations', 'share', 'compare', 'migration']),
        (L('التخصيص والمساعدة', 'Customize & help'), Icons.tune_outlined, ['layout', 'glossary', 'help', 'releases', 'settings']),
      ];

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final all = {for (final d in allDestinations(s)) d.id: d};
    final q = _q.trim().toLowerCase();
    bool hit(Destination d) => q.isEmpty || d.title.toLowerCase().contains(q) || d.keywords.any((k) => k.toLowerCase().contains(q));
    final used = <String>{};
    final groups = <(String, IconData, List<Destination>)>[];
    for (final g in _groups) {
      final list = [for (final id in g.$3) if (all[id] != null && hit(all[id]!)) all[id]!];
      used.addAll(g.$3);
      if (list.isNotEmpty) groups.add((g.$1, g.$2, list));
    }
    final rest = [for (final d in all.values) if (!used.contains(d.id) && hit(d)) d];
    if (rest.isNotEmpty) groups.add((L('أقسام تانية', 'Other sections'), Icons.more_horiz_rounded, rest));

    return RibbonFrame(
      title: L('كل الأقسام', 'All sections'),
      icon: Icons.menu_rounded,
      body: ListView(padding: const EdgeInsets.only(bottom: 20), children: [
        RibbonCard(
          icon: Icons.manage_search_rounded,
          title: L('بحث شامل', 'Search everything'),
          child: TextField(
            onChanged: (v) => setState(() => _q = v),
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: L('ابحث في إعدادات وخدمات التطبيق', 'Search the app\'s settings and services')),
          ),
        ),
        for (final g in groups)
          RibbonCard(
            icon: g.$2,
            title: g.$1,
            child: RibbonTileGrid(wideCols: 4, tiles: [
              for (final (i, d) in g.$3.indexed) RibbonTile(icon: d.icon, label: d.title, tint: i, onTap: () => d.open(context)),
            ]),
          ),
        if (groups.isEmpty) Padding(padding: const EdgeInsets.all(30), child: Center(child: Text(L('مفيش نتايج', 'No results'), style: TextStyle(color: p.muted)))),
      ]),
    );
  }
}

/// One row inside a card: tinted icon square, title and subtitle, and an
/// end widget (pill, switch...). Rows are split by a thin line.
class RibbonRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final int tint;
  final bool divider;
  const RibbonRow({super.key, required this.icon, required this.title, this.subtitle, this.trailing, this.onTap, this.tint = 0, this.divider = true});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final (fg, bg) = ribbonTint(context, tint);
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(border: divider ? Border(bottom: BorderSide(color: p.border)) : null),
        child: Row(children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, size: 19, color: fg),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(fontWeight: FontWeight.w800, color: p.text, fontSize: 14)),
              if (subtitle != null && subtitle!.isNotEmpty) Text(subtitle!, style: TextStyle(color: p.muted, fontSize: 11.5, height: 1.35)),
            ]),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ]),
      ),
    );
  }
}

/// Small rounded label in the design's soft colours: purple, green or peach.
class RibbonPill extends StatelessWidget {
  final String text;
  final int tint; // 0 purple, 1 peach, 2 green
  const RibbonPill(this.text, {super.key, this.tint = 0});
  @override
  Widget build(BuildContext context) {
    final (fg, bg) = ribbonTint(context, tint);
    return Container(
      constraints: const BoxConstraints(minWidth: 58),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
      child: Text(text, textAlign: TextAlign.center, style: TextStyle(color: fg, fontWeight: FontWeight.w800, fontSize: 11.5)),
    );
  }
}

/// Cards in two columns on wide screens (alternating), one column on phones.
class RibbonColumns extends StatelessWidget {
  final List<Widget> children;
  const RibbonColumns({super.key, required this.children});
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        if (c.maxWidth < 860) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
        final a = <Widget>[], b = <Widget>[];
        for (var i = 0; i < children.length; i++) {
          (i.isEven ? a : b).add(children[i]);
        }
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: a)),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: b)),
          ]),
        );
      });
}

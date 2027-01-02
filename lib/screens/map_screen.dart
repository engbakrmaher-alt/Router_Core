import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ui.dart';
import 'common.dart';
import 'devices_screen.dart';
import 'shell.dart';
import '../l10n.dart';

/// Router in the middle, every device around it, coloured by state.
class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  bool _list = false;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final nodes = [
      for (final d in s.devices) (mac: d.mac, name: s.nameOf(d.mac, d.hostname), icon: deviceIcon(d.hostname, d.interface)),
    ];
    final wifi = s.devices.where((d) => d.interface != 'lan').length;
    final lan = s.devices.length - wifi;

    return TabPage(
      icon: Icons.hub_outlined,
      title: tr('خريطة الشبكة'),
      onRefresh: () => s.refresh(),
      actions: [
        IconButton(tooltip: _list ? L('خريطة', 'Map') : L('قايمة', 'List'), icon: Icon(_list ? Icons.hub_rounded : Icons.list_rounded), onPressed: () => setState(() => _list = !_list)),
        EventsButton(),
      ],
      children: [
        PageHeading(tr('خريطة'), tr('الراوتر في النص وكل جهاز متصل حواليه. دوس على أي جهاز تتحكم فيه.'), highlight: tr('الشبكة')),
        if (_list)
          for (final d in s.devices) DeviceTile(mac: d.mac, device: d)
        else
        AppCard(
          padding: EdgeInsets.all(8),
          child: LayoutBuilder(builder: (context, c) {
            final size = math.min(c.maxWidth, 460.0);
            return Center(
              child: SizedBox(
                width: size,
                height: size,
                child: _MapView(nodes: nodes, size: size),
              ),
            );
          }),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Wrap(spacing: 14, runSpacing: 6, children: [
            _legend(p.primary, tr('متصل')),
            _legend(p.danger, tr('محظور')),
            _legend(p.warning, tr('جديد')),
          ]),
        ),
        Row(children: [
          Expanded(child: _stat(context, Icons.wifi_rounded, '$wifi', tr('واي فاي'), EdgeInsetsDirectional.fromSTEB(16, 6, 6, 6))),
          Expanded(child: _stat(context, Icons.cable_rounded, '$lan', tr('كابل'), EdgeInsetsDirectional.fromSTEB(6, 6, 6, 6))),
          Expanded(
              child: _stat(context, Icons.block_rounded, '${s.blocked.length}', tr('محظور'), EdgeInsetsDirectional.fromSTEB(6, 6, 16, 6))),
        ]),
      ],
    );
  }

  Widget _legend(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        SizedBox(width: 6),
        Text(t, style: TextStyle(fontSize: 12.5)),
      ]);

  Widget _stat(BuildContext context, IconData icon, String v, String l, EdgeInsetsGeometry m) {
    final p = context.pal;
    return AppCard(
      margin: m,
      padding: EdgeInsets.all(12),
      child: Column(children: [
        Icon(icon, color: p.primary),
        SizedBox(height: 4),
        Text(v, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: p.text)),
        Text(l, style: TextStyle(color: p.muted, fontSize: 12)),
      ]),
    );
  }
}

class _MapView extends StatelessWidget {
  final List<({String mac, String name, IconData icon})> nodes;
  final double size;
  const _MapView({required this.nodes, required this.size});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final center = Offset(size / 2, size / 2);
    final n = nodes.length;
    // Two rings when crowded
    final perRing = n > 10 ? (n / 2).ceil() : n;
    final positions = <Offset>[];
    for (var i = 0; i < n; i++) {
      final ring = i < perRing ? 0 : 1;
      final count = ring == 0 ? perRing : n - perRing;
      final idx = ring == 0 ? i : i - perRing;
      final r = size * (ring == 0 ? 0.38 : 0.24);
      final a = -math.pi / 2 + 2 * math.pi * idx / math.max(count, 1) + (ring == 1 ? math.pi / math.max(count, 1) : 0);
      positions.add(center + Offset(math.cos(a) * r, math.sin(a) * r));
    }
    Color colorOf(String mac) => s.blocked.contains(mac) ? p.danger : (s.isNew(mac) ? p.warning : p.primary);
    const node = 52.0;

    return Stack(children: [
      Positioned.fill(
        child: CustomPaint(
          painter: _LinksPainter(
            center: center,
            points: positions,
            colors: [for (final x in nodes) colorOf(x.mac)],
            ring: p.border,
            blocked: [for (final x in nodes) s.blocked.contains(x.mac)],
          ),
        ),
      ),
      Positioned(
        left: center.dx - 50,
        top: center.dy - 42,
        child: Column(children: [
          Container(
            width: 100,
            height: 70,
            decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(22)),
            padding: EdgeInsets.all(6),
            child: Image.asset('assets/images/hero_router.png'),
          ),
          Text(s.router.modelName, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: p.text)),
        ]),
      ),
      for (var i = 0; i < n; i++)
        Positioned(
          left: positions[i].dx - 40,
          top: positions[i].dy - node / 2,
          width: 80,
          child: GestureDetector(
            onTap: () => openDeviceSheet(context, nodes[i].mac),
            child: Column(children: [
              Container(
                width: node,
                height: node,
                decoration: BoxDecoration(
                  color: p.card,
                  shape: BoxShape.circle,
                  border: Border.all(color: colorOf(nodes[i].mac), width: 2),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 8)],
                ),
                child: Icon(s.blocked.contains(nodes[i].mac) ? Icons.block_rounded : nodes[i].icon,
                    color: colorOf(nodes[i].mac), size: 24),
              ),
              SizedBox(height: 3),
              Text(nodes[i].name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: p.text)),
            ]),
          ),
        ),
      if (n == 0)
        Positioned.fill(
          child: Align(
            alignment: Alignment(0, 0.6),
            child: Text(tr('مفيش أجهزة متصلة'), style: TextStyle(color: p.muted)),
          ),
        ),
    ]);
  }
}

class _LinksPainter extends CustomPainter {
  final Offset center;
  final List<Offset> points;
  final List<Color> colors;
  final List<bool> blocked;
  final Color ring;
  _LinksPainter({required this.center, required this.points, required this.colors, required this.blocked, required this.ring});

  @override
  void paint(Canvas canvas, Size size) {
    final rp = Paint()
      ..color = ring
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final f in [0.24, 0.38]) {
      canvas.drawCircle(center, size.width * f, rp);
    }
    for (var i = 0; i < points.length; i++) {
      final paint = Paint()
        ..color = colors[i].withValues(alpha: 0.55)
        ..strokeWidth = 2;
      if (blocked[i]) {
        // dashed line for blocked devices
        final d = points[i] - center;
        final len = d.distance;
        final dir = d / len;
        for (var t = 0.0; t < len; t += 10) {
          canvas.drawLine(center + dir * t, center + dir * math.min(t + 5, len), paint);
        }
      } else {
        canvas.drawLine(center, points[i], paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LinksPainter old) => true;
}

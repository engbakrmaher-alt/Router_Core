import 'package:flutter/material.dart';

/// Router Core colours. Light: cream and deep green. Dark: green-black.
/// Read them with `context.pal`.
@immutable
class Palette extends ThemeExtension<Palette> {
  final Color bg; // page background
  final Color header; // top bar and dark buttons
  final Color onHeader;
  final Color card;
  final Color border;
  final Color text;
  final Color muted;
  final Color accent; // lime green
  final Color accentSoft; // pale green fill
  final Color primary; // deep green used for text/icons on light cards
  final Color danger;
  final Color warning;
  final Color success;

  const Palette({
    required this.bg,
    required this.header,
    required this.onHeader,
    required this.card,
    required this.border,
    required this.text,
    required this.muted,
    required this.accent,
    required this.accentSoft,
    required this.primary,
    required this.danger,
    required this.warning,
    required this.success,
  });

  static const light = Palette(
    bg: Color(0xFFF5F2E9),
    header: Color(0xFF1E4A2C),
    onHeader: Colors.white,
    card: Colors.white,
    border: Color(0xFFE6E1D3),
    text: Color(0xFF1C2A20),
    muted: Color(0xFF6B746C),
    accent: Color(0xFF7CC243),
    accentSoft: Color(0xFFE5F2D5),
    primary: Color(0xFF2C6B3F),
    danger: Color(0xFFD5534F),
    warning: Color(0xFFDB9A2E),
    success: Color(0xFF4E9F3D),
  );

  static const dark = Palette(
    bg: Color(0xFF0C1510),
    header: Color(0xFF12291B),
    onHeader: Color(0xFFE9F3E6),
    card: Color(0xFF15231B),
    border: Color(0xFF243A2C),
    text: Color(0xFFE6EEE5),
    muted: Color(0xFF93A196),
    accent: Color(0xFF8FD15A),
    accentSoft: Color(0xFF1F3A25),
    primary: Color(0xFF9AD66C),
    danger: Color(0xFFEF6F6A),
    warning: Color(0xFFE9B04F),
    success: Color(0xFF7CC66A),
  );

  @override
  Palette copyWith() => this;

  @override
  Palette lerp(ThemeExtension<Palette>? other, double t) => t < 0.5 ? this : (other as Palette? ?? this);
}

extension PaletteX on BuildContext {
  Palette get pal => Theme.of(this).extension<Palette>() ?? Palette.light;
}

/// White (or dark) rounded card with a soft border, like the reference design.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;
  final Color? color;
  final Color? borderColor;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin = const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    this.onTap,
    this.color,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final radius = BorderRadius.circular(18);
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: color ?? p.card,
        borderRadius: radius,
        border: Border.all(color: borderColor ?? p.border),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 12, offset: const Offset(0, 4)),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Deep green full-width button ("Manage Network" style). [danger] makes it red.
class PrimaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool busy;
  final bool danger;
  final bool outlined;

  const PrimaryButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.busy = false,
    this.danger = false,
    this.outlined = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final bg = danger ? p.danger : p.header;
    final fg = outlined ? (danger ? p.danger : p.primary) : Colors.white;
    final enabled = onPressed != null && !busy;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: SizedBox(
        height: 52,
        child: Material(
          color: outlined ? Colors.transparent : bg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: outlined ? BorderSide(color: danger ? p.danger : p.primary, width: 1.4) : BorderSide.none,
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: enabled ? onPressed : null,
            child: Center(
              child: busy
                  ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: fg))
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                      if (icon != null) ...[Icon(icon, color: fg, size: 20), const SizedBox(width: 8)],
                      Text(label, style: TextStyle(color: fg, fontSize: 16, fontWeight: FontWeight.w700)),
                    ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small rounded label, e.g. "Healthy", "Online", "جديد".
class Pill extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  final bool dot;
  const Pill(this.text, this.color, {super.key, this.icon, this.dot = false});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (dot) ...[
            Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 5),
          ],
          if (icon != null) ...[Icon(icon, size: 13, color: color), const SizedBox(width: 4)],
          Text(text, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
        ]),
      );
}

/// Rounded square icon with a pale green fill.
class IconTile extends StatelessWidget {
  final IconData icon;
  final Color? color;
  final double size;
  const IconTile(this.icon, {super.key, this.color, this.size = 46});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final c = color ?? p.primary;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(icon, color: c, size: size * 0.5),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
        child: Row(children: [
          Expanded(
            child: Text(text,
                style: TextStyle(fontFamily: 'Amiri', fontSize: 21, fontWeight: FontWeight.w700, color: context.pal.text)),
          ),
          if (trailing != null) trailing!,
        ]),
      );
}

/// Big page title + subtitle, like "Network Map / See your router...".
class PageHeading extends StatelessWidget {
  final String title;
  final String? highlight; // printed in accent colour after the title
  final String subtitle;
  const PageHeading(this.title, this.subtitle, {super.key, this.highlight});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text.rich(
          TextSpan(children: [
            TextSpan(text: title),
            if (highlight != null) TextSpan(text: ' $highlight', style: TextStyle(color: p.primary)),
          ]),
          style: TextStyle(fontFamily: 'Amiri', fontSize: 30, fontWeight: FontWeight.w700, color: p.text, height: 1.35),
        ),
        const SizedBox(height: 6),
        Text(subtitle, style: TextStyle(color: p.muted, fontSize: 14, height: 1.5)),
      ]),
    );
  }
}

class RouterCoreLogo extends StatelessWidget {
  final double size;
  const RouterCoreLogo({super.key, this.size = 96});

  @override
  Widget build(BuildContext context) =>
      Image.asset('assets/images/logo_mark.png', width: size, height: size, filterQuality: FilterQuality.high);
}

class SignalBars extends StatelessWidget {
  final int level; // 0..5
  final Color? color;
  const SignalBars(this.level, {super.key, this.color});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final on = color ?? p.accent;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 1; i <= 5; i++)
          Container(
            width: 5,
            height: 5.0 + i * 3,
            margin: const EdgeInsets.symmetric(horizontal: 1.2),
            decoration: BoxDecoration(
              color: i <= level ? on : p.muted.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
      ],
    );
  }
}

class ErrorBox extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  const ErrorBox(this.message, {super.key, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AppCard(
      borderColor: p.danger.withValues(alpha: 0.4),
      color: p.danger.withValues(alpha: 0.06),
      child: Row(children: [
        Icon(Icons.error_outline_rounded, color: p.danger),
        const SizedBox(width: 10),
        Expanded(child: Text(message, style: TextStyle(color: p.text, height: 1.45))),
        if (onRetry != null) TextButton(onPressed: onRetry, child: const Text('حاول تاني')),
      ]),
    );
  }
}

/// Simple secondary page with the green header, used by tools screens.
class SubPage extends StatelessWidget {
  final String title;
  final Widget body;
  final List<Widget>? actions;
  const SubPage({super.key, required this.title, required this.body, this.actions});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Scaffold(
      backgroundColor: p.header,
      appBar: AppBar(
        backgroundColor: p.header,
        foregroundColor: p.onHeader,
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: actions,
      ),
      body: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        child: Container(color: p.bg, child: body),
      ),
    );
  }
}

String fmtBytes(double bytes) {
  if (bytes < 1024) return '${bytes.toStringAsFixed(0)} بايت';
  const units = ['ك.ب', 'م.ب', 'ج.ب', 'ت.ب'];
  var v = bytes / 1024;
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(v < 10 ? 2 : 1)} ${units[i]}';
}

String fmtRate(double bitsPerSecond) {
  if (bitsPerSecond >= 1e6) return '${(bitsPerSecond / 1e6).toStringAsFixed(1)} Mbps';
  if (bitsPerSecond >= 1e3) return '${(bitsPerSecond / 1e3).toStringAsFixed(0)} Kbps';
  return '${bitsPerSecond.toStringAsFixed(0)} bps';
}

/// Kept so older screens compile; the new design has a plain background.
class LuxBackground extends StatelessWidget {
  final Widget child;
  const LuxBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) => child;
}

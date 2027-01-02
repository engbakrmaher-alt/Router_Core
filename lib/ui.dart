import 'package:flutter/material.dart';
import 'l10n.dart';
import 'screens/ribbon.dart';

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

  /// Light palette from three brand colours.
  static Palette makeLight({required Color header, required Color primary, required Color accent, required Color bg}) =>
      Palette(
        bg: bg,
        header: header,
        onHeader: Colors.white,
        card: Colors.white,
        border: Color.alphaBlend(header.withValues(alpha: 0.10), Color(0xFFE9E6DE)),
        text: Color.alphaBlend(header.withValues(alpha: 0.25), Color(0xFF1A1D1B)),
        muted: Color(0xFF6E7470),
        accent: accent,
        accentSoft: Color.alphaBlend(accent.withValues(alpha: 0.18), Colors.white),
        primary: primary,
        danger: Color(0xFFD5534F),
        warning: Color(0xFFDB9A2E),
        success: Color(0xFF4E9F3D),
      );

  /// Dark palette: near-black tinted with the brand colour.
  static Palette makeDark({required Color header, required Color accent}) {
    Color tint(double a, Color base) => Color.alphaBlend(header.withValues(alpha: a), base);
    return Palette(
      bg: tint(0.25, Color(0xFF0A0C0B)),
      header: tint(0.55, Color(0xFF0C0F0D)),
      onHeader: Color(0xFFEDF1EE),
      card: tint(0.30, Color(0xFF151816)),
      border: tint(0.35, Color(0xFF252A27)),
      text: Color(0xFFE8ECE9),
      muted: Color(0xFF98A09B),
      accent: accent,
      accentSoft: Color.alphaBlend(accent.withValues(alpha: 0.18), Color(0xFF151816)),
      primary: Color.lerp(accent, Colors.white, 0.15)!,
      danger: Color(0xFFEF6F6A),
      warning: Color(0xFFE9B04F),
      success: Color(0xFF7CC66A),
    );
  }

  static final dark = makeDark(header: Color(0xFF1E4A2C), accent: Color(0xFF8FD15A));

  /// "Ribbon Flow": plum header, lavender accents, peach and pink ribbon.
  static const ribbon = Palette(
    bg: Color(0xFFF6EFF8),
    header: Color(0xFF542766),
    onHeader: Colors.white,
    card: Color(0xFFFFFAF9),
    border: Color(0xFFE5D7E9),
    text: Color(0xFF392347),
    muted: Color(0xFF7C6984),
    accent: Color(0xFF9D76D5),
    accentSoft: Color(0xFFEEE3FA),
    primary: Color(0xFF8055B5),
    danger: Color(0xFFC8473F),
    warning: Color(0xFFD0803A),
    success: Color(0xFF38845B),
  );

  static const ribbonDark = Palette(
    bg: Color(0xFF1A1020),
    header: Color(0xFF3A1B48),
    onHeader: Color(0xFFF6EFF8),
    card: Color(0xFF24172C),
    border: Color(0xFF3A2A44),
    text: Color(0xFFF1E8F4),
    muted: Color(0xFFB3A3BA),
    accent: Color(0xFFB08CF0),
    accentSoft: Color(0xFF362547),
    primary: Color(0xFFC3A4F5),
    danger: Color(0xFFEF7A70),
    warning: Color(0xFFF0A868),
    success: Color(0xFF6FC593),
  );

  @override
  Palette copyWith() => this;

  @override
  Palette lerp(ThemeExtension<Palette>? other, double t) => t < 0.5 ? this : (other as Palette? ?? this);
}

class ThemeSpec {
  final String ar;
  final String en;
  final Palette light;
  final Palette dark;
  const ThemeSpec(this.ar, this.en, this.light, this.dark);
}

ThemeSpec _spec(String ar, String en, Color header, Color primary, Color accent, Color bg) => ThemeSpec(
      ar,
      en,
      Palette.makeLight(header: header, primary: primary, accent: accent, bg: bg),
      Palette.makeDark(header: header, accent: accent),
    );

/// Built-in colour themes. The first one is the original Router Core look.
final Map<String, ThemeSpec> kThemes = {
  'ribbon': ThemeSpec(tr('شريط بنفسجي'), 'Ribbon Flow', Palette.ribbon, Palette.ribbonDark),
  'forest': ThemeSpec(tr('غابة'), 'Forest', Palette.light, Palette.dark),
  'ocean': _spec(tr('محيط'), 'Ocean', Color(0xFF173A5E), Color(0xFF1F5F99), Color(0xFF3FA7F0), Color(0xFFF1F4F8)),
  'royal': _spec(tr('ملكي'), 'Royal', Color(0xFF34205A), Color(0xFF5B3A9A), Color(0xFFB08CF5), Color(0xFFF4F1F8)),
  'sand': _spec(tr('ذهبي'), 'Gold', Color(0xFF3B2F1C), Color(0xFF8A6A2C), Color(0xFFE0B04F), Color(0xFFF7F2E8)),
  'coral': _spec(tr('مرجاني'), 'Coral', Color(0xFF5A2025), Color(0xFFB2473F), Color(0xFFF2846E), Color(0xFFF8F1EF)),
  'teal': _spec(tr('فيروزي'), 'Teal', Color(0xFF0F4545), Color(0xFF1C7A72), Color(0xFF3CCFB6), Color(0xFFEFF6F4)),
  'contrast': ThemeSpec(
    'تباين عالي',
    'High contrast',
    const Palette(
      bg: Colors.white, header: Colors.black, onHeader: Colors.white, card: Colors.white, border: Colors.black,
      text: Colors.black, muted: Color(0xFF333333), accent: Color(0xFF0050D0), accentSoft: Color(0xFFDCE8FF),
      primary: Colors.black, danger: Color(0xFFB00020), warning: Color(0xFF8A4B00), success: Color(0xFF005A2B),
    ),
    const Palette(
      bg: Colors.black, header: Colors.black, onHeader: Colors.white, card: Color(0xFF0A0A0A), border: Colors.white,
      text: Colors.white, muted: Color(0xFFE0E0E0), accent: Color(0xFFFFE000), accentSoft: Color(0xFF2A2600),
      primary: Color(0xFFFFE000), danger: Color(0xFFFF6B6B), warning: Color(0xFFFFB84D), success: Color(0xFF7CFF9B),
    ),
  ),
  'colorblind': ThemeSpec(
    'لعمى الألوان',
    'Colour-blind safe',
    const Palette(
      bg: Color(0xFFF3F4F7), header: Color(0xFF1B3A6B), onHeader: Colors.white, card: Colors.white, border: Color(0xFFDADDE5),
      text: Color(0xFF1A1D24), muted: Color(0xFF666B75), accent: Color(0xFF3D8BFF), accentSoft: Color(0xFFE1ECFF),
      primary: Color(0xFF1F5FBF), danger: Color(0xFFE07000), warning: Color(0xFFB58900), success: Color(0xFF1F77B4),
    ),
    const Palette(
      bg: Color(0xFF0C1018), header: Color(0xFF101A2E), onHeader: Color(0xFFEDF1F7), card: Color(0xFF151B26), border: Color(0xFF263042),
      text: Color(0xFFE8ECF3), muted: Color(0xFF9AA3B2), accent: Color(0xFF5DA0FF), accentSoft: Color(0xFF1A2740),
      primary: Color(0xFF7DB3FF), danger: Color(0xFFFF9D3B), warning: Color(0xFFE6C34A), success: Color(0xFF5DA0FF),
    ),
  ),
  'graphite': _spec(tr('جرافيت'), 'Graphite', Color(0xFF23272B), Color(0xFF3E4650), Color(0xFF8FA3B8), Color(0xFFF2F3F4)),
};

extension PaletteX on BuildContext {
  Palette get pal => Theme.of(this).extension<Palette>() ?? Palette.ribbon;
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
          BoxShadow(color: p.header.withValues(alpha: 0.07), blurRadius: 0, offset: Offset(0, 3)),
          BoxShadow(color: p.header.withValues(alpha: 0.05), blurRadius: 14, offset: Offset(0, 6)),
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
    final gradient = !outlined && !danger
        ? LinearGradient(
            begin: AlignmentDirectional.centerEnd,
            end: AlignmentDirectional.centerStart,
            colors: [Color.lerp(p.header, Colors.white, 0.12)!, Color.lerp(p.header, Colors.black, 0.38)!],
          )
        : null;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: SizedBox(
        height: 46,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: gradient,
            color: gradient == null ? (outlined ? Colors.transparent : bg) : null,
            borderRadius: BorderRadius.circular(12),
            border: outlined ? Border.all(color: danger ? p.danger : p.border, width: 1.2) : null,
          ),
          child: Material(
            color: outlined ? p.accentSoft.withValues(alpha: 0.6) : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: enabled ? onPressed : null,
              child: Center(
                child: busy
                    ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: fg))
                    : Row(mainAxisSize: MainAxisSize.min, children: [
                        if (icon != null) ...[Icon(icon, color: fg, size: 19), SizedBox(width: 8)],
                        Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontSize: 15, fontWeight: FontWeight.w800))),
                      ]),
              ),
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
        padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (dot) ...[
            Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            SizedBox(width: 5),
          ],
          if (icon != null) ...[Icon(icon, size: 13, color: color), SizedBox(width: 4)],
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
        padding: EdgeInsets.fromLTRB(20, 18, 20, 6),
        child: Row(children: [
          Expanded(
            child: Text(text,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: context.pal.text)),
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
    // The Ribbon frame already shows the page title with its icon, so this
    // keeps only the explanation line under it.
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 2, 20, 8),
      child: Text(subtitle, style: TextStyle(color: p.muted, fontSize: 13.5, height: 1.5)),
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
            margin: EdgeInsets.symmetric(horizontal: 1.2),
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
        SizedBox(width: 10),
        Expanded(child: Text(message, style: TextStyle(color: p.text, height: 1.45))),
        if (onRetry != null) TextButton(onPressed: onRetry, child: Text(tr('حاول تاني'))),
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
  Widget build(BuildContext context) => RibbonFrame(title: title, actions: actions, body: body);
}

/// GB (1000) by default; GiB (1024) when the user picks binary units.
bool kBinaryUnits = false;

String fmtBytes(double bytes) {
  final base = kBinaryUnits ? 1024.0 : 1000.0;
  if (bytes < base) return digits(trf('{0} بايت', [bytes.toStringAsFixed(0)]));
  final units = kBinaryUnits
      ? ['KiB', 'MiB', 'GiB', 'TiB']
      : [tr('ك.ب'), tr('م.ب'), tr('ج.ب'), tr('ت.ب')];
  var v = bytes / base;
  var i = 0;
  while (v >= base && i < units.length - 1) {
    v /= base;
    i++;
  }
  return digits('${v.toStringAsFixed(v < 10 ? 2 : 1)} ${units[i]}');
}

String fmtRate(double bitsPerSecond) {
  if (bitsPerSecond >= 1e6) return digits('${(bitsPerSecond / 1e6).toStringAsFixed(1)} Mbps');
  if (bitsPerSecond >= 1e3) return digits('${(bitsPerSecond / 1e3).toStringAsFixed(0)} Kbps');
  return digits('${bitsPerSecond.toStringAsFixed(0)} bps');
}

/// Kept so older screens compile; the new design has a plain background.
class LuxBackground extends StatelessWidget {
  final Widget child;
  const LuxBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) => child;
}

/// "Open" arrow that points the reading direction (left in Arabic).
class ForwardChevron extends StatelessWidget {
  final Color? color;
  const ForwardChevron({super.key, this.color});

  @override
  Widget build(BuildContext context) => Icon(
        Directionality.of(context) == TextDirection.rtl ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
        color: color,
        textDirection: TextDirection.ltr,
      );
}

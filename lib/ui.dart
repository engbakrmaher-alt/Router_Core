import 'package:flutter/material.dart';

/// Router Core look: midnight navy, champagne gold, glass cards.
class AppColors {
  static const bg = Color(0xFF070A12);
  static const bg2 = Color(0xFF0E1424);
  static const card = Color(0xFF121A2C);
  static const cardHi = Color(0xFF18223A);
  static const gold = Color(0xFFD9B066);
  static const goldLight = Color(0xFFF6E2A8);
  static const goldDark = Color(0xFF9E7537);
  static const text = Color(0xFFEDE6D6);
  static const muted = Color(0xFF8C93A6);
  static const danger = Color(0xFFE2606F);
  static const success = Color(0xFF63C7A3);
  static const warning = Color(0xFFE8B85C);

  static const goldGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [goldLight, gold, goldDark],
  );
}

/// Dark navy background with a faint gold glow at the top.
class LuxBackground extends StatelessWidget {
  final Widget child;
  const LuxBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.bg2, AppColors.bg],
        ),
      ),
      child: Stack(children: [
        Positioned(
          top: -160,
          left: -80,
          right: -80,
          child: IgnorePointer(
            child: Container(
              height: 360,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [
                  AppColors.gold.withValues(alpha: 0.13),
                  AppColors.gold.withValues(alpha: 0.0),
                ]),
              ),
            ),
          ),
        ),
        child,
      ]),
    );
  }
}

/// Card with a thin gold hairline border.
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;
  final Color? borderColor;
  final Gradient? gradient;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin = const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    this.onTap,
    this.borderColor,
    this.gradient,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(22);
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: gradient ??
            LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppColors.cardHi.withValues(alpha: 0.95), AppColors.card.withValues(alpha: 0.95)],
            ),
        border: Border.all(color: borderColor ?? AppColors.gold.withValues(alpha: 0.16)),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 18, offset: const Offset(0, 8)),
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

/// Main action button with a gold gradient.
class GoldButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool busy;
  final bool danger;

  const GoldButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.busy = false,
    this.danger = false,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    return Opacity(
      opacity: enabled ? 1 : 0.6,
      child: Container(
        height: 54,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: danger
              ? const LinearGradient(colors: [Color(0xFFEF7A86), AppColors.danger])
              : AppColors.goldGradient,
          boxShadow: [
            BoxShadow(
              color: (danger ? AppColors.danger : AppColors.gold).withValues(alpha: 0.30),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: enabled ? onPressed : null,
            child: Center(
              child: busy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.bg),
                    )
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                      if (icon != null) ...[
                        Icon(icon, color: danger ? Colors.white : AppColors.bg, size: 20),
                        const SizedBox(width: 8),
                      ],
                      Text(label,
                          style: TextStyle(
                            color: danger ? Colors.white : AppColors.bg,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          )),
                    ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Text painted with the gold gradient.
class GoldText extends StatelessWidget {
  final String text;
  final TextStyle style;
  final TextAlign? align;
  const GoldText(this.text, {super.key, required this.style, this.align});

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (r) => AppColors.goldGradient.createShader(r),
      child: Text(text, style: style, textAlign: align),
    );
  }
}

class Pill extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  const Pill(this.text, this.color, {super.key, this.icon});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 12, color: color), const SizedBox(width: 4)],
          Text(text, style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w700)),
        ]),
      );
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
  const SignalBars(this.level, {super.key});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 1; i <= 5; i++)
            Container(
              width: 5,
              height: 5.0 + i * 3.2,
              margin: const EdgeInsets.symmetric(horizontal: 1.2),
              decoration: BoxDecoration(
                gradient: i <= level ? AppColors.goldGradient : null,
                color: i <= level ? null : Colors.white.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
        ],
      );
}

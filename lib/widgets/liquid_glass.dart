import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

/// Autentický Apple Liquid Glass efekt s optickým rozostřením, lomem světla
/// na zakřivených okrajích, 1px spekulárním světelným rámečkem a fyzikou pružiny.
class LiquidGlassContainer extends StatelessWidget {
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final Color tintColor;
  final double blurSigma;
  final bool activeHighlight;
  final List<BoxShadow>? shadows;

  const LiquidGlassContainer({
    super.key,
    required this.child,
    this.borderRadius = 20,
    this.padding,
    this.tintColor = const Color(0x5218181E),
    this.blurSigma = 24,
    this.activeHighlight = false,
    this.shadows,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    return Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: shadows ??
            [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.36),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: CustomPaint(
            foregroundPainter: _LiquidSpecularBorderPainter(
              borderRadius: borderRadius,
              active: activeHighlight,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                color: tintColor,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Colors.white.withValues(alpha: activeHighlight ? 0.22 : 0.14),
                    Colors.white.withValues(alpha: 0.03),
                    Colors.black.withValues(alpha: 0.14),
                    Colors.white.withValues(alpha: 0.07),
                  ],
                  stops: const [0.0, 0.35, 0.72, 1.0],
                ),
              ),
              child: padding != null
                  ? Padding(padding: padding!, child: child)
                  : child,
            ),
          ),
        ),
      ),
    );
  }
}

class _LiquidSpecularBorderPainter extends CustomPainter {
  final double borderRadius;
  final bool active;

  const _LiquidSpecularBorderPainter({
    required this.borderRadius,
    required this.active,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(0.5),
      Radius.circular(borderRadius),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: active ? 0.65 : 0.45),
          Colors.white.withValues(alpha: 0.12),
          Colors.white.withValues(alpha: 0.06),
          Colors.white.withValues(alpha: active ? 0.38 : 0.24),
        ],
        stops: const [0.0, 0.36, 0.68, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant _LiquidSpecularBorderPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius || oldDelegate.active != active;
}

/// Pružný iOS Liquid Glass dotyk využívající fyzikální SpringSimulation
class LiquidGlassPressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;
  final bool haptic;

  const LiquidGlassPressable({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.93,
    this.haptic = true,
  });

  @override
  State<LiquidGlassPressable> createState() => _LiquidGlassPressableState();
}

class _LiquidGlassPressableState extends State<LiquidGlassPressable>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController.unbounded(
    vsync: this,
    value: 1.0,
  );

  static const SpringDescription _spring = SpringDescription(
    mass: 1.0,
    stiffness: 420.0,
    damping: 22.0,
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _animateTo(double target) {
    _ctrl.animateWith(SpringSimulation(_spring, _ctrl.value, target, 0.0));
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null
          ? null
          : (_) => _animateTo(widget.pressedScale),
      onTapCancel: widget.onTap == null ? null : () => _animateTo(1.0),
      onTapUp: widget.onTap == null ? null : (_) => _animateTo(1.0),
      onTap: widget.onTap == null
          ? null
          : () {
              if (widget.haptic) HapticFeedback.lightImpact();
              widget.onTap!();
            },
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (_, child) => Transform.scale(
          scale: _ctrl.value.clamp(0.86, 1.08).toDouble(),
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}

/// Kulatá Liquid Glass čočka pro tlačítka Zpět (‹) a Zavřít (✕)
class LiquidGlassLensButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final double size;
  final double iconSize;
  final String? label;

  const LiquidGlassLensButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.size = 36,
    this.iconSize = 17,
    this.label,
  });

  @override
  Widget build(BuildContext context) {
    final hasLabel = label != null && label!.isNotEmpty;
    return LiquidGlassPressable(
      onTap: onTap,
      pressedScale: 0.90,
      child: LiquidGlassContainer(
        borderRadius: 999,
        blurSigma: 22,
        tintColor: const Color(0x5E141418),
        padding: hasLabel
            ? const EdgeInsets.symmetric(horizontal: 12, vertical: 7)
            : EdgeInsets.zero,
        child: hasLabel
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, color: Colors.white, size: iconSize),
                  const SizedBox(width: 4),
                  Text(
                    label!,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                  ),
                ],
              )
            : SizedBox(
                width: size,
                height: size,
                child: Icon(icon, color: Colors.white, size: iconSize),
              ),
      ),
    );
  }
}

/// Plovoucí Liquid Glass pilulka pro filtry kategorií a kvality
class LiquidGlassPill extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  final IconData? icon;

  const LiquidGlassPill({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return LiquidGlassPressable(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      haptic: false,
      pressedScale: 0.94,
      child: LiquidGlassContainer(
        borderRadius: 999,
        blurSigma: 20,
        activeHighlight: active,
        tintColor: active
            ? Colors.white.withValues(alpha: 0.88)
            : const Color(0x58141418),
        shadows: const [],
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 13.5,
                color: active ? Colors.black : Colors.white,
              ),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                color: active ? Colors.black : Colors.white,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.15,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
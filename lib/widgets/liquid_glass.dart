import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_shader/liquid_glass_shader.dart';

/// Skleněný kontejner postavený na Impeller shaderu (`GlassSurface`)
/// bez ostrých bílých obrysů – pouze s jemným odleskem shora/zdola.
class LiquidGlassContainer extends StatelessWidget {
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final Color? tintColor;
  final double? blurSigma;
  final bool activeHighlight;
  final List<BoxShadow>? shadows;
  final bool shareBackdrop;
  final GlassStyle? style;

  const LiquidGlassContainer({
    super.key,
    required this.child,
    this.borderRadius = 22,
    this.padding,
    this.tintColor,
    this.blurSigma,
    this.activeHighlight = false,
    this.shadows,
    this.shareBackdrop = false,
    this.style,
  });

  @override
  Widget build(BuildContext context) {
    final effStyle =
        style ?? (activeHighlight ? GlassStyle.regular : GlassStyle.clear);
    return GlassSurface(
      borderRadius: BorderRadius.circular(borderRadius),
      padding: padding ?? EdgeInsets.zero,
      style: effStyle,
      shareBackdrop: shareBackdrop,
      rim: const Color(0x14FFFFFF),
      edge: Colors.transparent,
      shadows: shadows ??
          const [
            BoxShadow(
              color: Color(0x36000000),
              blurRadius: 18,
              offset: Offset(0, 6),
            ),
          ],
      child: activeHighlight
          ? DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xCC0A0A0E),
                borderRadius: BorderRadius.circular(borderRadius),
              ),
              child: child,
            )
          : child,
    );
  }
}

/// Pružný dotyk s fyzikou SpringSimulation.
class LiquidGlassPressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;
  final bool haptic;

  const LiquidGlassPressable({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 1.05,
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
          scale: _ctrl.value.clamp(0.90, 1.08).toDouble(),
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}

/// Kulatá skleněná čočka (‹, ✕, ikona) nad `GlassSurface` bez ostré linky,
/// se zvětšením 1.0 -> 1.05 při dotyku.
class LiquidGlassIconButton extends StatefulWidget {
  final IconData icon;
  final VoidCallback onTap;
  final double size;
  final double iconSize;
  final String? label;
  final bool shareBackdrop;

  const LiquidGlassIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.size = 36,
    this.iconSize = 17,
    this.label,
    this.shareBackdrop = false,
  });

  @override
  State<LiquidGlassIconButton> createState() => _LiquidGlassIconButtonState();
}

class _LiquidGlassIconButtonState extends State<LiquidGlassIconButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final hasLabel = widget.label != null && widget.label!.isNotEmpty;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: () {
        HapticFeedback.lightImpact();
        widget.onTap();
      },
      child: AnimatedScale(
        scale: _pressed ? 1.05 : 1.0,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutBack,
        child: GlassSurface(
          borderRadius: BorderRadius.circular(999),
          style: GlassStyle.clear,
          shareBackdrop: widget.shareBackdrop,
          rim: const Color(0x14FFFFFF),
          edge: Colors.transparent,
          shadows: const [
            BoxShadow(
              color: Color(0x36000000),
              blurRadius: 16,
              offset: Offset(0, 5),
            ),
          ],
          padding: hasLabel
              ? const EdgeInsets.symmetric(horizontal: 12, vertical: 7)
              : EdgeInsets.zero,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(999),
            ),
            child: hasLabel
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(widget.icon,
                          color: Colors.white, size: widget.iconSize),
                      const SizedBox(width: 4),
                      Text(
                        widget.label!,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ],
                  )
                : SizedBox(
                    width: widget.size,
                    height: widget.size,
                    child: Icon(
                      widget.icon,
                      color: Colors.white,
                      size: widget.iconSize,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Alias pro zachování kompatibility napříč existujícími obrazovkami.
class LiquidGlassLensButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final double size;
  final double iconSize;
  final String? label;
  final bool shareBackdrop;

  const LiquidGlassLensButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.size = 36,
    this.iconSize = 17,
    this.label,
    this.shareBackdrop = false,
  });

  @override
  Widget build(BuildContext context) {
    return LiquidGlassIconButton(
      icon: icon,
      onTap: onTap,
      size: size,
      iconSize: iconSize,
      label: label,
      shareBackdrop: shareBackdrop,
    );
  }
}

/// Plovoucí skleněná pilulka nad `GlassSurface` bez ostré bílé linky.
/// Aktivní stav má zapuštěnou tmavou výplň s čitelným bílým textem.
class LiquidGlassPill extends StatefulWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  final IconData? icon;
  final bool shareBackdrop;

  const LiquidGlassPill({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
    this.icon,
    this.shareBackdrop = false,
  });

  @override
  State<LiquidGlassPill> createState() => _LiquidGlassPillState();
}

class _LiquidGlassPillState extends State<LiquidGlassPill> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.active;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: () {
        HapticFeedback.lightImpact();
        widget.onTap();
      },
      child: AnimatedScale(
        scale: _pressed ? 1.05 : 1.0,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutBack,
        child: GlassSurface(
          borderRadius: BorderRadius.circular(999),
          style: GlassStyle.clear,
          shareBackdrop: widget.shareBackdrop,
          rim: const Color(0x14FFFFFF),
          edge: Colors.transparent,
          shadows: const [
            BoxShadow(
              color: Color(0x2E000000),
              blurRadius: 14,
              offset: Offset(0, 4),
            ),
          ],
          padding: EdgeInsets.zero,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: active
                  ? const Color(0xCC0A0A0E)
                  : Colors.black.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.icon != null) ...[
                  Icon(
                    widget.icon,
                    size: 13.5,
                    color: active ? Colors.white : const Color(0xFFE5E5EA),
                  ),
                  const SizedBox(width: 5),
                ],
                Text(
                  widget.label,
                  style: TextStyle(
                    color: active ? Colors.white : const Color(0xFFE5E5EA),
                    fontSize: 12.5,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                    letterSpacing: -0.15,
                    decoration: TextDecoration.none,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
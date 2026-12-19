import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:liquid_glass_shader/liquid_glass_shader.dart';

import '../models/models.dart';
export '../models/models.dart' show AppHaptics;

/// Skleněný kontejner postavený na Impeller shaderu (`GlassSurface`)
/// bez ostrých bílých obrysů (`rim: false, edge: false`) a bez vnitřního dvojitého rámečku.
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
    final paddedChild =
        padding != null ? Padding(padding: padding!, child: child) : child;

    return GlassSurface(
      borderRadius: BorderRadius.circular(borderRadius),
      padding: EdgeInsets.zero,
      style: effStyle,
      shareBackdrop: shareBackdrop,
      rim: false,
      edge: false,
      shadows: shadows ??
          const [
            BoxShadow(
              color: Color(0x36000000),
              blurRadius: 18,
              offset: Offset(0, 6),
            ),
          ],
      child: activeHighlight
          ? ColoredBox(
              color: const Color(0xCC0A0A0E),
              child: paddedChild,
            )
          : paddedChild,
    );
  }
}

/// Lehký, vysoce průhledný Liquid Glass povrch pro přehrávač a jeho panely
/// (jemný blur bez mléčného shader zkreslení přes tmavý videoobraz).
class PlayerGlassSurface extends StatelessWidget {
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final double blurSigma;
  final Color? fillColor;
  final Color? borderColor;
  final bool active;

  const PlayerGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = 20,
    this.padding,
    this.blurSigma = 7.0,
    this.fillColor,
    this.borderColor,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    final effFill = fillColor ??
        (active
            ? Colors.white.withValues(alpha: 0.22)
            : const Color(0xFF0E0E14).withValues(alpha: 0.34));
    final effBorder = borderColor ??
        (active
            ? Colors.white.withValues(alpha: 0.42)
            : Colors.white.withValues(alpha: 0.16));

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: effFill,
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(color: effBorder, width: 0.7),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Vysoce průhledné kulaté nebo textové tlačítko do ovládací lišty přehrávače.
class PlayerGlassIconButton extends StatefulWidget {
  final IconData icon;
  final VoidCallback onTap;
  final double size;
  final double iconSize;
  final String? label;

  const PlayerGlassIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.size = 38,
    this.iconSize = 18,
    this.label,
  });

  @override
  State<PlayerGlassIconButton> createState() => _PlayerGlassIconButtonState();
}

class _PlayerGlassIconButtonState extends State<PlayerGlassIconButton> {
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
        AppHaptics.light();
        widget.onTap();
      },
      child: AnimatedScale(
        scale: _pressed ? 0.92 : 1.0,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 6.5, sigmaY: 6.5),
            child: Container(
              width: hasLabel ? null : widget.size,
              height: hasLabel ? null : widget.size,
              padding: hasLabel
                  ? const EdgeInsets.symmetric(horizontal: 13, vertical: 8)
                  : EdgeInsets.zero,
              decoration: BoxDecoration(
                color: _pressed
                    ? Colors.white.withValues(alpha: 0.22)
                    : Colors.black.withValues(alpha: 0.26),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.20),
                  width: 0.7,
                ),
              ),
              alignment: Alignment.center,
              child: hasLabel
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          widget.icon,
                          color: Colors.white,
                          size: widget.iconSize,
                        ),
                        const SizedBox(width: 5),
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
                  : Icon(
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

/// Vysoce průhledná pilulka pro přehrávač a jeho panely (`Zvuk a titulky`, rychlost, časovač).
class PlayerGlassPill extends StatefulWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  final IconData? icon;
  final EdgeInsetsGeometry padding;

  const PlayerGlassPill({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
    this.icon,
    this.padding = const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
  });

  @override
  State<PlayerGlassPill> createState() => _PlayerGlassPillState();
}

class _PlayerGlassPillState extends State<PlayerGlassPill> {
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
        AppHaptics.selection();
        widget.onTap();
      },
      child: AnimatedScale(
        scale: _pressed ? 0.94 : 1.0,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 6.5, sigmaY: 6.5),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: widget.padding,
              decoration: BoxDecoration(
                color: active
                    ? Colors.white.withValues(alpha: 0.92)
                    : (_pressed
                        ? Colors.white.withValues(alpha: 0.18)
                        : Colors.black.withValues(alpha: 0.28)),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: active
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.20),
                  width: 0.7,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (widget.icon != null) ...[
                    Icon(
                      widget.icon,
                      size: 14,
                      color: active ? Colors.black : Colors.white,
                    ),
                    const SizedBox(width: 5.5),
                  ],
                  Text(
                    widget.label,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      color: active ? Colors.black : Colors.white,
                      fontSize: 12.5,
                      fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                      letterSpacing: -0.15,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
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
              if (widget.haptic) AppHaptics.light();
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

/// Kulatá skleněná čočka nebo pilulka s textem (`‹ Zpět`, `✕`, ikona) nad `GlassSurface`
/// bez dvojitého vnitřního oválného okraje.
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
        AppHaptics.light();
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
          rim: false,
          edge: false,
          shadows: const [
            BoxShadow(
              color: Color(0x36000000),
              blurRadius: 16,
              offset: Offset(0, 5),
            ),
          ],
          padding: EdgeInsets.zero,
          child: hasLabel
              ? ColoredBox(
                  color: Colors.black.withValues(alpha: 0.16),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          widget.icon,
                          color: Colors.white,
                          size: widget.iconSize,
                        ),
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
                    ),
                  ),
                )
              : Container(
                  width: widget.size,
                  height: widget.size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black.withValues(alpha: 0.16),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    widget.icon,
                    color: Colors.white,
                    size: widget.iconSize,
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

/// Plovoucí skleněná pilulka nad `GlassSurface` bez ostré bílé linky a bez dvojitého okraje.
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
        AppHaptics.light();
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
          rim: false,
          edge: false,
          shadows: const [
            BoxShadow(
              color: Color(0x2E000000),
              blurRadius: 14,
              offset: Offset(0, 4),
            ),
          ],
          padding: EdgeInsets.zero,
          child: ColoredBox(
            color: active
                ? const Color(0xCC0A0A0E)
                : Colors.black.withValues(alpha: 0.14),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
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
      ),
    );
  }
}
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:liquid_glass_shader/liquid_glass_shader.dart';

import '../models/models.dart';
export '../models/models.dart' show AppHaptics;

/// Paleta a prolínaný gradient převzatý přímo z loga KINO+ (oranžová → korálová → růžová).
class KinoLogoStyle {
  static const Color orange = Color(0xFFFF7A00);
  static const Color coral = Color(0xFFFF4F4F);
  static const Color pink = Color(0xFFFF2D78);

  static const LinearGradient gradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [orange, coral, pink],
  );

  static const LinearGradient diagonalGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [orange, coral, pink],
  );
}

/// Skleněný kontejner postavený na skutečném Impeller shaderu (`GlassSurface`).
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
              color: tintColor ?? const Color(0xB80A0A0E),
              child: paddedChild,
            )
          : (tintColor != null
              ? ColoredBox(color: tintColor!, child: paddedChild)
              : paddedChild),
    );
  }
}

/// Skutečný Apple Liquid Glass shader povrch (`GlassSurface`) naladěný pro video přehrávač
/// (čirý, pružný, s jemným tmavým nádechem pro perfektní čitelnost bez mléčného zákalu).
class PlayerGlassSurface extends StatelessWidget {
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final Color? fillColor;
  final bool active;
  final List<BoxShadow>? shadows;

  const PlayerGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = 22,
    this.padding,
    this.fillColor,
    this.active = false,
    this.shadows,
  });

  @override
  Widget build(BuildContext context) {
    final tint = fillColor ??
        (active
            ? Colors.white.withValues(alpha: 0.22)
            : Colors.black.withValues(alpha: 0.18));

    return GlassSurface(
      borderRadius: BorderRadius.circular(borderRadius),
      padding: EdgeInsets.zero,
      style: GlassStyle.clear,
      shareBackdrop: false,
      rim: false,
      edge: false,
      shadows: shadows ??
          const [
            BoxShadow(
              color: Color(0x40000000),
              blurRadius: 20,
              offset: Offset(0, 8),
            ),
          ],
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: tint,
          borderRadius: BorderRadius.circular(borderRadius),
          border: Border.all(
            color: Colors.white.withValues(alpha: active ? 0.34 : 0.16),
            width: 0.6,
          ),
        ),
        child: child,
      ),
    );
  }
}

/// Kulaté nebo textové Liquid Glass tlačítko pro přehrávač s pružnou Apple animací.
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

class _PlayerGlassIconButtonState extends State<PlayerGlassIconButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scaleCtrl = AnimationController.unbounded(
    vsync: this,
    value: 1.0,
  );
  bool _pressed = false;

  static const SpringDescription _spring = SpringDescription(
    mass: 1.0,
    stiffness: 480.0,
    damping: 22.0,
  );

  @override
  void dispose() {
    _scaleCtrl.dispose();
    super.dispose();
  }

  void _springTo(double target) {
    _scaleCtrl.animateWith(SpringSimulation(_spring, _scaleCtrl.value, target, 0));
  }

  @override
  Widget build(BuildContext context) {
    final hasLabel = widget.label != null && widget.label!.isNotEmpty;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) {
        setState(() => _pressed = true);
        _springTo(1.10);
      },
      onTapCancel: () {
        setState(() => _pressed = false);
        _springTo(1.0);
      },
      onTapUp: (_) {
        setState(() => _pressed = false);
        _springTo(1.0);
      },
      onTap: () {
        AppHaptics.light();
        widget.onTap();
      },
      child: AnimatedBuilder(
        animation: _scaleCtrl,
        builder: (_, child) => Transform.scale(
          scale: _scaleCtrl.value.clamp(0.88, 1.16).toDouble(),
          child: child,
        ),
        child: GlassSurface(
          borderRadius: BorderRadius.circular(999),
          style: GlassStyle.clear,
          shareBackdrop: false,
          rim: false,
          edge: false,
          shadows: const [
            BoxShadow(
              color: Color(0x30000000),
              blurRadius: 14,
              offset: Offset(0, 4),
            ),
          ],
          padding: EdgeInsets.zero,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            width: hasLabel ? null : widget.size,
            height: hasLabel ? null : widget.size,
            padding: hasLabel
                ? const EdgeInsets.symmetric(horizontal: 13, vertical: 8)
                : EdgeInsets.zero,
            decoration: BoxDecoration(
              color: _pressed
                  ? Colors.white.withValues(alpha: 0.22)
                  : Colors.black.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: Colors.white.withValues(alpha: _pressed ? 0.36 : 0.16),
                width: 0.6,
              ),
            ),
            alignment: Alignment.center,
            child: hasLabel
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        transitionBuilder: (c, a) =>
                            ScaleTransition(scale: a, child: c),
                        child: Icon(
                          widget.icon,
                          key: ValueKey(widget.icon),
                          color: Colors.white,
                          size: widget.iconSize,
                        ),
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
                : AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    transitionBuilder: (c, a) => ScaleTransition(
                      scale: a,
                      child: FadeTransition(opacity: a, child: c),
                    ),
                    child: Icon(
                      widget.icon,
                      key: ValueKey(widget.icon),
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

/// Liquid Glass pilulka pro přehrávač a jeho panely s pružnou Apple animací.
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

class _PlayerGlassPillState extends State<PlayerGlassPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scaleCtrl = AnimationController.unbounded(
    vsync: this,
    value: 1.0,
  );
  bool _pressed = false;

  static const SpringDescription _spring = SpringDescription(
    mass: 1.0,
    stiffness: 460.0,
    damping: 22.0,
  );

  @override
  void dispose() {
    _scaleCtrl.dispose();
    super.dispose();
  }

  void _springTo(double target) {
    _scaleCtrl.animateWith(SpringSimulation(_spring, _scaleCtrl.value, target, 0));
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.active;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) {
        setState(() => _pressed = true);
        _springTo(1.07);
      },
      onTapCancel: () {
        setState(() => _pressed = false);
        _springTo(1.0);
      },
      onTapUp: (_) {
        setState(() => _pressed = false);
        _springTo(1.0);
      },
      onTap: () {
        AppHaptics.selection();
        widget.onTap();
      },
      child: AnimatedBuilder(
        animation: _scaleCtrl,
        builder: (_, child) => Transform.scale(
          scale: _scaleCtrl.value.clamp(0.90, 1.12).toDouble(),
          child: child,
        ),
        child: GlassSurface(
          borderRadius: BorderRadius.circular(999),
          style: GlassStyle.clear,
          shareBackdrop: false,
          rim: false,
          edge: false,
          shadows: const [
            BoxShadow(
              color: Color(0x2E000000),
              blurRadius: 12,
              offset: Offset(0, 4),
            ),
          ],
          padding: EdgeInsets.zero,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: widget.padding,
            decoration: BoxDecoration(
              color: active
                  ? Colors.white.withValues(alpha: 0.90)
                  : (_pressed
                      ? Colors.white.withValues(alpha: 0.20)
                      : Colors.black.withValues(alpha: 0.16)),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: active
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.18),
                width: 0.6,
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
          scale: _ctrl.value.clamp(0.90, 1.10).toDouble(),
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}

/// Kulatá skleněná čočka nebo pilulka s textem (`‹ Zpět`, `✕`, ikona) nad `GlassSurface`.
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

class _LiquidGlassIconButtonState extends State<LiquidGlassIconButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scaleCtrl = AnimationController.unbounded(
    vsync: this,
    value: 1.0,
  );

  static const SpringDescription _spring = SpringDescription(
    mass: 1.0,
    stiffness: 460.0,
    damping: 22.0,
  );

  @override
  void dispose() {
    _scaleCtrl.dispose();
    super.dispose();
  }

  void _springTo(double target) {
    _scaleCtrl.animateWith(SpringSimulation(_spring, _scaleCtrl.value, target, 0));
  }

  @override
  Widget build(BuildContext context) {
    final hasLabel = widget.label != null && widget.label!.isNotEmpty;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _springTo(1.08),
      onTapCancel: () => _springTo(1.0),
      onTapUp: (_) => _springTo(1.0),
      onTap: () {
        AppHaptics.light();
        widget.onTap();
      },
      child: AnimatedBuilder(
        animation: _scaleCtrl,
        builder: (_, child) => Transform.scale(
          scale: _scaleCtrl.value.clamp(0.90, 1.12).toDouble(),
          child: child,
        ),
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

/// Plovoucí skleněná pilulka nad `GlassSurface`.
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

class _LiquidGlassPillState extends State<LiquidGlassPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scaleCtrl = AnimationController.unbounded(
    vsync: this,
    value: 1.0,
  );

  static const SpringDescription _spring = SpringDescription(
    mass: 1.0,
    stiffness: 460.0,
    damping: 22.0,
  );

  @override
  void dispose() {
    _scaleCtrl.dispose();
    super.dispose();
  }

  void _springTo(double target) {
    _scaleCtrl.animateWith(SpringSimulation(_spring, _scaleCtrl.value, target, 0));
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.active;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _springTo(1.06),
      onTapCancel: () => _springTo(1.0),
      onTapUp: (_) => _springTo(1.0),
      onTap: () {
        AppHaptics.light();
        widget.onTap();
      },
      child: AnimatedBuilder(
        animation: _scaleCtrl,
        builder: (_, child) => Transform.scale(
          scale: _scaleCtrl.value.clamp(0.90, 1.10).toDouble(),
          child: child,
        ),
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
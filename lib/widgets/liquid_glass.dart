import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:liquid_glass_shader/liquid_glass_shader.dart';

import '../models/models.dart';
export '../models/models.dart' show AppHaptics;

/// Globální signál pro čisté obnovení Impeller Liquid Glass vrstvy (např. spodní navigace)
/// po návratu z fullscreen `UiKitView` přehrávače, změně orientace nebo návratu z pozadí.
class LiquidGlassRefresh {
  LiquidGlassRefresh._();

  static final ValueNotifier<int> epoch = ValueNotifier<int>(0);
  static bool _scheduled = false;

  static void refreshNow() {
    epoch.value++;
  }

  static void scheduleRefresh({
    Duration delay = const Duration(milliseconds: 180),
  }) {
    if (_scheduled) return;
    _scheduled = true;
    Future<void>.delayed(delay, () {
      _scheduled = false;
      epoch.value++;
    });
  }
}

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

/// Průhledný skleněný povrch nad nativním video `UiKitView` založený na `BackdropFilter`,
/// nízké průhlednosti pozadí, vnitřním světelném gradientu a tenkém skleněném okraji.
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
    final br = BorderRadius.circular(borderRadius);
    final baseTint = fillColor ??
        Colors.white.withValues(alpha: active ? 0.16 : 0.10);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: br,
        boxShadow: shadows ??
            const [
              BoxShadow(
                color: Color(0x28000000),
                blurRadius: 18,
                offset: Offset(0, 6),
              ),
            ],
      ),
      child: ClipRRect(
        borderRadius: br,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: baseTint,
              borderRadius: br,
            ),
            child: Container(
              padding: padding,
              decoration: BoxDecoration(
                borderRadius: br,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Colors.white.withValues(alpha: active ? 0.28 : 0.22),
                    Colors.white.withValues(alpha: active ? 0.08 : 0.04),
                  ],
                ),
                border: Border.all(
                  color: Colors.white.withValues(alpha: active ? 0.42 : 0.28),
                  width: 1.0,
                ),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Průhledné kulaté nebo textové skleněné tlačítko pro HUD přehrávače nad `UiKitView`.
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
    final br = BorderRadius.circular(999);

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
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: br,
            boxShadow: const [
              BoxShadow(
                color: Color(0x22000000),
                blurRadius: 12,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: br,
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                curve: Curves.easeOutCubic,
                width: hasLabel ? null : widget.size,
                height: hasLabel ? null : widget.size,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: _pressed ? 0.20 : 0.10),
                  borderRadius: br,
                ),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  curve: Curves.easeOutCubic,
                  padding: hasLabel
                      ? const EdgeInsets.symmetric(horizontal: 13, vertical: 8)
                      : EdgeInsets.zero,
                  decoration: BoxDecoration(
                    borderRadius: br,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Colors.white.withValues(alpha: _pressed ? 0.32 : 0.22),
                        Colors.white.withValues(alpha: _pressed ? 0.10 : 0.04),
                      ],
                    ),
                    border: Border.all(
                      color:
                          Colors.white.withValues(alpha: _pressed ? 0.44 : 0.28),
                      width: 1.0,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: hasLabel
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 140),
                              child: Icon(
                                widget.icon,
                                key: ValueKey(widget.icon),
                                color: Colors.white,
                                size: widget.iconSize,
                                shadows: const [
                                  Shadow(
                                    color: Color(0x45000000),
                                    blurRadius: 4,
                                  ),
                                ],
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
                                shadows: [
                                  Shadow(
                                    color: Color(0x45000000),
                                    blurRadius: 4,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      : AnimatedSwitcher(
                          duration: const Duration(milliseconds: 140),
                          child: Icon(
                            widget.icon,
                            key: ValueKey(widget.icon),
                            color: Colors.white,
                            size: widget.iconSize,
                            shadows: const [
                              Shadow(
                                color: Color(0x45000000),
                                blurRadius: 4,
                              ),
                            ],
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Průhledná skleněná pilulka pro HUD přehrávače a jeho popovery nad `UiKitView`.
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
    final br = BorderRadius.circular(999);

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
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: br,
            boxShadow: const [
              BoxShadow(
                color: Color(0x22000000),
                blurRadius: 10,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: br,
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(
                    alpha: active ? 0.22 : (_pressed ? 0.18 : 0.10),
                  ),
                  borderRadius: br,
                ),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  curve: Curves.easeOutCubic,
                  padding: widget.padding,
                  decoration: BoxDecoration(
                    borderRadius: br,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Colors.white.withValues(
                          alpha: active ? 0.34 : (_pressed ? 0.30 : 0.22),
                        ),
                        Colors.white.withValues(
                          alpha: active ? 0.10 : (_pressed ? 0.08 : 0.04),
                        ),
                      ],
                    ),
                    border: Border.all(
                      color: Colors.white.withValues(
                        alpha: active ? 0.52 : (_pressed ? 0.42 : 0.28),
                      ),
                      width: 1.0,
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
                          color: Colors.white,
                          shadows: const [
                            Shadow(
                              color: Color(0x45000000),
                              blurRadius: 4,
                            ),
                          ],
                        ),
                        const SizedBox(width: 5.5),
                      ],
                      Text(
                        widget.label,
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight:
                              active ? FontWeight.w800 : FontWeight.w600,
                          letterSpacing: -0.15,
                          decoration: TextDecoration.none,
                          shadows: const [
                            Shadow(
                              color: Color(0x45000000),
                              blurRadius: 4,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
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
    this.pressedScale = 0.96,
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
    stiffness: 460.0,
    damping: 30.0,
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
          scale: _ctrl.value.clamp(0.90, 1.05).toDouble(),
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
        scale: _pressed ? 0.94 : 1.0,
        duration: const Duration(milliseconds: 130),
        curve: Curves.easeOutCubic,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: GlassSurface(
            borderRadius: BorderRadius.circular(999),
            style: GlassStyle.clear,
            shareBackdrop: widget.shareBackdrop,
            rim: false,
            edge: false,
            shadows: const [
              BoxShadow(
                color: Color(0x30000000),
                blurRadius: 16,
                offset: Offset(0, 5),
              ),
            ],
            padding: EdgeInsets.zero,
            child: hasLabel
                ? ColoredBox(
                    color: Colors.black.withValues(alpha: 0.14),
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
                      color: Colors.black.withValues(alpha: 0.14),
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
        scale: _pressed ? 0.94 : 1.0,
        duration: const Duration(milliseconds: 130),
        curve: Curves.easeOutCubic,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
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
      ),
    );
  }
}
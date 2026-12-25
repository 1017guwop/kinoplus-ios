import 'dart:async';
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:liquid_glass_shader/liquid_glass_shader.dart';

import '../models/models.dart';
export '../models/models.dart' show AppHaptics;

/// Globální signál pro čisté obnovení Impeller Liquid Glass vrstvy (spodní lišta)
/// s debouncem, aby obnova proběhla až po dokončení iOS rotace i animace návratu (~480 ms).
class LiquidGlassRefresh {
  LiquidGlassRefresh._();

  static final ValueNotifier<int> epoch = ValueNotifier<int>(0);
  static Timer? _debounceTimer;

  static void refreshNow() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    epoch.value++;
  }

  static void scheduleRefresh({
    Duration delay = const Duration(milliseconds: 480),
  }) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(delay, () {
      _debounceTimer = null;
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

/// Minimální ochranný tmavý gradient (24 px) čistě u spodní hrany pod plovoucí kapslí,
/// aby plakáty procházely přímo pod celou křišťálově čirou skleněnou navigací.
class LiquidGlassBottomFade extends StatelessWidget {
  final double height;

  const LiquidGlassBottomFade({super.key, this.height = 24});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: Container(
          height: height,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0x00000000),
                Color(0xA6000000),
              ],
              stops: [0.0, 1.0],
            ),
          ),
        ),
      ),
    );
  }
}

/// Spodní navigace poháněná oficiálním GPU shaderem `liquid_glass_shader: ^0.4.1`:
/// - Křišťálově čirá kapsle bez mléčné mlhy a bez tlustých šedých okrajů (`tinting: 0.0`, `rim: false`, `edge: false`).
/// - Klidová aktivní pilulka: tmavě kouřová (`Color(0x6608080C)`) bez rámečku a bez šedého obrysu.
/// - Dotyk / tažení prstem: čirá zvětšovací čočka (`magnification: 1.28`) s duhovou chromatickou aberací
///   (`dispersion: 0.75`) a živou želatinovou fyzikou (`maxStretch: 0.45`, `rubberBand: 0.25`).
/// - Čisté ikonky i text bez jakýchkoliv stínů.
class KinoLiquidTabBar extends StatelessWidget {
  final int tabCount;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final List<IconData> idleIcons;
  final List<IconData> activeIcons;
  final List<String> labels;
  final int refreshEpoch;

  const KinoLiquidTabBar({
    super.key,
    required this.tabCount,
    required this.selectedIndex,
    required this.onSelected,
    required this.idleIcons,
    required this.activeIcons,
    required this.labels,
    this.refreshEpoch = 0,
  });

  @override
  Widget build(BuildContext context) {
    return GlassScope(
      key: ValueKey('tab_glass_scope_$refreshEpoch'),
      tinting: 0.0,
      style: GlassStyle.clear,
      theme: GlassThemeData.dark(),
      child: LiquidTabBar(
        key: ValueKey('liquid_tab_bar_$refreshEpoch'),
        tabCount: tabCount,
        selectedIndex: selectedIndex,
        onSelected: onSelected,
        style: GlassStyle.clear,
        shareBackdrop: false,
        rim: false,
        edge: false,
        shadows: const [],
        metrics: LiquidTabBarMetrics.stacked.copyWith(
          thickness: 62,
          tabExtent: double.infinity,
        ),
        lens: const LiquidTabBarLens(
          tint: Color(0x6608080C),
          specular: 0.0,
          dispersion: 0.75,
          magnification: 1.28,
          liftedExtent: 1.32,
          liftedThickness: 1.35,
        ),
        motion: LiquidTabBarMotion.standard.copyWith(
          maxStretch: 0.45,
          rubberBand: 0.25,
          pressedScale: 1.04,
        ),
        onTick: LiquidTabBar.selectionClick,
        tabBuilder: (context, index, active) {
          final color =
              active ? Colors.white : Colors.white.withValues(alpha: 0.80);
          return Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                active ? activeIcons[index] : idleIcons[index],
                color: color,
                size: 22,
              ),
              const SizedBox(height: 2),
              Text(
                labels[index],
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  color: color,
                  fontSize: 10.5,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                  letterSpacing: -0.2,
                  decoration: TextDecoration.none,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Skleněný kontejner postavený přímo na Impeller GPU shaderu (`GlassSurface`).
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
  final bool rim;
  final bool edge;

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
    this.rim = false,
    this.edge = false,
  });

  @override
  Widget build(BuildContext context) {
    final effStyle = style ?? GlassStyle.clear;
    final paddedChild =
        padding != null ? Padding(padding: padding!, child: child) : child;

    return GlassSurface(
      borderRadius: BorderRadius.circular(borderRadius),
      padding: EdgeInsets.zero,
      style: effStyle,
      shareBackdrop: shareBackdrop,
      rim: rim,
      edge: edge,
      shadows: shadows ?? const [],
      child: activeHighlight
          ? ColoredBox(
              color: tintColor ?? const Color(0x6608080C),
              child: paddedChild,
            )
          : (tintColor != null
              ? ColoredBox(color: tintColor!, child: paddedChild)
              : paddedChild),
    );
  }
}

/// Čistý, lehký průhledný skleněný povrch pro přehrávač nad `UiKitView`:
/// nižší blur (`sigma 8`) pro 60/120 Hz ProMotion a bez ostrých bílých obrysů.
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

    return ClipRRect(
      borderRadius: br,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: br,
            color: fillColor ??
                Colors.black.withValues(alpha: active ? 0.28 : 0.20),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: active ? 0.16 : 0.10),
                Colors.white.withValues(alpha: active ? 0.04 : 0.02),
              ],
            ),
            border: Border.all(
              color: Colors.white.withValues(alpha: active ? 0.14 : 0.06),
              width: 0.5,
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Jemné kulaté nebo textové skleněné tlačítko pro HUD přehrávače (sigma 8, bez ostrých linek).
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
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: ClipRRect(
          borderRadius: br,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 110),
              curve: Curves.easeOutCubic,
              width: hasLabel ? null : widget.size,
              height: hasLabel ? null : widget.size,
              padding: hasLabel
                  ? const EdgeInsets.symmetric(horizontal: 13, vertical: 8)
                  : EdgeInsets.zero,
              decoration: BoxDecoration(
                borderRadius: br,
                color: Colors.black.withValues(alpha: _pressed ? 0.30 : 0.18),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Colors.white.withValues(alpha: _pressed ? 0.18 : 0.10),
                    Colors.white.withValues(alpha: _pressed ? 0.05 : 0.02),
                  ],
                ),
                border: Border.all(
                  color: Colors.white.withValues(alpha: _pressed ? 0.14 : 0.06),
                  width: 0.5,
                ),
              ),
              alignment: Alignment.center,
              child: hasLabel
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 120),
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
                      duration: const Duration(milliseconds: 120),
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
      ),
    );
  }
}

/// Jemná skleněná pilulka pro HUD přehrávače (sigma 8, bez ostrých bílých linek).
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
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: ClipRRect(
          borderRadius: br,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 130),
              curve: Curves.easeOutCubic,
              padding: widget.padding,
              decoration: BoxDecoration(
                borderRadius: br,
                color: Colors.black.withValues(
                  alpha: active ? 0.30 : (_pressed ? 0.26 : 0.18),
                ),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Colors.white.withValues(
                      alpha: active ? 0.18 : (_pressed ? 0.16 : 0.10),
                    ),
                    Colors.white.withValues(
                      alpha: active ? 0.06 : (_pressed ? 0.04 : 0.02),
                    ),
                  ],
                ),
                border: Border.all(
                  color: Colors.white.withValues(
                    alpha: active ? 0.18 : (_pressed ? 0.14 : 0.06),
                  ),
                  width: 0.5,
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
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: GlassSurface(
            borderRadius: BorderRadius.circular(999),
            style: GlassStyle.clear,
            shareBackdrop: widget.shareBackdrop,
            rim: false,
            edge: false,
            shadows: const [],
            padding: EdgeInsets.zero,
            child: hasLabel
                ? ColoredBox(
                    color: Colors.black.withValues(alpha: 0.22),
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
                      color: Colors.black.withValues(alpha: 0.24),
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

/// Plovoucí skleněná pilulka bez ostrých bílých rámečků a bez stínů.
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
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: GlassSurface(
            borderRadius: BorderRadius.circular(999),
            style: GlassStyle.clear,
            shareBackdrop: widget.shareBackdrop,
            rim: false,
            edge: false,
            shadows: const [],
            padding: EdgeInsets.zero,
            child: ColoredBox(
              color: active
                  ? const Color(0x9908080C)
                  : Colors.black.withValues(alpha: 0.22),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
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
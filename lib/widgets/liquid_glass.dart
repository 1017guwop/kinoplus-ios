import 'dart:async';
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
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

/// Položka spodní plovoucí lišty `LiquidGlassTabBar`.
class LiquidGlassTabItem {
  final IconData icon;
  final IconData? activeIcon;
  final String label;

  const LiquidGlassTabItem({
    required this.icon,
    this.activeIcon,
    required this.label,
  });
}

/// Jemný ochranný černý gradient pod spodní kapslí až ke spodní hraně displeje,
/// aby pod navigací nevykukoval uříznutý text nadpisů kategorií.
class LiquidGlassBottomFade extends StatelessWidget {
  final double height;

  const LiquidGlassBottomFade({super.key, this.height = 104});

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
                Color(0x88000000),
                Color(0xE0000000),
                Color(0xFF000000),
              ],
              stops: [0.0, 0.42, 0.78, 1.0],
            ),
          ),
        ),
      ),
    );
  }
}

/// Nativní plovoucí navigace ve stylu Apple iOS 26/27 Liquid Glass:
/// - Klidový stav: silné frosted rozostření (`sigmaX/Y: 24`) + kouřový podtón `Color(0x52121218)` + 1px Specular Rim.
/// - Dotyk / podržení / tažení: čočka se zvedne (`scale: 1.22`), zapne RGB chromatickou aberaci a optické zvětšení.
/// - Pružinová želatinová („jelly“) fyzika `SpringSimulation` + `Squash & Stretch` podle rychlosti pohybu.
class LiquidGlassTabBar extends StatefulWidget {
  final List<LiquidGlassTabItem> items;
  final int currentIndex;
  final ValueChanged<int> onChanged;
  final double height;
  final EdgeInsetsGeometry padding;
  final bool includeBottomFade;
  final Color activeTintColor;

  const LiquidGlassTabBar({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onChanged,
    this.height = 64,
    this.padding = const EdgeInsets.symmetric(horizontal: 18),
    this.includeBottomFade = true,
    this.activeTintColor = Colors.white,
  });

  @override
  State<LiquidGlassTabBar> createState() => _LiquidGlassTabBarState();
}

class _LiquidGlassTabBarState extends State<LiquidGlassTabBar>
    with TickerProviderStateMixin {
  static const SpringDescription _jellySpring = SpringDescription(
    mass: 1.0,
    stiffness: 320.0,
    damping: 16.0,
  );
  static const SpringDescription _liftSpring = SpringDescription(
    mass: 1.0,
    stiffness: 420.0,
    damping: 22.0,
  );

  late final AnimationController _posCtrl;
  late final AnimationController _liftCtrl;

  bool _isDragging = false;
  bool _isPressed = false;
  int _lastHapticIndex = 0;
  double _dragVelocityNorm = 0.0;
  double _lastDragX = 0.0;
  int _lastDragMs = 0;

  @override
  void initState() {
    super.initState();
    _lastHapticIndex = widget.currentIndex.clamp(0, widget.items.length - 1);
    _posCtrl = AnimationController.unbounded(
      vsync: this,
      value: _lastHapticIndex.toDouble(),
    );
    _liftCtrl = AnimationController.unbounded(
      vsync: this,
      value: 0.0,
    );
  }

  @override
  void didUpdateWidget(covariant LiquidGlassTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isDragging &&
        oldWidget.currentIndex != widget.currentIndex &&
        widget.items.isNotEmpty) {
      final target =
          widget.currentIndex.clamp(0, widget.items.length - 1).toDouble();
      _lastHapticIndex = target.round();
      _animatePosTo(target, velocity: _posCtrl.velocity);
    }
  }

  @override
  void dispose() {
    _posCtrl.dispose();
    _liftCtrl.dispose();
    super.dispose();
  }

  void _animatePosTo(double target, {double velocity = 0.0}) {
    _posCtrl.animateWith(
      SpringSimulation(_jellySpring, _posCtrl.value, target, velocity),
    );
  }

  void _animateLiftTo(double target, {double velocity = 0.0}) {
    _liftCtrl.animateWith(
      SpringSimulation(_liftSpring, _liftCtrl.value, target, velocity),
    );
  }

  void _maybeTriggerHapticForIndex(int idx) {
    if (idx != _lastHapticIndex && idx >= 0 && idx < widget.items.length) {
      _lastHapticIndex = idx;
      HapticFeedback.selectionClick();
    }
  }

  double _posFromLocalDx(double localDx, double pillWidth) {
    if (pillWidth <= 0 || widget.items.isEmpty) return 0.0;
    final raw = (localDx - 4.0) / pillWidth - 0.5;
    return raw.clamp(0.0, (widget.items.length - 1).toDouble());
  }

  void _handleTapDown(TapDownDetails details, double pillWidth) {
    _isPressed = true;
    final nextPos = _posFromLocalDx(details.localPosition.dx, pillWidth);
    final idx = nextPos.round().clamp(0, widget.items.length - 1);
    _animateLiftTo(1.0);
    if (idx != widget.currentIndex) {
      _maybeTriggerHapticForIndex(idx);
      _animatePosTo(idx.toDouble());
    }
  }

  void _handleTapUp(TapUpDetails details, double pillWidth) {
    _isPressed = false;
    final idx = _posFromLocalDx(details.localPosition.dx, pillWidth)
        .round()
        .clamp(0, widget.items.length - 1);
    _animateLiftTo(0.0);
    if (idx != widget.currentIndex) {
      _maybeTriggerHapticForIndex(idx);
      widget.onChanged(idx);
    }
    _animatePosTo(idx.toDouble());
  }

  void _handleTapCancel() {
    if (_isDragging) return;
    _isPressed = false;
    _animateLiftTo(0.0);
    _animatePosTo(widget.currentIndex.toDouble());
  }

  void _handleDragStart(DragStartDetails details, double pillWidth) {
    _isDragging = true;
    _isPressed = true;
    _dragVelocityNorm = 0.0;
    _lastDragX = details.localPosition.dx;
    _lastDragMs = DateTime.now().millisecondsSinceEpoch;
    _animateLiftTo(1.0);
    final pos = _posFromLocalDx(details.localPosition.dx, pillWidth);
    _posCtrl.value = pos;
    _maybeTriggerHapticForIndex(pos.round().clamp(0, widget.items.length - 1));
  }

  void _handleDragUpdate(DragUpdateDetails details, double pillWidth) {
    if (!_isDragging || pillWidth <= 0) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final dtSec = ((nowMs - _lastDragMs).clamp(4, 80)) / 1000.0;
    final dx = details.localPosition.dx - _lastDragX;
    _lastDragX = details.localPosition.dx;
    _lastDragMs = nowMs;

    final instantVel = (dx / pillWidth) / dtSec;
    _dragVelocityNorm = _dragVelocityNorm * 0.55 + instantVel * 0.45;

    final pos = _posFromLocalDx(details.localPosition.dx, pillWidth);
    _posCtrl.value = pos;
    _maybeTriggerHapticForIndex(pos.round().clamp(0, widget.items.length - 1));
  }

  void _handleDragEnd(DragEndDetails details, double pillWidth) {
    final velNorm = pillWidth > 0
        ? (details.velocity.pixelsPerSecond.dx / pillWidth).clamp(-10.0, 10.0)
        : 0.0;
    _isDragging = false;
    _isPressed = false;
    _dragVelocityNorm = 0.0;

    final projected = (_posCtrl.value + velNorm * 0.08)
        .clamp(0.0, (widget.items.length - 1).toDouble());
    final targetIdx = projected.round().clamp(0, widget.items.length - 1);
    _maybeTriggerHapticForIndex(targetIdx);
    _animateLiftTo(0.0);
    _animatePosTo(targetIdx.toDouble(), velocity: velNorm * 0.75);
    if (targetIdx != widget.currentIndex) {
      widget.onChanged(targetIdx);
    }
  }

  void _handleDragCancel() {
    _isDragging = false;
    _isPressed = false;
    _dragVelocityNorm = 0.0;
    _animateLiftTo(0.0);
    _animatePosTo(widget.currentIndex.toDouble());
  }

  Widget _buildTabContentRow({
    required double pillWidth,
    required double activePos,
    required bool magnifiedLayer,
  }) {
    const labelShadows = [
      Shadow(
        color: Colors.black54,
        blurRadius: 4,
        offset: Offset(0, 1),
      ),
    ];

    return Row(
      children: List.generate(widget.items.length, (idx) {
        final item = widget.items[idx];
        final dist = (activePos - idx).abs().clamp(0.0, 1.0);
        final selectedFactor = 1.0 - dist;
        final isSelected = selectedFactor > 0.5;
        final iconColor = magnifiedLayer
            ? widget.activeTintColor
            : Color.lerp(
                Colors.white.withValues(alpha: 0.76),
                widget.activeTintColor,
                selectedFactor,
              )!;
        final textColor = magnifiedLayer
            ? widget.activeTintColor
            : Color.lerp(
                Colors.white.withValues(alpha: 0.80),
                widget.activeTintColor,
                selectedFactor,
              )!;

        return SizedBox(
          width: pillWidth,
          height: widget.height - 8.0,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isSelected ? (item.activeIcon ?? item.icon) : item.icon,
                color: iconColor,
                size: 22,
                shadows: labelShadows,
              ),
              const SizedBox(height: 2.5),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: textColor,
                  fontSize: 10.5,
                  fontWeight:
                      isSelected ? FontWeight.w700 : FontWeight.w600,
                  letterSpacing: -0.15,
                  height: 1.05,
                  decoration: TextDecoration.none,
                  shadows: labelShadows,
                ),
              ),
            ],
          ),
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    final bottomPad = MediaQuery.of(context).padding.bottom;
    final capsuleBottom = bottomPad > 0 ? bottomPad : 12.0;

    final Widget barContent = Padding(
      padding: widget.padding,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final barWidth = constraints.maxWidth;
          final innerWidth = (barWidth - 8.0).clamp(1.0, double.infinity);
          final pillWidth = innerWidth / widget.items.length;
          final pillHeight = widget.height - 8.0;

          return SizedBox(
            height: widget.height,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => _handleTapDown(d, pillWidth),
              onTapUp: (d) => _handleTapUp(d, pillWidth),
              onTapCancel: _handleTapCancel,
              onHorizontalDragStart: (d) => _handleDragStart(d, pillWidth),
              onHorizontalDragUpdate: (d) => _handleDragUpdate(d, pillWidth),
              onHorizontalDragEnd: (d) => _handleDragEnd(d, pillWidth),
              onHorizontalDragCancel: _handleDragCancel,
              child: AnimatedBuilder(
                animation: Listenable.merge([_posCtrl, _liftCtrl]),
                builder: (context, _) {
                  final maxIdx = (widget.items.length - 1).toDouble();
                  final rawPos = _posCtrl.value;
                  // Lehké gumové přetažení na krajích
                  final clampedPos = rawPos.clamp(-0.18, maxIdx + 0.18);
                  final liftT = _liftCtrl.value.clamp(0.0, 1.35);
                  final visualLift = _liftCtrl.value.clamp(0.0, 1.0);

                  final activeVel =
                      _isDragging ? _dragVelocityNorm : _posCtrl.velocity;
                  final speed = activeVel.abs();
                  final stretch = (speed * 0.045).clamp(0.0, 0.24);
                  final jellyScaleX =
                      (1.0 + stretch) * (1.0 + 0.22 * liftT);
                  final jellyScaleY =
                      (1.0 - stretch * 0.42) * (1.0 + 0.22 * liftT);
                  final pillLeft = 4.0 + clampedPos * pillWidth;
                  final pillCenterX = pillLeft + pillWidth / 2.0;

                  final br = BorderRadius.circular(widget.height / 2.0);
                  final pillRadius = BorderRadius.circular(999);

                  return Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.centerLeft,
                    children: [
                      // 1. Hlavní frosted kapsle se silným blur efektem `sigma 24` + kouřový podtón
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: br,
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x66000000),
                                blurRadius: 28,
                                offset: Offset(0, 12),
                              ),
                              BoxShadow(
                                color: Color(0x28000000),
                                blurRadius: 6,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: br,
                            child: BackdropFilter(
                              filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: br,
                                  color: const Color(0x52121218),
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.white.withValues(alpha: 0.14),
                                      Colors.white.withValues(alpha: 0.04),
                                      Colors.white.withValues(alpha: 0.08),
                                    ],
                                    stops: const [0.0, 0.5, 1.0],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),

                      // 2. Aktivní klidová pilulka uvnitř kapsle (bez duhového lemu)
                      Positioned(
                        left: pillLeft,
                        top: 4.0,
                        width: pillWidth,
                        height: pillHeight,
                        child: Opacity(
                          opacity: (1.0 - visualLift * 0.92).clamp(0.0, 1.0),
                          child: Transform.scale(
                            scaleX: 1.0 + stretch * 0.85,
                            scaleY: 1.0 - stretch * 0.32,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: pillRadius,
                                color: Colors.white.withValues(alpha: 0.16),
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.white.withValues(alpha: 0.24),
                                    Colors.white.withValues(alpha: 0.10),
                                  ],
                                ),
                              ),
                              child: CustomPaint(
                                painter: _SpecularRimPainter(
                                  borderRadius: pillHeight / 2.0,
                                  strokeWidth: 0.8,
                                  topAlpha: 0.36,
                                  midAlpha: 0.10,
                                  bottomAlpha: 0.22,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),

                      // 3. Ikony a texty základní lišty
                      Positioned.fill(
                        child: Padding(
                          padding: const EdgeInsets.all(4.0),
                          child: _buildTabContentRow(
                            pillWidth: pillWidth,
                            activePos: clampedPos,
                            magnifiedLayer: false,
                          ),
                        ),
                      ),

                      // 4. Ostrý 1px stříbrno-bílý optický okraj kolem celé kapsle (Specular Rim)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: _SpecularRimPainter(
                              borderRadius: widget.height / 2.0,
                              strokeWidth: 1.0,
                              topAlpha: 0.42,
                              midAlpha: 0.12,
                              bottomAlpha: 0.28,
                            ),
                          ),
                        ),
                      ),

                      // 5. Aktivní zvednutá optická čočka s chromatickou aberací (RGB disperzí) a zvětšením
                      if (visualLift > 0.01 || _isPressed || _isDragging)
                        Positioned(
                          left: pillLeft,
                          top: 4.0,
                          width: pillWidth,
                          height: pillHeight,
                          child: IgnorePointer(
                            child: Transform.translate(
                              offset: Offset(0, -3.5 * visualLift),
                              child: Transform.scale(
                                scaleX: jellyScaleX,
                                scaleY: jellyScaleY,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius: pillRadius,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: 0.38 * visualLift,
                                        ),
                                        blurRadius: 18 * visualLift,
                                        offset: Offset(0, 8 * visualLift),
                                      ),
                                    ],
                                  ),
                                  child: ClipRRect(
                                    borderRadius: pillRadius,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        // Čirá optická čočka s lehkým vnitřním rozostřením
                                        BackdropFilter(
                                          filter: ImageFilter.blur(
                                            sigmaX: 2.0 + 4.0 * visualLift,
                                            sigmaY: 2.0 + 4.0 * visualLift,
                                          ),
                                          child: ColoredBox(
                                            color: Colors.white.withValues(
                                              alpha: 0.06 + 0.08 * visualLift,
                                            ),
                                          ),
                                        ),
                                        // Optické zvětšení (refraction magnification) ikon pod čočkou + jemný RGB duch na hraně
                                        OverflowBox(
                                          alignment: Alignment.centerLeft,
                                          minWidth: barWidth,
                                          maxWidth: barWidth,
                                          minHeight: pillHeight,
                                          maxHeight: pillHeight,
                                          child: Transform.translate(
                                            offset: Offset(
                                              4.0 +
                                                  pillWidth / 2.0 -
                                                  pillCenterX,
                                              0,
                                            ),
                                            child: Transform.scale(
                                              scale: 1.0 + 0.08 * visualLift,
                                              alignment: Alignment(
                                                ((pillCenterX / barWidth) * 2.0 -
                                                        1.0)
                                                    .clamp(-1.0, 1.0),
                                                0.0,
                                              ),
                                              child: _buildTabContentRow(
                                                pillWidth: pillWidth,
                                                activePos: clampedPos,
                                                magnifiedLayer: true,
                                              ),
                                            ),
                                          ),
                                        ),
                                        // Duhová chromatická aberace (RGB disperzní lem + Fresnel lesk)
                                        CustomPaint(
                                          painter: _ChromaticLensPainter(
                                            intensity: visualLift,
                                            borderRadius: pillHeight / 2.0,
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
                    ],
                  );
                },
              ),
            ),
          );
        },
      ),
    );

    if (!widget.includeBottomFade) {
      return Padding(
        padding: EdgeInsets.only(bottom: capsuleBottom),
        child: barContent,
      );
    }

    return SizedBox(
      height: capsuleBottom + widget.height + 28.0,
      child: Stack(
        alignment: Alignment.bottomCenter,
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: LiquidGlassBottomFade(
              height: capsuleBottom + widget.height + 28.0,
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: capsuleBottom,
            child: barContent,
          ),
        ],
      ),
    );
  }
}

/// Ostrý 1px stříbrno-bílý optický okraj (Specular Rim).
class _SpecularRimPainter extends CustomPainter {
  final double borderRadius;
  final double strokeWidth;
  final double topAlpha;
  final double midAlpha;
  final double bottomAlpha;

  const _SpecularRimPainter({
    required this.borderRadius,
    this.strokeWidth = 1.0,
    this.topAlpha = 0.42,
    this.midAlpha = 0.12,
    this.bottomAlpha = 0.28,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(strokeWidth * 0.5),
      Radius.circular(borderRadius),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: topAlpha),
          Colors.white.withValues(alpha: midAlpha),
          Colors.white.withValues(alpha: bottomAlpha),
        ],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant _SpecularRimPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.topAlpha != topAlpha ||
      oldDelegate.midAlpha != midAlpha ||
      oldDelegate.bottomAlpha != bottomAlpha;
}

/// Duhová chromatická aberace (RGB disperzní lem) a horní optický lesk zvednuté čočky.
class _ChromaticLensPainter extends CustomPainter {
  final double intensity;
  final double borderRadius;

  const _ChromaticLensPainter({
    required this.intensity,
    required this.borderRadius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (intensity <= 0.01) return;
    final rect = Offset.zero & size;
    final baseRRect = RRect.fromRectAndRadius(
      rect.deflate(1.0),
      Radius.circular(borderRadius),
    );

    // 1. Jemný vnitřní lesk skla (nahoře jasný oblouk, dole odraz)
    final sheenPaint = Paint()
      ..style = PaintingStyle.fill
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: 0.28 * intensity),
          Colors.white.withValues(alpha: 0.02 * intensity),
          Colors.white.withValues(alpha: 0.14 * intensity),
        ],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(rect);
    canvas.drawRRect(baseRRect, sheenPaint);

    // 2. RGB disperzní lemy posunuté horizontálně (modro-azurový vlevo, oranžovo-červený vpravo)
    final shift = 1.0 * intensity;
    final leftDispPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4 * intensity
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          const Color(0xFF38BDF8).withValues(alpha: 0.85 * intensity),
          const Color(0xFF818CF8).withValues(alpha: 0.55 * intensity),
          Colors.transparent,
        ],
        stops: const [0.0, 0.35, 0.72],
      ).createShader(rect);
    canvas.drawRRect(baseRRect.shift(Offset(-shift * 0.45, 0)), leftDispPaint);

    final rightDispPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4 * intensity
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          Colors.transparent,
          const Color(0xFFFF7A00).withValues(alpha: 0.58 * intensity),
          const Color(0xFFFF2D55).withValues(alpha: 0.88 * intensity),
        ],
        stops: const [0.28, 0.65, 1.0],
      ).createShader(rect);
    canvas.drawRRect(baseRRect.shift(Offset(shift * 0.45, 0)), rightDispPaint);

    // 3. Souvislý duhový SweepGradient obrys simulující lom světla na zakřivené čočce
    final chromaPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..shader = SweepGradient(
        colors: [
          const Color(0xFFFF453A).withValues(alpha: 0.75 * intensity),
          const Color(0xFFFF9F0A).withValues(alpha: 0.68 * intensity),
          Colors.white.withValues(alpha: 0.55 * intensity),
          const Color(0xFF64D2FF).withValues(alpha: 0.78 * intensity),
          const Color(0xFF5E5CE6).withValues(alpha: 0.78 * intensity),
          const Color(0xFFBF5AF2).withValues(alpha: 0.72 * intensity),
          const Color(0xFFFF453A).withValues(alpha: 0.75 * intensity),
        ],
      ).createShader(rect);
    canvas.drawRRect(baseRRect, chromaPaint);

    // 4. Tenký ostrý bílý Specular odlesk na horní hraně čočky
    final topGlintPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: 0.82 * intensity),
          Colors.white.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.36],
      ).createShader(rect);
    canvas.drawRRect(baseRRect.deflate(0.7), topGlintPaint);
  }

  @override
  bool shouldRepaint(covariant _ChromaticLensPainter oldDelegate) =>
      oldDelegate.intensity != intensity ||
      oldDelegate.borderRadius != borderRadius;
}

/// Skleněný kontejner postavený na Impeller shaderu (`GlassSurface`).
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
              color: Color(0x30000000),
              blurRadius: 16,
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
                            shadows: const [
                              Shadow(color: Color(0x55000000), blurRadius: 6),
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
                              Shadow(color: Color(0x55000000), blurRadius: 6),
                            ],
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
                        shadows: const [
                          Shadow(color: Color(0x55000000), blurRadius: 6),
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
                      shadows: const [
                        Shadow(color: Color(0x55000000), blurRadius: 6),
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
                      fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                      letterSpacing: -0.15,
                      decoration: TextDecoration.none,
                      shadows: const [
                        Shadow(color: Color(0x55000000), blurRadius: 6),
                      ],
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
            shadows: const [
              BoxShadow(
                color: Color(0x2A000000),
                blurRadius: 14,
                offset: Offset(0, 4),
              ),
            ],
            padding: EdgeInsets.zero,
            child: hasLabel
                ? ColoredBox(
                    color: Colors.black.withValues(alpha: 0.20),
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
                      color: Colors.black.withValues(alpha: 0.22),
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

/// Plovoucí skleněná pilulka bez ostrých bílých rámečků.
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
            shadows: const [
              BoxShadow(
                color: Color(0x28000000),
                blurRadius: 12,
                offset: Offset(0, 4),
              ),
            ],
            padding: EdgeInsets.zero,
            child: ColoredBox(
              color: active
                  ? const Color(0xE0141418)
                  : Colors.black.withValues(alpha: 0.20),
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
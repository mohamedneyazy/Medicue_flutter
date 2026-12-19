import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'common_widgets.dart';

// Small, reusable motion pieces. Every animation here runs once and stops,
// so screens settle (and widget tests can pumpAndSettle).

/// Fades and slides its child in when it first appears. Give list items
/// their [index] for a staggered entrance.
class FadeSlideIn extends StatefulWidget {
  final Widget child;
  final int index;
  final Duration duration;
  final Offset offset;

  const FadeSlideIn({
    super.key,
    required this.child,
    this.index = 0,
    this.duration = const Duration(milliseconds: 420),
    this.offset = const Offset(0, 0.12),
  });

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn> with SingleTickerProviderStateMixin {
  static const _step = 55; // ms between list items
  static const _maxStagger = 8;

  late final AnimationController _controller;
  late final Animation<double> _curve;

  @override
  void initState() {
    super.initState();
    // The delay is part of the same controller (no timers), so the
    // animation is frame-driven from start to end.
    final delay = math.min(widget.index, _maxStagger) * _step;
    final total = widget.duration.inMilliseconds + delay;
    _controller = AnimationController(vsync: this, duration: Duration(milliseconds: total));
    _curve = CurvedAnimation(
      parent: _controller,
      curve: Interval(delay / total, 1, curve: Curves.easeOutCubic),
    );
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _curve,
    child: SlideTransition(
      position: Tween<Offset>(begin: widget.offset, end: Offset.zero).animate(_curve),
      child: widget.child,
    ),
  );
}

/// Shrinks a little while pressed, for a tactile feel on cards and tiles.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius borderRadius;

  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
  });

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool down) {
    if (widget.onTap != null && _down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _down ? 0.97 : 1,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      child: Material(
        color: Colors.transparent,
        borderRadius: widget.borderRadius,
        child: InkWell(
          onTap: widget.onTap,
          onHighlightChanged: _set,
          borderRadius: widget.borderRadius,
          child: widget.child,
        ),
      ),
    );
  }
}

/// A round progress ring that sweeps to [value] (0..1) and animates
/// between values.
class ProgressRing extends StatelessWidget {
  final double value;
  final double size;
  final double stroke;
  final Color color;
  final Color trackColor;
  final Widget? center;
  final Duration duration;

  const ProgressRing({
    super.key,
    required this.value,
    this.size = 90,
    this.stroke = 9,
    this.color = AppColors.primary,
    this.trackColor = AppColors.lightBlue,
    this.center,
    this.duration = const Duration(milliseconds: 1100),
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value.clamp(0, 1).toDouble()),
        duration: duration,
        curve: Curves.easeOutCubic,
        builder:
            (context, v, child) =>
                CustomPaint(painter: _RingPainter(v, stroke, color, trackColor), child: child),
        child: Center(child: center),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double value;
  final double stroke;
  final Color color;
  final Color track;
  _RingPainter(this.value, this.stroke, this.color, this.track);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final arcRect = rect.deflate(stroke / 2);
    final base =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round;
    canvas.drawArc(arcRect, 0, math.pi * 2, false, base..color = track);
    if (value <= 0) return;
    canvas.drawArc(arcRect, -math.pi / 2, math.pi * 2 * value, false, base..color = color);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.color != color || old.track != track || old.stroke != stroke;
}

/// A number that counts up to [value] (and animates between values).
class CountUpText extends StatelessWidget {
  final num value;
  final TextStyle? style;
  final String suffix;
  final Duration duration;

  const CountUpText(
    this.value, {
    super.key,
    this.style,
    this.suffix = '',
    this.duration = const Duration(milliseconds: 900),
  });

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: value.toDouble()),
    duration: duration,
    curve: Curves.easeOutCubic,
    builder: (context, v, _) => Text('${v.round()}$suffix', style: style),
  );
}

/// A horizontal bar of coloured segments that grows in from the left.
class SegmentBar extends StatelessWidget {
  /// (amount, colour) pairs; amounts need not add up to anything.
  final List<(int, Color)> segments;
  final double height;

  const SegmentBar({super.key, required this.segments, this.height = 8});

  @override
  Widget build(BuildContext context) {
    final total = segments.fold<int>(0, (sum, s) => sum + s.$1);
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child:
            total == 0
                ? Container(color: AppColors.border)
                : TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 800),
                  curve: Curves.easeOutCubic,
                  builder:
                      (context, t, _) => Container(
                        color: AppColors.border,
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: t,
                          child: Row(
                            children: [
                              for (final (amount, color) in segments)
                                if (amount > 0)
                                  Expanded(flex: amount, child: Container(color: color)),
                            ],
                          ),
                        ),
                      ),
                ),
      ),
    );
  }
}

/// A check mark that pops in the middle of the screen with a ring burst,
/// plus a light haptic tap. Used when a dose is marked as taken.
void celebrateDoseTaken(BuildContext context, {String? message}) {
  HapticFeedback.mediumImpact();
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _Celebration(message: message, onDone: () => entry.remove()),
  );
  overlay.insert(entry);
}

class _Celebration extends StatefulWidget {
  final String? message;
  final VoidCallback onDone;
  const _Celebration({required this.onDone, this.message});

  @override
  State<_Celebration> createState() => _CelebrationState();
}

class _CelebrationState extends State<_Celebration> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )
    ..forward().whenComplete(() {
      if (mounted) widget.onDone();
    });

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pop = CurvedAnimation(
      parent: _c,
      curve: const Interval(0, 0.45, curve: Curves.elasticOut),
    );
    final burst = CurvedAnimation(
      parent: _c,
      curve: const Interval(0.05, 0.6, curve: Curves.easeOut),
    );
    final fade = CurvedAnimation(parent: _c, curve: const Interval(0.75, 1, curve: Curves.easeIn));
    return IgnorePointer(
      child: Material(
        type: MaterialType.transparency,
        child: AnimatedBuilder(
          animation: _c,
          builder:
              (context, _) => Opacity(
                opacity: 1 - fade.value,
                child: Container(
                  color: Colors.black.withValues(alpha: 0.12 * (1 - fade.value)),
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 170,
                        height: 170,
                        child: CustomPaint(
                          painter: _BurstPainter(burst.value),
                          child: Center(
                            child: Transform.scale(
                              scale: pop.value,
                              child: Container(
                                width: 96,
                                height: 96,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: const LinearGradient(
                                    colors: [Color(0xFF2BC48A), Color(0xFF16A06B)],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFF16A06B).withValues(alpha: 0.35),
                                      blurRadius: 24,
                                      offset: const Offset(0, 8),
                                    ),
                                  ],
                                ),
                                child: const Icon(
                                  Icons.check_rounded,
                                  color: Colors.white,
                                  size: 58,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (widget.message != null)
                        Transform.translate(
                          offset: Offset(0, 12 * (1 - pop.value.clamp(0, 1))),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(30),
                            ),
                            child: Text(
                              widget.message!,
                              style: const TextStyle(
                                color: AppColors.dark,
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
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

class _BurstPainter extends CustomPainter {
  final double t;
  _BurstPainter(this.t);

  static const _colors = [
    Color(0xFF2BC48A),
    AppColors.primary,
    Color(0xFFFFC145),
    Color(0xFF6C8CFF),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    final c = size.center(Offset.zero);
    final ring =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4 * (1 - t)
          ..color = const Color(0xFF2BC48A).withValues(alpha: 1 - t);
    canvas.drawCircle(c, 48 + 36 * t, ring);
    for (var i = 0; i < 12; i++) {
      final angle = i * math.pi / 6;
      final r = 56 + 30 * t;
      final dot = Paint()..color = _colors[i % _colors.length].withValues(alpha: 1 - t);
      canvas.drawCircle(c + Offset(math.cos(angle), math.sin(angle)) * r, 4.5 * (1 - t) + 1, dot);
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.t != t;
}

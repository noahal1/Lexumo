/// Animated pronunciation icon: the app's own speaker glyph with live sound
/// waves while an utterance is playing.
///
/// Shares the exact 24×24 geometry and stroke weight of `LexIcon(Ic.volume)`
/// (`icon_paths.dart`) so idle buttons are pixel-identical to before, and
/// transitions smoothly into radiating acoustic waves without layout shift.
/// Respects `MediaQuery.disableAnimations`: under reduced motion the animation
/// stays still while the speaker cone fills subtly so playback remains legible.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'lex_icon.dart';

// The three subpaths of `kIconPath['volume']`, parsed once and reused across
// every play button in the app.
final Path _kSpeakerCone = SvgPathParser.parse('M11 5 6 9H3v6h3l5 4V5Z');
final Path _kInnerWave = SvgPathParser.parse('M15.5 8.5a5 5 0 0 1 0 7');
final Path _kOuterWave = SvgPathParser.parse('M18.5 5.5a9 9 0 0 1 0 13');

/// A speaker icon that animates its sound-wave arcs while [speaking] is true.
class SpeakingIcon extends StatefulWidget {
  const SpeakingIcon({
    super.key,
    required this.speaking,
    this.size = 16,
    required this.color,
    this.strokeWidth = 1.7,
  });

  final bool speaking;
  final double size;
  final Color color;
  final double strokeWidth;

  @override
  State<SpeakingIcon> createState() => _SpeakingIconState();
}

class _SpeakingIconState extends State<SpeakingIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  bool _reducedMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    _syncAnimation();
  }

  @override
  void didUpdateWidget(SpeakingIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.speaking != widget.speaking) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    if (widget.speaking && !_reducedMotion) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else {
      if (_controller.isAnimating) {
        _controller.stop();
      }
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.speaking) {
      return LexIcon(
        Ic.volume,
        size: widget.size,
        color: widget.color,
        strokeWidth: widget.strokeWidth,
      );
    }

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (BuildContext context, Widget? _) {
          return CustomPaint(
            painter: _SpeakingPainter(
              progress: _controller.value,
              reducedMotion: _reducedMotion,
              color: widget.color,
              strokeWidth: widget.strokeWidth,
            ),
          );
        },
      ),
    );
  }
}

class _SpeakingPainter extends CustomPainter {
  const _SpeakingPainter({
    required this.progress,
    required this.reducedMotion,
    required this.color,
    required this.strokeWidth,
  });

  final double progress;
  final bool reducedMotion;
  final Color color;
  final double strokeWidth;

  static double _pulse(double phase) =>
      0.5 - 0.5 * math.cos(2 * math.pi * phase);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);

    // Softly filled speaker cone signals an active voice even at a glance or
    // when reduced motion suppresses the travelling wave animation.
    canvas.drawPath(
      _kSpeakerCone,
      Paint()
        ..color = color.withValues(alpha: reducedMotion ? 0.24 : 0.20)
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );

    final Paint coneStroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    canvas.drawPath(_kSpeakerCone, coneStroke);

    if (reducedMotion) {
      final Paint staticWave = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth + 0.15
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true;
      canvas.drawPath(_kInnerWave, staticWave);
      canvas.drawPath(_kOuterWave, staticWave);
      canvas.restore();
      return;
    }

    // Inner wave leads the outer wave by a quarter cycle so the pulse reads as
    // acoustic energy moving outward from the cone.
    final double w1 = _pulse((progress + 0.25) % 1.0);
    final double w2 = _pulse(progress);

    _drawWave(
      canvas,
      _kInnerWave,
      alpha: 0.22 + 0.78 * w1,
      dx: 0.7 * w1,
    );
    _drawWave(
      canvas,
      _kOuterWave,
      alpha: 0.14 + 0.86 * w2,
      dx: 1.1 * w2,
    );

    canvas.restore();
  }

  void _drawWave(
    Canvas canvas,
    Path path, {
    required double alpha,
    required double dx,
  }) {
    canvas.save();
    canvas.translate(dx, 0);
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SpeakingPainter old) =>
      old.progress != progress ||
      old.reducedMotion != reducedMotion ||
      old.color != color ||
      old.strokeWidth != strokeWidth;
}

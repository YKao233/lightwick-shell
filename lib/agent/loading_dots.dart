import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Kelivo 那套「正在写」的三点：一颗主点带着两个跟随点，按正弦相位
/// 依次放大、变实，1.1 秒走完一圈。流式和开页等待共用它。
class LoadingDots extends StatefulWidget {
  const LoadingDots({
    super.key,
    this.color,
    this.dotSize = 7,
    this.spacing = 5,
    this.height = 14,
  });

  final Color? color;
  final double dotSize;
  final double spacing;
  final double height;

  @override
  State<LoadingDots> createState() => _LoadingDotsState();
}

class _LoadingDotsState extends State<LoadingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color =
        widget.color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return RepaintBoundary(
      child: Semantics(
        label: '正在写',
        child: CustomPaint(
          size: Size(
            widget.dotSize * 3 + widget.spacing * 2,
            widget.height,
          ),
          painter: _DotsPainter(
            animation: _controller,
            color: color,
            dotSize: widget.dotSize,
            spacing: widget.spacing,
          ),
        ),
      ),
    );
  }
}

class _DotsPainter extends CustomPainter {
  _DotsPainter({
    required this.animation,
    required this.color,
    required this.dotSize,
    required this.spacing,
  }) : super(repaint: animation);

  final ValueListenable<double> animation;
  final Color color;
  final double dotSize;
  final double spacing;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < 3; i++) {
      final phase = (animation.value - i * 0.22) * 2 * math.pi;
      final wave = (math.sin(phase) + 1) / 2;
      final scale = 0.85 + 0.15 * wave;
      final opacity = 0.45 + 0.45 * wave;
      final cx = i * (dotSize + spacing) + dotSize / 2;
      final cy = size.height / 2;
      canvas.save();
      canvas.translate(cx, cy);
      canvas.scale(scale);
      canvas.drawCircle(
        Offset.zero,
        dotSize / 2,
        Paint()..color = color.withValues(alpha: opacity),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _DotsPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.dotSize != dotSize ||
      oldDelegate.spacing != spacing;
}

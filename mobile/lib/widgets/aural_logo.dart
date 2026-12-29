import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

class AuralLogo extends StatelessWidget {
  const AuralLogo({
    super.key,
    this.size = 88,
    this.showWordmark = false,
    this.showGlow = true,
  });

  final double size;
  final bool showWordmark;
  final bool showGlow;

  @override
  Widget build(BuildContext context) {
    final mark = CustomPaint(
      size: Size.square(size),
      painter: _AuralSpiralPainter(showGlow: showGlow),
    );

    if (!showWordmark) {
      return mark;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        mark,
        SizedBox(height: size * 0.24),
        ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              Colors.white,
              Colors.white,
              AppColors.cyan,
              Color(0xFFF3C6A2),
              AppColors.orangeWarm,
            ],
            stops: [0.0, 0.30, 0.56, 0.80, 1.0],
          ).createShader(bounds),
          child: const Text(
            'Aural',
            style: TextStyle(
              fontSize: 40,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.9,
              color: Colors.white,
            ),
          ),
        ),
      ],
    );
  }
}

class _AuralSpiralPainter extends CustomPainter {
  const _AuralSpiralPainter({required this.showGlow});

  final bool showGlow;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final strokeWidth = w * 0.068;

    final path = Path()
      ..moveTo(w * 0.06, h * 0.14)
      ..lineTo(w * 0.88, h * 0.14)
      ..lineTo(w * 0.88, h * 0.86)
      ..lineTo(w * 0.16, h * 0.86)
      ..lineTo(w * 0.16, h * 0.29)
      ..lineTo(w * 0.73, h * 0.29)
      ..lineTo(w * 0.73, h * 0.71)
      ..lineTo(w * 0.31, h * 0.71)
      ..lineTo(w * 0.31, h * 0.50)
      ..lineTo(w * 0.56, h * 0.50);

    final rect = Offset.zero & size;
    final shader = AppColors.logoGradient.createShader(rect);

    if (showGlow) {
      final glowPaint = Paint()
        ..shader = shader
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth * 1.9
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..colorFilter = ColorFilter.mode(
          Colors.white.withValues(alpha: 0.14),
          BlendMode.dstIn,
        )
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.075);
      canvas.drawPath(path, glowPaint);
    }

    final strokePaint = Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(path, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _AuralSpiralPainter oldDelegate) {
    return oldDelegate.showGlow != showGlow;
  }
}

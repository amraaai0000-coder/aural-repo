import 'dart:math' as math;

import 'package:flutter/material.dart';

Paint _stroke(Color color, double width) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

/// Database cylinder with a small clock.
class HistoryIconPainter extends CustomPainter {
  const HistoryIconPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 24;
    final pen = _stroke(color, 1.7 * u);
    canvas.drawOval(Rect.fromLTWH(3 * u, 2.5 * u, 14 * u, 5 * u), pen);
    canvas.drawPath(
      Path()
        ..moveTo(3 * u, 5 * u)
        ..lineTo(3 * u, 18 * u)
        ..quadraticBezierTo(4 * u, 20.5 * u, 10 * u, 20.5 * u)
        ..moveTo(17 * u, 5 * u)
        ..lineTo(17 * u, 10 * u)
        ..moveTo(3 * u, 11.5 * u)
        ..quadraticBezierTo(5 * u, 14 * u, 10.5 * u, 14 * u),
      pen,
    );
    final center = Offset(17 * u, 17 * u);
    canvas.drawCircle(center, 5 * u, pen);
    canvas.drawPath(
      Path()
        ..moveTo(center.dx, center.dy - 2.6 * u)
        ..lineTo(center.dx, center.dy)
        ..lineTo(center.dx + 2 * u, center.dy + u),
      pen,
    );
  }

  @override
  bool shouldRepaint(HistoryIconPainter old) => old.color != color;
}

/// Bar chart with a star.
class ProgressIconPainter extends CustomPainter {
  const ProgressIconPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 24;
    final pen = _stroke(color, 1.7 * u);
    for (final (x, top) in const [(3.0, 14.0), (9.5, 9.0), (16.0, 12.0)]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(x * u, top * u, (x + 4.5) * u, 21 * u),
          Radius.circular(u),
        ),
        pen,
      );
    }
    final star = Path();
    final center = Offset(18.5 * u, 5 * u);
    for (var i = 0; i < 10; i++) {
      final angle = -math.pi / 2 + i * math.pi / 5;
      final radius = (i.isEven ? 3.6 : 1.6) * u;
      final point = center + Offset(math.cos(angle), math.sin(angle)) * radius;
      i == 0
          ? star.moveTo(point.dx, point.dy)
          : star.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(star..close(), Paint()..color = color);
  }

  @override
  bool shouldRepaint(ProgressIconPainter old) => old.color != color;
}

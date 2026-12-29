import 'package:flutter/material.dart';

/// Open book with two sparkles, used for the Learn tab.
class LearnIconPainter extends CustomPainter {
  const LearnIconPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // Traced on a 394 unit square so the numbers match the design image.
    canvas.scale(size.width / 394, size.height / 394);
    canvas.translate(-56, -19);

    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 28
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    final book = Path()
      ..moveTo(400, 272)
      ..lineTo(400, 345)
      ..cubicTo(345, 332, 286, 340, 238, 374)
      ..cubicTo(190, 340, 130, 332, 80, 345)
      ..lineTo(80, 128)
      ..cubicTo(130, 100, 196, 108, 238, 145)
      ..lineTo(264, 137)
      ..moveTo(238, 145)
      ..lineTo(238, 374);
    canvas.drawPath(book, line);

    final fill = Paint()..color = color;
    canvas.drawPath(_sparkle(const Offset(336, 105), 64), fill);
    canvas.drawPath(_sparkle(const Offset(404, 193), 40), fill);
  }

  Path _sparkle(Offset at, double r) {
    final x = at.dx;
    final y = at.dy;
    final c = r * 0.2;
    return Path()
      ..moveTo(x, y - r)
      ..quadraticBezierTo(x + c, y - c, x + r, y)
      ..quadraticBezierTo(x + c, y + c, x, y + r)
      ..quadraticBezierTo(x - c, y + c, x - r, y)
      ..quadraticBezierTo(x - c, y - c, x, y - r)
      ..close();
  }

  @override
  bool shouldRepaint(LearnIconPainter oldDelegate) => oldDelegate.color != color;
}

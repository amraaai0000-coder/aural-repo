import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

// UI only for now: plans and rewarded ads are not wired to the backend.

Widget _accentIcon(Widget icon) => ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: AppColors.accentGradient.createShader,
      child: icon,
    );

class UpgradePlanCard extends StatelessWidget {
  const UpgradePlanCard({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    Color tint(Color color, double alpha) =>
        Color.alphaBlend(color.withValues(alpha: alpha), p.surface);

    Widget plan(String price, String name, {bool featured = false}) {
      return Expanded(
        child: Container(
          padding: EdgeInsets.all(featured ? 2 : 1),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: featured ? null : p.border,
            gradient: featured ? AppColors.accentGradient : null,
          ),
          child: Container(
            padding: EdgeInsets.symmetric(vertical: featured ? 7 : 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              color: featured ? tint(AppColors.cyan, 0.12) : p.surface,
            ),
            child: Column(
              children: [
                Text(
                  price,
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(name, style: TextStyle(color: p.textMuted, fontSize: 11)),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          colors: [
            AppColors.cyan.withValues(alpha: 0.3),
            p.border,
            AppColors.orange.withValues(alpha: 0.3),
          ],
        ),
      ),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            gradient: LinearGradient(
              colors: [
                tint(AppColors.cyan, 0.13),
                p.surface,
                tint(AppColors.orange, 0.1),
              ],
            ),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  _accentIcon(
                    const CustomPaint(
                      size: Size(22, 18),
                      painter: _CrownPainter(),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Upgrade Plan',
                    style: TextStyle(color: p.textPrimary, fontSize: 18),
                  ),
                  const SizedBox(width: 8),
                  _accentIcon(const Icon(Icons.auto_awesome, size: 20)),
                  const Spacer(),
                  Icon(Icons.chevron_right, color: p.textSecondary),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  plan('₹199', 'Starter'),
                  const SizedBox(width: 12),
                  plan('₹299', 'Pro', featured: true),
                  const SizedBox(width: 12),
                  plan('₹499', 'Max'),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CrownPainter extends CustomPainter {
  const _CrownPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..color = Colors.white;
    final crown = Path()
      ..moveTo(w * 0.14, h * 0.7)
      ..lineTo(w * 0.05, h * 0.15)
      ..lineTo(w * 0.32, h * 0.4)
      ..lineTo(w * 0.5, h * 0.05)
      ..lineTo(w * 0.68, h * 0.4)
      ..lineTo(w * 0.95, h * 0.15)
      ..lineTo(w * 0.86, h * 0.7)
      ..close();
    canvas.drawPath(crown, line);
    canvas.drawLine(Offset(w * 0.14, h * 0.95), Offset(w * 0.86, h * 0.95), line);
  }

  @override
  bool shouldRepaint(_CrownPainter oldDelegate) => false;
}

class WatchAdCard extends StatelessWidget {
  const WatchAdCard({super.key, required this.onWatch});

  final VoidCallback onWatch;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 9, 12, 9),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: p.surface,
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          Icon(Icons.ondemand_video, color: p.textSecondary),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Kept on one line on narrow phones.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Watch Ad to Increase Limit',
                    style: TextStyle(color: p.textPrimary, fontSize: 13.5),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Upgrade your plan or watch an ad to boost learning minutes.',
                  style: TextStyle(
                    color: p.textMuted,
                    fontSize: 10.5,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          OutlinedButton(
            onPressed: onWatch,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(66, 32),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              backgroundColor: p.surfaceElevated,
              foregroundColor:
                  p.isDark ? const Color(0xFF8AB4F8) : const Color(0xFF1A5FB4),
              side: BorderSide(color: p.borderStrong),
              shape: const StadiumBorder(),
            ),
            child: const Text('Watch'),
          ),
        ],
      ),
    );
  }
}

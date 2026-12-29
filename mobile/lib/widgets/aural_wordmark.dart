import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

class AuralWordmark extends StatelessWidget {
  const AuralWordmark({super.key});

  @override
  Widget build(BuildContext context) {
    final start = context.palette.textPrimary;
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => LinearGradient(
        colors: [start, AppColors.cyan, AppColors.orangeWarm],
        stops: const [0.15, 0.6, 1.0],
      ).createShader(bounds),
      child: const Text(
        'Aural',
        style: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          color: Colors.white,
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../core/app_config.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// Photo when the backend has one, otherwise a strictly monochrome icon.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.avatarUrl,
    this.size = 30,
    this.outline = true,
  });

  final String? avatarUrl;
  final double size;
  final bool outline;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color =
        p.isDark ? AppColors.profileIconDark : AppColors.profileIconLight;
    final placeholder = outline
        ? Icon(Icons.account_circle_outlined, size: size, color: color)
        : Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: p.avatarBackground,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.person,
              size: size * 0.68,
              color: p.avatarIcon,
            ),
          );
    final url = AppConfig.resolveMediaUrl(avatarUrl);
    if (url == null) return placeholder;
    return ClipOval(
      child: Image.network(
        url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => placeholder,
      ),
    );
  }
}

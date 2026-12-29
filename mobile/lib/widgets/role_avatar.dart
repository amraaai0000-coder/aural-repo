import 'package:flutter/material.dart';

/// Robot avatar dressed for the role.
class RoleAvatar extends StatelessWidget {
  const RoleAvatar({super.key, required this.roleId, this.size = 40});

  final String roleId;
  final double size;

  static const _known = {
    'job_interview',
    'teacher_tutor',
    'office_colleague',
    'shopkeeper_market',
    'auto_driver_directions',
    'doctor_chemist',
    'customer_care',
    'new_neighbor',
    'male_friend',
    'female_friend',
    'tech_recruiter',
  };

  @override
  Widget build(BuildContext context) {
    // Roles added on the server later get the plain robot until art exists.
    final name = _known.contains(roleId) ? roleId : 'default';
    return Image.asset(
      'assets/images/roles/$name.png',
      width: size,
      height: size,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
    );
  }
}

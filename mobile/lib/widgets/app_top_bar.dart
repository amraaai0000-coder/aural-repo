import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/constants.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../viewmodels/auth_viewmodel.dart';
import '../viewmodels/progress_viewmodel.dart';
import '../viewmodels/settings_viewmodel.dart';
import '../views/onboarding/language_selection_screen.dart';
import '../views/settings/account_settings_screen.dart';
import 'profile_avatar.dart';

class AppTopBar extends StatelessWidget {
  const AppTopBar({super.key, this.beforeLeaving});

  /// Lets the practice screen mute before another route opens.
  final VoidCallback? beforeLeaving;

  void _open(BuildContext context, Widget screen) {
    beforeLeaving?.call();
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final settings = context.watch<SettingsViewModel>();
    final avatar = context.watch<AuthViewModel>().user?.avatarUrl;
    final streak = context.watch<ProgressViewModel>().streakDays;
    final native = settings.nativeLang.isEmpty
        ? AppConstants.defaultNativeLang
        : settings.nativeLang;
    final target = settings.targetLang.isEmpty
        ? AppConstants.defaultTargetLang
        : settings.targetLang;
    final pill = BoxDecoration(
      color: p.isDark ? AppColors.pillDark : p.surfaceElevated,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: p.border),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _open(
                  context,
                  const LanguageSelectionScreen(isOnboarding: false),
                ),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: pill,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${settings.languageNameFor(native)} → '
                      '${settings.languageNameFor(target)}',
                      style: TextStyle(color: p.textPrimary, fontSize: 13),
                    ),
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Account',
            visualDensity: VisualDensity.compact,
            onPressed: () => _open(context, const AccountSettingsScreen()),
            icon: ProfileAvatar(avatarUrl: avatar, size: 28),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            decoration: pill.copyWith(
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              '🔥 $streak',
              style: const TextStyle(
                color: AppColors.streakOrange,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

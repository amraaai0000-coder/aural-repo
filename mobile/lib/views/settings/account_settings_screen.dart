import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../viewmodels/auth_viewmodel.dart';
import '../../viewmodels/settings_viewmodel.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/plan_cards.dart';
import '../../widgets/profile_avatar.dart';
import '../onboarding/language_selection_screen.dart';

class AccountSettingsScreen extends StatelessWidget {
  const AccountSettingsScreen({super.key});

  void _message(BuildContext context, String text) => ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _pickAvatar(BuildContext context) async {
    final auth = context.read<AuthViewModel>();
    try {
      final file =
          await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null) return;
      final error = await auth.uploadAvatar(file);
      if (error != null && context.mounted) _message(context, error);
    } catch (_) {
      if (context.mounted) _message(context, 'Could not open the gallery.');
    }
  }

  Future<void> _setTheme(BuildContext context, ThemeMode mode) async {
    final settings = context.read<SettingsViewModel>();
    final ok = await settings.setThemeMode(mode);
    if (!ok && context.mounted && settings.errorMessage != null) {
      _message(context, settings.errorMessage!);
    }
  }

  static String _levelName(String level) =>
      level.isEmpty ? level : '${level[0].toUpperCase()}${level.substring(1)}';

  Future<void> _pickLevel(BuildContext context) async {
    final auth = context.read<AuthViewModel>();
    final api = context.read<AppServices>().api;
    final target = auth.user?.targetLang;
    if (target == null) return;
    final current = auth.user?.levels?[target] ?? 'beginner';
    final level = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final value in const [
              'beginner',
              'intermediate',
              'advanced',
              'fluent',
            ])
              ListTile(
                title: Text(_levelName(value)),
                selected: value == current,
                trailing: value == current ? const Icon(Icons.check) : null,
                onTap: () => Navigator.of(sheet).pop(value),
              ),
          ],
        ),
      ),
    );
    if (level == null || level == current) return;
    try {
      await api.putJson('/api/levels', {'lang': target, 'level': level});
      final user = auth.user;
      if (user == null) return;
      auth.applyUserUpdate(
        user.copyWith(levels: {...?user.levels, target: level}),
      );
    } on ApiException catch (error) {
      if (context.mounted) _message(context, error.message);
    }
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final auth = context.read<AuthViewModel>();
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Delete account?'),
        content: const Text(
          'Your sessions, messages, progress and photo will be deleted. '
          'This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text(
              'Delete',
              style: TextStyle(color: AppColors.error),
            ),
          ),
        ],
      ),
    );
    if (yes != true) return;
    final error = await auth.deleteAccount();
    if (error != null && context.mounted) _message(context, error);
  }

  static const _rowText = TextStyle(fontSize: 13);

  static const Map<String, String> _fontNames = {
    'noto_serif': 'Kirok Serif',
    'system': 'Default System',
  };

  Future<void> _pickFont(BuildContext context) async {
    final settings = context.read<SettingsViewModel>();
    final style = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in _fontNames.entries)
              ListTile(
                title: Text(entry.value),
                selected: entry.key == settings.fontStyle,
                trailing: entry.key == settings.fontStyle
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.of(sheet).pop(entry.key),
              ),
          ],
        ),
      ),
    );
    if (style == null) return;
    final ok = await settings.setFontStyle(style);
    if (!ok && context.mounted && settings.errorMessage != null) {
      _message(context, settings.errorMessage!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final auth = context.watch<AuthViewModel>();
    final settings = context.watch<SettingsViewModel>();
    final user = auth.user;
    final native = settings.languageNameFor(settings.nativeLang);
    final target = settings.languageNameFor(settings.targetLang);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: const Text(
          'Account',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        shape: Border(bottom: BorderSide(color: p.border)),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  children: [
                    GlassCard(
                      accent: true,
                      child: Row(
                        children: [
                          Semantics(
                            button: true,
                            label: 'Change profile photo',
                            child: GestureDetector(
                              onTap: auth.isUploadingAvatar
                                  ? null
                                  : () => _pickAvatar(context),
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  ProfileAvatar(
                                    avatarUrl: user?.avatarUrl,
                                    size: 76,
                                    outline: false,
                                  ),
                                  Positioned(
                                    right: -2,
                                    bottom: -2,
                                    child: CircleAvatar(
                                      radius: 13,
                                      backgroundColor: p.surfaceElevated,
                                      child: auth.isUploadingAvatar
                                          ? const SizedBox.square(
                                              dimension: 13,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            )
                                          : Icon(
                                              Icons.photo_camera_outlined,
                                              size: 14,
                                              color: p.isDark
                                                  ? AppColors.profileIconDark
                                                  : AppColors.profileIconLight,
                                            ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  user?.email ?? '',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: p.textPrimary,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: p.surfaceElevated,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    user?.providerLabel ?? '',
                                    style: TextStyle(
                                      color: p.textSecondary,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    GlassCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.palette_outlined,
                                color: p.textSecondary,
                              ),
                              const SizedBox(width: 12),
                              const Text('Appearance'),
                            ],
                          ),
                          const SizedBox(height: 10),
                          _ThemeToggle(
                            selected: settings.themeMode,
                            enabled: !settings.isSavingTheme,
                            onChanged: (mode) => _setTheme(context, mode),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    UpgradePlanCard(
                      onTap: () => _message(context, 'Plans are coming soon.'),
                    ),
                    const SizedBox(height: 9),
                    WatchAdCard(
                      onWatch: () => _message(context, 'Ads are coming soon.'),
                    ),
                    const SizedBox(height: 9),
                    GlassCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      onTap: () => _pickFont(context),
                      child: Row(
                        children: [
                          Icon(Icons.font_download_outlined,
                              color: p.textSecondary),
                          const SizedBox(width: 12),
                          const Expanded(child: Text('Font Style', style: _rowText)),
                          Text(
                            _fontNames[settings.fontStyle] ?? '',
                            style: _rowText.copyWith(color: p.textSecondary),
                          ),
                          Icon(Icons.chevron_right, color: p.textSecondary),
                        ],
                      ),
                    ),
                    const SizedBox(height: 9),
                    GlassCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const LanguageSelectionScreen(
                            isOnboarding: false,
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.language, color: p.textSecondary),
                          const SizedBox(width: 12),
                          Expanded(
                            // Long pairs shrink instead of wrapping.
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                native.isEmpty || target.isEmpty
                                    ? 'Language'
                                    : 'Language ($native → $target)',
                                style: _rowText,
                              ),
                            ),
                          ),
                          Icon(Icons.chevron_right, color: p.textSecondary),
                        ],
                      ),
                    ),
                    if (user?.targetLang != null) ...[
                      const SizedBox(height: 9),
                      GlassCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        onTap: () => _pickLevel(context),
                        child: Row(
                          children: [
                            Icon(Icons.school_outlined, color: p.textSecondary),
                            const SizedBox(width: 12),
                            const Expanded(child: Text('Level', style: _rowText)),
                            Text(
                              _levelName(
                                user?.levels?[user.targetLang] ?? 'beginner',
                              ),
                              style: _rowText.copyWith(color: p.textSecondary),
                            ),
                            Icon(Icons.chevron_right, color: p.textSecondary),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 28),
                    _AccountRow(
                      icon: Icons.logout,
                      label: 'Logout',
                      onTap: auth.logout,
                    ),
                    _AccountRow(
                      icon: Icons.delete_outline,
                      iconColor: AppColors.error,
                      label: 'Delete Account',
                      onTap: () => _confirmDelete(context),
                    ),
                    // Footer: the brand sits below the account actions.
                    Padding(
                      padding: const EdgeInsets.only(top: 32, bottom: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Image.asset(
                            'assets/images/aural_logo.png',
                            width: 37,
                            height: 37,
                            filterQuality: FilterQuality.medium,
                          ),
                          const SizedBox(width: 12),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Aural by Kirok Ai',
                                style: TextStyle(color: p.textPrimary, fontSize: 14),
                              ),
                              Text(
                                'v.2.4.1',
                                style: TextStyle(color: p.textMuted, fontSize: 12),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small icon and text row, white on dark and black on light.
class _AccountRow extends StatelessWidget {
  const _AccountRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.iconColor,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final color = context.palette.isDark ? Colors.white : Colors.black;
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14),
      leading: Icon(icon, size: 19, color: iconColor ?? color),
      title: Text(label, style: TextStyle(color: color, fontSize: 14)),
      onTap: onTap,
    );
  }
}

class _ThemeToggle extends StatelessWidget {
  const _ThemeToggle({
    required this.selected,
    required this.enabled,
    required this.onChanged,
  });

  final ThemeMode selected;
  final bool enabled;
  final ValueChanged<ThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    Widget option(String label, ThemeMode mode, [String? note]) {
      final on = mode == selected;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: GestureDetector(
            onTap: enabled ? () => onChanged(mode) : null,
            child: Container(
              height: 52,
              padding: const EdgeInsets.all(1.3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                gradient: on ? AppColors.accentGradient : null,
              ),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  color: on ? p.surface : Colors.transparent,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 13,
                          color: on ? p.textPrimary : p.textMuted,
                        ),
                      ),
                      if (note != null)
                        Text(
                          note,
                          style: TextStyle(fontSize: 7.2, color: p.textMuted),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Row(
        children: [
          option('Dark', ThemeMode.dark, 'Recommended'),
          option('Light', ThemeMode.light),
          option('System', ThemeMode.system),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../viewmodels/auth_viewmodel.dart';
import '../../viewmodels/settings_viewmodel.dart';
import '../../widgets/bottom_nav_shell.dart';

/// Asked once for each target language.
class LevelScreen extends StatefulWidget {
  const LevelScreen({super.key});

  @override
  State<LevelScreen> createState() => _LevelScreenState();
}

class _LevelScreenState extends State<LevelScreen> {
  static const _levels = ['Beginner', 'Intermediate', 'Advanced', 'Fluent'];
  String? _selected;
  bool _saving = false;

  Future<void> _save(String target) async {
    final api = context.read<AppServices>().api;
    final auth = context.read<AuthViewModel>();
    setState(() => _saving = true);
    try {
      await api.putJson('/api/levels', {
        'lang': target,
        'level': _selected!.toLowerCase(),
      });
      final user = auth.user;
      if (user == null) return;
      openPracticeRequest.value = true;
      auth.applyUserUpdate(
        user.copyWith(
          levels: {...?user.levels, target: _selected!.toLowerCase()},
        ),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final target = context.watch<AuthViewModel>().user?.targetLang ?? '';
    final name = context.watch<SettingsViewModel>().languageNameFor(target);
    return Scaffold(
      backgroundColor: p.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 32),
              Text(
                'What is your level in $name?',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 20),
              for (final level in _levels) _option(level),
              const Spacer(),
              FilledButton(
                onPressed: _selected == null || _saving
                    ? null
                    : () => _save(target),
                style: FilledButton.styleFrom(
                  backgroundColor: p.actionBackground,
                  foregroundColor: p.actionForeground,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text('Continue'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Same look as the quiz answer buttons.
  Widget _option(String level) {
    final p = context.palette;
    final selected = level == _selected;
    final fill = selected
        ? (p.isDark ? const Color(0xFF6B7280) : AppColors.lightTextPrimary)
        : Colors.white;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: fill,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: selected ? Colors.transparent : p.borderStrong,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _selected = level),
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.centerLeft,
              child: Text(
                level,
                style: TextStyle(
                  color: selected ? Colors.white : Colors.black,
                  fontSize: 16,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

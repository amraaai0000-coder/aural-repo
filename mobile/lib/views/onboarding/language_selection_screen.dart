import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/language_model.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../viewmodels/auth_viewmodel.dart';
import '../../viewmodels/settings_viewmodel.dart';
import '../../widgets/bottom_nav_shell.dart';

class LanguageSelectionScreen extends StatefulWidget {
  const LanguageSelectionScreen({
    super.key,
    required this.isOnboarding,
    this.onCompleted,
  });

  final bool isOnboarding;
  final VoidCallback? onCompleted;

  @override
  State<LanguageSelectionScreen> createState() =>
      _LanguageSelectionScreenState();
}

class _LanguageSelectionScreenState extends State<LanguageSelectionScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String? _selectedNativeFilter;
  String? _selectedNativeLang;
  String? _selectedTargetLang;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final settings = context.read<SettingsViewModel>();
      if (settings.languages.isEmpty && !settings.isLoadingLanguages) {
        unawaited(settings.loadLanguages());
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  LanguagePair? _resolveSelectedPair({
    required List<LanguagePair> allPairs,
    required String? nativeCode,
    required String? targetCode,
  }) {
    if (nativeCode == null || targetCode == null) {
      return null;
    }
    for (final pair in allPairs) {
      if (pair.native.code == nativeCode && pair.target.code == targetCode) {
        return pair;
      }
    }
    return null;
  }

  Future<void> _handleSave(LanguagePair? selectedPair) async {
    if (selectedPair == null) {
      return;
    }
    final settings = context.read<SettingsViewModel>();
    final ok = await settings.setLanguagePair(
      nativeLang: selectedPair.native.code,
      targetLang: selectedPair.target.code,
    );
    if (!mounted) {
      return;
    }
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            settings.errorMessage ?? 'Could not save language preferences.',
          ),
        ),
      );
      return;
    }
    widget.onCompleted?.call();
    // The root gate now shows the level page (for a new account) or the app,
    // which opens on Practice.
    openPracticeRequest.value = true;
    if (!widget.isOnboarding) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final auth = context.watch<AuthViewModel>();
    final settings = context.watch<SettingsViewModel>();

    final allPairs = settings.languagePairs;
    final currentNative = _selectedNativeLang ??
        auth.user?.nativeLang ??
        (settings.nativeLang.isNotEmpty ? settings.nativeLang : null);
    final currentTarget = _selectedTargetLang ??
        auth.user?.targetLang ??
        (settings.targetLang.isNotEmpty ? settings.targetLang : null);
    final selectedPair = _resolveSelectedPair(
      allPairs: allPairs,
      nativeCode: currentNative,
      targetCode: currentTarget,
    );
    final filteredPairs = LanguagePair.filterPairs(
      pairs: allPairs,
      query: _searchQuery,
      nativeFilterCode: _selectedNativeFilter,
    );

    final titleText =
        widget.isOnboarding ? 'Choose your languages' : 'Change languages';
    final buttonText = widget.isOnboarding ? 'Continue' : 'Save';
    final buttonBg = palette.isDark ? Colors.white : const Color(0xFF0E0F12);
    final buttonFg = palette.isDark ? const Color(0xFF0E0F12) : Colors.white;
    final canSubmit = selectedPair != null &&
        !settings.isSavingPreferences &&
        !settings.isLoadingLanguages;

    return PopScope(
      canPop: !widget.isOnboarding,
      child: Scaffold(
        backgroundColor: palette.background,
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: palette.background,
              border: Border(
                bottom: BorderSide(color: palette.border, width: 1),
              ),
            ),
            child: SafeArea(
              bottom: false,
              child: SizedBox(
                height: 56,
                child: Padding(
                  padding: EdgeInsets.only(
                    left: widget.isOnboarding ? 20 : 4,
                    right: 16,
                  ),
                  child: Row(
                    children: [
                      if (!widget.isOnboarding)
                        IconButton(
                          icon: const Icon(
                            Icons.chevron_left_rounded,
                            size: 30,
                          ),
                          color: palette.textPrimary,
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                      Expanded(
                        child: Text(
                          titleText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
              child: TextField(
                key: const ValueKey('language_search_field'),
                controller: _searchController,
                onChanged: (value) => setState(() => _searchQuery = value),
                style: TextStyle(color: palette.textPrimary, fontSize: 15),
                decoration: InputDecoration(
                  hintText: 'Search languages (e.g. Kannada)',
                  hintStyle: TextStyle(color: palette.textMuted, fontSize: 14),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: palette.textSecondary,
                  ),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: palette.textSecondary,
                          ),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: palette.surface,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: palette.borderStrong),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: palette.borderStrong),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: AppColors.cyan),
                  ),
                ),
              ),
            ),
            if (settings.languages.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: SizedBox(
                  height: 38,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    itemCount: settings.languages.length + 1,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      final isAll = index == 0;
                      final language =
                          isAll ? null : settings.languages[index - 1];
                      final isSelected = isAll
                          ? _selectedNativeFilter == null
                          : _selectedNativeFilter == language!.code;
                      return _NativeFilterChip(
                        label: isAll ? 'All' : language!.name,
                        selected: isSelected,
                        onTap: () {
                          setState(() {
                            _selectedNativeFilter =
                                isAll ? null : language!.code;
                          });
                        },
                      );
                    },
                  ),
                ),
              ),
            Expanded(
              child: _buildListBody(
                context: context,
                settings: settings,
                filteredPairs: filteredPairs,
                selectedPair: selectedPair,
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                color: palette.background,
                border: Border(
                  top: BorderSide(color: palette.border, width: 1),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                  child: SizedBox(
                    height: 52,
                    child: ElevatedButton(
                      key: const ValueKey('language_submit_button'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: buttonBg,
                        foregroundColor: buttonFg,
                        disabledBackgroundColor:
                            buttonBg.withValues(alpha: 0.35),
                        disabledForegroundColor:
                            buttonFg.withValues(alpha: 0.6),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed:
                          canSubmit ? () => _handleSave(selectedPair) : null,
                      child: settings.isSavingPreferences
                          ? SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: buttonFg,
                              ),
                            )
                          : Text(
                              buttonText,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildListBody({
    required BuildContext context,
    required SettingsViewModel settings,
    required List<LanguagePair> filteredPairs,
    required LanguagePair? selectedPair,
  }) {
    final palette = context.palette;

    if (settings.isLoadingLanguages && settings.languages.isEmpty) {
      return Center(
        child: CircularProgressIndicator(color: palette.textSecondary),
      );
    }

    if (settings.languagesError != null && settings.languages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                settings.languagesError!,
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.textSecondary, fontSize: 14),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => settings.loadLanguages(forceRefresh: true),
                child: Text(
                  'Retry',
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (filteredPairs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'No language pairs match your search.',
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.textSecondary, fontSize: 14),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: () {
                  _searchController.clear();
                  setState(() {
                    _searchQuery = '';
                    _selectedNativeFilter = null;
                  });
                },
                child: Text(
                  'Clear filters',
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
      itemCount: filteredPairs.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final pair = filteredPairs[index];
        final isSelected = selectedPair == pair;
        return _LanguagePairRow(
          key: ValueKey('pair_${pair.native.code}_${pair.target.code}'),
          pair: pair,
          selected: isSelected,
          onTap: () {
            setState(() {
              _selectedNativeLang = pair.native.code;
              _selectedTargetLang = pair.target.code;
            });
          },
        );
      },
    );
  }
}

class _NativeFilterChip extends StatelessWidget {
  const _NativeFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    final inner = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: selected ? palette.surface : palette.surfaceElevated,
        borderRadius: BorderRadius.circular(18),
        border: selected ? null : Border.all(color: palette.border),
      ),
      alignment: Alignment.center,
      child: Text(
        label,
        style: TextStyle(
          color: selected ? palette.textPrimary : palette.textSecondary,
          fontSize: 13,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
        ),
      ),
    );

    return GestureDetector(
      onTap: onTap,
      child: selected
          ? Container(
              padding: const EdgeInsets.all(1.2),
              decoration: BoxDecoration(
                gradient: AppColors.accentGradient,
                borderRadius: BorderRadius.circular(19),
              ),
              child: inner,
            )
          : inner,
    );
  }
}

class _LanguagePairRow extends StatelessWidget {
  const _LanguagePairRow({
    super.key,
    required this.pair,
    required this.selected,
    required this.onTap,
  });

  final LanguagePair pair;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    final rowContent = Row(
      children: [
        Expanded(
          child: Text(
            pair.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 15,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
        if (selected)
          const Icon(
            Icons.check_rounded,
            size: 20,
            color: AppColors.cyan,
          ),
      ],
    );

    if (selected) {
      return Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(15),
        child: InkWell(
          borderRadius: BorderRadius.circular(15),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(1.3),
            decoration: BoxDecoration(
              gradient: AppColors.accentGradient,
              borderRadius: BorderRadius.circular(15),
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(13.7),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color.alphaBlend(
                      AppColors.cyan.withValues(alpha: palette.isDark ? 0.12 : 0.08),
                      palette.surface,
                    ),
                    palette.surface,
                    Color.alphaBlend(
                      AppColors.orange.withValues(alpha: palette.isDark ? 0.10 : 0.08),
                      palette.surface,
                    ),
                  ],
                  stops: const [0.0, 0.5, 1.0],
                ),
              ),
              child: rowContent,
            ),
          ),
        ),
      );
    }

    return Material(
      color: palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: palette.borderStrong),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          child: rowContent,
        ),
      ),
    );
  }
}

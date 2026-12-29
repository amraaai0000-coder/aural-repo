import 'package:flutter/material.dart';

import '../core/constants.dart';
import '../models/language_model.dart';
import '../models/user_model.dart';
import '../services/language_service.dart';
import '../services/preferences_service.dart';
import '../services/roleplay_service.dart';

class SettingsViewModel extends ChangeNotifier {
  SettingsViewModel({
    required PreferencesService preferencesService,
    required LanguageService languageService,
    UserModel? initialUser,
    ValueChanged<UserModel>? onUserUpdated,
  })  : _preferencesService = preferencesService,
        _languageService = languageService,
        _onUserUpdated = onUserUpdated,
        _themeMode = _parseThemeMode(initialUser?.themeMode),
        _fontStyle = initialUser?.fontStyle ?? 'noto_serif',
        _nativeLang = initialUser?.nativeLang ?? '',
        _targetLang = initialUser?.targetLang ?? '';

  final PreferencesService _preferencesService;
  final LanguageService _languageService;
  final ValueChanged<UserModel>? _onUserUpdated;

  ThemeMode _themeMode;
  String _fontStyle;
  bool _isSavingFont = false;
  String _nativeLang;
  String _targetLang;
  List<LanguageModel> _languages = const [];
  List<LanguagePair> _languagePairs = const [];
  bool _isLoadingLanguages = false;
  bool _isSavingTheme = false;
  bool _isSavingPreferences = false;
  String? _languagesError;
  String? _errorMessage;
  bool _disposed = false;

  ThemeMode get themeMode => _themeMode;
  bool get isDarkMode => _themeMode == ThemeMode.dark;
  String get fontStyle => _fontStyle;

  /// Font of the chat text; null is the device's own font.
  String? get chatFontFamily => _fontStyle == 'system' ? null : 'NotoSerif';

  String get nativeLang => _nativeLang;
  String get targetLang => _targetLang;
  List<LanguageModel> get languages => _languages;
  List<LanguagePair> get languagePairs => _languagePairs;
  bool get isLoadingLanguages => _isLoadingLanguages;
  bool get isSavingTheme => _isSavingTheme;
  bool get isSavingPreferences => _isSavingPreferences;
  String? get languagesError => _languagesError;
  String? get errorMessage => _errorMessage;

  String get languagePairLabel {
    if (_nativeLang.isEmpty || _targetLang.isEmpty) {
      return '';
    }
    return '${languageNameFor(_nativeLang)} -> ${languageNameFor(_targetLang)}';
  }

  String languageNameFor(String code) {
    final trimmed = code.trim();
    if (trimmed.isEmpty) {
      return '';
    }
    for (final language in _languages) {
      if (language.code == trimmed) {
        return language.name;
      }
    }
    return AppConstants.languageNameFor(trimmed);
  }

  void syncFromUser(UserModel? user) {
    final nextTheme = _parseThemeMode(user?.themeMode);
    final nextFont = user?.fontStyle ?? 'noto_serif';
    final nextNative = user?.nativeLang ?? '';
    final nextTarget = user?.targetLang ?? '';
    if (_themeMode == nextTheme &&
        _fontStyle == nextFont &&
        _nativeLang == nextNative &&
        _targetLang == nextTarget) {
      return;
    }
    _themeMode = nextTheme;
    _fontStyle = nextFont;
    _nativeLang = nextNative;
    _targetLang = nextTarget;
    _errorMessage = null;
    _notify();
  }

  Future<void> loadLanguages({bool forceRefresh = false}) async {
    if (_isLoadingLanguages) {
      return;
    }
    if (_languages.isNotEmpty && !forceRefresh) {
      return;
    }
    _isLoadingLanguages = true;
    _languagesError = null;
    _notify();

    try {
      final fetched = await _languageService.fetchLanguages();
      _languages = fetched;
      _languagePairs = LanguagePair.buildDirectionalPairs(fetched);
    } on ServiceException catch (error) {
      _languagesError = error.message;
    } catch (_) {
      _languagesError = 'Could not load languages right now.';
    } finally {
      _isLoadingLanguages = false;
      _notify();
    }
  }

  Future<bool> setThemeMode(ThemeMode mode) async {
    if (_isSavingTheme) {
      return false;
    }
    if (_themeMode == mode) {
      return true;
    }
    _isSavingTheme = true;
    _errorMessage = null;
    _notify();

    final wireValue = mode.name;
    try {
      final updatedUser = await _preferencesService.updatePreferences(
        themeMode: wireValue,
      );
      _applyUser(updatedUser);
      _onUserUpdated?.call(updatedUser);
      return true;
    } on ServiceException catch (error) {
      _errorMessage = error.message;
      return false;
    } catch (_) {
      _errorMessage = 'Could not update theme right now.';
      return false;
    } finally {
      _isSavingTheme = false;
      _notify();
    }
  }

  Future<bool> setFontStyle(String style) async {
    if (_isSavingFont) {
      return false;
    }
    if (_fontStyle == style) {
      return true;
    }
    _isSavingFont = true;
    _errorMessage = null;

    try {
      final updatedUser = await _preferencesService.updatePreferences(
        fontStyle: style,
      );
      _applyUser(updatedUser);
      _onUserUpdated?.call(updatedUser);
      return true;
    } on ServiceException catch (error) {
      _errorMessage = error.message;
      return false;
    } catch (_) {
      _errorMessage = 'Could not update the font right now.';
      return false;
    } finally {
      _isSavingFont = false;
      _notify();
    }
  }

  Future<bool> setLanguagePair({
    required String nativeLang,
    required String targetLang,
  }) async {
    final normalizedNative = nativeLang.trim();
    final normalizedTarget = targetLang.trim();
    if (normalizedNative.isEmpty || normalizedTarget.isEmpty) {
      _errorMessage = 'Select both native and target languages.';
      _notify();
      return false;
    }
    if (normalizedNative == normalizedTarget) {
      _errorMessage = 'Native and target languages must be different.';
      _notify();
      return false;
    }
    if (_isSavingPreferences) {
      return false;
    }
    if (_nativeLang == normalizedNative && _targetLang == normalizedTarget) {
      return true;
    }

    _isSavingPreferences = true;
    _errorMessage = null;
    _notify();

    try {
      final updatedUser = await _preferencesService.updatePreferences(
        nativeLang: normalizedNative,
        targetLang: normalizedTarget,
      );
      _applyUser(updatedUser);
      _onUserUpdated?.call(updatedUser);
      return true;
    } on ServiceException catch (error) {
      _errorMessage = error.message;
      return false;
    } catch (_) {
      _errorMessage = 'Could not save language preferences right now.';
      return false;
    } finally {
      _isSavingPreferences = false;
      _notify();
    }
  }

  void clearError() {
    if (_errorMessage == null) {
      return;
    }
    _errorMessage = null;
    _notify();
  }

  void _applyUser(UserModel user) {
    _themeMode = _parseThemeMode(user.themeMode);
    _fontStyle = user.fontStyle;
    _nativeLang = user.nativeLang ?? '';
    _targetLang = user.targetLang ?? '';
    _errorMessage = null;
  }

  static ThemeMode _parseThemeMode(String? raw) {
    return switch (raw?.trim().toLowerCase()) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

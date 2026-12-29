import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'core/api_client.dart';
import 'core/app_state.dart';
import 'core/secure_storage.dart';
import 'services/auth_service.dart';
import 'services/language_service.dart';
import 'services/preferences_service.dart';
import 'theme/app_theme.dart';
import 'viewmodels/auth_viewmodel.dart';
import 'viewmodels/settings_viewmodel.dart';
import 'views/auth/login_screen.dart';
import 'views/onboarding/language_selection_screen.dart';
import 'views/onboarding/level_screen.dart';
import 'views/splash/splash_screen.dart';
import 'widgets/bottom_nav_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AuralApp());
}

class AuralApp extends StatefulWidget {
  const AuralApp({super.key});

  @override
  State<AuralApp> createState() => _AuralAppState();
}

class _AuralAppState extends State<AuralApp> {
  final _navigator = GlobalKey<NavigatorState>();
  final _secure = SecureStorage();
  late final ApiClient _api = ApiClient(secureStorage: _secure);
  late final AuthViewModel _auth = AuthViewModel(
    authService: AuthService(apiClient: _api),
    secureStorage: _secure,
    onSignedOut: () =>
        _navigator.currentState?.popUntil((route) => route.isFirst),
  );
  late final SettingsViewModel _settings = SettingsViewModel(
    languageService: LanguageService(tokenProvider: _secure.readAccessToken),
    preferencesService: PreferencesService(
      tokenProvider: _secure.readAccessToken,
      onUnauthorized: () => unawaited(_auth.handleUnauthorized()),
    ),
    onUserUpdated: _auth.applyUserUpdate,
  );
  late final AppServices _services = AppServices(api: _api);

  @override
  void initState() {
    super.initState();
    _api.onUnauthorized = () => unawaited(_auth.handleUnauthorized());
    _auth.addListener(_syncSettings);
  }

  void _syncSettings() => _settings.syncFromUser(_auth.user);

  @override
  void dispose() {
    _auth.dispose();
    _settings.dispose();
    _api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<AppServices>.value(value: _services),
        ChangeNotifierProvider<AuthViewModel>.value(value: _auth),
        ChangeNotifierProvider<SettingsViewModel>.value(value: _settings),
      ],
      child: Consumer2<AuthViewModel, SettingsViewModel>(
        builder: (context, auth, settings, _) {
          return MaterialApp(
            title: 'Aural',
            debugShowCheckedModeBanner: false,
            navigatorKey: _navigator,
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: settings.themeMode,
            builder: (context, child) {
              final dark = Theme.of(context).brightness == Brightness.dark;
              return AnnotatedRegion<SystemUiOverlayStyle>(
                value: dark
                    ? SystemUiOverlayStyle.light
                    : SystemUiOverlayStyle.dark,
                child: child!,
              );
            },
            home: const _RootGate(),
          );
        },
      ),
    );
  }
}

/// Splash first, then login, language choice or the app, following auth state.
class _RootGate extends StatefulWidget {
  const _RootGate();

  @override
  State<_RootGate> createState() => _RootGateState();
}

class _RootGateState extends State<_RootGate> {
  bool _started = false;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthViewModel>();
    if (!_started) {
      return SplashScreen(
        onLoadUser: () async {
          // Splash calls this from initState; wait until the build is over
          // before restoreSession notifies listeners.
          await Future<void>.delayed(Duration.zero);
          await auth.restoreSession();
          return auth.user;
        },
        onComplete: (_) => setState(() => _started = true),
      );
    }
    final user = auth.user;
    if (user == null) return const LoginScreen();
    if (!user.hasSelectedLanguages) {
      return const LanguageSelectionScreen(isOnboarding: true);
    }
    if (user.needsLevel) {
      return LevelScreen(key: ValueKey(user.targetLang));
    }
    return BottomNavShell(key: ValueKey(user.id));
  }
}

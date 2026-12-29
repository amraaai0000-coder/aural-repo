import 'dart:convert';
import 'dart:io';

import 'package:aural/models/user_model.dart';
import 'package:aural/services/language_service.dart';
import 'package:aural/services/preferences_service.dart';
import 'package:aural/viewmodels/settings_viewmodel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// No test binding here, so the service can reach the local server.
void main() {
  test('theme change is saved by the server and applied from it', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    String? call;
    Object? sent;
    server.listen((request) async {
      call = '${request.method} ${request.uri.path}';
      sent = jsonDecode(await utf8.decoder.bind(request).join());
      request.response
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'id': 1,
            'email': 'a@b.co',
            'provider': 'email',
            'native_lang': 'hi-IN',
            'target_lang': 'ta-IN',
            'theme_mode': 'light',
          }),
        );
      await request.response.close();
    });

    final base = 'http://127.0.0.1:${server.port}';
    UserModel? updated;
    final settings = SettingsViewModel(
      preferencesService: PreferencesService(
        baseUrl: base,
        tokenProvider: () async => 't',
      ),
      languageService: LanguageService(baseUrl: base),
      onUserUpdated: (user) => updated = user,
    );

    expect(await settings.setThemeMode(ThemeMode.light), isTrue);
    expect(call, 'PATCH /api/auth/preferences');
    expect(sent, {'theme_mode': 'light'});
    expect(settings.themeMode, ThemeMode.light);
    expect(settings.targetLang, 'ta-IN');
    expect(updated?.themeMode, 'light');
    expect(updated?.nativeLang, 'hi-IN');
  });

  test('no SharedPreferences is left in the app', () {
    final offenders = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.readAsStringSync().contains('package:shared_preferences'))
          file.path,
    ];
    expect(offenders, isEmpty);
    expect(
      File('pubspec.yaml').readAsStringSync().contains('shared_preferences'),
      isFalse,
    );
  });
}

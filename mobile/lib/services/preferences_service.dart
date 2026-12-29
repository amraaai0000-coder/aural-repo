import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/user_model.dart';
import 'language_service.dart';
import 'roleplay_service.dart';

class PreferencesService {
  PreferencesService({
    String? baseUrl,
    this.tokenProvider,
    this.onUnauthorized,
    this.timeout = const Duration(seconds: 12),
    HttpClient? client,
  })  : baseUrl = LanguageService.normalizeApiBase(baseUrl),
        _client = client ?? HttpClient() {
    _client.connectionTimeout = timeout;
  }

  final String baseUrl;
  final Future<String?> Function()? tokenProvider;
  final void Function()? onUnauthorized;
  final Duration timeout;
  final HttpClient _client;

  Future<UserModel> updatePreferences({
    String? nativeLang,
    String? targetLang,
    String? themeMode,
    String? fontStyle,
  }) async {
    final body = <String, dynamic>{};
    if (nativeLang != null) {
      body['native_lang'] = nativeLang.trim();
    }
    if (targetLang != null) {
      body['target_lang'] = targetLang.trim();
    }
    if (themeMode != null) {
      final normalizedTheme = themeMode.trim().toLowerCase();
      if (!const {'dark', 'light', 'system'}.contains(normalizedTheme)) {
        throw const ServiceException(
          'Theme mode must be "dark", "light" or "system".',
        );
      }
      body['theme_mode'] = normalizedTheme;
    }
    if (fontStyle != null) {
      body['font_style'] = fontStyle;
    }
    if (body.isEmpty) {
      throw const ServiceException('No preferences provided to update.');
    }

    final uri = Uri.parse('$baseUrl/auth/preferences');
    final decoded = await _patchJson(uri, body);
    return _parseUser(decoded);
  }

  Future<dynamic> _patchJson(Uri uri, Map<String, dynamic> body) async {
    try {
      final request = await _client.openUrl('PATCH', uri).timeout(timeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final token = await tokenProvider?.call();
      if (token != null && token.isNotEmpty) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(body)));

      final response = await request.close().timeout(timeout);
      final rawBody = await utf8.decoder.bind(response).join().timeout(timeout);
      final decoded = rawBody.trim().isEmpty ? null : jsonDecode(rawBody);

      if (response.statusCode == 401) {
        onUnauthorized?.call();
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ServiceException(
          _extractErrorMessage(decoded, response.statusCode),
          statusCode: response.statusCode,
        );
      }
      return decoded;
    } on ServiceException {
      rethrow;
    } on TimeoutException {
      throw const ServiceException('Request timed out. Please try again.');
    } on SocketException {
      throw const ServiceException(
        'Unable to reach server. Check your connection.',
      );
    } on HttpException catch (err) {
      throw ServiceException('Network error: ${err.message}');
    } on FormatException {
      throw const ServiceException('Received invalid data from server.');
    }
  }

  UserModel _parseUser(dynamic decoded) {
    if (decoded is Map<String, dynamic>) {
      final inner = decoded['user'] ?? decoded['data'];
      if (inner is Map<String, dynamic>) {
        return UserModel.fromJson(inner);
      }
      return UserModel.fromJson(decoded);
    }
    throw const ServiceException('Unexpected preferences response format.');
  }

  String _extractErrorMessage(dynamic decoded, int statusCode) {
    if (decoded is Map<String, dynamic>) {
      for (final key in const ['message', 'detail', 'error']) {
        final value = decoded[key];
        if (value is String && value.trim().isNotEmpty) {
          return value.trim();
        }
      }
    }
    return 'Request failed with status $statusCode.';
  }

  void dispose() {
    _client.close(force: true);
  }
}

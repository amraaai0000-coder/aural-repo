import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../core/app_config.dart';
import '../models/language_model.dart';
import 'roleplay_service.dart';

class LanguageService {
  LanguageService({
    String? baseUrl,
    this.tokenProvider,
    this.timeout = const Duration(seconds: 12),
    HttpClient? client,
  })  : baseUrl = normalizeApiBase(baseUrl),
        _client = client ?? HttpClient() {
    _client.connectionTimeout = timeout;
  }

  final String baseUrl;
  final Future<String?> Function()? tokenProvider;
  final Duration timeout;
  final HttpClient _client;

  static String normalizeApiBase(String? raw) {
    final candidate = (raw ?? AppConfig.normalizedApiBaseUrl)
        .trim()
        .replaceAll(RegExp(r'/+$'), '');
    if (candidate.isEmpty) {
      return '${AppConfig.normalizedApiBaseUrl}/api';
    }
    return candidate.endsWith('/api') ? candidate : '$candidate/api';
  }

  Future<List<LanguageModel>> fetchLanguages() async {
    final uri = Uri.parse('$baseUrl/languages');
    final decoded = await _getJson(uri);
    final list = _extractList(decoded);

    final languages = <LanguageModel>[];
    final seenCodes = <String>{};
    for (final entry in list) {
      if (entry is Map<String, dynamic>) {
        final language = LanguageModel.fromJson(entry);
        if (language.code.isNotEmpty &&
            language.name.isNotEmpty &&
            seenCodes.add(language.code)) {
          languages.add(language);
        }
      }
    }
    return List.unmodifiable(languages);
  }

  Future<dynamic> _getJson(Uri uri) async {
    try {
      final request = await _client.openUrl('GET', uri).timeout(timeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final token = await tokenProvider?.call();
      if (token != null && token.isNotEmpty) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      final response = await request.close().timeout(timeout);
      final rawBody = await utf8.decoder.bind(response).join().timeout(timeout);
      final decoded = rawBody.trim().isEmpty ? null : jsonDecode(rawBody);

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

  List<dynamic> _extractList(dynamic decoded) {
    if (decoded is List<dynamic>) {
      return decoded;
    }
    if (decoded is Map<String, dynamic>) {
      for (final key in const ['languages', 'items', 'data']) {
        final candidate = decoded[key];
        if (candidate is List<dynamic>) {
          return candidate;
        }
      }
    }
    throw const ServiceException('Unexpected languages response format.');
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

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import 'app_config.dart';
import 'secure_storage.dart';

class ApiException implements Exception {
  const ApiException({
    required this.message,
    this.statusCode,
  });

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient({
    required SecureStorage secureStorage,
    http.Client? httpClient,
    String? baseUrl,
    this.onUnauthorized,
  })  : _secureStorage = secureStorage,
        _httpClient = httpClient ?? http.Client(),
        _baseUrl = baseUrl ?? AppConfig.normalizedApiBaseUrl;

  static const Duration _timeout = Duration(seconds: 25);

  final SecureStorage _secureStorage;
  final http.Client _httpClient;
  final String _baseUrl;
  void Function()? onUnauthorized;

  Uri _buildUri(String path, [Map<String, String>? queryParameters]) {
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    final uri = Uri.parse('$_baseUrl$normalizedPath');
    if (queryParameters == null || queryParameters.isEmpty) {
      return uri;
    }
    return uri.replace(queryParameters: queryParameters);
  }

  Future<Map<String, String>> _buildHeaders({
    required bool auth,
    bool jsonContentType = false,
  }) async {
    final headers = <String, String>{
      'Accept': 'application/json',
    };
    if (jsonContentType) {
      headers['Content-Type'] = 'application/json';
    }
    if (auth) {
      final token = await _secureStorage.readAccessToken();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }
    return headers;
  }

  Future<dynamic> getJson(
    String path, {
    bool auth = true,
    Map<String, String>? queryParameters,
  }) async {
    final uri = _buildUri(path, queryParameters);
    final headers = await _buildHeaders(auth: auth);
    return _send(
      () => _httpClient.get(uri, headers: headers).timeout(_timeout),
      auth: auth,
    );
  }

  Future<dynamic> postJson(
    String path,
    Map<String, dynamic> body, {
    bool auth = true,
    Duration? timeout,
  }) async {
    final uri = _buildUri(path);
    final headers = await _buildHeaders(auth: auth, jsonContentType: true);
    final encoded = jsonEncode(body);
    return _send(
      () => _httpClient
          .post(uri, headers: headers, body: encoded)
          .timeout(timeout ?? _timeout),
      auth: auth,
    );
  }

  Future<dynamic> putJson(String path, Map<String, dynamic> body) async {
    final uri = _buildUri(path);
    final headers = await _buildHeaders(auth: true, jsonContentType: true);
    final encoded = jsonEncode(body);
    return _send(
      () => _httpClient
          .put(uri, headers: headers, body: encoded)
          .timeout(_timeout),
      auth: true,
    );
  }

  Future<dynamic> patchJson(
    String path,
    Map<String, dynamic> body, {
    bool auth = true,
  }) async {
    final uri = _buildUri(path);
    final headers = await _buildHeaders(auth: auth, jsonContentType: true);
    final encoded = jsonEncode(body);
    return _send(
      () => _httpClient
          .patch(uri, headers: headers, body: encoded)
          .timeout(_timeout),
      auth: auth,
    );
  }

  Future<dynamic> uploadMultipartFile({
    required String path,
    required String fieldName,
    required List<int> bytes,
    required String filename,
    required MediaType contentType,
    Map<String, String>? fields,
    bool auth = true,
  }) async {
    final uri = _buildUri(path);
    final headers = await _buildHeaders(auth: auth);
    final request = http.MultipartRequest('POST', uri)
      ..headers.addAll(headers)
      ..fields.addAll(fields ?? const <String, String>{})
      ..files.add(
        http.MultipartFile.fromBytes(
          fieldName,
          bytes,
          filename: filename,
          contentType: contentType,
        ),
      );

    return _send(() async {
      final streamed = await _httpClient.send(request).timeout(_timeout);
      return http.Response.fromStream(streamed);
    }, auth: auth);
  }

  Future<dynamic> deleteJson(String path, {bool auth = true}) async {
    final uri = _buildUri(path);
    final headers = await _buildHeaders(auth: auth);
    return _send(
      () => _httpClient.delete(uri, headers: headers).timeout(_timeout),
      auth: auth,
    );
  }

  /// POST whose successful body is returned as a byte stream (TTS audio).
  Future<Stream<List<int>>> postStream(
    String path,
    Map<String, dynamic> body,
  ) async {
    final headers = await _buildHeaders(auth: true, jsonContentType: true);
    headers['Accept'] = 'audio/mpeg';
    final request = http.Request('POST', _buildUri(path))
      ..headers.addAll(headers)
      ..body = jsonEncode(body);
    try {
      final response = await _httpClient.send(request).timeout(_timeout);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response.stream;
      }
      final text = await response.stream.bytesToString();
      if (response.statusCode == 401) {
        onUnauthorized?.call();
      }
      throw ApiException(
        statusCode: response.statusCode,
        message: _extractErrorMessage(text) ??
            'Audio request failed (${response.statusCode}).',
      );
    } on TimeoutException {
      throw const ApiException(message: 'Audio request timed out.');
    } on SocketException {
      throw const ApiException(
        message: 'Could not reach the server. Check your connection.',
      );
    } on http.ClientException {
      throw const ApiException(
        message: 'Network request failed. Check your connection.',
      );
    }
  }

  Future<dynamic> _send(
    Future<http.Response> Function() execute, {
    required bool auth,
  }) async {
    http.Response response;
    try {
      response = await execute();
    } on TimeoutException {
      throw const ApiException(
        message: 'Request timed out. Check your connection and try again.',
      );
    } on SocketException {
      throw const ApiException(
        message: 'Could not reach the server. Check your connection.',
      );
    } on http.ClientException {
      throw const ApiException(
        message: 'Network request failed. Check your connection.',
      );
    }

    if (response.statusCode == 401 && auth) {
      onUnauthorized?.call();
      throw ApiException(
        statusCode: 401,
        message: _extractErrorMessage(response.body) ?? 'Session expired.',
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        statusCode: response.statusCode,
        message: _extractErrorMessage(response.body) ??
            'Request failed (${response.statusCode}).',
      );
    }

    if (response.body.trim().isEmpty) {
      return null;
    }

    try {
      return jsonDecode(response.body);
    } on FormatException {
      throw const ApiException(message: 'Invalid response from server.');
    }
  }

  String? _extractErrorMessage(String body) {
    if (body.trim().isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final detail = decoded['detail'];
        if (detail is String && detail.trim().isNotEmpty) {
          return detail.trim();
        }
        if (detail is List && detail.isNotEmpty) {
          final first = detail.first;
          if (first is Map<String, dynamic> && first['msg'] is String) {
            return (first['msg'] as String).trim();
          }
        }
        final message = decoded['message'] ?? decoded['error'];
        if (message is String && message.trim().isNotEmpty) {
          return message.trim();
        }
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  void dispose() {
    _httpClient.close();
  }
}

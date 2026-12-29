import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http_parser/http_parser.dart';
import 'package:image_picker/image_picker.dart';

import '../core/api_client.dart';
import '../core/app_config.dart';
import '../core/constants.dart';
import '../models/user_model.dart';

class AuthResult {
  const AuthResult({
    required this.accessToken,
    required this.tokenType,
    required this.user,
  });

  final String accessToken;
  final String tokenType;
  final UserModel user;

  factory AuthResult.fromJson(Map<String, dynamic> json) {
    final userRaw = json['user'];
    if (userRaw is! Map<String, dynamic>) {
      throw const ApiException(message: 'Auth response missing user profile.');
    }
    final token = (json['access_token'] ?? '').toString();
    if (token.isEmpty) {
      throw const ApiException(message: 'Auth response missing access token.');
    }
    return AuthResult(
      accessToken: token,
      tokenType: (json['token_type'] ?? 'bearer').toString(),
      user: UserModel.fromJson(userRaw),
    );
  }
}

class EmailCodeResult {
  const EmailCodeResult({
    required this.sent,
    required this.email,
    required this.expiresInMinutes,
  });

  final bool sent;
  final String email;
  final int expiresInMinutes;

  factory EmailCodeResult.fromJson(Map<String, dynamic> json) {
    return EmailCodeResult(
      sent: json['sent'] == true,
      email: (json['email'] ?? '').toString(),
      expiresInMinutes: (json['expires_in_minutes'] is num)
          ? (json['expires_in_minutes'] as num).round()
          : 10,
    );
  }
}

class AuthService {
  AuthService({
    required ApiClient apiClient,
    GoogleSignIn? googleSignIn,
  })  : _apiClient = apiClient,
        _googleSignInOverride = googleSignIn;

  final ApiClient _apiClient;
  final GoogleSignIn? _googleSignInOverride;
  GoogleSignIn? _cachedGoogleSignIn;

  GoogleSignIn _resolveGoogleSignIn() {
    if (_googleSignInOverride != null) {
      return _googleSignInOverride;
    }
    return _cachedGoogleSignIn ??= GoogleSignIn(
      scopes: const ['email', 'profile'],
      serverClientId: AppConfig.googleServerClientId,
    );
  }

  Future<AuthResult?> signInWithGoogle() async {
    if (_googleSignInOverride == null &&
        AppConfig.googleServerClientId.trim().isEmpty) {
      throw const ApiException(
        message: 'GOOGLE_SERVER_CLIENT_ID is not configured.',
      );
    }

    try {
      final account = await _resolveGoogleSignIn().signIn();
      if (account == null) {
        return null;
      }
      final authentication = await account.authentication;
      final idToken = authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const ApiException(
          message: 'Google Sign-In did not return an ID token.',
        );
      }

      final response = await _apiClient.postJson(
        '/api/auth/google',
        {'id_token': idToken},
        auth: false,
      );
      if (response is! Map<String, dynamic>) {
        throw const ApiException(message: 'Unexpected auth response format.');
      }
      return AuthResult.fromJson(response);
    } on PlatformException catch (error) {
      throw ApiException(
        message: error.message ?? 'Google Sign-In failed.',
      );
    }
  }

  Future<EmailCodeResult> sendEmailCode(String email) async {
    final response = await _apiClient.postJson(
      '/api/auth/email/send-code',
      {'email': email.trim()},
      auth: false,
    );
    if (response is! Map<String, dynamic>) {
      throw const ApiException(message: 'Unexpected send-code response.');
    }
    return EmailCodeResult.fromJson(response);
  }

  Future<AuthResult> verifyEmailCode({
    required String email,
    required String code,
  }) async {
    final response = await _apiClient.postJson(
      '/api/auth/email/verify-code',
      {
        'email': email.trim(),
        'code': code.trim(),
      },
      auth: false,
    );
    if (response is! Map<String, dynamic>) {
      throw const ApiException(message: 'Unexpected verify-code response.');
    }
    return AuthResult.fromJson(response);
  }

  Future<UserModel> fetchCurrentUser() async {
    final response = await _apiClient.getJson('/api/auth/me', auth: true);
    if (response is! Map<String, dynamic>) {
      throw const ApiException(message: 'Unexpected profile response.');
    }
    final payload = response['user'] is Map<String, dynamic>
        ? response['user'] as Map<String, dynamic>
        : response;
    return UserModel.fromJson(payload);
  }

  Future<void> deleteAccount() async {
    await _apiClient.deleteJson('/api/auth/account');
  }

  Future<String> uploadAvatar(XFile file) async {
    final filename = file.name.trim().isNotEmpty ? file.name.trim() : file.path;
    final extension = _extractExtension(filename);
    if (!AppConstants.allowedAvatarExtensions.contains(extension)) {
      throw const ApiException(
        message: 'Choose a JPG, JPEG, PNG, or WEBP image.',
      );
    }

    final sizeBytes = await file.length();
    if (sizeBytes <= 0) {
      throw const ApiException(message: 'Selected image file is empty.');
    }
    if (sizeBytes > AppConstants.maxAvatarBytes) {
      throw const ApiException(message: 'Avatar must be 5 MB or smaller.');
    }

    final bytes = await file.readAsBytes();
    final response = await _apiClient.uploadMultipartFile(
      path: '/api/auth/avatar',
      fieldName: 'file',
      bytes: bytes,
      filename: 'avatar.$extension',
      contentType: _mediaTypeForExtension(extension),
      auth: true,
    );

    if (response is! Map<String, dynamic>) {
      throw const ApiException(message: 'Unexpected avatar upload response.');
    }
    final avatarUrl = (response['avatar_url'] ?? '').toString().trim();
    if (avatarUrl.isEmpty) {
      throw const ApiException(message: 'Avatar upload returned no URL.');
    }
    return avatarUrl;
  }

  Future<void> signOutGoogle() async {
    try {
      await _cachedGoogleSignIn?.signOut();
      await _googleSignInOverride?.signOut();
    } on PlatformException {
      return;
    }
  }

  String _extractExtension(String nameOrPath) {
    final dotIndex = nameOrPath.lastIndexOf('.');
    if (dotIndex < 0 || dotIndex == nameOrPath.length - 1) {
      return '';
    }
    return nameOrPath.substring(dotIndex + 1).toLowerCase();
  }

  MediaType _mediaTypeForExtension(String extension) {
    return switch (extension) {
      'png' => MediaType('image', 'png'),
      'webp' => MediaType('image', 'webp'),
      _ => MediaType('image', 'jpeg'),
    };
  }
}

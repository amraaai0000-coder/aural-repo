import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract class AuthTokenStore {
  Future<String?> getToken();
  Future<void> saveToken(String token);
  Future<void> clearToken();
}

class InMemoryAuthTokenStore implements AuthTokenStore {
  InMemoryAuthTokenStore([this._token]);

  String? _token;

  @override
  Future<String?> getToken() async => _token;

  @override
  Future<void> saveToken(String token) async {
    _token = token;
  }

  @override
  Future<void> clearToken() async {
    _token = null;
  }
}

class SecureStorage implements AuthTokenStore {
  SecureStorage({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  static const String _accessTokenKey = 'aural_access_token';
  final FlutterSecureStorage _storage;

  Future<String?> readAccessToken() async {
    try {
      return await _storage.read(key: _accessTokenKey);
    } on PlatformException {
      // Android keystore restoration can invalidate old encrypted entries.
      await _storage.deleteAll();
      return null;
    }
  }

  Future<void> writeAccessToken(String token) {
    return _storage.write(key: _accessTokenKey, value: token);
  }

  Future<void> deleteAccessToken() {
    return _storage.delete(key: _accessTokenKey);
  }

  @override
  Future<String?> getToken() => readAccessToken();

  @override
  Future<void> saveToken(String token) => writeAccessToken(token);

  @override
  Future<void> clearToken() => deleteAccessToken();
}

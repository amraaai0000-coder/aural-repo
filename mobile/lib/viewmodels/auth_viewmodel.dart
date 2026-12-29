import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

import '../core/api_client.dart';
import '../core/constants.dart';
import '../core/secure_storage.dart';
import '../models/user_model.dart';
import '../services/auth_service.dart';

class AuthViewModel extends ChangeNotifier {
  AuthViewModel({
    required AuthService authService,
    required SecureStorage secureStorage,
    VoidCallback? onSignedOut,
  })  : _authService = authService,
        _secureStorage = secureStorage,
        _onSignedOut = onSignedOut;

  static final RegExp _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  final AuthService _authService;
  final SecureStorage _secureStorage;
  final VoidCallback? _onSignedOut;

  UserModel? _user;
  String? _pendingEmail;
  String? _errorMessage;
  bool _isInitializing = true;
  bool _isGoogleLoading = false;
  bool _isSendingCode = false;
  bool _isVerifyingCode = false;
  bool _isUploadingAvatar = false;
  int _resendSecondsRemaining = 0;
  Timer? _resendTimer;
  bool _disposed = false;

  UserModel? get user => _user;
  bool get isAuthenticated => _user != null;
  bool get hasSelectedLanguages => _user?.hasSelectedLanguages ?? false;
  String? get pendingEmail => _pendingEmail;
  String? get errorMessage => _errorMessage;
  bool get isInitializing => _isInitializing;
  bool get isGoogleLoading => _isGoogleLoading;
  bool get isSendingCode => _isSendingCode;
  bool get isVerifyingCode => _isVerifyingCode;
  bool get isUploadingAvatar => _isUploadingAvatar;
  bool get isBusy => _isGoogleLoading || _isSendingCode || _isVerifyingCode;
  int get resendSecondsRemaining => _resendSecondsRemaining;
  bool get canResendCode => _resendSecondsRemaining == 0 && !_isSendingCode;

  void applyUserUpdate(UserModel updatedUser) {
    _user = updatedUser;
    _errorMessage = null;
    _notify();
  }

  Future<void> restoreSession() async {
    _isInitializing = true;
    _notify();

    final token = await _secureStorage.readAccessToken();
    if (token == null || token.isEmpty) {
      _isInitializing = false;
      _notify();
      return;
    }

    try {
      _user = await _authService.fetchCurrentUser();
    } on ApiException catch (error) {
      if (error.statusCode == 401) {
        await _secureStorage.deleteAccessToken();
      }
      _user = null;
    } finally {
      _isInitializing = false;
      _notify();
    }
  }

  Future<void> handleUnauthorized() async {
    await _secureStorage.deleteAccessToken();
    _stopResendTimer();
    _user = null;
    _errorMessage = null;
    _notify();
    _onSignedOut?.call();
  }

  Future<bool> signInWithGoogle() async {
    if (_isGoogleLoading) {
      return false;
    }
    _errorMessage = null;
    _isGoogleLoading = true;
    _notify();

    try {
      final result = await _authService.signInWithGoogle();
      if (result == null) {
        return false;
      }
      await _secureStorage.writeAccessToken(result.accessToken);
      _user = result.user;
      _pendingEmail = null;
      _stopResendTimer();
      return true;
    } on ApiException catch (error) {
      _errorMessage = error.message;
      return false;
    } finally {
      _isGoogleLoading = false;
      _notify();
    }
  }

  Future<bool> sendEmailCode(String rawEmail) async {
    final email = rawEmail.trim();
    if (!_emailPattern.hasMatch(email)) {
      _errorMessage = 'Enter a valid email address.';
      _notify();
      return false;
    }

    _errorMessage = null;
    _isSendingCode = true;
    _notify();

    try {
      final result = await _authService.sendEmailCode(email);
      if (!result.sent) {
        _errorMessage = 'Could not send verification code.';
        return false;
      }
      _pendingEmail = result.email.isNotEmpty ? result.email : email;
      _startResendTimer();
      return true;
    } on ApiException catch (error) {
      _errorMessage = error.message;
      return false;
    } finally {
      _isSendingCode = false;
      _notify();
    }
  }

  Future<bool> resendEmailCode(String email) {
    if (!canResendCode) {
      return Future.value(false);
    }
    return sendEmailCode(email);
  }

  Future<bool> verifyEmailCode({
    required String email,
    required String code,
  }) async {
    final trimmedCode = code.trim();
    if (trimmedCode.length != AppConstants.otpLength) {
      _errorMessage = 'Enter the 6-digit verification code.';
      _notify();
      return false;
    }

    _errorMessage = null;
    _isVerifyingCode = true;
    _notify();

    try {
      final result = await _authService.verifyEmailCode(
        email: email,
        code: trimmedCode,
      );
      await _secureStorage.writeAccessToken(result.accessToken);
      _user = result.user;
      _pendingEmail = null;
      _stopResendTimer();
      return true;
    } on ApiException catch (error) {
      _errorMessage = error.message;
      return false;
    } finally {
      _isVerifyingCode = false;
      _notify();
    }
  }

  Future<String?> uploadAvatar(XFile file) async {
    if (_user == null || _isUploadingAvatar) {
      return null;
    }
    _errorMessage = null;
    _isUploadingAvatar = true;
    _notify();

    try {
      final avatarUrl = await _authService.uploadAvatar(file);
      _user = _user!.copyWith(avatarUrl: avatarUrl);
      return null;
    } on ApiException catch (error) {
      return error.message;
    } finally {
      _isUploadingAvatar = false;
      _notify();
    }
  }

  /// Deletes the account and signs out; returns the error text if it fails.
  Future<String?> deleteAccount() async {
    try {
      await _authService.deleteAccount();
    } on ApiException catch (error) {
      return error.message;
    }
    await logout();
    return null;
  }

  Future<void> logout() async {
    _stopResendTimer();
    await _secureStorage.deleteAccessToken();
    await _authService.signOutGoogle();
    _user = null;
    _pendingEmail = null;
    _errorMessage = null;
    _notify();
    _onSignedOut?.call();
  }

  void clearError() {
    if (_errorMessage == null) {
      return;
    }
    _errorMessage = null;
    _notify();
  }

  void _startResendTimer() {
    _stopResendTimer();
    _resendSecondsRemaining = AppConstants.otpResendSeconds;
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_resendSecondsRemaining <= 1) {
        _resendSecondsRemaining = 0;
        timer.cancel();
      } else {
        _resendSecondsRemaining -= 1;
      }
      _notify();
    });
  }

  void _stopResendTimer() {
    _resendTimer?.cancel();
    _resendTimer = null;
    _resendSecondsRemaining = 0;
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _stopResendTimer();
    super.dispose();
  }
}

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../viewmodels/auth_viewmodel.dart';
import '../../widgets/aural_logo.dart';

class OtpVerifyScreen extends StatefulWidget {
  const OtpVerifyScreen({
    super.key,
    required this.email,
  });

  final String email;

  @override
  State<OtpVerifyScreen> createState() => _OtpVerifyScreenState();
}

class _OtpVerifyScreenState extends State<OtpVerifyScreen> {
  // Zero-width space lets Android soft keyboards fire onChanged on empty backspace.
  static const String _sentinel = '\u200B';

  final List<String> _digits = List.filled(AppConstants.otpLength, '');
  late final List<TextEditingController> _controllers;
  late final List<FocusNode> _focusNodes;
  bool _isUpdating = false;
  int _focusedIndex = 0;

  @override
  void initState() {
    super.initState();
    _controllers = List.generate(
      AppConstants.otpLength,
      (_) => TextEditingController(text: _sentinel),
    );
    _focusNodes = List.generate(AppConstants.otpLength, (index) {
      final node = FocusNode();
      node.addListener(() {
        if (node.hasFocus && mounted) {
          setState(() => _focusedIndex = index);
          _moveCursorToEnd(index);
        }
      });
      return node;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _focusNodes[0].requestFocus();
      }
    });
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    for (final node in _focusNodes) {
      node.dispose();
    }
    super.dispose();
  }

  String get _currentCode => _digits.join();

  void _moveCursorToEnd(int index) {
    final controller = _controllers[index];
    controller.selection = TextSelection.collapsed(
      offset: controller.text.length,
    );
  }

  void _syncBox(int index) {
    final value = _digits[index].isEmpty ? _sentinel : _digits[index];
    final controller = _controllers[index];
    controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  void _handleDigitChanged(int index, String rawValue) {
    if (_isUpdating) {
      return;
    }
    context.read<AuthViewModel>().clearError();
    _isUpdating = true;

    try {
      final digitsOnly = rawValue.replaceAll(RegExp(r'[^0-9]'), '');

      if (digitsOnly.isEmpty) {
        if (_digits[index].isNotEmpty) {
          _digits[index] = '';
          _syncBox(index);
        } else {
          _syncBox(index);
          if (index > 0) {
            _digits[index - 1] = '';
            _syncBox(index - 1);
            _focusNodes[index - 1].requestFocus();
          }
        }
        return;
      }

      if (digitsOnly.length == 1) {
        _digits[index] = digitsOnly;
        _syncBox(index);
        if (index < AppConstants.otpLength - 1) {
          _focusNodes[index + 1].requestFocus();
        } else {
          _focusNodes[index].unfocus();
        }
        return;
      }

      if (digitsOnly.length == 2 && _digits[index].isNotEmpty) {
        final previous = _digits[index];
        final replacement = digitsOnly[0] == previous
            ? digitsOnly[1]
            : (digitsOnly[1] == previous ? digitsOnly[0] : null);
        if (replacement != null) {
          _digits[index] = replacement;
          _syncBox(index);
          if (index < AppConstants.otpLength - 1) {
            _focusNodes[index + 1].requestFocus();
          } else {
            _focusNodes[index].unfocus();
          }
          return;
        }
      }

      final startIndex =
          digitsOnly.length >= AppConstants.otpLength ? 0 : index;
      var cursor = startIndex;
      for (var i = 0; i < digitsOnly.length && cursor < AppConstants.otpLength; i++) {
        _digits[cursor] = digitsOnly[i];
        cursor += 1;
      }
      for (var i = 0; i < AppConstants.otpLength; i++) {
        _syncBox(i);
      }

      final allFilled = _digits.every((digit) => digit.isNotEmpty);
      if (allFilled) {
        _focusNodes[index].unfocus();
      } else {
        final nextFocus = math.min(cursor, AppConstants.otpLength - 1);
        _focusNodes[nextFocus].requestFocus();
      }
    } finally {
      _isUpdating = false;
    }
  }

  void _clearBoxes() {
    _isUpdating = true;
    try {
      for (var i = 0; i < AppConstants.otpLength; i++) {
        _digits[i] = '';
        _syncBox(i);
      }
    } finally {
      _isUpdating = false;
    }
    if (mounted) {
      _focusNodes[0].requestFocus();
    }
  }

  Future<void> _handleVerify() async {
    final auth = context.read<AuthViewModel>();
    final ok = await auth.verifyEmailCode(
      email: widget.email,
      code: _currentCode,
    );
    if (!mounted || !ok) {
      return;
    }
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _handleResend() async {
    final auth = context.read<AuthViewModel>();
    final sent = await auth.resendEmailCode(widget.email);
    if (!mounted || !sent) {
      return;
    }
    _clearBoxes();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final auth = context.watch<AuthViewModel>();
    final secondsRemaining = auth.resendSecondsRemaining;

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          auth.clearError();
        }
      },
      child: Scaffold(
        backgroundColor: palette.background,
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.chevron_left_rounded, size: 30),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const AuralLogo(
                      size: 74,
                      showWordmark: false,
                      showGlow: true,
                    ),
                    const SizedBox(height: 44),
                    Text(
                      'Enter verification code',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      widget.email,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 30),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: List.generate(AppConstants.otpLength, (index) {
                        final isFocused = _focusedIndex == index &&
                            _focusNodes[index].hasFocus;
                        return Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(
                              right: index == AppConstants.otpLength - 1 ? 0 : 8,
                            ),
                            child: AspectRatio(
                              aspectRatio: 0.90,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: palette.surfaceElevated,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isFocused
                                        ? AppColors.cyan
                                        : palette.borderStrong,
                                    width: isFocused ? 1.5 : 1,
                                  ),
                                  boxShadow: isFocused
                                      ? [
                                          BoxShadow(
                                            color: AppColors.cyan
                                                .withValues(alpha: 0.22),
                                            blurRadius: 10,
                                          ),
                                        ]
                                      : null,
                                ),
                                child: Center(
                                  child: TextField(
                                    controller: _controllers[index],
                                    focusNode: _focusNodes[index],
                                    keyboardType: TextInputType.number,
                                    textAlign: TextAlign.center,
                                    autofillHints: index == 0
                                        ? const [AutofillHints.oneTimeCode]
                                        : null,
                                    cursorColor: AppColors.cyan,
                                    style: TextStyle(
                                      color: palette.textPrimary,
                                      fontSize: 22,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    decoration: const InputDecoration(
                                      border: InputBorder.none,
                                      isCollapsed: true,
                                      contentPadding: EdgeInsets.zero,
                                    ),
                                    onTap: () => _moveCursorToEnd(index),
                                    onChanged: (value) =>
                                        _handleDigitChanged(index, value),
                                    onSubmitted: (_) {
                                      if (_currentCode.length ==
                                              AppConstants.otpLength &&
                                          !auth.isVerifyingCode) {
                                        _handleVerify();
                                      }
                                    },
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: 28),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: palette.actionBackground,
                          foregroundColor: palette.actionForeground,
                          disabledBackgroundColor:
                              palette.actionBackground.withValues(alpha: 0.65),
                          elevation: 0,
                          shape: const StadiumBorder(),
                        ),
                        onPressed: auth.isVerifyingCode ? null : _handleVerify,
                        child: auth.isVerifyingCode
                            ? SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: palette.actionForeground,
                                ),
                              )
                            : const Text(
                                'Verify',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    if (secondsRemaining > 0)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.schedule_rounded,
                            size: 16,
                            color: palette.textMuted,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Resend code in ${secondsRemaining}s',
                            style: TextStyle(
                              color: palette.textMuted,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      )
                    else
                      TextButton(
                        onPressed: auth.canResendCode ? _handleResend : null,
                        child: auth.isSendingCode
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: palette.textSecondary,
                                ),
                              )
                            : Text(
                                'Resend code',
                                style: TextStyle(
                                  color: palette.textSecondary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                      ),
                    if (auth.errorMessage != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        auth.errorMessage!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppColors.error,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

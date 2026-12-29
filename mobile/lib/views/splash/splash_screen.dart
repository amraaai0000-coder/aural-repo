import 'dart:async' show unawaited;
import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/user_model.dart';

enum SplashDestination {
  login,
  languageSelection,
  home,
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({
    super.key,
    required this.onLoadUser,
    required this.onComplete,
    this.onThemeModeResolved,
  });

  final Future<UserModel?> Function() onLoadUser;
  final ValueChanged<SplashDestination> onComplete;
  final ValueChanged<ThemeMode>? onThemeModeResolved;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  static const Color _background = Color(0xFF0E0F12);
  static const double _logoWidth = 156.0;
  static const int _settleMs = 150;
  static const int _drawMs = 1650;
  static const int _holdMs = 900;
  static const int _totalMs = _settleMs + _drawMs + _holdMs;

  late final AnimationController _timelineController;
  late final CurvedAnimation _drawProgress;
  late final AnimationController _shimmerController;
  bool _didComplete = false;

  @override
  void initState() {
    super.initState();
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: _background,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
    );
    _timelineController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: _totalMs),
    );
    _drawProgress = CurvedAnimation(
      parent: _timelineController,
      curve: const Interval(
        _settleMs / _totalMs,
        (_settleMs + _drawMs) / _totalMs,
        curve: Curves.easeInOutCubic,
      ),
    );
    _shimmerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();

    unawaited(_runStartupSequence());
  }

  Future<void> _runStartupSequence() async {
    final authFuture = _fetchUserAndApplyTheme();
    final animationFuture = _timelineController.forward();
    final user = await authFuture;
    await animationFuture;
    if (!mounted || _didComplete) return;
    _didComplete = true;
    widget.onComplete(_resolveDestination(user));
  }

  Future<UserModel?> _fetchUserAndApplyTheme() async {
    UserModel? user;
    try {
      user = await widget.onLoadUser();
    } catch (_) {
      return null;
    }
    if (mounted && user != null) {
      final mode = user.themeMode.toLowerCase() == 'light'
          ? ThemeMode.light
          : ThemeMode.dark;
      widget.onThemeModeResolved?.call(mode);
    }
    return user;
  }

  SplashDestination _resolveDestination(UserModel? user) {
    if (user == null) {
      return SplashDestination.login;
    }
    if (user.nativeLang == null || user.targetLang == null) {
      return SplashDestination.languageSelection;
    }
    return SplashDestination.home;
  }

  @override
  void dispose() {
    _drawProgress.dispose();
    _timelineController.dispose();
    _shimmerController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,
      body: Center(
        child: SizedBox(
          width: _logoWidth,
          height: _logoWidth,
          child: AnimatedBuilder(
            animation: Listenable.merge([
              _timelineController,
              _shimmerController,
            ]),
            builder: (context, _) {
              return CustomPaint(
                painter: _AuralSpiralPainter(
                  drawProgress: _drawProgress.value,
                  shimmerValue: _shimmerController.value,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _AuralSpiralPainter extends CustomPainter {
  const _AuralSpiralPainter({
    required this.drawProgress,
    required this.shimmerValue,
  });

  final double drawProgress;
  final double shimmerValue;

  static const Color _cyanBlue = Color(0xFF31ACEB);
  static const Color _silverMist = Color(0xFFA8BFBD);
  static const Color _warmOrange = Color(0xFFF89747);

  static const List<Offset> _spiralPoints = [
    Offset(-2.85, -2.50),
    Offset(2.35, -2.50),
    Offset(2.35, 2.50),
    Offset(-2.15, 2.50),
    Offset(-2.15, -1.45),
    Offset(1.35, -1.45),
    Offset(1.35, 1.45),
    Offset(-1.05, 1.45),
    Offset(-1.05, -0.35),
    Offset(0.25, -0.35),
    Offset(0.25, 0.35),
    Offset(-0.25, 0.35),
  ];

  static const double _spanX = 5.20;
  static const double _spanY = 5.00;
  static const double _centerX = -0.25;
  static const double _centerY = 0.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final progress = drawProgress.clamp(0.0, 1.0);
    if (progress <= 0.0) return;

    final strokeWidth = size.width * 0.056;
    final scaleX = (size.width - strokeWidth) / _spanX;
    final scaleY = (size.height - strokeWidth) / _spanY;
    final unit = scaleX < scaleY ? scaleX : scaleY;
    final cx = size.width / 2;
    final cy = size.height / 2;

    Offset mapPoint(Offset p) => Offset(
          cx + (p.dx - _centerX) * unit,
          cy + (p.dy - _centerY) * unit,
        );

    final path = Path();
    final start = mapPoint(_spiralPoints.first);
    path.moveTo(start.dx, start.dy);
    for (var i = 1; i < _spiralPoints.length; i++) {
      final point = mapPoint(_spiralPoints[i]);
      path.lineTo(point.dx, point.dy);
    }

    final metrics = path.computeMetrics().iterator;
    if (!metrics.moveNext()) return;
    final PathMetric metric = metrics.current;
    final revealLength = metric.length * progress;
    if (revealLength <= 0.0) return;
    final revealedPath = metric.extractPath(0.0, revealLength);

    final gradientRect = Rect.fromCenter(
      center: Offset(cx, cy),
      width: _spanX * unit + strokeWidth,
      height: _spanY * unit + strokeWidth,
    );

    final bloomPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = strokeWidth * 2.1
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, strokeWidth * 1.15)
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          _cyanBlue.withValues(alpha: 0.40),
          _silverMist.withValues(alpha: 0.40),
          _warmOrange.withValues(alpha: 0.40),
        ],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(gradientRect);
    canvas.drawPath(revealedPath, bloomPaint);

    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = strokeWidth
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [_cyanBlue, _silverMist, _warmOrange],
        stops: [0.0, 0.5, 1.0],
      ).createShader(gradientRect);
    canvas.drawPath(revealedPath, strokePaint);

    final shimmerCenter = -2.2 + shimmerValue * 4.4;
    const halfBand = 0.7;
    final shimmerPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = strokeWidth
      ..shader = LinearGradient(
        begin: Alignment(shimmerCenter - halfBand, shimmerCenter - halfBand),
        end: Alignment(shimmerCenter + halfBand, shimmerCenter + halfBand),
        colors: [
          Colors.white.withValues(alpha: 0.0),
          Colors.white.withValues(alpha: 0.45),
          Colors.white.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(gradientRect);
    canvas.drawPath(revealedPath, shimmerPaint);

    if (progress < 1.0) {
      final tangent = metric.getTangentForOffset(revealLength);
      if (tangent != null) {
        final fadeIn = (progress / 0.05).clamp(0.0, 1.0);
        final fadeOut = ((1.0 - progress) / 0.12).clamp(0.0, 1.0);
        final tipAlpha = fadeIn < fadeOut ? fadeIn : fadeOut;
        if (tipAlpha > 0.0) {
          final tipColor = _gradientColorAt(tangent.position, gradientRect);
          final haloPaint = Paint()
            ..color = tipColor.withValues(alpha: 0.70 * tipAlpha)
            ..maskFilter = MaskFilter.blur(
              BlurStyle.normal,
              strokeWidth * 0.9,
            );
          canvas.drawCircle(tangent.position, strokeWidth * 1.1, haloPaint);

          final corePaint = Paint()
            ..color = Colors.white.withValues(alpha: 0.92 * tipAlpha)
            ..maskFilter = MaskFilter.blur(
              BlurStyle.normal,
              strokeWidth * 0.25,
            );
          canvas.drawCircle(tangent.position, strokeWidth * 0.42, corePaint);
        }
      }
    }
  }

  Color _gradientColorAt(Offset point, Rect bounds) {
    final dx = point.dx - bounds.left;
    final dy = point.dy - bounds.top;
    final denom = bounds.width * bounds.width + bounds.height * bounds.height;
    final t = denom == 0.0
        ? 0.0
        : ((dx * bounds.width + dy * bounds.height) / denom).clamp(0.0, 1.0);
    if (t <= 0.5) {
      return Color.lerp(_cyanBlue, _silverMist, t * 2.0)!;
    }
    return Color.lerp(_silverMist, _warmOrange, (t - 0.5) * 2.0)!;
  }

  @override
  bool shouldRepaint(covariant _AuralSpiralPainter oldDelegate) {
    return oldDelegate.drawProgress != drawProgress ||
        oldDelegate.shimmerValue != shimmerValue;
  }
}

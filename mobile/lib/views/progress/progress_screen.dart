import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/progress_model.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../viewmodels/progress_viewmodel.dart';
import '../../viewmodels/settings_viewmodel.dart';
import '../../widgets/app_top_bar.dart';
import '../../widgets/glass_card.dart';

class ProgressScreen extends StatelessWidget {
  const ProgressScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final vm = context.watch<ProgressViewModel>();
    final settings = context.watch<SettingsViewModel>();
    final data = vm.data;
    TextStyle heading() => TextStyle(
          color: p.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        );

    return Column(
      children: [
        const AppTopBar(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: vm.load,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (vm.error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      '${vm.error} Pull down to try again.',
                      style: const TextStyle(color: AppColors.error),
                    ),
                  ),
                GlassCard(
                  accent: true,
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    children: [
                      const Text('🔥', style: TextStyle(fontSize: 52)),
                      const SizedBox(width: 18),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text.rich(
                              TextSpan(
                                text: '${data.streakDays} Day ',
                                children: const [
                                  TextSpan(
                                    text: 'Streak',
                                    style: TextStyle(
                                      color: AppColors.streakOrange,
                                    ),
                                  ),
                                ],
                              ),
                              style: TextStyle(
                                color: p.textPrimary,
                                fontSize: 24,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Keep speaking daily',
                              style: TextStyle(color: p.textSecondary),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _Kpi(
                        icon: Icons.headset_mic_outlined,
                        value: data.totalSessions,
                        label: 'Sessions',
                        color: AppColors.cyan,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _Kpi(
                        icon: Icons.forum_outlined,
                        value: data.totalTurns,
                        label: 'Turns',
                        color: AppColors.orange,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                GlassCard(
                  accent: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('This Week', style: heading()),
                      const SizedBox(height: 14),
                      _WeekChart(vm.week),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                Text('Languages', style: heading()),
                const SizedBox(height: 10),
                if (data.languages.isEmpty)
                  Text(
                    'Finish a session to see your languages here.',
                    style: TextStyle(color: p.textMuted),
                  ),
                for (final language in data.languages)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _LanguageCard(
                      name: settings.languageNameFor(language.code),
                      language: language,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({
    required this.icon,
    required this.value,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final int value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      child: Column(
        children: [
          Icon(icon, color: color),
          const SizedBox(height: 6),
          Text(
            '$value',
            style: TextStyle(
              color: color,
              fontSize: 24,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            label,
            style: TextStyle(color: context.palette.textMuted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _WeekChart extends StatelessWidget {
  const _WeekChart(this.values);

  final List<int> values;

  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final most = values.fold<int>(1, math.max);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        for (var i = 0; i < 7; i++)
          Semantics(
            label: '${_days[i]}: ${values[i]}',
            child: Column(
              children: [
                Container(
                  width: 11,
                  height: 90,
                  alignment: Alignment.bottomCenter,
                  decoration: BoxDecoration(
                    color: p.surfaceElevated,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: FractionallySizedBox(
                    heightFactor: values[i] / most,
                    widthFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [AppColors.cyan, AppColors.orange],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _days[i],
                  style: TextStyle(color: p.textMuted, fontSize: 11),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Points where each level starts, and its place along the bar.
const _steps = [
  ('Beginner', 0, 0.0),
  ('Intermediate', 2000, 0.4),
  ('Advanced', 5000, 0.65),
  ('Fluent', 10000, 1.0),
];

double _fillFor(double points) {
  for (var i = 1; i < _steps.length; i++) {
    final (_, from, start) = _steps[i - 1];
    final (_, to, end) = _steps[i];
    if (points < to) {
      return start + (end - start) * (points - from) / (to - from);
    }
  }
  return 1;
}

class _LanguageCard extends StatelessWidget {
  const _LanguageCard({required this.name, required this.language});

  final String name;
  final LanguageProgress language;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final level = (language.level ?? '').isEmpty ? 'beginner' : language.level!;
    final title = '${level[0].toUpperCase()}${level.substring(1)}';
    final points = language.points;
    final shown = points == points.roundToDouble()
        ? '${points.round()}'
        : points.toStringAsFixed(1);
    final rank = _steps.indexWhere((s) => s.$1 == title);
    final next = _steps.where((s) => s.$2 > points && _steps.indexOf(s) > rank);
    final goal = next.isEmpty
        ? ''
        : ', reach ${next.first.$2} points to become ${next.first.$1}';
    final small = TextStyle(color: p.textPrimary, fontSize: 10, height: 1.2);
    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(name, style: TextStyle(color: p.textPrimary)),
              ),
              Text(
                '$title · ${language.turns} turns',
                style: const TextStyle(color: AppColors.orange, fontSize: 13),
              ),
              if (language.trend != null)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Icon(
                    language.trend == 'up'
                        ? Icons.arrow_upward
                        : Icons.arrow_downward,
                    size: 14,
                    color: language.trend == 'up'
                        ? AppColors.cyan
                        : AppColors.error,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 12,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(
                  height: 5,
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: p.surfaceElevated,
                    borderRadius: BorderRadius.circular(3),
                  ),
                  // A beginner's bar stays empty; only the spark moves.
                  child: rank <= 0
                      ? null
                      : FractionallySizedBox(
                          widthFactor: _fillFor(points),
                          heightFactor: 1,
                          child: const _PulsingBar(),
                        ),
                ),
                const SizedBox(width: 12, height: 7, child: _PulsingBar()),
                for (final (_, _, at) in _steps)
                  Align(
                    alignment: Alignment(at * 2 - 1, 0),
                    child: Container(width: 1.5, height: 12, color: p.textPrimary),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 3),
          SizedBox(
            height: 26,
            child: Stack(
              children: [
                for (final (label, from, at) in _steps)
                  Align(
                    alignment: Alignment(at * 2 - 1, -1),
                    child: Text(
                      from == 0 ? label : '$label\n$from+',
                      textAlign: TextAlign.center,
                      textScaler: TextScaler.noScaling,
                      style: small,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '($shown) Current points: $shown$goal',
            style: TextStyle(color: p.textSecondary, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _PulsingBar extends StatefulWidget {
  const _PulsingBar();

  @override
  State<_PulsingBar> createState() => _PulsingBarState();
}

class _PulsingBarState extends State<_PulsingBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
    lowerBound: 0.55,
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _pulse,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: AppColors.accentGradient,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
    );
  }
}

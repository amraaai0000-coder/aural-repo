import 'session_model.dart';

class LanguageProgress {
  const LanguageProgress({
    required this.code,
    required this.turns,
    this.level,
    this.mastery,
    this.trend,
    this.points = 0,
  });

  final double points;

  final String code;
  final int turns;

  final String? level;

  /// 0..100, null until there are enough attempts.
  final int? mastery;

  /// 'up', 'down' or null.
  final String? trend;
}

class ProgressData {
  const ProgressData({
    this.totalTurns = 0,
    this.totalSessions = 0,
    this.streakDays = 0,
    this.languages = const [],
  });

  final int totalTurns;
  final int totalSessions;
  final int streakDays;
  final List<LanguageProgress> languages;

  static int _int(Object? v) =>
      v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;

  factory ProgressData.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic> map(Object? v) =>
        v is Map<String, dynamic> ? v : const {};
    // practice_turns: turns per target language (practice and roleplay).
    // per_language: number of sessions per target language.
    final turns = map(json['practice_turns']);
    final codes = <String>{
      ...turns.keys,
      ...map(json['per_language']).keys,
      ...map(json['languages']).keys,
    };
    final languages = [
      for (final code in codes)
        LanguageProgress(
          code: code,
          points: (map(map(json['languages'])[code])['points'] as num?)?.toDouble() ?? 0,
          turns: _int(turns[code]),
          level: map(map(json['languages'])[code])['level'] as String?,
          mastery: (map(map(json['languages'])[code])['mastery'] as num?)?.toInt(),
          trend: map(map(json['languages'])[code])['trend'] as String?,
        ),
    ]..sort((a, b) => b.turns.compareTo(a.turns));

    return ProgressData(
      totalTurns: _int(json['total_turns']),
      totalSessions: _int(json['total_sessions']),
      streakDays: _int(json['streak_days']),
      languages: languages,
    );
  }
}

/// Activity for the current Monday..Sunday week, from session timestamps.
List<int> weeklyActivity(List<SessionSummary> sessions, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final monday = DateTime.utc(today.year, today.month, today.day)
      .subtract(Duration(days: today.weekday - 1));
  final days = List<int>.filled(7, 0);
  for (final session in sessions) {
    final t = session.updatedAt;
    if (t == null) continue;
    final index = DateTime.utc(t.year, t.month, t.day).difference(monday).inDays;
    if (index >= 0 && index < 7) days[index] += session.turnCount ?? 1;
  }
  return days;
}

import 'turn_models.dart';

/// Server timestamps without an offset are treated as UTC.
DateTime? parseServerTime(Object? value) {
  if (value is! String || value.trim().isEmpty) return null;
  var text = value.trim();
  if (!RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(text)) text = '${text}Z';
  return DateTime.tryParse(text)?.toLocal();
}

String formatSessionTime(DateTime? time, {DateTime? now}) {
  if (time == null) return '';
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final today = now ?? DateTime.now();
  final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
  final clock =
      '$hour:${time.minute.toString().padLeft(2, '0')} ${time.hour < 12 ? 'AM' : 'PM'}';
  final days = DateTime.utc(today.year, today.month, today.day)
      .difference(DateTime.utc(time.year, time.month, time.day))
      .inDays;
  if (days == 0) return 'Today, $clock';
  if (days == 1) return 'Yesterday, $clock';
  final year = time.year == today.year ? '' : ' ${time.year}';
  return '${months[time.month - 1]} ${time.day}$year, $clock';
}

String _text(Object? value) => value == null ? '' : value.toString().trim();

class SessionSummary {
  const SessionSummary({
    required this.id,
    required this.title,
    required this.mode,
    required this.nativeLang,
    required this.targetLang,
    this.updatedAt,
    this.turnCount,
    this.roleId,
    this.voiceId,
    this.verdict,
  });

  final String id;
  final String title;
  final String mode;
  final String nativeLang;
  final String targetLang;
  final DateTime? updatedAt;
  final int? turnCount;
  final String? roleId;
  final String? voiceId;
  final String? verdict;

  bool get isRoleplay => mode.toLowerCase() == 'roleplay';

  SessionSummary copyWith({String? title}) => SessionSummary(
        id: id,
        title: title ?? this.title,
        mode: mode,
        nativeLang: nativeLang,
        targetLang: targetLang,
        updatedAt: updatedAt,
        turnCount: turnCount,
        roleId: roleId,
        voiceId: voiceId,
        verdict: verdict,
      );

  factory SessionSummary.fromJson(Map<String, dynamic> json) {
    String? optional(Object? v) => _text(v).isEmpty ? null : _text(v);
    // Each turn is stored as one user and one assistant message.
    final messageCount = json['message_count'];
    final mode = _text(json['mode']).isEmpty ? 'practice' : _text(json['mode']);
    final title = _text(json['title']);
    return SessionSummary(
      id: _text(json['id'] ?? json['session_id']),
      title: title.isNotEmpty
          ? title
          : (mode == 'roleplay' ? 'Roleplay session' : 'Learn session'),
      mode: mode,
      nativeLang: _text(json['native_lang']),
      targetLang: _text(json['target_lang']),
      updatedAt: parseServerTime(json['updated_at'] ?? json['created_at']),
      turnCount:
          messageCount is num ? (messageCount.toInt() + 1) ~/ 2 : null,
      roleId: optional(json['role_id']),
      voiceId: optional(json['voice_id']),
      verdict: optional(json['verdict'] ?? json['last_verdict']),
    );
  }
}

class SessionDetail {
  const SessionDetail({
    required this.summary,
    required this.messages,
    this.lastTargetPhrase,
    this.sessionLang,
  });

  /// Roleplay language: null for older sessions, empty while not yet chosen.
  final String? sessionLang;

  final SessionSummary summary;
  final List<ChatMessage> messages;
  final String? lastTargetPhrase;

  factory SessionDetail.fromJson(
    Map<String, dynamic> json, {
    SessionSummary? fallback,
  }) {
    final rawMessages = json['messages'];
    final messages = <ChatMessage>[];
    String? phrase;
    if (rawMessages is List) {
      for (final message in rawMessages) {
        if (message is! Map<String, dynamic>) continue;
        final fromUser = message['sender'] == 'user';
        // User turns have narration_text only, roleplay replies target_text
        // only, and practice replies have both.
        final narration = _text(message['narration_text']);
        final target = _text(message['target_text']);
        // Practice order: sentence, then explanation; a question has only
        // the answer.
        final text = stripSoundTags(
          target.isEmpty || message['verdict'] == 'question'
              ? narration
              : (narration.isEmpty ? target : '$target\n$narration'),
        );
        if (text.isNotEmpty) {
          final id = message['id'];
          messages.add(ChatMessage(
            fromUser: fromUser,
            text: text,
            options: fromUser ? const [] : optionsFrom(message['options']),
            id: !fromUser && id is num ? id.toInt() : null,
          ));
        }
        // The latest reply holds the phrase the learner should say next.
        if (!fromUser) phrase = _text(message['target_en']);
      }
    }

    final parsed = SessionSummary.fromJson(json);
    return SessionDetail(
      summary: parsed.id.isEmpty && fallback != null ? fallback : parsed,
      messages: messages,
      lastTargetPhrase: phrase,
      sessionLang: json['session_lang']?.toString(),
    );
  }
}

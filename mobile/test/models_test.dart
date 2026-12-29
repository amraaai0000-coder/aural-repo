import 'package:aural/core/constants.dart';
import 'package:aural/models/progress_model.dart';
import 'package:aural/models/role_model.dart';
import 'package:aural/models/session_model.dart';
import 'package:aural/models/turn_models.dart';
import 'package:aural/repositories/catalog_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  RoleModel role(String id) =>
      AppConstants.fallbackRoles.firstWhere((r) => r.id == id);

  test('role voice labels', () {
    expect(roleVoiceLabel(role('job_interview')), 'sanchita +2 voices');
    expect(roleVoiceLabel(role('doctor_chemist')), 'ritu +1 voice');
    final parsed = RoleModel.fromJson({
      'id': 'x',
      'title': 'X',
      'default_voice': 'ritu_hi_medical',
      'voices': ['ritu_hi_medical', 'priya_hi_recovery'],
    });
    expect(roleVoiceLabel(parsed), 'ritu +1 voice');
  });

  test('turn requests carry voice_id', () {
    final practice = const PracticeTurnRequest(
      userText: 'hi',
      expectedPhrase: '',
      nativeLang: 'hi-IN',
      targetLang: 'en-IN',
      voiceId: 'shubh_hi_ads',
    ).toJson();
    expect(practice['voice_id'], 'shubh_hi_ads');
    expect(
      practice.keys,
      containsAll([
        'user_text',
        'expected_phrase',
        'native_lang',
        'target_lang',
        'session_id',
      ]),
    );

    final roleplay = const RoleplayTurnRequest(
      roleId: 'job_interview',
      userText: 'hi',
      nativeLang: 'hi-IN',
      targetLang: 'en-IN',
      voiceId: 'aditya_hi_sales',
      sessionId: 's1',
    ).toJson();
    expect(roleplay['voice_id'], 'aditya_hi_sales');
    expect(roleplay['role_id'], 'job_interview');
    expect(roleplay['session_id'], 's1');
  });

  test('PracticeTurnResponse parses audio cues', () {
    final response = PracticeTurnResponse.fromJson(
      {
        'session_id': 's1',
        'verdict': 'close',
        'confidence': 0.7,
        'narration': 'Try this:',
        'target_phrase_en': 'Where is the metro?',
        'target_text': 'Where is the metro?',
        'audio_cues': [
          {'chunk': 0, 'text': 'Try this:', 'lang': 'hi-IN', 'pace': 1},
        ],
      },
      fallbackVoiceId: 'shubh_hi_ads',
    );
    expect(response.sessionId, 's1');
    expect(response.confidence, 0.7);
    expect(response.displayText, 'Try this:\nWhere is the metro?');
    expect(response.audioCues.single.voiceId, 'shubh_hi_ads');
    expect(response.audioCues.single.pace, 1.0);
  });

  test('history list matches the backend shape', () {
    final summary = SessionSummary.fromJson({
      'id': 's2',
      'mode': 'roleplay',
      'role_id': 'job_interview',
      'voice_id': 'sanchita_hi_interview',
      'native_lang': 'hi-IN',
      'target_lang': 'en-IN',
      'title': 'Job Interview',
      'created_at': '2026-12-27T07:45:00+00:00',
      'updated_at': '2026-12-27T07:45:00+00:00',
      'message_count': 24,
    });
    expect(summary.id, 's2');
    expect(summary.turnCount, 12);
    expect(summary.isRoleplay, isTrue);
    expect(summary.updatedAt, isNotNull);
  });

  test('history detail matches the backend shape', () {
    final detail = SessionDetail.fromJson({
      'id': 's1',
      'title': 'Practice',
      'mode': 'practice',
      'messages': [
        {'id': 1, 'sender': 'user', 'narration_text': 'a'},
        {
          'id': 2,
          'sender': 'assistant',
          'narration_text': 'Say this:',
          'target_text': 'Hello',
          'target_en': 'Hello',
        },
        {'id': 3, 'sender': 'assistant', 'target_text': '[laughs] Hi'},
      ],
    });
    expect(detail.summary.id, 's1');
    expect(detail.messages.map((m) => m.text), ['a', 'Hello\nSay this:', 'Hi']);
    expect(detail.messages.map((m) => m.fromUser), [true, false, false]);
    expect(detail.lastTargetPhrase, '');
  });

  test('session time labels', () {
    final now = DateTime(2026, 12, 27, 18);
    expect(
      formatSessionTime(DateTime(2026, 12, 27, 13, 15), now: now),
      'Today, 1:15 PM',
    );
    expect(
      formatSessionTime(DateTime(2026, 12, 26, 18, 30), now: now),
      'Yesterday, 6:30 PM',
    );
    expect(
      formatSessionTime(DateTime(2026, 12, 24, 11, 5), now: now),
      'Dec 24, 11:05 AM',
    );
  });

  test('progress matches the backend shape', () {
    final data = ProgressData.fromJson({
      'user_id': '1',
      'total_turns': 5,
      'total_sessions': 3,
      'per_language': {'en-IN': 2, 'ta-IN': 1},
      'practice_turns': {'en-IN': 5},
      'streak_days': 3,
    });
    expect(data.totalSessions, 3);
    expect(data.streakDays, 3);
    expect(data.languages.map((l) => l.code), ['en-IN', 'ta-IN']);
    expect(data.languages.map((l) => l.turns), [5, 0]);
  });
}

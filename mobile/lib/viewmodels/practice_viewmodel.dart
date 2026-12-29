import 'dart:math';

import '../core/app_config.dart';
import '../models/session_model.dart';
import '../models/turn_models.dart';
import '../services/practice_service.dart';
import 'voice_session_viewmodel.dart';

class PracticeViewModel extends VoiceSessionViewModel {
  PracticeViewModel({
    required PracticeService service,
    required super.capture,
    required super.stt,
    required super.tts,
    required super.nativeLang,
    required super.targetLang,
    super.endingDuration,
    super.liveStt,
  })  : _service = service,
        super(voiceId: AppConfig.defaultPracticeVoiceId);

  final PracticeService _service;
  String _expectedPhrase = '';

  @override
  String get ttsPath => PracticeService.ttsPath;

  @override
  bool get repliesToSilence => true;

  @override
  Future<TurnResult> sendTurn(String userText) async {
    final response = await _service.turn(
      PracticeTurnRequest(
        turnId: '${DateTime.now().microsecondsSinceEpoch}-'
            '${Random().nextInt(1 << 32)}',
        userText: userText,
        expectedPhrase: _expectedPhrase,
        nativeLang: nativeLang,
        targetLang: targetLang,
        sessionId: sessionId,
        voiceId: voiceId,
      ),
    );
    _expectedPhrase = response.targetPhraseEn;
    return TurnResult(
      sessionId: response.sessionId,
      messageId: response.messageId,
      replyText: response.displayText,
      audioCues: response.audioCues,
    );
  }

  Future<void> resume(SessionDetail detail) async {
    await restore(detail.summary.id, detail.messages);
    _expectedPhrase = detail.lastTargetPhrase ?? '';
    final saved = detail.summary.voiceId;
    if (saved != null) setVoice(saved);
  }

  @override
  void onSessionCleared() => _expectedPhrase = '';
}

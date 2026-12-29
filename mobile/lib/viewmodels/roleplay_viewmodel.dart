import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/constants.dart';
import '../core/api_client.dart';
import '../models/role_model.dart';
import '../models/session_model.dart';
import '../models/turn_models.dart';
import '../models/voice_session_state.dart';
import '../repositories/catalog_repository.dart';
import '../services/roleplay_service.dart';
import 'voice_session_viewmodel.dart';

class RoleListViewModel extends ChangeNotifier {
  RoleListViewModel(this._catalog);

  final CatalogRepository _catalog;
  List<RoleModel> roles = AppConstants.fallbackRoles;
  String? selectedId;
  bool _disposed = false;

  Future<void> load() async {
    final result = await Future.wait([_catalog.roles(), _catalog.voices()]);
    if (_disposed) return;
    roles = result.first as List<RoleModel>;
    notifyListeners();
  }

  void select(String id) {
    selectedId = id;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class RoleplayViewModel extends VoiceSessionViewModel {
  RoleplayViewModel({
    required this.role,
    required RoleplayService service,
    required super.capture,
    required super.stt,
    required super.tts,
    required super.nativeLang,
    required super.targetLang,
    super.endingDuration,
    super.liveStt,
  })  : _service = service,
        super(voiceId: role.defaultVoiceId);

  final RoleModel role;
  final RoleplayService _service;

  @override
  String get ttsPath => RoleplayService.ttsPath;

  /// Chosen by the learner at the start of the session.
  String? sessionLang;

  @override
  String get sttLang => sessionLang ?? 'unknown';

  RoleplayTurnRequest _request(String userText) => RoleplayTurnRequest(
        roleId: role.id,
        userText: userText,
        nativeLang: nativeLang,
        targetLang: targetLang,
        voiceId: voiceId,
        sessionId: sessionId,
      );

  @override
  Future<void> openSession() async {
    if (sessionId != null || messages.isNotEmpty) return;
    final started = epoch;
    thinking = true;
    orbState = OrbState.thinking;
    refresh();
    try {
      final response = await _service.start(_request(''));
      if (started != epoch) {
        // Hung up before the session id arrived.
        final abandoned = response.sessionId;
        if (abandoned != null) unawaited(_endOnServer(abandoned));
        return;
      }
      sessionId = response.sessionId;
      thinking = false;
      messages.add(ChatMessage(
        fromUser: false,
        text: response.replyText,
        id: response.messageId,
        options: response.options,
      ));
      await speakReply(response.messageId, response.audioCues, started);
    } on ApiException catch (e) {
      if (started == epoch) error = e.message;
    } catch (_) {
      if (started == epoch) error = 'Could not start the roleplay.';
    } finally {
      if (started == epoch) thinking = false;
    }
  }

  @override
  Future<void> end() async {
    if (!active || orbState == OrbState.ending) return;
    final id = sessionId;
    // Not awaited: a slow network must not hold the screen.
    if (id != null) unawaited(_endOnServer(id));
    await super.end();
  }

  Future<void> _endOnServer(String id) async {
    try {
      await _service.end(id);
    } catch (e) {
      debugPrint('roleplay end failed: $e');
    }
  }

  Future<void> resume(SessionDetail detail) async {
    final saved = detail.summary.voiceId;
    // A friend never resumes with a voice that is not in their list.
    final friend = role.id == 'male_friend' || role.id == 'female_friend';
    if (saved != null && (!friend || role.voiceIds.contains(saved))) {
      setVoice(saved);
    }
    await restore(detail.summary.id, detail.messages);
    // Older sessions have no choice stored and use the target language.
    final lang = detail.sessionLang ?? targetLang;
    sessionLang = lang.isEmpty ? null : lang;
  }

  @override
  void onSessionCleared() => sessionLang = null;

  @override
  Future<TurnResult> sendTurn(String userText) async {
    final response = await _service.turn(_request(userText));
    sessionLang = response.sessionLang;
    return TurnResult(
      sessionId: response.sessionId,
      messageId: response.messageId,
      replyText: stripSoundTags(response.replyText),
      audioCues: response.audioCues,
      options: response.options,
      feedback: response.feedback,
      feedbackId: response.feedbackMessageId,
    );
  }
}

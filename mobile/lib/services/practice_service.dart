import '../core/api_client.dart';
import '../models/turn_models.dart';

class PracticeService {
  PracticeService(this._api);

  static const String turnPath = '/api/practice/turn';
  static const String ttsPath = '/api/practice/tts';

  final ApiClient _api;

  Future<PracticeTurnResponse> turn(PracticeTurnRequest request) async {
    final response = await _api.postJson(turnPath, request.toJson());
    if (response is! Map<String, dynamic>) {
      throw const ApiException(message: 'Unexpected practice response.');
    }
    return PracticeTurnResponse.fromJson(
      response,
      fallbackVoiceId: request.voiceId,
      fallbackLang: request.targetLang,
    );
  }
}

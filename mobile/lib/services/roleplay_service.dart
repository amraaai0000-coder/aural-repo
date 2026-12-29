import '../core/api_client.dart';
import '../models/role_model.dart';
import '../models/turn_models.dart';

// Older services import ServiceException from this file.
export '../core/service_exception.dart';

class RoleplayService {
  RoleplayService(this._api);

  static const String rolesPath = '/api/roleplay/roles';
  static const String turnPath = '/api/roleplay/turn';
  static const String ttsPath = '/api/roleplay/tts';
  static const String startPath = '/api/roleplay/start';
  static const String endPath = '/api/roleplay/end';

  final ApiClient _api;

  Future<List<RoleModel>> fetchRoles() async {
    final response = await _api.getJson(rolesPath);
    final list = response is Map<String, dynamic> ? response['roles'] : response;
    if (list is! List) {
      throw const ApiException(message: 'Unexpected roles response.');
    }
    return [
      for (final item in list)
        if (item is Map<String, dynamic>) RoleModel.fromJson(item),
    ];
  }

  Future<void> end(String sessionId) async {
    await _api.postJson(endPath, {'session_id': sessionId});
  }

  /// Opens a session with the "which language" question.
  Future<RoleplayTurnResponse> start(RoleplayTurnRequest request) async {
    final body = request.toJson()
      ..remove('user_text')
      ..remove('session_id');
    final response = await _api.postJson(startPath, body);
    if (response is! Map<String, dynamic>) {
      throw const ApiException(message: 'Unexpected roleplay response.');
    }
    return RoleplayTurnResponse.fromJson(
      response,
      fallbackVoiceId: request.voiceId,
      fallbackLang: request.nativeLang,
    );
  }

  Future<RoleplayTurnResponse> turn(RoleplayTurnRequest request) async {
    // A hard Teacher question or a Tavily search can take longer than 25 s.
    final response = await _api.postJson(
      turnPath,
      request.toJson(),
      timeout: const Duration(seconds: 70),
    );
    if (response is! Map<String, dynamic>) {
      throw const ApiException(message: 'Unexpected roleplay response.');
    }
    return RoleplayTurnResponse.fromJson(
      response,
      fallbackVoiceId: request.voiceId,
      fallbackLang: request.targetLang,
    );
  }
}

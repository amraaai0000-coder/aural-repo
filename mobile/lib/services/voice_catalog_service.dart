import '../core/api_client.dart';
import '../models/voice_model.dart';

class VoiceCatalogService {
  VoiceCatalogService(this._api);

  final ApiClient _api;

  /// Address of the stored preview clip for a voice.
  Future<String> previewUrl(String voiceId) async {
    final response = await _api.getJson('/api/voices/$voiceId/preview');
    final url = response is Map<String, dynamic> ? response['url'] : null;
    if (url is! String || url.isEmpty) {
      throw const ApiException(message: 'Preview not available.');
    }
    return url;
  }

  /// [mode] is 'practice' or 'roleplay', in rank order; null is every voice.
  Future<List<VoiceModel>> fetchVoices({String? mode}) async {
    final response = await _api.getJson(
      '/api/voices',
      queryParameters: mode == null ? null : {'mode': mode},
    );
    final list =
        response is Map<String, dynamic> ? response['voices'] : response;
    if (list is! List) {
      throw const ApiException(message: 'Unexpected voices response.');
    }
    return [
      for (final item in list)
        if (item is Map<String, dynamic>) VoiceModel.fromJson(item),
    ];
  }
}

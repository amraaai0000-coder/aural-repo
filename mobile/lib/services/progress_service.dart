import '../core/api_client.dart';
import '../models/progress_model.dart';

class ProgressService {
  ProgressService(this._api);

  final ApiClient _api;

  Future<ProgressData> fetch({String? targetLang}) async {
    final response = await _api.getJson(
      '/api/progress',
      queryParameters: {if (targetLang != null) 'target_lang': targetLang},
    );
    if (response is! Map<String, dynamic>) {
      throw const ApiException(message: 'Unexpected progress response.');
    }
    return ProgressData.fromJson(response);
  }
}

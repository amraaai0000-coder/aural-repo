import '../core/api_client.dart';
import '../models/session_model.dart';

class HistoryService {
  HistoryService(this._api);

  static const String path = '/api/history/sessions';

  final ApiClient _api;

  Future<List<SessionSummary>> fetchSessions({String? mode}) async {
    final response = await _api.getJson(
      path,
      queryParameters: {if (mode != null) 'mode': mode, 'limit': '50'},
    );
    final list = response is Map<String, dynamic>
        ? response['sessions'] ?? response['items']
        : response;
    if (list is! List) {
      throw const ApiException(message: 'Unexpected history response.');
    }
    return [
      for (final item in list)
        if (item is Map<String, dynamic>) SessionSummary.fromJson(item),
    ];
  }

  Future<SessionDetail> fetchSession(SessionSummary summary) async {
    final response =
        await _api.getJson('$path/${Uri.encodeComponent(summary.id)}');
    if (response is! Map<String, dynamic>) {
      throw const ApiException(message: 'Unexpected session response.');
    }
    return SessionDetail.fromJson(response, fallback: summary);
  }

  /// Returns the title as saved by the server.
  Future<String> renameSession(String id, String title) async {
    final response = await _api.patchJson(
      '$path/${Uri.encodeComponent(id)}',
      {'title': title},
    );
    final saved = response is Map<String, dynamic> ? response['title'] : null;
    if (saved is! String) {
      throw const ApiException(message: 'Unexpected rename response.');
    }
    return saved;
  }

  Future<void> deleteSession(String id) =>
      _api.deleteJson('$path/${Uri.encodeComponent(id)}');
}

import 'dart:typed_data';

import 'package:http_parser/http_parser.dart';

import '../core/api_client.dart';

abstract class SttService {
  Future<String> transcribe(Uint8List wav, {required String languageCode});
}

class RestSttService implements SttService {
  RestSttService(this._api);

  static const String path = '/api/practice/stt';

  final ApiClient _api;

  @override
  Future<String> transcribe(
    Uint8List wav, {
    required String languageCode,
  }) async {
    final response = await _api.uploadMultipartFile(
      path: path,
      fieldName: 'file',
      bytes: wav,
      filename: 'audio.wav',
      contentType: MediaType('audio', 'wav'),
      fields: {'language_code': languageCode},
    );
    return transcriptFrom(response);
  }

  static String transcriptFrom(Object? response) {
    if (response is! Map<String, dynamic>) return '';
    final direct = response['transcript'];
    if (direct is String && direct.trim().isNotEmpty) return direct.trim();
    final list = response['transcripts'];
    if (list is List && list.isNotEmpty && list.first is Map) {
      return ((list.first as Map)['transcript'] ?? '').toString().trim();
    }
    return '';
  }
}

// WebSocket relay seam: once a FastAPI router exposes relay_streaming_stt()
// (backend/app/services/stt.py), add a WebSocketSttService implements
// SttService here. The view models and UI do not need to change.

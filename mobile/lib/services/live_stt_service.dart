import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Speech to text that receives the audio while the learner is still speaking.
abstract class LiveSttService {
  LiveSttSession open({required void Function(String text) onPartial});
}

/// One utterance.
abstract class LiveSttSession {
  /// PCM16 mono 16 kHz, without a WAV header.
  void add(Uint8List pcm);

  /// Ends the utterance. Null means the socket failed: use the recorded clip.
  Future<String?> finish();

  void cancel();
}

class WebSocketSttService implements LiveSttService {
  WebSocketSttService({
    required this.baseUrl,
    required this.token,
    this.connectTimeout = const Duration(seconds: 4),
    this.finalTimeout = const Duration(seconds: 6),
  });

  static const String path = '/ws/practice-stt';

  final String baseUrl;
  final Future<String?> Function() token;
  final Duration connectTimeout;
  final Duration finalTimeout;

  @override
  LiveSttSession open({required void Function(String text) onPartial}) =>
      _RelaySession(this, onPartial).._connect();
}

class _RelaySession implements LiveSttSession {
  _RelaySession(this._service, this._onPartial);

  final WebSocketSttService _service;
  final void Function(String text) _onPartial;
  final Completer<String?> _result = Completer<String?>();

  /// Frames captured before the socket is open.
  final List<Uint8List> _pending = [];
  WebSocket? _socket;
  bool _ending = false;

  Future<void> _connect() async {
    try {
      final token = await _service.token();
      if (token == null || token.isEmpty || _result.isCompleted) {
        return _complete(null);
      }
      final base = _service.baseUrl.replaceAll(RegExp(r'/+$'), '');
      final uri = Uri.parse('$base${WebSocketSttService.path}')
          .replace(queryParameters: {'token': token, 'language_code': 'auto'});
      final client = HttpClient()..connectionTimeout = _service.connectTimeout;
      final socket = await WebSocket.connect('$uri', customClient: client);
      if (_result.isCompleted) {
        unawaited(socket.close());
        return;
      }
      _socket = socket;
      socket.listen(
        _onMessage,
        onError: (Object _) => _complete(null),
        onDone: () => _complete(null),
      );
      _pending.forEach(socket.add);
      _pending.clear();
      if (_ending) socket.add('end');
    } catch (_) {
      _complete(null);
    }
  }

  void _onMessage(dynamic message) {
    if (message is! String || _result.isCompleted) return;
    try {
      final data = jsonDecode(message);
      if (data is! Map) return;
      final text = (data['text'] ?? '').toString();
      switch (data['event']) {
        case 'partial':
          _onPartial(text);
        case 'final':
          _complete(text);
        case 'error':
          _complete(null);
      }
    } on FormatException {
      _complete(null);
    }
  }

  void _complete(String? text) {
    if (!_result.isCompleted) _result.complete(text);
    _pending.clear();
    final socket = _socket;
    _socket = null;
    if (socket != null) unawaited(socket.close());
  }

  @override
  void add(Uint8List pcm) {
    if (_ending || _result.isCompleted) return;
    final socket = _socket;
    socket == null ? _pending.add(pcm) : socket.add(pcm);
  }

  @override
  Future<String?> finish() {
    _ending = true;
    _socket?.add('end');
    return _result.future.timeout(
      _service.finalTimeout,
      onTimeout: () {
        _complete(null);
        return null;
      },
    );
  }

  @override
  void cancel() => _complete(null);
}

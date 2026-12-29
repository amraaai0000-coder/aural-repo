import 'dart:convert';
import 'dart:typed_data';

import 'package:aural/core/api_client.dart';
import 'package:aural/core/secure_storage.dart';
import 'package:aural/models/turn_models.dart';
import 'package:aural/models/voice_session_state.dart';
import 'package:aural/services/practice_service.dart';
import 'package:aural/services/stt_service.dart';
import 'package:aural/services/tts_player.dart';
import 'package:aural/services/voice_capture.dart';
import 'package:aural/viewmodels/practice_viewmodel.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class FakeCapture implements VoiceCapture {
  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<void> start({
    required void Function(Uint8List wav) onUtterance,
    void Function()? onSpeechStart,
    void Function(double level)? onLevel,
    void Function(Object error)? onError,
  }) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

class FakeStt implements SttService {
  @override
  Future<String> transcribe(
    Uint8List wav, {
    required String languageCode,
  }) async =>
      'hello';
}

class FakeTts implements TtsPlayer {
  final played = <(String, String)>[];

  @override
  Future<void> play(AudioCue cue, {required String endpoint}) async =>
      played.add((endpoint, cue.voiceId));

  @override
  Future<void> playMessage(int messageId, {required String voiceId}) async =>
      played.add(('message:$messageId', voiceId));

  @override
  Future<void> playUrl(String url) async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> resume() async {}

  @override
  int? get loadedMessageId => null;

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('one practice turn, then end session', () async {
    FlutterSecureStorage.setMockInitialValues({'aural_access_token': 't'});
    Map<String, dynamic>? sent;
    final client = MockClient((request) async {
      sent = jsonDecode(request.body) as Map<String, dynamic>;
      return http.Response(
        jsonEncode({
          'session_id': 's1',
          'narration': 'Say: Hello',
          'target_text': 'Hello',
          'audio_cues': [
            {'text': 'Say: Hello', 'lang': 'en-IN', 'voice_id': 'other'},
          ],
        }),
        200,
      );
    });
    final api = ApiClient(
      secureStorage: SecureStorage(),
      httpClient: client,
      baseUrl: 'https://example.com',
    );
    final tts = FakeTts();
    final vm = PracticeViewModel(
      service: PracticeService(api),
      capture: FakeCapture(),
      stt: FakeStt(),
      tts: tts,
      nativeLang: () => 'hi-IN',
      targetLang: () => 'en-IN',
      endingDuration: Duration.zero,
    );

    await vm.start();
    expect(vm.orbState, OrbState.listening);
    await vm.handleUtterance(Uint8List(0));

    expect(sent!['voice_id'], 'shubh_hi_ads');
    expect(vm.sessionId, 's1');
    expect(vm.messages.map((m) => m.text), ['hello', 'Say: Hello']);
    expect(tts.played, [('/api/practice/tts', 'shubh_hi_ads')]);
    expect(vm.orbState, OrbState.listening);

    await vm.end();
    expect(vm.active, isFalse);
    expect(vm.messages, isEmpty);
    expect(vm.orbState, OrbState.idle);
    vm.dispose();
  });
}

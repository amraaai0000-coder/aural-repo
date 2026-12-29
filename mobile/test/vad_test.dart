import 'dart:typed_data';

import 'package:aural/services/voice_activity_detector.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List pcm(int ms, int amplitude) {
  final samples = 16000 * ms ~/ 1000;
  final data = ByteData(samples * 2);
  for (var i = 0; i < samples; i++) {
    data.setInt16(i * 2, i.isEven ? amplitude : -amplitude, Endian.little);
  }
  return data.buffer.asUint8List();
}

void main() {
  test('speech starts, then ends after exactly 500 ms of silence', () {
    final vad = VoiceActivityDetector();
    expect(vad.silenceEndMs, 500);
    expect(vad.addChunk(pcm(500, 0)), isEmpty);

    final started = vad.addChunk(pcm(300, 8000));
    expect(started.single.type, VadEventType.startSpeech);
    expect(started.single.atMs, 530);

    expect(vad.addChunk(pcm(490, 0)), isEmpty);
    final ended = vad.addChunk(pcm(10, 0)).single;
    expect(ended.type, VadEventType.endOfSpeech);
    expect(ended.atMs, 1300);
    // 200 ms pre-roll + 300 ms speech + 500 ms silence at 32 bytes per ms.
    expect(ended.pcm!.length, 1000 * 32);
  });

  test('timing does not depend on chunk size', () {
    final vad = VoiceActivityDetector();
    final all = [...pcm(500, 0), ...pcm(300, 8000), ...pcm(550, 0)];
    final times = <int>[];
    for (var i = 0; i < all.length; i += 333) {
      final end = i + 333 > all.length ? all.length : i + 333;
      final chunk = Uint8List.fromList(all.sublist(i, end));
      times.addAll(vad.addChunk(chunk).map((e) => e.atMs));
    }
    expect(times, [530, 1300]);
  });

  test('WAV wrapper adds a 44 byte header', () {
    final wav = pcm16ToWav(Uint8List(320));
    expect(wav.length, 364);
    expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
  });
}

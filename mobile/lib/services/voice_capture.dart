import 'dart:typed_data';

/// A capture that can also hand out the PCM of an utterance while it is spoken.
abstract class FrameSource {
  set onFrame(void Function(Uint8List pcm)? listener);
}

/// Microphone capture that reports one WAV buffer per spoken utterance.
abstract class VoiceCapture {
  Future<bool> hasPermission();

  Future<void> start({
    required void Function(Uint8List wav) onUtterance,
    void Function()? onSpeechStart,
    void Function(double level)? onLevel,
    void Function(Object error)? onError,
  });

  Future<void> stop();

  Future<void> dispose();
}

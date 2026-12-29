import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:record/record.dart';

import '../core/app_config.dart';
import 'silero_vad.dart';
import 'voice_activity_detector.dart';
import 'voice_capture.dart';

class AudioRecorderService implements VoiceCapture, FrameSource {
  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _subscription;
  late VoiceActivityDetector _vad;
  SileroVad? _model;
  final List<int> _carry = [];

  /// Chunks are processed strictly in order, as model inference is async.
  Future<void> _processing = Future<void>.value();

  @override
  void Function(Uint8List pcm)? onFrame;
  int _generation = 0;
  Future<void> _queue = Future<void>.value();

  AudioRecorder get _device => _recorder ??= AudioRecorder();

  /// Runs device calls one at a time, so a quick mute/unmute cannot overlap.
  Future<void> _serial(Future<void> Function() action) {
    final next = _queue.then((_) => action());
    _queue = next.catchError((Object _) {});
    return next;
  }

  @override
  Future<bool> hasPermission() => _device.hasPermission();

  @override
  Future<void> start({
    required void Function(Uint8List wav) onUtterance,
    void Function()? onSpeechStart,
    void Function(double level)? onLevel,
    void Function(Object error)? onError,
  }) {
    final generation = ++_generation;
    return _serial(() async {
      await _release();
      if (generation != _generation) return;
      try {
        _model = await SileroVad.open();
      } catch (error) {
        // The energy detector keeps the mic usable if the model cannot load.
        debugPrint('silero_vad unavailable: $error');
        _model = null;
      }
      _vad = _model == null
          ? VoiceActivityDetector()
          : VoiceActivityDetector(frameMs: 32, startMs: 96);
      _carry.clear();
      _processing = Future<void>.value();

      // 16 kHz mono PCM, streamed in chunks.
      final stream = await _device.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: AppConfig.audioSampleRateHz,
          numChannels: AppConfig.audioNumChannels,
          echoCancel: true,
          noiseSuppress: true,
        ),
      );
      if (generation != _generation) {
        await _device.stop();
        return;
      }
      final model = _model;
      final detector = _vad;
      final frameBytes = model == null ? 320 : SileroVad.frameBytes;

      Future<void> process(Uint8List chunk) async {
        if (generation != _generation) return;
        _carry.addAll(chunk);
        while (generation == _generation && _carry.length >= frameBytes) {
          final frame = Uint8List.fromList(_carry.sublist(0, frameBytes));
          _carry.removeRange(0, frameBytes);
          final wasSpeaking = detector.inSpeech;
          final List<VadEvent> events;
          if (model == null) {
            events = detector.addChunk(frame);
          } else {
            final probability = await model.score(frame);
            if (generation != _generation) return;
            events = detector.addScoredFrame(frame, probability);
          }
          if (wasSpeaking) onFrame?.call(frame);
          for (final event in events) {
            if (event.type == VadEventType.startSpeech) {
              onSpeechStart?.call();
              onFrame?.call(detector.speechSoFar);
            } else {
              onUtterance(pcm16ToWav(event.pcm!));
            }
          }
          onLevel?.call(detector.level);
        }
      }

      _subscription = stream.listen(
        (chunk) {
          _processing = _processing.then((_) => process(chunk)).catchError(
            (Object error) {
              if (generation == _generation) onError?.call(error);
            },
          );
        },
        onError: (Object error) => onError?.call(error),
      );
    });
  }

  Future<void> _release() async {
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
    await _recorder?.stop();
  }

  @override
  Future<void> stop() {
    _generation++;
    return _serial(_release);
  }

  @override
  Future<void> dispose() {
    _generation++;
    return _serial(() async {
      await _release();
      await _recorder?.dispose();
      _recorder = null;
    });
  }
}

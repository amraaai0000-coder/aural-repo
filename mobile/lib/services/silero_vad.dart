import 'dart:typed_data';

import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

/// Silero VAD (neural, MIT licence): probability that a frame is human speech.
/// One instance holds the state of one audio stream.
class SileroVad {
  SileroVad._(this._session);

  static const String asset = 'assets/models/silero_vad.onnx';

  /// 32 ms at 16 kHz, the only frame size the model accepts at this rate.
  static const int frameSamples = 512;
  static const int frameBytes = frameSamples * 2;
  static const int _context = 64;

  /// The model is loaded once and shared by every recorder.
  static Future<OrtSession>? _shared;

  /// The sample rate tensor never changes, so it is created once.
  static OrtValue? _rate;

  final OrtSession _session;
  final Float32List _input = Float32List(_context + frameSamples);
  Float32List _state = Float32List(2 * 128);

  static Future<SileroVad> open() async {
    final pending = _shared ??= OnnxRuntime().createSessionFromAsset(asset);
    try {
      return SileroVad._(await pending);
    } catch (_) {
      _shared = null;
      rethrow;
    }
  }

  Future<double> score(Uint8List frame) async {
    final data = ByteData.sublistView(frame);
    // The model expects the last 64 samples of the previous frame first.
    _input.setRange(0, _context, _input, frameSamples);
    for (var i = 0; i < frameSamples; i++) {
      _input[_context + i] = data.getInt16(i * 2, Endian.little) / 32768.0;
    }
    final inputs = <String, OrtValue>{
      'input': await OrtValue.fromList(_input, [1, _input.length]),
      'state': await OrtValue.fromList(_state, [2, 1, 128]),
      'sr': _rate ??= await OrtValue.fromList(Int64List.fromList([16000]), [1]),
    };
    Map<String, OrtValue> outputs = const {};
    try {
      outputs = await _session.run(inputs);
      final probability = await outputs['output']!.asFlattenedList();
      final state = await outputs['stateN']!.asFlattenedList();
      _state = Float32List.fromList([
        for (final v in state) (v as num).toDouble(),
      ]);
      return (probability.first as num).toDouble();
    } finally {
      for (final value in [
        inputs['input']!,
        inputs['state']!,
        ...outputs.values,
      ]) {
        await value.dispose();
      }
    }
  }
}

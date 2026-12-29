import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import '../core/app_config.dart';

const int kSilenceEndMs = AppConfig.silenceEndMs;

enum VadEventType { startSpeech, endOfSpeech }

class VadEvent {
  const VadEvent(this.type, this.atMs, [this.pcm]);

  final VadEventType type;
  final int atMs;

  /// PCM16 mono for the whole utterance, set on [VadEventType.endOfSpeech].
  final Uint8List? pcm;
}

/// Speech start/end detector over PCM16 frames. Frames are judged by energy
/// ([addChunk]) or by a neural speech probability ([addScoredFrame]).
class VoiceActivityDetector {
  VoiceActivityDetector({
    this.sampleRate = AppConfig.audioSampleRateHz,
    this.silenceEndMs = kSilenceEndMs,
    this.threshold = 0.015,
    this.startMs = 30,
    this.preRollMs = 200,
    this.maxUtteranceMs = 30000,
    this.frameMs = 10,
    this.speechThreshold = 0.6,
    this.silenceThreshold = 0.35,
  });

  /// Length of one frame: 10 ms for energy, 32 ms for Silero.
  final int frameMs;

  /// Probability needed to start speech, and the lower one that keeps it going.
  final double speechThreshold;
  final double silenceThreshold;

  final int sampleRate;
  final int silenceEndMs;
  final double threshold;
  final int startMs;
  final int preRollMs;
  final int maxUtteranceMs;

  int get _frameBytes => sampleRate * frameMs ~/ 1000 * 2;

  final List<int> _carry = [];
  final Queue<Uint8List> _preRoll = Queue();
  final BytesBuilder _speech = BytesBuilder();
  bool _inSpeech = false;
  int _loudMs = 0;
  int _silentMs = 0;
  int _speechMs = 0;
  int _elapsedMs = 0;
  double _noiseFloor = 0;

  /// Latest frame level, 0..1, for the orb animation.
  double level = 0;

  bool get inSpeech => _inSpeech;

  /// The utterance so far, including the pre-roll.
  Uint8List get speechSoFar => _speech.toBytes();

  /// Takes one whole frame with the model's probability that it is speech.
  List<VadEvent> addScoredFrame(Uint8List frame, double probability) {
    final events = <VadEvent>[];
    _addFrame(frame, events, probability);
    return events;
  }

  List<VadEvent> addChunk(Uint8List chunk) {
    final events = <VadEvent>[];
    _carry.addAll(chunk);
    var offset = 0;
    while (_carry.length - offset >= _frameBytes) {
      final frame =
          Uint8List.fromList(_carry.sublist(offset, offset + _frameBytes));
      offset += _frameBytes;
      _addFrame(frame, events);
    }
    _carry.removeRange(0, offset);
    return events;
  }

  void _addFrame(
    Uint8List frame,
    List<VadEvent> events, [
    double? probability,
  ]) {
    _elapsedMs += frameMs;
    final rms = _rms(frame);
    final loud = probability == null
        ? rms >= math.max(threshold, _noiseFloor * 3)
        : probability >= (_inSpeech ? silenceThreshold : speechThreshold);
    // With the model, only a human voice moves the orb.
    level = probability == null || loud ? (rms * 6).clamp(0.0, 1.0) : 0;

    if (!_inSpeech) {
      if (!loud) _noiseFloor = _noiseFloor * 0.95 + rms * 0.05;
      _preRoll.add(frame);
      while (_preRoll.length * frameMs > preRollMs + startMs) {
        _preRoll.removeFirst();
      }
      _loudMs = loud ? _loudMs + frameMs : 0;
      if (_loudMs >= startMs) {
        _inSpeech = true;
        _silentMs = 0;
        _speechMs = _loudMs;
        _preRoll.forEach(_speech.add);
        _preRoll.clear();
        events.add(VadEvent(VadEventType.startSpeech, _elapsedMs));
      }
      return;
    }

    _speech.add(frame);
    _speechMs += frameMs;
    _silentMs = loud ? 0 : _silentMs + frameMs;
    if (_silentMs >= silenceEndMs || _speechMs >= maxUtteranceMs) {
      events.add(
        VadEvent(VadEventType.endOfSpeech, _elapsedMs, _speech.takeBytes()),
      );
      _inSpeech = false;
      _loudMs = 0;
      _silentMs = 0;
      _speechMs = 0;
    }
  }

  double _rms(Uint8List frame) {
    final data = ByteData.sublistView(frame);
    var sum = 0.0;
    final samples = frame.length ~/ 2;
    for (var i = 0; i < samples; i++) {
      final s = data.getInt16(i * 2, Endian.little) / 32768.0;
      sum += s * s;
    }
    return samples == 0 ? 0 : math.sqrt(sum / samples);
  }

  void reset() {
    _carry.clear();
    _preRoll.clear();
    _speech.clear();
    _inSpeech = false;
    _loudMs = 0;
    _silentMs = 0;
    _speechMs = 0;
    _elapsedMs = 0;
    _noiseFloor = 0;
    level = 0;
  }
}

/// Wraps raw PCM16 in a 44 byte WAV header.
Uint8List pcm16ToWav(
  Uint8List pcm, {
  int sampleRate = AppConfig.audioSampleRateHz,
  int channels = AppConfig.audioNumChannels,
}) {
  final header = ByteData(44);
  void tag(int at, String value) {
    for (var i = 0; i < value.length; i++) {
      header.setUint8(at + i, value.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  header.setUint32(4, 36 + pcm.length, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, channels, Endian.little);
  header.setUint32(24, sampleRate, Endian.little);
  header.setUint32(28, sampleRate * channels * 2, Endian.little);
  header.setUint16(32, channels * 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  header.setUint32(40, pcm.length, Endian.little);

  return (BytesBuilder()
        ..add(header.buffer.asUint8List())
        ..add(pcm))
      .takeBytes();
}

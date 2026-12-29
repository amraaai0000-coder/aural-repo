// ignore_for_file: experimental_member_use
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../core/api_client.dart';
import '../models/turn_models.dart';
import 'tts_player.dart';

/// Plays MP3 while the response is still arriving, and can pause and replay it.
class TtsPlayerService implements TtsPlayer, SpeechProgressSource {
  TtsPlayerService(this._api);

  final ApiClient _api;
  AudioPlayer? _player;
  int _generation = 0;

  _Clip? _clip;
  Future<_Clip>? _loading;
  int? _loadedId;
  bool _sourceSet = false;
  bool _pauseRequested = false;

  /// Completed by pause and stop, so that a play call ends at once instead of
  /// waiting for a download. The download itself carries on.
  Completer<void> _halt = Completer<void>();

  void _release() {
    if (!_halt.isCompleted) _halt.complete();
  }

  void _newHalt() {
    _release();
    _halt = Completer<void>();
  }

  StreamSubscription<Duration>? _positions;
  bool _audible = false;

  @override
  final ValueNotifier<SpeechProgress?> progress = ValueNotifier(null);

  void _onPosition(Duration position) {
    final player = _player;
    final clip = _clip;
    if (!_audible || player == null || clip == null || !player.playing) return;
    if (player.processingState != ProcessingState.ready ||
        position <= Duration.zero) {
      return;
    }
    final length = clip.length;
    progress.value = SpeechProgress(
      position,
      total: clip.done ? length : null,
      buffered: length,
    );
  }

  void _silence() {
    _audible = false;
    progress.value = null;
  }

  @override
  int? get loadedMessageId => _loadedId;

  @override
  Future<void> play(AudioCue cue, {required String endpoint}) =>
      _open(null, () => _api.postStream(endpoint, cue.toTtsJson()));

  @override
  Future<void> playMessage(int messageId, {required String voiceId}) => _open(
        messageId,
        () => _api.postStream('/api/audio/$messageId', {'voice_id': voiceId}),
      );

  Future<void> _open(
    int? id,
    Future<Stream<List<int>>> Function() fetch,
  ) async {
    final generation = ++_generation;
    _pauseRequested = false;
    _newHalt();
    _silence();
    await _player?.stop();
    var loading = _loading;
    if (id == null ||
        id != _loadedId ||
        loading == null ||
        (_clip?.failed ?? false)) {
      // The clip reads the whole response even if playback is paused or
      // stopped, so the server always finishes and saves the audio.
      late final Future<_Clip> request;
      request = fetch().then((source) {
        final clip = _Clip(source);
        if (identical(_loading, request)) _clip = clip;
        return clip;
      });
      // A failed request is made again next time.
      request.then<void>((_) {}, onError: (Object _) {
        if (identical(_loading, request)) _loading = null;
      });
      loading = request;
      if (generation == _generation) {
        _clip = null;
        _loadedId = id;
        _sourceSet = false;
        _loading = request;
      }
    }
    await _start(generation, loading);
  }

  Future<void> _start(int generation, Future<_Clip> loading) async {
    if (generation != _generation) return;
    // Wait for the whole clip: the player then gets a known length, so it
    // never asks for the source again and the reply plays only once.
    final clip = await Future.any<_Clip?>([
      loading.then((clip) async {
        await clip.complete;
        return clip;
      }),
      _halt.future.then((_) => null),
    ]);
    if (clip == null || generation != _generation) return;
    _clip = clip;
    _sourceSet = false;
    await _guard(generation, () async {
      await (_player ??= AudioPlayer())
          .setAudioSource(_StreamingMp3Source(clip));
      if (generation != _generation) return;
      _sourceSet = true;
      await _run(generation);
    });
  }

  @override
  Future<void> playUrl(String url) async {
    final generation = ++_generation;
    _pauseRequested = false;
    _newHalt();
    _clip = null;
    _loading = null;
    _loadedId = null;
    await _player?.stop();
    await _guard(generation, () async {
      await (_player ??= AudioPlayer()).setUrl(url);
      if (generation != _generation) return;
      await _run(generation);
    });
  }

  @override
  Future<void> pause() async {
    _pauseRequested = true;
    _release();
    await _player?.pause();
  }

  @override
  Future<void> resume() async {
    final player = _player;
    final clip = _clip;
    final generation = ++_generation;
    _pauseRequested = false;
    _newHalt();
    // Paused before the download ended: wait for the rest, then play.
    if (player == null || clip == null || !clip.done) {
      final loading = _loading;
      if (loading != null) await _start(generation, loading);
      return;
    }
    await _guard(generation, () async {
      // Start over after the end or a stop; otherwise keep the position.
      if (!_sourceSet ||
          player.processingState == ProcessingState.completed ||
          player.processingState == ProcessingState.idle) {
        await player.setAudioSource(_StreamingMp3Source(clip));
        if (generation != _generation) return;
        _sourceSet = true;
      }
      await _run(generation);
    });
  }

  Future<void> _run(int generation) async {
    final player = _player;
    if (player == null || _pauseRequested) return;
    _positions ??= player.positionStream.listen(_onPosition);
    _audible = true;
    await player.play();
    if (generation == _generation &&
        player.processingState == ProcessingState.completed) {
      await player.pause();
    }
  }

  Future<void> _guard(int generation, Future<void> Function() action) async {
    try {
      await action();
    } on PlayerInterruptedException {
      return;
    } on PlayerException catch (error) {
      if (generation != _generation) return;
      throw ApiException(message: error.message ?? 'Audio playback failed.');
    }
  }

  @override
  Future<void> stop() async {
    _generation++;
    _release();
    _silence();
    await _player?.stop();
  }

  @override
  Future<void> dispose() async {
    _generation++;
    _release();
    _audible = false;
    await _positions?.cancel();
    _positions = null;
    progress.dispose();
    await _player?.dispose();
    _player = null;
  }
}

class _Clip {
  _Clip(Stream<List<int>> source) {
    source.listen(
      (data) {
        buffer.addAll(data);
        updates.add(null);
      },
      // A dropped connection ends the clip where it stopped, so the player's
      // proxy can close the response instead of waiting for ever.
      onError: (Object _) {
        failed = true;
        _finish();
      },
      onDone: _finish,
    );
  }

  final List<int> buffer = [];
  final StreamController<void> updates = StreamController<void>.broadcast();
  bool done = false;
  bool failed = false;

  /// Completes when the whole response has arrived.
  Future<void> get complete {
    if (done) return Future<void>.value();
    final finish = Completer<void>();
    late StreamSubscription<void> sub;
    sub = updates.stream.listen((_) {
      if (!done) return;
      sub.cancel();
      if (!finish.isCompleted) finish.complete();
    });
    return finish.future;
  }

  /// Play time of the bytes so far, from the first MP3 frame's bit rate.
  Duration? get length {
    final rate = _kbps ??= _readKbps();
    if (rate == null) return null;
    return Duration(microseconds: buffer.length * 8000 ~/ rate);
  }

  int? _kbps;

  int? _readKbps() {
    const v1 = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320];
    const v2 = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160];
    var start = 0;
    // Skip an ID3 tag, which some encoders put first.
    if (buffer.length > 10 &&
        buffer[0] == 0x49 &&
        buffer[1] == 0x44 &&
        buffer[2] == 0x33) {
      start = 10 +
          (buffer[6] << 21 | buffer[7] << 14 | buffer[8] << 7 | buffer[9]);
    }
    for (var i = start; i + 2 < buffer.length; i++) {
      // Layer III frame sync.
      if (buffer[i] != 0xFF || (buffer[i + 1] & 0xE6) != 0xE2) continue;
      final index = buffer[i + 2] >> 4;
      if (index == 0 || index == 15) continue;
      return (buffer[i + 1] & 0x18) == 0x18 ? v1[index] : v2[index];
    }
    return null;
  }

  void _finish() {
    done = true;
    updates.add(null);
  }
}

class _StreamingMp3Source extends StreamAudioSource {
  _StreamingMp3Source(this._clip);

  final _Clip _clip;

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    // While downloading, the length is unknown: ignore any range and answer
    // from the first byte with a plain 200 (offset must then be null).
    if (!_clip.done) {
      return StreamAudioResponse(
        rangeRequestsSupported: false,
        sourceLength: null,
        contentLength: null,
        offset: null,
        stream: _read(0, null),
        contentType: 'audio/mpeg',
      );
    }
    final to = math.min(end ?? _clip.buffer.length, _clip.buffer.length);
    final from = math.min(start ?? 0, to);
    return StreamAudioResponse(
      rangeRequestsSupported: false,
      sourceLength: _clip.buffer.length,
      contentLength: to - from,
      offset: from,
      stream: _read(from, to),
      contentType: 'audio/mpeg',
    );
  }

  Stream<List<int>> _read(int from, int? end) async* {
    var position = from;
    while (true) {
      final limit =
          end == null ? _clip.buffer.length : math.min(end, _clip.buffer.length);
      if (position < limit) {
        final part = _clip.buffer.sublist(position, limit);
        position = limit;
        yield part;
        continue;
      }
      if (_clip.done || (end != null && position >= end)) return;
      await _clip.updates.stream.first;
    }
  }
}

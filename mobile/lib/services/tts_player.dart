import 'package:flutter/foundation.dart';

import '../models/turn_models.dart';

abstract class TtsPlayer {
  /// The play methods complete when playback ends, pauses or is stopped.
  Future<void> play(AudioCue cue, {required String endpoint});

  /// Plays the saved audio of one AI message.
  Future<void> playMessage(int messageId, {required String voiceId});

  Future<void> playUrl(String url);

  Future<void> pause();

  /// Continues a paused clip from where it stopped.
  Future<void> resume();

  /// The message whose audio is currently loaded.
  int? get loadedMessageId;

  Future<void> stop();

  Future<void> dispose();
}

/// Where playback of the current clip is.
class SpeechProgress {
  const SpeechProgress(this.position, {this.total, this.buffered});

  final Duration position;

  /// Known once the whole clip has arrived.
  final Duration? total;

  /// Length of the audio received so far.
  final Duration? buffered;

  /// 0..1 of a clip that speaks [characters] characters. There are no word
  /// timestamps, so this is an estimate.
  double fraction(int characters) {
    var length = total ?? Duration(milliseconds: characters * 70);
    final got = buffered;
    if (total == null && got != null && got > length) length = got;
    if (length <= Duration.zero) return 0;
    return (position.inMicroseconds / length.inMicroseconds).clamp(0.0, 1.0);
  }
}

/// A player that reports [SpeechProgress]; null until audio is heard.
abstract class SpeechProgressSource {
  ValueListenable<SpeechProgress?> get progress;
}

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/api_client.dart';
import '../models/turn_models.dart';
import '../models/voice_session_state.dart';
import '../services/live_stt_service.dart';
import '../services/stt_service.dart';
import '../services/tts_player.dart';
import '../services/voice_capture.dart';

/// Shared listen -> transcribe -> reply -> speak loop.
abstract class VoiceSessionViewModel extends ChangeNotifier {
  VoiceSessionViewModel({
    required VoiceCapture capture,
    required SttService stt,
    required TtsPlayer tts,
    required String Function() nativeLang,
    required String Function() targetLang,
    required this.voiceId,
    this.endingDuration = const Duration(milliseconds: 800),
    this.liveStt,
  })  : _capture = capture,
        _stt = stt,
        _tts = tts,
        _nativeLang = nativeLang,
        _targetLang = targetLang;

  final VoiceCapture _capture;
  final SttService _stt;
  final TtsPlayer _tts;
  final String Function() _nativeLang;
  final String Function() _targetLang;
  final Duration endingDuration;

  /// Streaming speech to text; without it the whole clip is uploaded.
  final LiveSttService? liveStt;
  LiveSttSession? _live;

  /// Transcript of the utterance being spoken or just finished.
  String partial = '';

  final ValueNotifier<SpeechProgress?> _noProgress = ValueNotifier(null);

  /// Position of the reply being heard; null until its audio starts.
  ValueListenable<SpeechProgress?> get speechProgress {
    final tts = _tts;
    return tts is SpeechProgressSource
        ? (tts as SpeechProgressSource).progress
        : _noProgress;
  }

  bool get reportsProgress => _tts is SpeechProgressSource;

  /// Characters in the audio of the last reply, which may repeat a phrase.
  int get spokenLength =>
      _lastCues.fold(
        0,
        (total, cue) =>
            total + stripSoundTags(cue.text).replaceAll(RegExp(r'\s*\([^()]*\)'), '').length,
      );

  /// The answer button just tapped, until the reply arrives.
  String? selectedOption;
  String? _queuedOption;

  /// The next question, held back until the check has been heard.
  ChatMessage? _pendingQuestion;
  List<AudioCue> _pendingCues = const [];

  String voiceId;
  String? sessionId;
  final List<ChatMessage> messages = [];
  OrbState orbState = OrbState.idle;
  bool active = false;
  bool muted = false;
  bool thinking = false;
  bool userSpeaking = false;
  bool micDenied = false;
  String? error;

  /// Separate from notifyListeners so that only the orb repaints.
  final ValueNotifier<double> level = ValueNotifier(0);

  int _epoch = 0;
  bool _busy = false;
  bool _paused = false;
  bool _held = false;
  bool _interrupted = false;
  bool _disposed = false;

  /// The AI message being spoken right now.
  int? playingId;
  bool _resumable = false;
  List<AudioCue> _lastCues = const [];
  ChatMessage? _queued;

  ChatMessage? get _lastReply {
    for (final m in messages.reversed) {
      if (!m.fromUser) return m;
    }
    return null;
  }

  bool get canReplay => active && _lastReply != null;

  /// The new reply being heard for the first time; only this one is typed out.
  ChatMessage? typing;

  /// The AI message whose audio is playing now.
  ChatMessage? get speakingMessage {
    if (orbState != OrbState.speaking) return null;
    if (playingId == null) return _lastReply;
    return messages
        .where((m) => !m.fromUser && m.id == playingId)
        .firstOrNull;
  }

  /// The message that was paused part way, if it can still continue.
  ChatMessage? get pausedMessage => !_resumable
      ? null
      : messages
          .where((m) =>
              !m.fromUser && m.id != null && m.id == _tts.loadedMessageId)
          .firstOrNull;

  /// Language sent to speech to text.
  String get sttLang => 'unknown';

  /// Whether an empty transcript is sent on, so the server can ask again.
  @protected
  bool get repliesToSilence => false;

  /// Runs once when a new session starts, before the mic opens.
  @protected
  Future<void> openSession() async {}

  String get nativeLang => _nativeLang();
  String get targetLang => _targetLang();

  String get ttsPath;

  Future<TurnResult> sendTurn(String userText);

  @protected
  void onSessionCleared() {}

  Future<void> start() async {
    if (active || orbState == OrbState.ending) return;
    final epoch = _epoch;
    error = null;
    bool granted;
    try {
      granted = await _capture.hasPermission();
    } catch (_) {
      granted = false;
    }
    if (epoch != _epoch || _disposed || active) return;
    micDenied = !granted;
    if (!granted) {
      _notify();
      return;
    }
    active = true;
    muted = false;
    _paused = false;
    _busy = true;
    try {
      await openSession();
    } finally {
      if (epoch == _epoch) _busy = false;
    }
    if (epoch == _epoch) await _afterPlayback();
  }

  /// The small button: pause while speaking, otherwise continue the paused
  /// message or play the last reply. With [latestOnly], as on the voice screen,
  /// an older paused message is left alone.
  Future<void> togglePlay({bool latestOnly = false}) async {
    if (orbState == OrbState.speaking) {
      _interrupted = true;
      _resumable = true;
      typing = null;
      await _tts.pause();
      return;
    }
    final next = latestOnly ? _lastReply : pausedMessage ?? _lastReply;
    if (next != null) await playReply(next);
  }

  /// Sends a tapped or typed option, cutting off the question if it is playing.
  Future<void> chooseOption(String option) async {
    final text = option.trim();
    if (text.isEmpty || !active || thinking || selectedOption != null) return;
    if (orbState == OrbState.ending) return;
    if (_busy && orbState != OrbState.speaking) return;
    selectedOption = text;
    _paused = false;
    if (_busy) {
      _queuedOption = text;
      _interrupted = true;
      _notify();
      await _tts.stop();
      return;
    }
    await _sendOption(text);
  }

  Future<void> _sendOption(String text) async {
    final epoch = _epoch;
    _busy = true;
    _resumable = false;
    _dropLive();
    orbState = OrbState.thinking;
    level.value = 0;
    error = null;
    _notify();
    try {
      await _capture.stop();
      if (epoch != _epoch) return;
      await _exchange(text, epoch);
    } on ApiException catch (e) {
      if (epoch == _epoch) error = e.message;
    } catch (_) {
      if (epoch == _epoch) error = 'Something went wrong. Please try again.';
    } finally {
      if (epoch == _epoch) {
        _busy = false;
        thinking = false;
        selectedOption = null;
        await _afterPlayback();
      }
    }
  }

  /// Adds the learner's line, asks the server and speaks the reply.
  Future<void> _exchange(String text, int epoch) async {
    // Answering before the question appeared: keep the conversation in order.
    final unasked = _pendingQuestion;
    if (unasked != null) {
      _pendingQuestion = null;
      messages.add(unasked);
    }
    if (text.isNotEmpty) {
      messages.add(ChatMessage(fromUser: true, text: text));
    }
    thinking = true;
    _notify();

    final result = await sendTurn(text);
    if (epoch != _epoch) return;
    sessionId = result.sessionId ?? sessionId;
    thinking = false;
    selectedOption = null;
    final reply = ChatMessage(
      fromUser: false,
      text: result.replyText,
      id: result.messageId,
      extra: result.replyExtra,
      options: result.options,
    );
    if (result.feedback.isNotEmpty && result.audioCues.length > 1) {
      messages.add(ChatMessage(
        fromUser: false,
        text: result.feedback,
        id: result.feedbackId,
      ));
      // _afterPlayback asks the question once the check is over.
      _pendingQuestion = reply;
      _pendingCues = result.audioCues.sublist(1);
      await speakReply(
        result.feedbackId,
        result.audioCues.sublist(0, 1),
        epoch,
      );
      return;
    }
    if (reply.text.isNotEmpty) messages.add(reply);
    await speakReply(result.messageId, result.audioCues, epoch);
  }

  /// Shows the held question and speaks it.
  Future<void> _askQuestion(ChatMessage question) async {
    final epoch = _epoch;
    _pendingQuestion = null;
    _busy = true;
    _resumable = false;
    _interrupted = false;
    try {
      // The mic may be open after a pause.
      _dropLive();
      await _capture.stop();
      if (epoch != _epoch) return;
      messages.add(question);
      await speakReply(question.id, _pendingCues, epoch);
    } on ApiException catch (e) {
      if (epoch == _epoch) error = e.message;
    } catch (_) {
      if (epoch == _epoch) error = 'Could not play the question.';
    } finally {
      if (epoch == _epoch) {
        _busy = false;
        await _afterPlayback();
      }
    }
  }

  /// Plays one AI message from its saved audio.
  Future<void> playReply(ChatMessage message) async {
    if (!active) return;
    if (orbState == OrbState.speaking) {
      if (message.id == playingId) return togglePlay();
      _queued = message;
      _interrupted = true;
      typing = null;
      await _tts.stop();
      return;
    }
    if (_busy) return;
    final epoch = _epoch;
    final isLast = identical(message, _lastReply);
    final resume = _resumable &&
        message.id != null &&
        _tts.loadedMessageId == message.id;
    _busy = true;
    _paused = false;
    _interrupted = false;
    _resumable = false;
    error = null;
    level.value = 0;
    orbState = OrbState.speaking;
    playingId = message.id;
    typing = null;
    _notify();
    try {
      await _capture.stop();
      if (epoch != _epoch || _interrupted || _paused) return;
      if (resume) {
        await _tts.resume();
      } else if (message.id != null) {
        await _tts.playMessage(message.id!, voiceId: voiceId);
      } else if (isLast) {
        for (final cue in _lastCues) {
          if (epoch != _epoch || _interrupted || _paused) break;
          await _tts.play(cue.withVoice(voiceId), endpoint: ttsPath);
        }
      }
    } on ApiException catch (e) {
      if (epoch == _epoch) error = e.message;
    } catch (_) {
      if (epoch == _epoch) error = 'Could not play this reply.';
    } finally {
      if (epoch == _epoch) {
        _busy = false;
        await _afterPlayback();
      }
    }
  }

  Future<void> _afterPlayback() async {
    playingId = null;
    typing = null;
    final option = _queuedOption;
    _queuedOption = null;
    if (option != null && !_paused) {
      orbState = OrbState.idle;
      return _sendOption(option);
    }
    final next = _queued;
    _queued = null;
    if (next != null && !_paused) {
      orbState = OrbState.idle;
      return playReply(next);
    }
    // A paused check keeps the question back until it is played to the end.
    final question = _pendingQuestion;
    if (question != null && !_paused && !_held && !_resumable) {
      return _askQuestion(question);
    }
    await _listen();
  }

  Future<void> toggleMic() async {
    if (!active) return start();
    muted = !muted;
    _paused = false;
    if (muted) {
      _dropLive();
      await _capture.stop();
      level.value = 0;
      if (!_busy) orbState = OrbState.idle;
      _notify();
    } else if (!_busy) {
      await _afterPlayback();
    } else {
      _notify();
    }
  }

  /// Tap on the orb: starts a session, or interrupts the spoken reply.
  Future<void> tapOrb() async {
    if (!active) return start();
    if (orbState == OrbState.speaking) {
      _interrupted = true;
      await _tts.stop();
    }
  }

  /// Mutes and silences, keeping the conversation (tab switch, background).
  Future<void> pause() async {
    if (!active) return;
    muted = true;
    _paused = true;
    if (_queuedOption != null) {
      _queuedOption = null;
      selectedOption = null;
    }
    level.value = 0;
    _dropLive();
    if (!_busy) orbState = OrbState.idle;
    _notify();
    await Future.wait([_capture.stop(), _tts.stop()]);
  }

  /// Temporarily closes the mic, for example while previewing voices.
  Future<void> holdCapture() async {
    _held = true;
    _dropLive();
    await _capture.stop();
    if (!_disposed) level.value = 0;
  }

  Future<void> releaseCapture() async {
    _held = false;
    if (active && !_busy) await _afterPlayback();
  }

  Future<void> end() async {
    if (!active || orbState == OrbState.ending) return;
    final epoch = ++_epoch;
    _dropLive();
    orbState = OrbState.ending;
    thinking = false;
    level.value = 0;
    _notify();
    await Future.wait([
      _capture.stop(),
      _tts.stop(),
      Future<void>.delayed(endingDuration),
    ]);
    if (epoch != _epoch) return;
    _clear();
    _notify();
  }

  /// Drops the conversation at once, without the ending animation.
  Future<void> reset() async {
    _epoch++;
    _clear();
    _notify();
    await Future.wait([_capture.stop(), _tts.stop()]);
  }

  /// Loads a saved conversation; the mic stays off until the user taps it.
  Future<void> restore(String id, List<ChatMessage> saved) async {
    await reset();
    sessionId = id;
    messages.addAll(saved);
    active = true;
    muted = true;
    _notify();
  }

  void setVoice(String id) {
    voiceId = id;
    _notify();
  }

  void _clear() {
    active = false;
    muted = false;
    thinking = false;
    _dropLive();
    _busy = false;
    _paused = false;
    playingId = null;
    typing = null;
    _resumable = false;
    _lastCues = const [];
    _queued = null;
    _queuedOption = null;
    _pendingQuestion = null;
    selectedOption = null;
    messages.clear();
    sessionId = null;
    error = null;
    orbState = OrbState.idle;
    level.value = 0;
    onSessionCleared();
  }

  Future<void> _listen() async {
    if (_disposed || !active) return;
    if (muted || _held) {
      orbState = OrbState.idle;
      level.value = 0;
      _notify();
      return;
    }
    final epoch = _epoch;
    orbState = OrbState.listening;
    _notify();
    final capture = _capture;
    if (capture is FrameSource) {
      (capture as FrameSource).onFrame = (pcm) {
        if (epoch == _epoch) _live?.add(pcm);
      };
    }
    try {
      await _capture.start(
        onUtterance: (wav) {
          if (epoch == _epoch) unawaited(handleUtterance(wav));
        },
        onSpeechStart: () {
          debugPrint('start_speech');
          if (epoch != _epoch) return;
          _resumable = false;
          _dropLive();
          userSpeaking = true;
          if (capture is FrameSource) {
            _live = liveStt?.open(
              onPartial: (text) {
                if (epoch != _epoch) return;
                partial = text;
                _notify();
              },
            );
          }
          _notify();
        },
        onLevel: (value) {
          if (epoch == _epoch) level.value = value;
        },
        onError: (_) => _fail('The microphone stopped. Tap the mic again.'),
      );
    } catch (_) {
      _fail('Could not start the microphone. Tap the mic to retry.');
    }
  }

  void _dropLive() {
    _live?.cancel();
    _live = null;
    userSpeaking = false;
    partial = '';
  }

  void _fail(String message) {
    if (_disposed) return;
    _dropLive();
    error = message;
    muted = true;
    orbState = OrbState.idle;
    level.value = 0;
    _notify();
  }

  Future<void> handleUtterance(Uint8List wav) async {
    if (!active || _busy) return;
    final epoch = _epoch;
    _busy = true;
    userSpeaking = false;
    final live = _live;
    _live = null;
    debugPrint('end_of_speech');
    orbState = OrbState.thinking;
    level.value = 0;
    error = null;
    _notify();
    try {
      await _capture.stop();
      // Null when there is no socket or it failed: upload the recorded clip.
      final heard = await live?.finish();
      if (epoch != _epoch) return;
      final text =
          (heard ?? await _stt.transcribe(wav, languageCode: sttLang)).trim();
      if (epoch != _epoch) return;
      if (text.isEmpty) debugPrint('empty_transcript');
      // The detector only reports a human voice, so practice always answers.
      if (text.isEmpty && !repliesToSilence) return;
      partial = '';
      _resumable = false;
      await _exchange(text, epoch);
    } on ApiException catch (e) {
      if (epoch == _epoch) error = e.message;
    } catch (_) {
      if (epoch == _epoch) error = 'Something went wrong. Please try again.';
    } finally {
      if (epoch == _epoch) {
        _busy = false;
        thinking = false;
        partial = '';
        await _afterPlayback();
      }
    }
  }

  @protected
  Future<void> speakReply(int? messageId, List<AudioCue> cues, int epoch) async {
    _lastCues = cues;
    if ((cues.isEmpty && messageId == null) || _paused) return;
    _interrupted = false;
    orbState = OrbState.speaking;
    playingId = messageId;
    typing = _lastReply;
    _notify();
    if (messageId != null) {
      // One saved file holds the whole reply.
      await _tts.playMessage(messageId, voiceId: voiceId);
      return;
    }
    for (final cue in cues) {
      if (epoch != _epoch || _interrupted || _paused) break;
      // The voice chosen on this device is always the one sent to TTS.
      await _tts.play(cue.withVoice(voiceId), endpoint: ttsPath);
    }
  }

  /// Changes whenever the conversation is cleared.
  @protected
  int get epoch => _epoch;

  @protected
  void refresh() => _notify();

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    _live?.cancel();
    _noProgress.dispose();
    unawaited(_capture.dispose());
    unawaited(_tts.dispose());
    level.dispose();
    super.dispose();
  }
}
